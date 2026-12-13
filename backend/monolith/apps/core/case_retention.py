"""Eligibility shared by every case-linked privacy sweep.

Callers lock the case before checking. A cursor is only a scheduling hint. It
must never be used as proof that a row is eligible for erasure.
"""

from datetime import timedelta

from django.core.cache import cache
from django.utils import timezone
from django.db.models import Exists, F, OuterRef, Q

from apps.chat.models import ChatMessageReport
from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.models import RetentionHold
from apps.core.retention_policy import InvalidRetentionPolicy, retention_days
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.finance.models import (
    FinanceHold,
    PaymentAttempt,
    PaymentOrder,
    PaymentProvider,
    PaymentProviderEvent,
    ProviderDispute,
    PaymentRefund,
    Payout,
    StripeDisbursement,
    StripeDisbursementAllocation,
)
from apps.finance.operations import payment_attention_queryset
from apps.parcels.models import ParcelRequest
from apps.problems.models import ShipmentProblem

CLOSED_DEALS = (
    Deal.Status.COMPLETED,
    Deal.Status.EXPIRED,
    Deal.Status.CANCELLED,
    Deal.Status.REFUNDED,
    Deal.Status.PARTIALLY_REFUNDED,
)


def candidate_ids(scope, queryset, limit, *, advance=True):
    """Rotate past long holds and failed deletes. Each pass reads at most limit keys."""
    if limit <= 0:
        return []
    key = f"retention:cursor:{scope}"
    after = cache.get(key, 0)
    ids = queryset.order_by("pk").values_list("pk", flat=True)
    batch = list(ids.filter(pk__gt=after)[:limit])
    if after and len(batch) < limit:
        batch.extend(ids.filter(pk__lte=after)[: limit - len(batch)])
    if advance:
        cache.set(key, batch[-1] if batch else 0, timeout=None)
    return batch


def on_hold(user_id):
    return RetentionHold.objects.filter(
        user_id=user_id, released_at__isnull=True
    ).exists()


def _card_evidence_needed(attempts, now):
    # Both checkout rails take cards. A refund never shortens the chargeback window.
    cards = attempts.filter(provider__in=(PaymentProvider.STRIPE, PaymentProvider.CHARGILY))
    if cards.filter(status=PaymentAttempt.Status.SUCCEEDED).exclude(
        succeeded_at__lte=now - timedelta(days=180)
    ).exists():
        return True

    # A signed provider dispute can arrive before its source FK is populated.
    charges = cards.filter(
        provider=OuterRef("provider"), provider_mode=OuterRef("provider_mode")
    ).exclude(provider_charge_id="").values("provider_charge_id")
    return ProviderDispute.objects.filter(
        Q(source_attempt__in=cards) | Q(source_charge_id__in=charges)
    ).exclude(status__in=("won", "lost", "warning_closed")).exists()


def _unsettled_bank_payouts(payouts, cutoff):
    # Periodic checks also run on settled payouts. An unresolved bank event or
    # a verified failure awaiting reversal evidence must protect the case.
    events = PaymentProviderEvent.objects.filter(
        provider="stripe", endpoint_scope="connect", signature_verified=True,
        provider_mode=OuterRef("disbursement__provider_mode"),
        provider_account_id=OuterRef("disbursement__account__provider_account_id"),
        object_id=OuterRef("disbursement__provider_payout_id"),
    ).exclude(processing_result__in=("applied", "ignored"))
    settled = StripeDisbursementAllocation.objects.filter(
        active=True,
        disbursement__status=StripeDisbursement.Status.PAID,
        disbursement__paid_at__lte=cutoff,
        disbursement__provider_payout_id=F("payout__provider_payout_id"),
        disbursement__operations__kind="bank_payout_create",
        disbursement__operations__status="accepted",
        disbursement__operations__provider_object_status="paid",
    ).filter(~Exists(events))
    return payouts.filter(
        method=Payout.Method.STRIPE_TRANSFER, status=Payout.Status.PAID,
    ).exclude(pk__in=settled.values("payout_id")).exists()


