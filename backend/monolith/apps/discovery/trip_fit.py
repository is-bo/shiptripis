"""Trip-fit alerts: "a parcel fits your trip" (spec 17.2, plan L12A).

When a request becomes open, the travelers whose published trip really fits it
are told once. "Really fits" is the matching engine's verdict and nothing
else: this module calls `compatible_journeys_for_request`, the function Find
Travelers and the Matches tier use, and keeps the direct fits in the engine's
own ranking order.

It runs inside the request's route-alert fan-out job, before the route alerts,
so it is as durable as they are and re-reads every gate at run time: the
switch, the request still listable (the caller's check), and each journey
still discoverable and not paused (the engine's own queryset).

Limits, all in policy: at most ``trip_fit_max_travelers`` travelers per
request, best ranked first; at most ``trip_fit_daily_cap`` alerts per traveler
in 24 hours; never twice for the same request and journey. A traveler with
two fitting trips is told once, about the better ranked one, because the limit
counts travelers. The `TripFitAlert` row is written in the same transaction as
the notification, so a replay notifies nobody twice, and the event id is
derived from the request and the journey as a second guard.

The alert is not an offer: it carries the request and journey ids only,
reserves nothing, and the sender still proposes first.

`notify_fitting_senders` is the same alert the other way, run by a published
journey's fan-out: "a traveler can take your parcel", for the senders whose
open request the trip really fits and who left the switch on. The same job tells
the trip's traveler how many open requests already fit it (`notify_waiting_requests`):
one notification for all of them, once per trip.
"""

from __future__ import annotations

from collections import Counter
from datetime import datetime, timedelta

from django.contrib.auth import get_user_model
from django.db import transaction
from django.db.models import Q

from apps.core import channels, redis_bus
from apps.core.marketplace_policy import MarketplacePolicy
from apps.matching.discovery import (
    compatible_journeys_for_request,
    compatible_requests_for_journey,
    phase2_policy,
)
from apps.parcels.models import DeliveryRequest
from apps.trips.models import Journey

from .models import TripFitAlert

#: The daily cap is counted over the last 24 hours, like "I can carry this".
CAP_WINDOW = timedelta(hours=24)
#: A sender hears about one request at most once in this time.
SENDER_QUIET_PERIOD = timedelta(hours=6)


def notify_fitting_travelers(
    delivery_request: DeliveryRequest, *, policy: MarketplacePolicy, at: datetime
) -> frozenset[int]:
    """Tell the travelers whose trip fits; return everyone told about this request.

    The returned ids include travelers told by an earlier run of the same job,
    so the route-alert step leaves the same people out on a replay.
    """

    if policy.discovery.trip_fit_alerts_enabled:
        _notify(delivery_request, policy=policy, at=at)
    return frozenset(
        TripFitAlert.objects.filter(delivery_request=delivery_request).values_list(
            "traveler_id", flat=True
        )
    )


def _notify(delivery_request: DeliveryRequest, *, policy: MarketplacePolicy, at) -> None:
    ranked: dict[int, int] = {}  # traveler id -> best ranked journey id
    for evaluation in compatible_journeys_for_request(
        delivery_request=delivery_request, policy=phase2_policy(), at=at
    ):
        if evaluation.compatibility.compatible:
            ranked.setdefault(evaluation.journey.traveler_id, evaluation.journey.pk)
    if not ranked:
        return

    with transaction.atomic():
        # Each traveler's cap is serialised on their row, in id order, so two
        # requests opening together can neither overrun a cap nor deadlock.
        list(
            get_user_model()
            .objects.select_for_update(no_key=True)
            .filter(pk__in=ranked)
            .order_by("pk")
            .values_list("pk", flat=True)
        )
        told = set(
            TripFitAlert.objects.filter(delivery_request=delivery_request).values_list(
                "traveler_id", flat=True
            )
        )
        sent_recently = Counter(
            TripFitAlert.objects.filter(
                traveler_id__in=ranked, created_at__gt=at - CAP_WINDOW
            ).values_list("traveler_id", flat=True)
        )
        room = policy.discovery.trip_fit_max_travelers - len(told)
        chosen: list[TripFitAlert] = []
        for traveler_id, journey_id in ranked.items():
            if room <= 0:
                break
            if traveler_id in told:
                continue
            if sent_recently[traveler_id] >= policy.discovery.trip_fit_daily_cap:
                continue
            chosen.append(
                TripFitAlert(
                    delivery_request=delivery_request,
                    journey_id=journey_id,
                    traveler_id=traveler_id,
                )
            )
            room -= 1
        TripFitAlert.objects.bulk_create(chosen)
        for alert in chosen:
            redis_bus.publish_after_commit(
                channels.DISCOVERY_REQUEST_FITS_TRIP,
                {"request_id": delivery_request.pk, "journey_id": alert.journey_id},
                targets=[alert.traveler_id],
                idempotency_key=f"trip_fit:{delivery_request.pk}:{alert.journey_id}",
            )


def fitting_requests(
    journey: Journey, *, policy: MarketplacePolicy, at: datetime
) -> list[DeliveryRequest]:
    """The open requests this trip really fits, best ranked first."""

    if not policy.discovery.trip_fit_alerts_enabled:
        return []
    return [
        evaluation.delivery_request
        for evaluation in compatible_requests_for_journey(
            journey=journey, policy=phase2_policy(), at=at
        )
        if evaluation.compatibility.compatible
    ]


def notify_waiting_requests(journey: Journey, fits: list[DeliveryRequest]) -> None:
    """Tell the traveler how many parcels were already waiting for this trip."""

    if not fits:
        return
    # The inbox row and its delivery job are written together or not at all.
    with transaction.atomic():
        redis_bus.publish_after_commit(
            channels.DISCOVERY_REQUESTS_WAITING,
            {"journey_id": journey.pk, "count": len(fits)},
            targets=[journey.traveler_id],
            idempotency_key=f"requests_waiting:{journey.pk}",
        )


def notify_fitting_senders(
    journey: Journey, fits: list[DeliveryRequest], *, at: datetime
) -> frozenset[int]:
    """Tell the senders whose request this trip fits; return all of them.

    A sender with several fitting requests is told once, about the best ranked
    one. The returned ids include those kept quiet, so the route-alert step
    never says the same thing twice.
    """

    ranked: dict[int, int] = {}  # sender id -> best ranked request id
    for request in fits:
        if request.traveler_alerts:
            ranked.setdefault(request.sender_id, request.pk)
    for sender_id, request_id in ranked.items():
        with transaction.atomic():
            # One guarded UPDATE, so two trips published together cannot both pass.
            claimed = (
                DeliveryRequest.objects.filter(pk=request_id, traveler_alerts=True)
                .filter(
                    Q(traveler_alerted_at__isnull=True)
                    | Q(traveler_alerted_at__lte=at - SENDER_QUIET_PERIOD)
                )
                .update(traveler_alerted_at=at)
            )
            if claimed:
                redis_bus.publish_after_commit(
                    channels.DISCOVERY_TRIP_FITS_REQUEST,
                    {"request_id": request_id, "journey_id": journey.pk},
                    targets=[sender_id],
                    idempotency_key=f"trip_fits_request:{request_id}:{journey.pk}",
                )
    return frozenset(ranked)
