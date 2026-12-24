"""The Matches tier: how many real matches each of the caller's own items has.

It counts over the two existing engines and nothing else (spec 4.1: "No second
matching implementation may exist"): the trips `find_travelers` would show for
one of a sender's open requests, the parcels `compatible-requests` would show
for one of a traveler's journeys. Home and the browse screens show the count and
open those screens for the rows, so counting stops one past the last number a
screen names. At most three items.
"""

from __future__ import annotations

from collections.abc import Iterator
from datetime import datetime

from django.db.models import OuterRef, Subquery

from apps.core.prepared import prepared_read
from apps.locations.models import attach_places
from apps.matching.discovery import (
    FIRST_LOOK,
    CandidateEvaluation,
    count_fits,
    journey_evaluations,
    request_evaluations,
)
from apps.matching.policy import Phase2Policy
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.trips.lifecycle import discoverable
from apps.trips.models import Journey, JourneyLeg

from .places import locality_block

MAX_ITEMS = 3
MAX_FITS_PER_ITEM = 3

STATE_RESULTS = "results"
STATE_NONE = "none"
STATE_NO_ACTIVE_ITEMS = "no_active_items"


def _envelope(groups: list[dict]) -> dict:
    if not groups:
        state = STATE_NO_ACTIVE_ITEMS
    elif any(group["fits"] for group in groups):
        state = STATE_RESULTS
    else:
        state = STATE_NONE
    return {"state": state, "groups": groups}


def _fits(evaluations: Iterator[CandidateEvaluation], policy: Phase2Policy) -> dict:
    found = count_fits(evaluations, most=min(MAX_FITS_PER_ITEM + 1, policy.result_limit))
    fits = min(found, MAX_FITS_PER_ITEM)
    return {"fits": fits, "more_available": found > fits}


@prepared_read
def _open_requests(*, sender_id, at):
    return (
        DeliveryRequest.objects.select_related(
            "sender",
            "pickup_location",
            "delivery_location",
        )
        .filter(
            sender_id=sender_id,
            kind=ParcelRequest.Kind.DELIVERY,
            status=ParcelRequest.Status.OPEN,
            deadline_at__gt=at,
        )
        .order_by("-created_at", "-pk")
    )


@prepared_read
def _departing_journeys(*, traveler_id, at):
    next_departure = (
        JourneyLeg.objects.filter(journey_id=OuterRef("pk"), depart_at__gt=at)
        .order_by("depart_at", "pk")
        .values("depart_at")[:1]
    )
    return (
        discoverable(Journey.objects.all(), at=at)
        .filter(traveler_id=traveler_id)
        .annotate(next_departure=Subquery(next_departure))
        .filter(next_departure__isnull=False)
        .order_by("next_departure", "pk")
    )


def sender_matches(*, user, policy: Phase2Policy, at: datetime) -> dict:
    requests = _open_requests(sender_id=user.pk, at=at)[:MAX_ITEMS]
    attach_places((requests, "pickup_place", "delivery_place"))
    groups = []
    for delivery_request in requests:
        groups.append(
            {
                "request": {
                    "id": delivery_request.pk,
                    "pickup": locality_block(delivery_request.pickup_place),
                    "delivery": locality_block(delivery_request.delivery_place),
                    "deadline_at": delivery_request.deadline_at.isoformat(),
                },
                **_fits(
                    journey_evaluations(
                        delivery_request=delivery_request,
                        policy=policy,
                        at=at,
                        first=FIRST_LOOK,
                    ),
                    policy,
                ),
            }
        )
    return _envelope(groups)


def traveler_matches(*, user, policy: Phase2Policy, at: datetime) -> dict:
    journeys = _departing_journeys(traveler_id=user.pk, at=at)[:MAX_ITEMS]
    attach_places((journeys, "start_place", "destination_place"))
    groups = []
    for journey in journeys:
        groups.append(
            {
                "journey": {
                    "id": journey.pk,
                    "origin": locality_block(journey.start_place),
                    "destination": locality_block(journey.destination_place),
                    "next_departure_at": journey.next_departure.isoformat(),
                },
                **_fits(
                    request_evaluations(
                        journey=journey, policy=policy, at=at, first=FIRST_LOOK
                    ),
                    policy,
                ),
            }
        )
    return _envelope(groups)
