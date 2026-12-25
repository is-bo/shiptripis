"""Expire case contacts and chat copies while preserving financial identities."""

from datetime import timedelta

from django.db import transaction
from django.db.models import Exists, OuterRef, Q

from apps.accounts.models import TermsAcceptance
from apps.chat.models import ChatMessage
from apps.chat.moderation import forget_text_in_inbox
from apps.core.case_retention import (
    CLOSED_DEALS,
    candidate_ids,
    deal_due,
    on_hold,
    payments_due,
    request_due,
)
from apps.core.stored_photos import release_object
from apps.deals.models import Deal, DealRecipient
from apps.finance.models import (
    GuestPaymentLink,
    PaymentAttempt,
    PaymentOrder,
    PaymentProviderEvent,
)
from apps.finance.services import forget_checkout_email
from apps.notifications.models import OutboundMessage
from apps.parcels.models import ParcelRequest


def purge_chat(*, cutoff, now, limit):
    messages = ChatMessage.objects.filter(
        match__deal__status__in=CLOSED_DEALS, created_at__lte=cutoff
    ).exclude(body="", photo_key="")
    for pk in candidate_ids("chat", messages, limit):
        with transaction.atomic():
            deal = Deal.objects.select_for_update(no_key=True, of=("self",)).get(
                match__chat_messages__pk=pk
            )
            row = messages.select_for_update(of=("self",)).filter(pk=pk).first()
            if not row or not deal_due(deal, cutoff=cutoff, now=now):
                continue
            forget_text_in_inbox(row.pk)
            row.reports.update(note="", decision_reason="")
            if row.photo_key:
                release_object(row.photo_bucket, row.photo_key)
            # Keep the message id, dimensions (so photo_expired stays true) and
            # tombstone for retry and moderation history.
            row.body = ""
            row.photo_bucket = ""
            row.photo_key = ""
            row.photo_sha256 = ""
            row.removed_at = row.removed_at or now
            row.save(
                update_fields=(
                    "body",
                    "photo_bucket",
                    "photo_key",
                    "photo_sha256",
                    "removed_at",
                )
            )


SUPPORT_NO_DEAL_RETENTION = timedelta(days=90)


def purge_support(*, cutoff, now, limit):
    from apps.support.models import SupportMessage, SupportThread
    from apps.support.services import clear_message

    plain_cutoff = now - SUPPORT_NO_DEAL_RETENTION
    messages = SupportMessage.objects.filter(
        Q(deal__status__in=CLOSED_DEALS, created_at__lte=cutoff)
        | Q(
            deal__isnull=True,
            created_at__lte=plain_cutoff,
            thread__state__in=(
                SupportThread.State.WAITING_MEMBER,
                SupportThread.State.SOLVED,
            ),
        )
    ).exclude(body="", photo_key="")
    for pk in candidate_ids("support", messages, limit):
        with transaction.atomic():
            snapshot = (
                SupportMessage.objects.values("thread_id", "deal_id")
                .filter(pk=pk)
                .first()
            )
            if snapshot is None:
                continue
            if snapshot["deal_id"] is not None:
                deal = Deal.objects.select_for_update(no_key=True, of=("self",)).get(
                    pk=snapshot["deal_id"]
                )
                row = (
                    SupportMessage.objects.select_for_update(of=("self",))
                    .filter(pk=pk, deal_id=deal.pk, created_at__lte=cutoff)
                    .exclude(body="", photo_key="")
                    .first()
                )
                if not row or not deal_due(deal, cutoff=cutoff, now=now):
                    continue
            else:
                thread = SupportThread.objects.select_for_update(of=("self",)).get(
                    pk=snapshot["thread_id"]
                )
                if thread.state == SupportThread.State.WAITING_US or on_hold(
                    thread.member_id
                ):
                    continue
                row = (
                    SupportMessage.objects.select_for_update(of=("self",))
                    .filter(pk=pk, deal__isnull=True, created_at__lte=plain_cutoff)
                    .exclude(body="", photo_key="")
                    .first()
                )
                if not row:
                    continue
            clear_message(row, now=now)


