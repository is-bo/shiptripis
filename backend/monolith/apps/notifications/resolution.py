"""Owner-scoped SQL resolution before pagination; reading is independent.

Action notifications follow their authoritative entities. Informational events
remain in the inbox until viewed. History retains every row and original payload.
"""
from django.db.models import BigIntegerField, BooleanField, Case, CharField, Exists, F, OuterRef, Q, Subquery, Value, When
from django.db.models.functions import Cast
from django.db.models.fields.json import KeyTextTransform
from django.utils import timezone

from .models import Notification


def _current_total_reminders(user, notices, at):
    """Resolve earlier cuts when the price moves again, even without consent.

    Compute the same event IDs as acceptance using the live offer projection.
    The notice itself needs no price and the inbox owns no money calculation.
    """
    from apps.core import channels, redis_bus
    from apps.matching.models import Offer
    from apps.matching.offer_economics import (
        OfferEconomicsReader, needs_traveler_confirmation, total_change_key,
    )

    changed_offers = notices.filter(
        channel=channels.OFFER_UPDATED, payload__kind="offer_total_changed"
    ).annotate(changed_id=F("_offer_id")).values("changed_id")
    pending = Offer.objects.filter(
        pk__in=changed_offers, proposer=user, match__traveler=user,
        match__status="pending", match__parcel__status="open", status="pending",
    ).filter(
        Q(expires_at__isnull=True) | Q(expires_at__gt=at)
    ).select_related("match__parcel__deliveryrequest")
    reader = OfferEconomicsReader()
    current = []
    for offer in pending:
        total = reader.project(offer, offer.match)["traveler_total_minor"]
        if needs_traveler_confirmation(offer, total):
            current.append(redis_bus.idempotent_event_id(
                channels.OFFER_UPDATED, total_change_key(offer.pk, total)
            ))
    return current


