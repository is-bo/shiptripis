"""Transactional domain services for ParcelRequest lifecycle changes."""

from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal

from django.db import transaction
from django.utils import timezone

from apps.core import channels, redis_bus
from apps.core.business_settings import get_active_business_settings
from apps.core.event_resources import match_resources
from apps.core.financial_locks import lock_request_graph
from apps.finance.models import PaymentOrder, PaymentRefund, ScheduledJob
from apps.finance.services import (
    cancel_order,
    posting_settings_version,
    refund_order_in_full,
    schedule_job,
)
from apps.matching.compatibility import ACTIVE_DEAL_STATUSES
from apps.matching.models import Match, MatchEvent, Offer
from apps.matching.policy import Phase2Policy
from apps.matching.posting_pricing import paid_reward_covers

from .models import DeliveryRequest, ParcelRequest
from .serializers import validate_ready_window, validate_route_places


CANCELLABLE_STATUSES = frozenset(
    {
        ParcelRequest.Status.OPEN,
        ParcelRequest.Status.AWAITING_DEPOSIT,
        ParcelRequest.Status.PENDING_APPROVAL,
    }
)
#: The app's two size cards, longest side first (T2). They mirror `_SizePreset`
#: in mobile/lib/features/requests/request_create_screen.dart.
SMALL_PARCEL_MAX_CM = (30, 20, 15)
MEDIUM_PARCEL_MAX_CM = (40, 30, 20)


def effective_weight_kg(
    *, category: str, actual_weight_kg: Decimal | None
) -> Decimal | None:
    """The weight a request is priced and stored with.

    A documents envelope has no weight of its own: it prices and stores with
    the marketplace's weight step, so the row still carries the physical number
    pricing, capacity and the V1 constraint read. Every other category keeps
    the weight its sender declared.
    """

    if category != ParcelRequest.ItemType.DOCUMENTS:
        return actual_weight_kg
    return Phase2Policy.from_settings(
        get_active_business_settings()
    ).weight_increment_kg


def parcel_size_class(delivery_request: DeliveryRequest) -> str | None:
    """The size card a parcel fits, from its dimensions taken longest side first.

    "small" and "medium" are the app's cards; anything bigger is "large". A
    documents envelope is always small, and a parcel the sender gave no
    dimensions for has an unknown size (None) and is never refused for it.
    """

    if delivery_request.is_envelope:
        return "small"
    sides = (
        delivery_request.length_cm,
        delivery_request.width_cm,
        delivery_request.height_cm,
    )
    if any(side is None for side in sides):
        return None
    longest_first = sorted(sides, reverse=True)
    for size, bounds in (
        ("small", SMALL_PARCEL_MAX_CM),
        ("medium", MEDIUM_PARCEL_MAX_CM),
    ):
        if all(side <= bound for side, bound in zip(longest_first, bounds, strict=True)):
            return size
    return "large"


class ParcelCancellationError(RuntimeError):
    code = "parcel_cancellation_failed"


class ParcelCancellationForbidden(ParcelCancellationError):
    code = "parcel_cancellation_forbidden"


class ParcelHasDeal(ParcelCancellationError):
    code = "deal_cancellation_not_available"


class ParcelNotCancellable(ParcelCancellationError):
    code = "parcel_not_cancellable"

    def __init__(self, parcel_status: str):
        super().__init__(f"Cannot cancel a parcel in status '{parcel_status}'.")
        self.parcel_status = parcel_status


class ParcelUpdateError(RuntimeError):
    code = "parcel_update_failed"


class ParcelUpdateForbidden(ParcelUpdateError):
    code = "parcel_update_forbidden"


class ParcelUpdateHasDeal(ParcelUpdateError):
    code = "parcel_has_deal"


class ParcelRouteCountryChanged(ParcelUpdateError):
    code = "route_country_changed"


class ParcelRouteTooFar(ParcelUpdateError):
    code = "route_too_far"


class ParcelNotUpdatable(ParcelUpdateError):
    code = "parcel_not_updatable"

    def __init__(self, parcel_status: str):
        super().__init__(f"Cannot update a parcel in status '{parcel_status}'.")
        self.parcel_status = parcel_status


@dataclass(frozen=True, slots=True)
class ParcelCancellationResult:
    parcel_id: int