def _clear_mail(messages, cutoff):
    # The transport may still need this address. Keep the whole contact
    # together until the last copy has finished dispatch.
    rows = messages.select_for_update().exclude(to_email="").order_by("pk")
    if any(
        row.status == OutboundMessage.Status.PENDING or row.updated_at > cutoff
        for row in rows
    ):
        return False
    rows.update(to_email="", context={}, secret_ref="", last_error="")
    return True


def _purge_recipients(cutoff, limit, now):
    recipients = DealRecipient.objects.filter(deal=OuterRef("pk"))
    messages = OutboundMessage.objects.exclude(to_email="")
    candidates = Deal.objects.filter(
        Exists(recipients) | Exists(messages.filter(deal=OuterRef("pk"))),
        status__in=CLOSED_DEALS,
    )
    for pk in candidate_ids("recipient", candidates, limit):
        with transaction.atomic():
            deal = Deal.objects.select_for_update(no_key=True).get(pk=pk)
            if not deal_due(deal, cutoff=cutoff, now=now):
                continue
            recipient = (
                DealRecipient.objects.select_for_update().filter(deal=deal).first()
            )
            if recipient and recipient.updated_at > cutoff:
                continue
            if _clear_mail(messages.filter(deal=deal), cutoff) and recipient:
                recipient.delete()


@transaction.atomic
def _purge_guest(snapshot, cutoff, now):
    # Posting deposits can be used by a later delivery on the same parcel.
    if snapshot.deal_id:
        deal = Deal.objects.select_for_update(no_key=True).get(pk=snapshot.deal_id)
        if not deal_due(deal, cutoff=cutoff, now=now):
            return
    elif snapshot.delivery_request_id:
        request = ParcelRequest.objects.select_for_update(no_key=True).get(
            pk=snapshot.delivery_request_id
        )
        if not request_due(request, cutoff, now=now):
            return
    else:
        return
    order = PaymentOrder.objects.select_for_update(no_key=True).get(pk=snapshot.pk)
    if (order.deal_id, order.delivery_request_id) != (
        snapshot.deal_id,
        snapshot.delivery_request_id,
    ):
        return
    if on_hold(order.owner_id) or not payments_due(
        PaymentOrder.objects.filter(pk=order.pk), cutoff=cutoff, now=now
    ):
        return
    links = GuestPaymentLink.objects.filter(order=order)
    if (
        links.filter(
            revoked_at__isnull=True, consumed_at__isnull=True, expires_at__gt=cutoff
        ).exists()
        or links.filter(Q(revoked_at__gt=cutoff) | Q(consumed_at__gt=cutoff)).exists()
    ):
        return
    messages = OutboundMessage.objects.filter(
        context__payment_reference=str(order.public_reference)
    )
    if not _clear_mail(messages, cutoff):
        return
    attempts = PaymentAttempt.objects.filter(order=order)
    attempts.exclude(guest_email="").update(guest_email="")
    forget_checkout_email(attempts.filter(guest_link__isnull=False))
    TermsAcceptance.objects.filter(guest_link__in=links).update(guest_email="")
    links.update(label="", token_seed="")
    # Preserve the original signed-event fingerprint for duplicate detection.
    events = PaymentProviderEvent.objects.select_for_update().filter(
        Q(order=order) | Q(attempt__in=attempts),
        normalized_event__has_key="guest_email",
    )
    for event in events:
        if event.normalized_event.get("guest_email"):
            del event.normalized_event["guest_email"]
            event.save(update_fields=("normalized_event",))


def purge_contacts(*, cutoff, limit, now=None):
    _purge_recipients(cutoff, limit, now)
    links = GuestPaymentLink.objects.filter(order=OuterRef("pk"))
    attempts = PaymentAttempt.objects.filter(order=OuterRef("pk")).exclude(
        guest_email=""
    )
    terms = TermsAcceptance.objects.filter(guest_link__order=OuterRef("pk")).exclude(
        guest_email=""
    )
    candidates = PaymentOrder.objects.filter(
        Exists(links.exclude(label="", token_seed=""))
        | Exists(attempts)
        | Exists(terms),
        updated_at__lte=cutoff,
    )
    for order in PaymentOrder.objects.filter(
        pk__in=candidate_ids("guest", candidates, limit)
    ):
        _purge_guest(order, cutoff, now)
