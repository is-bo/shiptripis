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
    # Each rule below belongs to its own channels. Most members have a handful
    # of them, so only their rules are asked; `channels` also bounds the rows,
    # so one that arrives in between waits for the next read.
    channels = set(rows.values_list("channel", flat=True).distinct())
    rows = rows.filter(channel__in=channels)
    whens = []

    def present(*names):
        return not channels.isdisjoint(names)

    def with_ids(*names):
        # Legacy payloads are untyped. Bound and validate IDs before casting so a
        # malformed historic event cannot break the entire inbox.
        return rows.alias(**{f"_{name}": Case(
            When(**{f"payload__{name}__regex": r"^[1-9][0-9]{0,17}$"},
                 then=Cast(KeyTextTransform(name, "payload"), BigIntegerField())),
            default=Value(None), output_field=BigIntegerField(),
        ) for name in names})

    deals = Deal.objects.filter(Q(sender=user) | Q(traveler=user)).filter(
        Q(pk=OuterRef("_deal_id")) | Q(match_id=OuterRef("_match_id"))
    )
    if present(
        "offer.accepted", "payment.failed", "payment.required", "rating.required", "rating.prompt",
        "dispute.action_required", "recipient.required", "handover.delivery_code_available",
        "journey.schedule_change_proposed",
    ):
        rows = with_ids("deal_id", "match_id")
    if present("offer.accepted", "payment.failed", "payment.required"):
        rows = rows.alias(
            _owned_deal=Exists(deals),
            _payment=Exists(deals.filter(activity_q("active"), sender=user, funded_at__isnull=True)),
        )
        whens.append(When(
            channel__in=["offer.accepted", "payment.failed", "payment.required"], _owned_deal=True,
            then=~Q(_payment=True)))
    if present("journey.leg_reminder"):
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
        rows = with_ids("leg_id", "journey_id")
        rows = rows.annotate(_leg_position=Subquery(leg_position)).alias(
            _progress_kind=KeyTextTransform("progress_kind", "payload")
        ).alias(
            _leg_reported=Exists(reported.filter(leg__journey__traveler=user)),
            _leg_superseded=Exists(superseded.filter(leg__journey__traveler=user)),
        )
        whens.append(When(
            channel="journey.leg_reminder",
            then=Q(_leg_reported=True) | Q(_leg_superseded=True)))
    if present("journey.schedule_change_proposed"):
        # L9A: new times wait on this sender's answer only while their consent is
        # pending on a change that is still waiting.
        awaiting_answer = JourneyScheduleChangeConsent.objects.filter(
            change_id=OuterRef("_schedule_change_id"),
            deal_id=OuterRef("_deal_id"),
            deal__sender=user,
            state=JourneyScheduleChangeConsent.State.PENDING,
            change__status="pending_senders",
        )
        rows = with_ids("schedule_change_id")
        rows = rows.alias(_awaiting_answer=Exists(awaiting_answer))
        whens.append(When(
            channel="journey.schedule_change_proposed", then=~Q(_awaiting_answer=True)))
    if present("rating.required", "rating.prompt"):
        rated = Rating.objects.filter(deal_id=OuterRef("pk"), rater=user)
        rateable = with_review_deadline(deals).filter(
            review_window_open_q(at=at)
        ).alias(_rated=Exists(rated)).filter(_rated=False)
        rows = rows.alias(_rating=Exists(rateable))
        whens.append(When(
            channel__in=["rating.required", "rating.prompt"], then=~Q(_rating=True)))
    if present("dispute.action_required"):
        prior_dispute = Dispute.objects.filter(
            deal_id=OuterRef("pk"), status__in=[*Dispute.ACTIVE_STATUSES, "resolved"])
        disputable = deals.filter(
            Q(status__in=IN_CARRIAGE_STATUSES)
            | (Q(delivery_confirmed_at__isnull=False) &
               (Q(protection_ends_at__gt=at) | Q(protection_ends_at__isnull=True)))
        ).alias(_prior=Exists(prior_dispute)).filter(_prior=False)
        rows = rows.alias(_dispute=Exists(disputable))
        whens.append(When(channel="dispute.action_required", then=~Q(_dispute=True)))
    if present("recipient.required"):
        rows = rows.alias(_recipient=Exists(deals.filter(
            sender=user, funded_at__isnull=False, recipient__isnull=True,
        ).filter(activity_q("active"))))
        whens.append(When(channel="recipient.required", then=~Q(_recipient=True)))
    if present("handover.delivery_code_available"):
        rows = rows.alias(_delivery_code=Exists(deals.filter(
            sender=user, delivery_confirmed_at__isnull=True, funded_at__isnull=False,
        ).filter(activity_q("active"))))
        whens.append(When(
            channel="handover.delivery_code_available", then=~Q(_delivery_code=True)))
    if present("chat.message.new", "support.message.new"):
        rows = with_ids("message_id")
    if present("chat.message.new"):
        rows = rows.alias(_chat=Exists(
            ChatMessage.objects.filter(pk=OuterRef("_message_id"), read_at__isnull=True)
            .filter(Q(match__sender=user) | Q(match__traveler=user)).exclude(sender=user)))
        whens.append(When(channel="chat.message.new", then=~Q(_chat=True)))
    if present("support.message.new"):
        rows = rows.alias(_support=Exists(SupportMessage.objects.filter(
            pk=OuterRef("_message_id"), read_at__isnull=True, from_staff=True,
            thread__member=user)))
        whens.append(When(channel="support.message.new", then=~Q(_support=True)))
    if present("offer.created", "offer.updated", "offer.response_reminder"):
        rows = with_ids("offer_id")
        total_reminders = (
            _current_total_reminders(user, rows, at) if present("offer.updated") else []
        )
        rows = rows.alias(_offer=Exists(
            Offer.objects.filter(Q(match__sender=user) | Q(match__traveler=user))
            .filter(pk=OuterRef("_offer_id"), status="pending")
            .exclude(proposer=user)
            .filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))))
        whens += [
            When(channel="offer.updated", payload__kind="offer_total_changed",
                 then=~Q(event_id__in=total_reminders) if total_reminders else Value(True)),
            When(channel__in=["offer.created", "offer.updated", "offer.response_reminder"],
                 then=~Q(_offer=True)),
        ]
    if present("payout.status_changed"):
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
        eur_reqs = summary["eur"].get("requirements") or {}
        eur_requirements_clear = bool(
            summary["eur"]["ready"]
            and not eur_reqs.get("items")
            and not eur_reqs.get("payouts_paused")
        )
        whens += [
            When(channel="payout.status_changed", payload__event="setup_required",
                 then=~Q(payload__payout_reference__in=setup_pending) if setup_pending else Value(True)),
            When(channel="payout.status_changed", payload__event="profile_needs_attention", payload__currency="EUR",
                 then=Value(summary["eur"]["ready"])),
            When(channel="payout.status_changed",
                 payload__event__in=(
                     "requirements_needed",
                     "requirements_deadline_7d",
                     "requirements_deadline_1d",
                     "payouts_paused",
                 ),
                 payload__currency="EUR",
                 then=Value(eur_requirements_clear)),
            When(channel="payout.status_changed", payload__event="profile_needs_attention", payload__currency="DZD",
                 then=Value(summary["dzd"]["ready"])),
        ]
    whens.append(When(channel__in=["deal.updated", "offer.economics_changed"], then=Value(True)))
    return rows.annotate(resolved=Case(
        *whens, default=Q(read_at__isnull=False), output_field=BooleanField(),
    ))