@transaction.atomic
def cancel_delivery_request(
    *, request_id: int, actor_id: int
) -> ParcelCancellationResult:
    """Cancel a request and make its current payment truth part of that commit.

    The request/negotiation graph is locked before its PaymentOrder. Payment
    reconciliation uses the same order, so payment success either commits
    first and creates a refund obligation here, or cancellation commits first
    and the later success is recorded as unapplied and creates the obligation.
    """

    graph = lock_request_graph(request_id, include_negotiation=True)
    delivery = graph.request
    parcel = delivery.parcelrequest_ptr
    if parcel.sender_id != actor_id:
        raise ParcelCancellationForbidden("Only the sender can cancel.")
    # An unpaid deal that expires puts the parcel back to OPEN, so only a live deal blocks this.
    if delivery.deals.filter(status__in=ACTIVE_DEAL_STATUSES).exists():
        raise ParcelHasDeal(
            "A request with a Deal must use the Deal cancellation workflow."
        )
    if parcel.status not in CANCELLABLE_STATUSES:
        raise ParcelNotCancellable(parcel.status)

    now = timezone.now()
    pending_matches = tuple(
        row for row in graph.matches if row.status == Match.Status.PENDING
    )
    pending_ids = [row.pk for row in pending_matches]
    if pending_ids:
        Offer.objects.filter(
            match_id__in=pending_ids,
            status=Offer.Status.PENDING,
        ).update(status=Offer.Status.WITHDRAWN, responded_at=now)
        Match.objects.filter(pk__in=pending_ids).update(status=Match.Status.CANCELLED)
        MatchEvent.objects.bulk_create(
            [
                MatchEvent(
                    match=row,
                    actor_id=actor_id,
                    kind=MatchEvent.Kind.MATCH_CANCELLED,
                    payload={"reason": "parcel_cancelled"},
                )
                for row in pending_matches
            ]
        )

    parcel.status = ParcelRequest.Status.CANCELLED
    parcel.save(update_fields=["status", "updated_at"])

    locked_orders = tuple(
        PaymentOrder.objects.select_for_update(no_key=True)
        .filter(delivery_request_id=parcel.pk)
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .order_by("pk")
    )

    from apps.boosts.services import close_request_boost  # noqa: WPS433

    # End ranking and return all applied captures in this transaction.
    delivery.status = parcel.status
    close_request_boost(delivery_request=delivery, actor_id=actor_id)

    request_orders = tuple(
        order
        for order in locked_orders
        if order.purpose in (PaymentOrder.Purpose.POSTING_DEPOSIT, PaymentOrder.Purpose.BOOST)
        and not order.deal_id
    )
    for order in request_orders:
        if int(order.paid_eur_cents) > 0:
            refund_order_in_full(
                order_id=order.pk,
                reason=PaymentRefund.Reason.SENDER_CANCELLED,
                requested_by_id=actor_id,
            )
        cancel_order(order_id=order.pk, reason="sender_cancelled_request")

    redis_bus.publish_after_commit(
        channels.PARCEL_CANCELLED,
        {"parcel_id": parcel.pk, "sender_id": parcel.sender_id},
        targets=[parcel.sender_id],
        actor_id=actor_id,
    )
    for match in pending_matches:
        redis_bus.publish_after_commit(
            channels.OFFER_UPDATED,
            {**match_resources(match), "reason": "parcel_cancelled"},
            targets=[match.sender_id, match.traveler_id],
            actor_id=actor_id,
        )
    return ParcelCancellationResult(parcel_id=parcel.pk)


@dataclass(frozen=True, slots=True)
class ParcelUpdateResult:
    parcel_id: int
    withdrawn_proposals: int


#: The fields `update_delivery_request` may change that live on the child table.
DELIVERY_UPDATE_FIELDS = frozenset(
    {"pickup_place", "delivery_place", "ready_window_start", "ready_window_end"}
)


