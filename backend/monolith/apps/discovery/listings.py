"""The Listings tier: published trips and open requests, strictly public.

Two rules shape every function here.

**Listed means sellable now.** A trip is listed only while the matching engine
itself could still offer on it: the lifecycle says it is active, unpaused and
has inventory ahead (`trips.lifecycle.discoverable`), the traveler is an
active, unbanned member with a current ID check, every ticket the journey
needs is approved (`trips.proofs`), every sea leg's crossing is open and the
switch is on, and every leg still ahead has room by weight, volume and parcel
slots. An open, untargeted request with no active Deal stays visible while its
deadline is ahead, even when its pickup window has passed: the sender can
still update it.

**Cards are allowlists.** `trip_card` and `request_card` build their payload
key by key from spec 4.2. A field that is not written here cannot be
published here, and `tests/test_privacy.py` walks every payload for the keys
and strings that must never appear.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal

from django.db.models import (
    Count,
    DecimalField,
    Exists,
    F,
    IntegerField,
    OuterRef,
    Q,
    QuerySet,
    Subquery,
    Sum,
    Value,
)
from django.db.models.functions import Coalesce

from apps.accounts.blocks import not_blocked_with
from apps.accounts.photos import public_photo
from apps.core.prepared import prepared_read
from apps.deals.models import Deal, DealLegAllocation
from apps.locations.models import attach_places
from apps.matching.compatibility import ACTIVE_DEAL_STATUSES
from apps.matching.discovery import current_id_check
from apps.matching.find_travelers import first_name, project_route
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.projection import item_photo_media_id, parcel_category_keys
from apps.trips.lifecycle import discoverable
from apps.trips.models import Journey, JourneyLeg
from apps.trips.proofs import proof_gap_exists
from apps.trips.transport_rules import sea_crossing_active_exists

from .places import locality_block

#: Default and largest page of a listing. Five cards fill Home's section; a
#: full browse screen pages twenty at a time.
DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 50

_DECIMAL = DecimalField(max_digits=10, decimal_places=3)


@dataclass(frozen=True, slots=True)
class RouteFilter:
    """Where a listing must go, as catalogue rows and country codes.

    `origin_place_ids` / `destination_place_ids` are already expanded with
    `matching.discovery.places_of_localities`, so a filter on a city matches the
    city and every airport that serves it.
    """

    origin_place_ids: list[int] | None = None
    destination_place_ids: list[int] | None = None
    #: One country each, in the list a prepared read binds.
    origin_country: list[str] | None = None
    destination_country: list[str] | None = None

    @property
    def has_origin(self) -> bool:
        return self.origin_place_ids is not None or self.origin_country is not None

    @property
    def has_destination(self) -> bool:
        return (
            self.destination_place_ids is not None
            or self.destination_country is not None
        )


def end_q(field: str, place_ids: list[int] | None, country: list[str] | None) -> Q:
    condition = Q()
    if place_ids is not None:
        condition &= Q(**{f"{field}_id__in": place_ids})
    if country is not None:
        condition &= Q(**{f"{field}__country_id__in": country})
    return condition


def journey_route_exists(
    route: RouteFilter, *, journey_ref: str = "pk", departing_after: datetime | None
) -> Q:
    """True when the journey picks up at the origin and later reaches the destination.

    A stop is a leg endpoint, so "from A to B" means some leg departs from A
    and that leg or a later one arrives at B. That is the node order canonical
    matching requires; a journey that only passes B before A is not "A to B".
    With `departing_after`, the pickup leg must still be ahead, because a stop
    the traveler has already left cannot take a parcel.
    """

    if not route.has_origin and not route.has_destination:
        return Q()
    origin = end_q("origin_place", route.origin_place_ids, route.origin_country)
    destination = end_q(
        "destination_place", route.destination_place_ids, route.destination_country
    )
    legs = JourneyLeg.objects.filter(journey_id=OuterRef(journey_ref))
    if departing_after is not None:
        legs = legs.filter(depart_at__gt=departing_after)
    if not route.has_origin:
        return Q(Exists(legs.filter(destination)))
    if not route.has_destination:
        return Q(Exists(legs.filter(origin)))
    later = JourneyLeg.objects.filter(
        journey_id=OuterRef("journey_id"), position__gte=OuterRef("position")
    ).filter(destination)
    return Q(Exists(legs.filter(origin).filter(Exists(later))))


def request_route_q(route: RouteFilter) -> Q:
    return end_q("pickup_place", route.origin_place_ids, route.origin_country) & end_q(
        "delivery_place", route.destination_place_ids, route.destination_country
    )


# ---------------------------------------------------------------------------
# Trips
# ---------------------------------------------------------------------------


def listable_journeys(*, at: datetime, sea_legs_enabled: bool) -> QuerySet:
    """Every journey a member may browse right now.

    `matching.discovery.ranked_journeys` loads what its card shows.

    ``sea_legs_enabled`` is the "Sea legs" switch the caller read from its own
    `marketplace_policy()` at the moment of the request. With it off, no
    journey with a sea leg is listed; with it on, one is listed only while
    every crossing it uses is active (spec 5.3).
    """

    active_allocations = (
        DealLegAllocation.objects.active(at=at)
        .filter(journey_leg_id=OuterRef("pk"))
        .values("journey_leg_id")
    )
    reserved = active_allocations.annotate(total=Sum("allocated_weight_kg")).values(
        "total"
    )[:1]
    reserved_volume = active_allocations.annotate(
        total=Sum("allocated_volume_l")
    ).values("total")[:1]
    reserved_parcels = active_allocations.annotate(total=Count("pk")).values(
        "total"
    )[:1]
    full_leg_ahead = (
        JourneyLeg.objects.filter(journey_id=OuterRef("pk"), depart_at__gt=at)
        .annotate(
            reserved_weight=Coalesce(
                Subquery(reserved, output_field=_DECIMAL),
                Value(Decimal("0.000")),
                output_field=_DECIMAL,
            ),
            reserved_volume=Coalesce(
                Subquery(reserved_volume, output_field=_DECIMAL),
                Value(Decimal("0.000")),
                output_field=_DECIMAL,
            ),
            reserved_parcels=Coalesce(
                Subquery(reserved_parcels, output_field=IntegerField()),
                Value(0),
                output_field=IntegerField(),
            ),
        )
        .filter(
            Q(capacity_kg__lte=F("reserved_weight"))
            | Q(capacity_volume_l__isnull=False, capacity_volume_l__lte=F("reserved_volume"))
            | Q(capacity_parcels__isnull=False, capacity_parcels__lte=F("reserved_parcels"))
        )
    )
    sea_legs = JourneyLeg.objects.filter(
        journey_id=OuterRef("pk"), mode=JourneyLeg.Mode.SEA
    )
    if sea_legs_enabled:
        sea_legs = sea_legs.alias(open=sea_crossing_active_exists()).filter(open=False)
    next_departure = (
        JourneyLeg.objects.filter(journey_id=OuterRef("pk"), depart_at__gt=at)
        .order_by("depart_at", "pk")
        .values("depart_at")[:1]
    )
    return (
        discoverable(Journey.objects.all(), at=at)
        .filter(
            current_id_check("traveler_id", at=at),
            traveler__is_active=True,
            traveler__is_banned=False,
            traveler__deletion_confirmed_at__isnull=True,
        )
        .alias(
            proof_gap=proof_gap_exists(),
            unavailable_sea_leg=Exists(sea_legs),
            full_leg_ahead=Exists(full_leg_ahead),
        )
        .filter(proof_gap=False, unavailable_sea_leg=False, full_leg_ahead=False)
        .annotate(next_departure=Subquery(next_departure))
        .filter(next_departure__isnull=False)
    )


@prepared_read
def soonest_departures(
    *,
    at,
    departing_after,
    sea_legs_enabled,
    viewer_id,
    origin_place_ids,
    destination_place_ids,
    origin_country,
    destination_country,
):
    """Ids of the listed trips on a route, soonest departure first.

    It walks the departures still ahead in time order and tests each trip as it
    meets it, so a page costs the trips it shows. Sorting the trips themselves
    tests every published trip first.
    """

    route = RouteFilter(
        origin_place_ids, destination_place_ids, origin_country, destination_country
    )
    journeys = listable_journeys(at=at, sea_legs_enabled=sea_legs_enabled)
    if viewer_id is not None:
        journeys = journeys.exclude(traveler_id=viewer_id).filter(
            not_blocked_with(viewer_id, "traveler_id")
        )
    ahead = JourneyLeg.objects.filter(depart_at__gt=at)
    earlier = ahead.filter(journey_id=OuterRef("journey_id")).filter(
        Q(depart_at__lt=OuterRef("depart_at"))
        | Q(depart_at=OuterRef("depart_at"), pk__lt=OuterRef("pk"))
    )
    departures = ahead.filter(~Exists(earlier)).filter(
        journey_route_exists(
            route, journey_ref="journey_id", departing_after=departing_after
        ),
        journey__in=journeys.values("pk"),
    )
    if not route.has_origin:
        # With an origin, "departing after" is about the pickup stop's own leg;
        # the trip may have started earlier somewhere else.
        departures = departures.filter(depart_at__gte=departing_after)
    return departures.order_by("depart_at", "journey_id").values_list(
        "journey_id", flat=True
    )


def _isoformat(value) -> str | None:
    return value.isoformat() if value is not None else None


def trip_card(journey: Journey, *, trust: dict, at: datetime) -> dict:
    """Spec 4.2 trip card. Every key is written here, and nothing else ships.

    Stops are cities (`locality_block`), never an airport name, a street or a
    coordinate. The traveler appears by first name and photo (spec 21) with the
    same trust summary Find Travelers shows for them, so the two screens can
    never disagree.

    `free_weight_kg` is the smallest free weight on the legs still ahead, in
    whole kilos rounded down, so the card never promises room that is not
    there. The declared capacity per leg is already readable by any signed-in
    member, so the figure discloses nothing new.
    """

    legs = list(journey._matching_legs)
    route = project_route(
        legs,
        journey_leg_count=len(legs),
        first_covered_position=0 if legs else None,
        last_covered_position=len(legs) - 1 if legs else None,
    )
    ahead = [leg for leg in legs if leg.depart_at > at]
    smallest_free = min(
        (Decimal(leg.capacity_kg) - leg.reserved_capacity_value for leg in ahead),
        default=Decimal("0"),
    )
    return {
        "journey_id": journey.pk,
        "traveler": {
            "display_name": first_name(journey.traveler.full_name),
            "photo": public_photo(journey.traveler),
            # A listed trip has passed the current-ID gate; see the queryset.
            "identity_verified": True,
            "rating": trust["rating"],
            "completed_deliveries": trust["completed_deliveries"],
        },
        "stops": [
            {
                "place_id": stop["place_id"],
                "label": stop["label"],
                "country_code": stop["country_code"],
                "time_zone": stop["time_zone"],
            }
            for stop in route["stops"]
        ],
        "legs": [
            {
                "mode": segment["mode"],
                "depart_at": segment["depart_at"],
                "arrive_at": segment["arrive_at"],
            }
            for segment in route["segments"]
        ],
        "departs_at": _isoformat(legs[0].depart_at) if legs else None,
        "next_departure_at": _isoformat(ahead[0].depart_at) if ahead else None,
        "arrives_at": _isoformat(legs[-1].arrive_at) if legs else None,
        "free_weight_kg": max(int(smallest_free), 0),
    }


# ---------------------------------------------------------------------------
# Requests
# ---------------------------------------------------------------------------


def listable_requests(*, at: datetime, viewer_id: int | None = None) -> QuerySet:
    """Every open request a traveler may browse right now.

    A request whose deadline has passed is not listed. One whose pickup window
    has passed still is, because its sender can update the window.

    With no ``viewer_id`` this is the public browse: only untargeted requests.
    A traveler passing their own id also sees a request aimed at them, which is
    theirs to answer.
    """

    targets = Q(target_traveler__isnull=True)
    if viewer_id is not None:
        targets |= Q(target_traveler_id=viewer_id)
    active_deal = Deal.objects.filter(
        delivery_request_id=OuterRef("pk"), status__in=ACTIVE_DEAL_STATUSES
    )
    return (
        DeliveryRequest.objects.select_related("sender__profile_photo")
        .filter(
            targets,
            kind=ParcelRequest.Kind.DELIVERY,
            status=ParcelRequest.Status.OPEN,
            hidden_at__isnull=True,
            sender__is_active=True,
            sender__is_banned=False,
            sender__deletion_confirmed_at__isnull=True,
            deadline_at__gt=at,
            actual_weight_kg__isnull=False,
        )
        .alias(has_active_deal=Exists(active_deal))
        .filter(has_active_deal=False)
    )


@prepared_read
def newest_requests(
    *,
    at,
    viewer_id,
    category,
    departing_after,
    origin_place_ids,
    destination_place_ids,
    origin_country,
    destination_country,
):
    """Ids of the listed requests on a route, newest first."""

    queryset = listable_requests(at=at).filter(
        request_route_q(
            RouteFilter(
                origin_place_ids, destination_place_ids, origin_country, destination_country
            )
        )
    )
    if viewer_id is not None:
        queryset = queryset.exclude(sender_id=viewer_id).filter(
            not_blocked_with(viewer_id, "sender_id")
        )
    if category is not None:
        # Product snapshots carry parent keys only; rows without snapshots
        # fall back to their summary category, like the card's keys.
        queryset = queryset.filter(
            Q(products__contains=[{"category": category}])
            | (Q(products=[]) & Q(category=category))
        )
    if departing_after is not None:
        # "Ready to leave on or after": the parcel can still be handed over then.
        queryset = queryset.filter(ready_window_end__gte=departing_after)
    return queryset.order_by("-created_at", "-pk").values_list("pk", flat=True)


@prepared_read
def _request_card_rows(ids, with_media):
    queryset = DeliveryRequest.objects.filter(pk__in=ids).select_related(
        "sender__profile_photo"
    )
    return (queryset.prefetch_related("media") if with_media else queryset).order_by()


def listed_requests(ids: list[int], *, with_media: bool) -> list[DeliveryRequest]:
    """These requests in this order, as `request_card` reads them."""

    if not ids:
        return []
    rows = {row.pk: row for row in _request_card_rows(ids=ids, with_media=with_media)}
    attach_places((rows.values(), "pickup_place", "delivery_place"))
    return [rows[pk] for pk in ids if pk in rows]


def request_card(
    delivery_request: DeliveryRequest, *, include_photo_id: bool = False
) -> dict:
    """Spec 4.2 request card. Never the recipient, the address or a dimension.

    `item_photo_media_id` is included only for signed-in members; guests never
    receive the key.
    """

    reward = int(delivery_request.traveler_reward_eur_cents or 0)
    boost = int(delivery_request.boost_eur_cents or 0)
    card = {
        "request_id": delivery_request.pk,
        "sender": {
            "display_name": first_name(delivery_request.sender.full_name),
            "photo": public_photo(delivery_request.sender),
        },
        "pickup": locality_block(delivery_request.pickup_place),
        "delivery": locality_block(delivery_request.delivery_place),
        "title": delivery_request.title,
        "category": delivery_request.category,
        # Only the root keys: a public card never shows line weights or values.
        "category_keys": parcel_category_keys(delivery_request),
        "fragile": bool(delivery_request.fragile),
        "weight_kg": str(delivery_request.actual_weight_kg),
        "ready_window_start": _isoformat(delivery_request.ready_window_start),
        "ready_window_end": _isoformat(delivery_request.ready_window_end),
        "deadline_at": _isoformat(delivery_request.deadline_at),
        "currency": "EUR",
        "traveler_reward_eur_cents": reward,
        "boost_eur_cents": boost,
        "total_offered_reward_eur_cents": reward + boost,
    }
    if include_photo_id:
        card["item_photo_media_id"] = item_photo_media_id(delivery_request)
    return card


def window(ids, load, *, limit: int, offset: int) -> tuple[list, int | None]:
    """One page of ranked ids, as `load` reads them, and the offset of the next.

    No COUNT: a listing never needs the total, only whether there is more.
    """

    page = list(ids[offset : offset + limit + 1])
    return load(page[:limit]), (offset + limit) if len(page) > limit else None