def payments_due(orders, *, cutoff, payouts=None, now=None):
    """The provider and staff must have finished every obligation, including the deposit."""
    if orders.exclude(
        status__in=(
            PaymentOrder.Status.PAID,
            PaymentOrder.Status.REFUNDED,
            PaymentOrder.Status.PARTIALLY_REFUNDED,
            PaymentOrder.Status.CANCELLED,
        ),
        updated_at__lte=cutoff,
    ).exists():
        return False
    attempts = PaymentAttempt.objects.filter(order__in=orders)
    if attempts.exclude(
        status__in=PaymentAttempt.TERMINAL_STATUSES, updated_at__lte=cutoff
    ).exists():
        return False
    if _card_evidence_needed(attempts, now or timezone.now()):
        return False
    if payment_attention_queryset(attempts).exists():
        return False
    result = PaymentProviderEvent.ProcessingResult
    if (
        PaymentProviderEvent.objects.filter(
            Q(order__in=orders) | Q(attempt__in=attempts)
        )
        .exclude(processing_result__in=(result.APPLIED, result.IGNORED))
        .exists()
    ):
        return False
    if (
        PaymentRefund.objects.filter(order__in=orders)
        .exclude(
            status=PaymentRefund.Status.SUCCEEDED,
            requires_manual_action=False,
            succeeded_at__lte=cutoff,
        )
        .exists()
    ):
        return False
    holds = Q(source_attempt__in=attempts)
    if payouts is not None:
        if payouts.exclude(
            status__in=(Payout.Status.PAID, Payout.Status.CANCELLED),
            updated_at__lte=cutoff,
        ).exists() or _unsettled_bank_payouts(payouts, cutoff):
            return False
        holds |= Q(payout__in=payouts) | Q(
            account_id__in=payouts.values("stripe_account_id")
        )
    return (
        not FinanceHold.objects.filter(holds).exclude(cleared_at__lte=cutoff).exists()
    )


def deal_due(deal, *, cutoff, now=None):
    """A missing closure, ongoing case or recent release protects all related data."""
    if deal.status not in CLOSED_DEALS:
        return False
    closed = deal.completed_at or deal.cancelled_at or deal.updated_at
    if closed > cutoff or (
        deal.protection_ends_at and deal.protection_ends_at > cutoff
    ):
        return False
    if RetentionHold.objects.filter(
        user_id__in=(deal.sender_id, deal.traveler_id), released_at__isnull=True
    ).exists():
        return False
    if deal.disputes.exclude(
        Q(status=Dispute.Status.RESOLVED, resolved_at__lte=cutoff)
        | Q(status=Dispute.Status.CLOSED, closed_at__lte=cutoff)
    ).exists():
        return False
    if deal.problems.exclude(
        status=ShipmentProblem.Status.CLOSED, closed_at__lte=cutoff
    ).exists():
        return False
    if (
        ChatMessageReport.objects.filter(message__match_id=deal.match_id)
        .exclude(decided_at__lte=cutoff)
        .exists()
    ):
        return False
    if deal.arrival_reports.exclude(decided_at__lte=cutoff).exists():
        return False
    if deal.finance_holds.exclude(cleared_at__lte=cutoff).exists():
        return False
    orders = PaymentOrder.objects.filter(
        Q(deal_id=deal.pk)
        | Q(credited_into__deal_id=deal.pk)
        | Q(delivery_request_id=deal.delivery_request_id)
    )
    return payments_due(
        orders, cutoff=cutoff, now=now, payouts=Payout.objects.filter(deal_id=deal.pk)
    )


def delivery_media_expired(*, deal=None, parcel=None, staff_review=False):
    """Stop issuing links even if deletion is delayed by a storage outage."""
    if deal is not None and deal.status not in CLOSED_DEALS:
        return False
    if parcel is not None and parcel.status not in CLOSED_PARCELS:
        return False
    try:
        cutoff = timezone.now() - timedelta(days=retention_days()["delivery_media"])
    except (NoActiveBusinessSettings, InvalidRetentionPolicy):
        # Invalid settings cannot establish expiry. Only an authorized review
        # may still get a link, and callers check actual deletion separately.
        return not staff_review
    if deal is not None:
        return deal_due(deal, cutoff=cutoff)
    return request_due(parcel, cutoff, lock=False)


CLOSED_PARCELS = (
    ParcelRequest.Status.COMPLETED,
    ParcelRequest.Status.EXPIRED,
    ParcelRequest.Status.CANCELLED,
)


def request_due(request, cutoff, *, lock=True, now=None):
    deals = Deal.objects.filter(delivery_request_id=request.pk).order_by("pk")
    if lock:
        deals = deals.select_for_update(no_key=True)
    return (
        request.status in CLOSED_PARCELS
        and request.updated_at <= cutoff
        and not on_hold(request.sender_id)
        and all(deal_due(deal, cutoff=cutoff, now=now) for deal in deals)
        and payments_due(
            PaymentOrder.objects.filter(delivery_request_id=request.pk), cutoff=cutoff, now=now
        )
    )