@transaction.atomic
def update_delivery_request(
    *, request_id: int, actor_id: int, changes: dict
) -> ParcelUpdateResult:
    """Change an open request's dates or places within the same countries.

    The route may move pickup or delivery to another city in the same country
    to fit a trip (a partial match). The fixed price the sender paid at posting
    stays locked: no extra charge and no refund of any difference (Ismail,
    2026-12-17), so the new route may not be worth much more than that price
    (Ismail, 2026-12-23; `paid_reward_covers`). A pending proposal was
    evaluated against the route and dates as they were, so the sender's own
    pending proposals are withdrawn in the same commit rather than left for a
    traveler to accept against terms the sender has left behind.
    """

    graph = lock_request_graph(request_id, include_negotiation=True)
    delivery = graph.request
    parcel = delivery.parcelrequest_ptr
    if parcel.sender_id != actor_id:
        raise ParcelUpdateForbidden("Only the sender can update this request.")
    # An unpaid deal that expires puts the parcel back to OPEN, so only a live
    # deal keeps it frozen.
    if delivery.deals.filter(status__in=ACTIVE_DEAL_STATUSES).exists():
        raise ParcelUpdateHasDeal("A request with a Deal cannot be changed.")
    if parcel.status not in (
        ParcelRequest.Status.OPEN,
        ParcelRequest.Status.PENDING_APPROVAL,
    ):
        raise ParcelNotUpdatable(parcel.status)

    changed = {
        name: value
        for name, value in changes.items()
        if getattr(delivery, name) != value
    }
    if not changed:
        return ParcelUpdateResult(parcel_id=parcel.pk, withdrawn_proposals=0)
    if parcel.status == ParcelRequest.Status.PENDING_APPROVAL:
        # Staff review the route as posted: while awaiting approval only a
        # later deadline and the ready window may move.
        if set(changed) - {"deadline_at", "ready_window_start", "ready_window_end"}:
            raise ParcelNotUpdatable(parcel.status)
        if (
            "deadline_at" in changed
            and delivery.deadline_at is not None
            and changed["deadline_at"] <= delivery.deadline_at
        ):
            raise ParcelNotUpdatable(parcel.status)

    old_places = {
        "pickup_place": delivery.pickup_place,
        "delivery_place": delivery.delivery_place,
    }
    for name, value in changed.items():
        setattr(delivery, name, value)
    # The posting rules, on the merged values as they are under the lock.
    validate_route_places(delivery.pickup_place, delivery.delivery_place)
    for place_field, old_place in old_places.items():
        if place_field not in changed:
            continue
        old_locality = old_place.resolve_matching_locality()
        new_locality = getattr(delivery, place_field).resolve_matching_locality()
        if (
            old_locality is None
            or new_locality is None
            or old_locality.country_id != new_locality.country_id
        ):
            raise ParcelRouteCountryChanged(
                "A pickup or delivery place can only move within its country."
            )
    if {"pickup_place", "delivery_place"} & set(changed) and not paid_reward_covers(
        delivery,
        pickup_place=delivery.pickup_place,
        delivery_place=delivery.delivery_place,
        settings_version=posting_settings_version(delivery),
    ):
        raise ParcelRouteTooFar("The new route costs much more than the price paid.")
    validate_ready_window(
        delivery.ready_window_start, delivery.ready_window_end, delivery.deadline_at
    )
    child_fields = [name for name in changed if name in DELIVERY_UPDATE_FIELDS]
    for place_field, location_field in (
        ("pickup_place", "pickup_location"),
        ("delivery_place", "delivery_location"),
    ):
        if place_field in changed:
            # The preferred meeting point belonged to the old city.
            setattr(delivery, location_field, None)
            child_fields.append(location_field)
    if child_fields:
        delivery.save(update_fields=child_fields)
    # `deadline_at` and `updated_at` live on the parent table, so they are
    # written on the parent row; the child save above must not carry them.
    if "deadline_at" in changed:
        parcel.deadline_at = changed["deadline_at"]
    parcel.save(update_fields=["deadline_at", "updated_at"])
    if "deadline_at" in changed:
        from apps.boosts.services import close_pending_boost, recompute_request_boost  # noqa: WPS433

        # A Boost's ranking lasts exactly as long as the request's deadline.
        close_pending_boost(delivery)
        recompute_request_boost(delivery)
        # The deadline check (notice, then full refund) follows the new deadline.
        schedule_job(
            kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND,
            key=f"deposit_expiry_refund:request:{parcel.pk}",
            run_at=parcel.deadline_at,
            payload={"delivery_request_id": parcel.pk},
        )

    now = timezone.now()
    pending_matches = tuple(
        row for row in graph.matches if row.status == Match.Status.PENDING
    )
    pending_ids = [row.pk for row in pending_matches]
    if pending_ids:
        Offer.objects.filter(
            match_id__in=pending_ids,
            status=Offer.Status.PENDING,
        ).update(status=Offer.Status.WITHDRAWN, responded_at=now)
        Match.objects.filter(pk__in=pending_ids).update(status=Match.Status.CANCELLED)
        MatchEvent.objects.bulk_create(
            [
                MatchEvent(
                    match=row,
                    actor_id=actor_id,
                    kind=MatchEvent.Kind.MATCH_CANCELLED,
                    payload={
                        "reason": "parcel_updated",
                        "changed": sorted(changed),
                    },
                )
                for row in pending_matches
            ]
        )
        for match in pending_matches:
            redis_bus.publish_after_commit(
                channels.OFFER_UPDATED,
                {**match_resources(match), "reason": "parcel_changed"},
                targets=[match.sender_id, match.traveler_id],
                actor_id=actor_id,
            )
    return ParcelUpdateResult(
        parcel_id=parcel.pk, withdrawn_proposals=len(pending_matches)
    )