def resolved_notifications(user, *, at=None):
    from apps.chat.models import ChatMessage
    from apps.deals.activity import activity_q
    from apps.deals.models import Deal
    from apps.disputes.models import Dispute
    from apps.finance.payout_mobile import payout_summary, payout_read_rows, page_context, payout_attention
    from apps.finance.models import Payout
    from apps.matching.models import Offer
    from apps.ratings.models import Rating
    from apps.trips.models import JourneyLeg, JourneyLegProgress, JourneyScheduleChangeConsent
    from apps.ratings.services import review_window_open_q, with_review_deadline
    from apps.deals.lifecycle import IN_CARRIAGE_STATUSES
    from apps.support.models import SupportMessage

    at = at or timezone.now()
    rows = Notification.objects.filter(recipient=user)
    # Legacy payloads are untyped. Bound and validate IDs before casting so a
    # malformed historic event cannot break the entire inbox.
    for name in (
        "deal_id",
        "match_id",
        "message_id",
        "offer_id",
        "leg_id",
        "journey_id",
        "schedule_change_id",
    ):
        rows = rows.alias(**{f"_{name}": Case(
            When(**{f"payload__{name}__regex": r"^[1-9][0-9]{0,17}$"},
                 then=Cast(KeyTextTransform(name, "payload"), BigIntegerField())),
            default=Value(None), output_field=BigIntegerField(),
        )})
    total_reminders = _current_total_reminders(user, rows, at)
    reported = JourneyLegProgress.objects.filter(
        leg_id=OuterRef("_leg_id"),
        kind=OuterRef("_progress_kind"),
        retracted_at__isnull=True,
    )
    # R3: a reminder is also answered when a later event of the same journey has
    # a live report: a later kind on the same leg (an arrival), or any kind on a
    # leg further along the trip. The notification leg's position is resolved on
    # the outer row; OuterRef does not reach through a nested subquery.
    leg_position = JourneyLeg.objects.filter(pk=OuterRef("_leg_id")).values("position")[:1]
    superseded = JourneyLegProgress.objects.filter(
        retracted_at__isnull=True,
        leg__journey_id=OuterRef("_journey_id"),
    ).filter(
        Q(leg_id=OuterRef("_leg_id"), kind=JourneyLegProgress.Kind.ARRIVED)
        | Q(leg__position__gt=OuterRef("_leg_position"))
    )
    # L9A: new times wait on this sender's answer only while their consent is
    # pending on a change that is still waiting.
    awaiting_answer = JourneyScheduleChangeConsent.objects.filter(
        change_id=OuterRef("_schedule_change_id"),
        deal_id=OuterRef("_deal_id"),
        deal__sender=user,
        state=JourneyScheduleChangeConsent.State.PENDING,
        change__status="pending_senders",
    )
    deals = Deal.objects.filter(Q(sender=user) | Q(traveler=user)).filter(
        Q(pk=OuterRef("_deal_id")) | Q(match_id=OuterRef("_match_id"))
    )
    rated = Rating.objects.filter(deal_id=OuterRef("pk"), rater=user)
    prior_dispute = Dispute.objects.filter(deal_id=OuterRef("pk"), status__in=[*Dispute.ACTIVE_STATUSES, "resolved"])
    rateable = with_review_deadline(deals).filter(
        review_window_open_q(at=at)
    ).alias(_rated=Exists(rated)).filter(_rated=False)
    disputable = deals.filter(
        Q(status__in=IN_CARRIAGE_STATUSES)
        | (Q(delivery_confirmed_at__isnull=False) &
           (Q(protection_ends_at__gt=at) | Q(protection_ends_at__isnull=True)))
    ).alias(_prior=Exists(prior_dispute)).filter(_prior=False)
    summary = payout_summary(user)
    # Funded setup events belong to their frozen instruction, never today's
    # preference. Reuse Finance's batched authoritative blocker projection.
    references = rows.filter(channel="payout.status_changed", payload__event="setup_required").annotate(
        reference=KeyTextTransform("payout_reference", "payload")).values("reference")
    payouts = list(payout_read_rows(Payout.objects.filter(traveler=user).exclude(status__in=["paid", "cancelled"]).alias(
        _reference=Cast("public_reference", CharField())).filter(_reference__in=references)))
    context = page_context(payouts, include_actions=False)
    setup_pending = [str(p.public_reference) for p in payouts if
                     payout_attention(p, context=context)["block_reason"] in
                     ("payout_setup_required", "payout_profile_needs_attention")]
    rows = rows.annotate(_leg_position=Subquery(leg_position))
    rows = rows.alias(_progress_kind=KeyTextTransform("progress_kind", "payload")).alias(
        _owned_deal=Exists(deals),
        _payment=Exists(deals.filter(activity_q("active"), sender=user, funded_at__isnull=True)),
        _rating=Exists(rateable),
        _dispute=Exists(disputable),
        _recipient=Exists(deals.filter(sender=user, funded_at__isnull=False,
                                       recipient__isnull=True).filter(activity_q("active"))),
        _delivery_code=Exists(deals.filter(sender=user, delivery_confirmed_at__isnull=True,
                                           funded_at__isnull=False).filter(activity_q("active"))),
        _leg_reported=Exists(reported.filter(leg__journey__traveler=user)),
        _leg_superseded=Exists(superseded.filter(leg__journey__traveler=user)),
        _awaiting_answer=Exists(awaiting_answer),
        _chat=Exists(ChatMessage.objects.filter(pk=OuterRef("_message_id"), read_at__isnull=True)
                     .filter(Q(match__sender=user) | Q(match__traveler=user)).exclude(sender=user)),
        _support=Exists(SupportMessage.objects.filter(
            pk=OuterRef("_message_id"), read_at__isnull=True, from_staff=True, thread__member=user)),
        _offer=Exists(Offer.objects.filter(Q(match__sender=user) | Q(match__traveler=user))
                      .filter(pk=OuterRef("_offer_id"), status="pending")
                      .exclude(proposer=user)
                      .filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))),
    )
    return rows.annotate(resolved=Case(
        When(channel__in=["offer.accepted", "payment.failed", "payment.required"], _owned_deal=True,
             then=~Q(_payment=True)),
        When(
            channel="journey.leg_reminder",
            then=Q(_leg_reported=True) | Q(_leg_superseded=True),
        ),
        When(channel="journey.schedule_change_proposed", then=~Q(_awaiting_answer=True)),
        When(channel__in=["rating.required", "rating.prompt"], then=~Q(_rating=True)),
        When(channel="dispute.action_required", then=~Q(_dispute=True)),
        When(channel="recipient.required", then=~Q(_recipient=True)),
        When(channel="handover.delivery_code_available", then=~Q(_delivery_code=True)),
        When(channel="chat.message.new", then=~Q(_chat=True)),
        When(channel="support.message.new", then=~Q(_support=True)),
        When(channel="offer.updated", payload__kind="offer_total_changed",
             then=~Q(event_id__in=total_reminders) if total_reminders else Value(True)),
        When(channel__in=["offer.created", "offer.updated", "offer.response_reminder"],
             then=~Q(_offer=True)),
        When(channel="payout.status_changed", payload__event="setup_required",
             then=~Q(payload__payout_reference__in=setup_pending) if setup_pending else Value(True)),
        When(channel="payout.status_changed", payload__event="profile_needs_attention", payload__currency="EUR",
             then=Value(summary["eur"]["ready"])),
        When(channel="payout.status_changed", payload__event="profile_needs_attention", payload__currency="DZD",
             then=Value(summary["dzd"]["ready"])),
        When(channel__in=["deal.updated", "offer.economics_changed"], then=Value(True)),
        default=Q(read_at__isnull=False), output_field=BooleanField(),
    ))
