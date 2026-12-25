from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass
from decimal import Decimal
from functools import partial
from itertools import chain, islice

from django.db.models import (
    BooleanField,
    Case,
    Count,
    DecimalField,
    Exists,
    IntegerField,
    OuterRef,
    Q,
    QuerySet,
    Subquery,
    Sum,
    Value,
    When,
)
from django.db.models.functions import Cast, Coalesce
from django.utils import timezone
from django.conf import settings

from apps.accounts.blocks import not_blocked_with
from apps.core.business_settings import get_active_business_settings
from apps.core.prepared import prepared_read
from apps.deals.models import Deal, DealLegAllocation
from apps.kyc.models import KycSubmission
from apps.locations.city_names import card_place
from apps.locations.models import (
    AirportLocalityMapping,
    Place,
    attach_places,
)
from apps.locations.serializers import PublicLocationSerializer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.projection import parcel_category_keys
from apps.routing.providers import RouteProvider, get_route_provider
from apps.trips.lifecycle import discoverable
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof, JourneyStopDetail
from apps.trips.transport_rules import sea_crossing_active_exists, sea_legs_enabled

from .compatibility import (
    ACTIVE_DEAL_STATUSES,
    ADJUSTABLE_TIMING_CODES,
    ROUTE_STOP_CODES,
    CompatibilityResult,
    evaluate_compatibility,
    evaluate_route_alternative,
    _matching_locality_id,
)
from .policy import Phase2Policy
from .pricing import PricingQuote, calculate_pricing_quote
from .public_contract import public_compatibility_payload, public_pricing_payload
from .ranking import rank_compatible_candidate


@dataclass(frozen=True, slots=True)
class CandidateEvaluation:
    delivery_request: DeliveryRequest
    journey: Journey
    compatibility: CompatibilityResult
    pricing: PricingQuote | None
    ranking: dict | None
    #: Server-side clock verdict for the card label; the client never compares
    #: `ready_window_end` with its own clock.
    pickup_window_passed: bool = False

    def _request_block(self, *, cards: bool = False) -> dict:
        request = self.delivery_request
        place_summary = card_place if cards else _place_summary
        return {
            "id": request.pk,
            "sender_id": request.sender_id,
            "pickup": _endpoint(
                request.pickup_location, request.pickup_place, cards=cards
            ),
            "delivery": _endpoint(
                request.delivery_location, request.delivery_place, cards=cards
            ),
            "pickup_place": place_summary(request.pickup_place),
            "delivery_place": place_summary(request.delivery_place),
            # The mobile card shows the category instead of a weight for
            # documents, so the two facts always travel together.
            "category": request.category,
            "category_keys": parcel_category_keys(request),
            "actual_weight_kg": str(self.delivery_request.actual_weight_kg),
            "ready_window_start": self.delivery_request.ready_window_start,
            "ready_window_end": self.delivery_request.ready_window_end,
            "pickup_window_passed": self.pickup_window_passed,
            "deadline_at": self.delivery_request.deadline_at,
            "traveler_reward_eur_cents": (
                self.delivery_request.traveler_reward_eur_cents
            ),
            # J2. A Boost is extra reward the sender has attached to this
            # request, so it is part of the offer a traveler is looking at --
            # not private commercial history. The total is computed here
            # because no client should be adding up money.
            "boost_eur_cents": int(self.delivery_request.boost_eur_cents or 0),
            "total_offered_reward_eur_cents": (
                int(self.delivery_request.traveler_reward_eur_cents or 0)
                + int(self.delivery_request.boost_eur_cents or 0)
            ),
        }

    def _journey_block(self, compatibility: dict, *, cards: bool = False) -> dict:
        legs = list(getattr(self.journey, "_matching_legs", ()))
        covered_leg_ids = compatibility.get("covered_leg_ids") or []
        start_leg_id = compatibility.get("start_leg_id")
        end_leg_id = compatibility.get("end_leg_id")
        if start_leg_id is None and covered_leg_ids:
            start_leg_id = covered_leg_ids[0]
        if end_leg_id is None and covered_leg_ids:
            end_leg_id = covered_leg_ids[-1]

        journey = self.journey
        place_summary = card_place if cards else _place_summary
        return {
            "id": journey.pk,
            "traveler_id": journey.traveler_id,
            "start_location": _endpoint(
                journey.start_location, journey.start_place, cards=cards
            ),
            "destination_location": _endpoint(
                journey.destination_location, journey.destination_place, cards=cards
            ),
            "start_place": place_summary(self.journey.start_place),
            "destination_place": place_summary(self.journey.destination_place),
            "first_departure": legs[0].depart_at if legs else None,
            # Proposing needs both endpoint leg IDs and rendering needs the leg
            # modes/labels. Both are served here so a candidate row never costs
            # the client an extra GET /journeys/{id}.
            "start_leg_id": start_leg_id,
            "end_leg_id": end_leg_id,
            "covered_legs": compatibility.get("covered_legs", []),
        }

    def as_dict(self) -> dict:
        """Internal/admin representation. Never serialize this to a party."""

        return {
            "delivery_request": self._request_block(),
            "journey": self._journey_block(self.compatibility.as_dict()),
            "compatibility": self.compatibility.as_dict(),
            "pricing": self.pricing.as_dict() if self.pricing else None,
            "ranking": self.ranking,
        }

    def as_public_dict(self, *, include_recommendation: bool) -> dict:
        """Pre-funding representation for a party.

        `include_recommendation` is set only when the caller owns the delivery
        request. Ranking is omitted in both directions: its factors are linear
        in detour, added distance and delivery time, and they carry the ranking
        weights a sender could otherwise game.
        """

        compatibility = public_compatibility_payload(self.compatibility.as_dict())
        assert compatibility is not None
        return {
            "delivery_request": self._request_block(),
            "journey": self._journey_block(compatibility),
            "compatibility": compatibility,
            "route_difference": public_route_difference(self.compatibility),
            "pricing": public_pricing_payload(
                self.pricing.as_dict() if self.pricing else None,
                include_recommendation=include_recommendation,
            ),
        }

    def as_card_row(self) -> dict:
        """`as_public_dict` for a list row, where every place names a city.

        The owner's rule (P2): cards and list rows show cities, detail pages
        the catalogue place. The compatible-requests list (the traveler's
        journey screen) renders this, so every place in it, covered legs
        included, is the card projection
        (`apps.locations.city_names.card_place`), and a preferred map point
        never stands in for a catalogue place. The recommendation is withheld,
        as on every traveler-facing list.
        """

        compatibility = public_compatibility_payload(self.compatibility.as_dict())
        assert compatibility is not None
        legs = {leg.pk: leg for leg in getattr(self.journey, "_matching_legs", ())}
        for covered in compatibility.get("covered_legs") or ():
            leg = legs.get(covered.get("journey_leg_id"))
            if leg is None:
                continue
            for side in ("origin", "destination"):
                place = getattr(leg, f"{side}_place")
                if place is not None:
                    covered[side] = card_place(place)
                    covered[f"{side}_place"] = card_place(place)
        return {
            "delivery_request": self._request_block(cards=True),
            "journey": self._journey_block(compatibility, cards=True),
            "compatibility": compatibility,
            "route_difference": public_route_difference(self.compatibility),
            "pricing": public_pricing_payload(
                self.pricing.as_dict() if self.pricing else None,
                include_recommendation=False,
            ),
        }


def _place_summary(place: Place | None) -> dict | None:
    """A catalogue place as a detail page and the staff explain carry it."""

    if place is None:
        return None
    return {
        "id": place.pk,
        "name": place.display_name,
        "display_label": place.display_label,
        "place_type": place.place_type,
        "country_code": place.country_id,
        "iata_code": place.iata_code or None,
        "time_zone": place.time_zone,
        "matching_locality_id": _matching_locality_id(place),
    }


def _endpoint(location, place: Place | None, *, cards: bool) -> dict | None:
    """A route endpoint: the preferred point's public summary, else the place.

    On a card the catalogue place wins whenever there is one, so the row names
    its city and never the point's own label.
    """

    if cards and place is not None:
        return card_place(place)
    if location is not None:
        return PublicLocationSerializer(location).data
    return _place_summary(place)


def public_route_difference(compatibility: CompatibilityResult) -> dict | None:
    """The trip stops a route alternative asks the sender to reach for.

    Each side is a card-level catalogue place and a whole-kilometre
    straight-line gap between two cities both parties already name; the exact
    handover points never ride here.
    """

    difference = compatibility.route_difference
    if difference is None:
        return None

    def side(place: Place | None, metres: int | None) -> dict | None:
        if place is None:
            return None
        return {"place": card_place(place), "distance_km": round((metres or 0) / 1000)}

    return {
        "pickup": side(difference.pickup_place, difference.pickup_distance_meters),
        "delivery": side(
            difference.delivery_place, difference.delivery_distance_meters
        ),
    }


def _sort_group(compatibility: CompatibilityResult) -> tuple[int, int, bool]:
    """Direct fit first, then an exact-route date conflict, then an alternative.

    Alternatives are ordered by the straight-line gap they add, and at an equal
    gap a date-fitting one comes before one that also needs new dates.
    """

    if compatibility.compatible:
        return (0, 0, False)
    difference = compatibility.route_difference
    if difference is None:
        return (1, 0, False)
    return (
        2,
        difference.distance_meters,
        bool(ADJUSTABLE_TIMING_CODES.intersection(compatibility.rejection_codes)),
    )


def phase2_policy() -> Phase2Policy:
    return Phase2Policy.from_settings(get_active_business_settings())


def ranked_rows(loader: QuerySet, ids) -> list:
    """The rows of a ranked, already cut list of ids, in that order.

    Ranking reads every candidate, so it runs on ids alone: with the joined
    member, place and photo columns in the sort, Postgres carries them for
    thousands of rows it then throws away. `loader` only loads what a row needs;
    the ids were filtered in the query that ranked them, a moment before.
    """

    ids = list(ids)
    rows = loader.in_bulk(ids)
    return [rows[pk] for pk in ids if pk in rows]


def ranked_journeys(ids, *, at) -> list[Journey]:
    """Trips as matching reads them, with their legs and places, in this order."""

    ids = list(ids)
    if not ids:
        return []
    rows = {journey.pk: journey for journey in _journey_rows(ids=ids, at=at)}
    for journey in rows.values():
        journey._matching_legs = []
    for leg in _leg_rows(journey_ids=ids, at=at):
        if leg.journey_id in rows:
            leg.journey = rows[leg.journey_id]
            leg.journey._matching_legs.append(leg)
    journeys = [rows[pk] for pk in ids if pk in rows]
    attach_places(
        (journeys, "start_place", "destination_place"),
        (
            [leg for journey in journeys for leg in journey._matching_legs],
            "origin_place",
            "destination_place",
        ),
    )
    return journeys


def _matching_journey(pk: int, *, at) -> Journey:
    for journey in ranked_journeys([pk], at=at):
        return journey
    raise Journey.DoesNotExist


def _stop_value(field: str, *, offset: int):
    position = OuterRef("position") + offset if offset else OuterRef("position")
    return Subquery(
        JourneyStopDetail.objects.filter(
            journey_id=OuterRef("journey_id"), position=position
        ).values(field)[:1]
    )


def _stop_flag(field: str, *, offset: int):
    """A stop with no detail row accepts both pickup and drop-off."""

    return Coalesce(
        _stop_value(field, offset=offset), Value(True), output_field=BooleanField()
    )


@prepared_read
def _leg_rows(journey_ids, at):
    approved_proof = JourneyLegProof.objects.filter(
        leg_id=OuterRef("pk"),
        status=JourneyLegProof.Status.APPROVED,
    )
    active_allocations = (
        DealLegAllocation.objects.active(at=at)
        .filter(journey_leg_id=OuterRef("pk"))
        .values("journey_leg_id")
    )
    allocated = active_allocations.annotate(total=Sum("allocated_weight_kg")).values(
        "total"
    )[:1]
    allocated_volume = active_allocations.annotate(
        total=Sum("allocated_volume_l")
    ).values("total")[:1]
    allocated_parcels = active_allocations.annotate(total=Count("pk")).values(
        "total"
    )[:1]
    decimal_field = DecimalField(max_digits=10, decimal_places=3)
    return (
        JourneyLeg.objects.filter(journey_id__in=journey_ids)
        .select_related("origin", "destination")
        .annotate(
            has_approved_proof_value=Exists(approved_proof),
            reserved_capacity_value=Coalesce(
                Subquery(allocated, output_field=decimal_field),
                Value(Decimal("0.000")),
                output_field=decimal_field,
            ),
            # L3A. Volume and parcel slots already held, the active crossing a
            # sea leg needs, and the two stop options a node anchor reads. As
            # annotations rather than prefetches, so a scan's query count does
            # not move.
            reserved_volume_value=Coalesce(
                Subquery(allocated_volume, output_field=decimal_field),
                Value(Decimal("0.000")),
                output_field=decimal_field,
            ),
            reserved_parcels_value=Coalesce(
                Subquery(allocated_parcels, output_field=IntegerField()),
                Value(0),
                output_field=IntegerField(),
            ),
            sea_crossing_active_value=sea_crossing_active_exists(),
            origin_accepts_pickup_value=_stop_flag("accepts_pickup", offset=0),
            destination_accepts_dropoff_value=_stop_flag("accepts_dropoff", offset=1),
            origin_window_start_value=_stop_value("window_start", offset=0),
            origin_window_end_value=_stop_value("window_end", offset=0),
        )
        .order_by("position", "pk")
    )


def current_id_check(member: str, *, at) -> Exists:
    """Whether the member `member` names on the row has a current ID check."""

    return Exists(
        KycSubmission.objects.filter(
            user_id=OuterRef(member), status=KycSubmission.Status.APPROVED
        ).filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))
    )


@prepared_read
def _journey_rows(ids, at):
    return (
        Journey.objects.filter(pk__in=ids)
        .select_related(
            "traveler",
            # The traveler's photo rides on the same row (spec 21), so a card
            # or a Find Travelers row publishes it without a query of its own.
            "traveler__profile_photo",
            "start_location",
            "destination_location",
        )
        .annotate(has_current_kyc_value=current_id_check("traveler_id", at=at))
        .order_by()
    )


def _attach_sea_switch(journeys: list[Journey]) -> None:
    """Read the "Sea legs" switch once for a scan, and only if it matters.

    A scan with no sea leg reads nothing, which keeps Find Travelers and
    compatible-requests at their pinned query counts.
    """

    if not any(
        leg.mode == JourneyLeg.Mode.SEA
        for journey in journeys
        for leg in getattr(journey, "_matching_legs", ())
    ):
        return
    enabled = sea_legs_enabled()
    for journey in journeys:
        journey.sea_legs_enabled_value = enabled


@prepared_read
def _airports_serving(locality_ids):
    """Airports whose active primary served mapping is one of these."""

    return AirportLocalityMapping.objects.filter(
        locality_id__in=locality_ids,
        active=True,
        is_primary=True,
        relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
        locality__active=True,
    ).values_list("locality_id", "airport_id")


def places_of_localities(*locality_ids: int) -> dict[int, list[int]]:
    """Every catalogue row that resolves to each of these cities, for a SQL filter.

    Read before the search and not inside it: with the ids in hand Postgres
    knows how few rows they match and starts from those.
    """

    places = {pk: [pk] for pk in locality_ids}
    for locality_id, airport_id in _airports_serving(locality_ids=[*places]):
        places[locality_id].append(airport_id)
    return places


def evaluate_candidate(
    *,
    delivery_request: DeliveryRequest,
    journey: Journey,
    policy: Phase2Policy,
    at=None,
    route_provider: RouteProvider | None = None,
    alternatives: bool = False,
) -> CandidateEvaluation:
    at = at or timezone.now()
    compatibility = evaluate_compatibility(
        delivery_request=delivery_request,
        journey=journey,
        policy=policy,
        at=at,
        route_provider=route_provider,
    )
    if (
        alternatives
        and not compatibility.discoverable
        and compatibility.rejection_codes
        and ROUTE_STOP_CODES.issuperset(compatibility.rejection_codes)
    ):
        alternative = evaluate_route_alternative(
            delivery_request=delivery_request,
            journey=journey,
            policy=policy,
            at=at,
            route_provider=route_provider,
        )
        if alternative is not None:
            compatibility = alternative
    pricing = None
    ranking = None
    if compatibility.discoverable:
        assert compatibility.matched_distance_meters is not None
        assert compatibility.delivery_at is not None
        pricing = calculate_pricing_quote(
            delivery_request=delivery_request,
            matched_distance_meters=compatibility.matched_distance_meters,
            matched_distance_method=compatibility.matched_distance_method,
            added_distance_meters=compatibility.added_distance_meters,
            estimated_arrival_at=compatibility.delivery_at,
            policy=policy,
        )
        if compatibility.compatible:
            ranking = rank_compatible_candidate(
                compatibility=compatibility,
                delivery_request=delivery_request,
                policy=policy,
                at=at,
            )
    return CandidateEvaluation(
        delivery_request=delivery_request,
        journey=journey,
        compatibility=compatibility,
        pricing=pricing,
        ranking=ranking,
        pickup_window_passed=(
            delivery_request.ready_window_end is not None
            and delivery_request.ready_window_end <= at
        ),
    )


def _flag(condition: Q) -> Case:
    # Cast: a condition no row can meet leaves only the 0, and `ORDER BY 0` is an error.
    return Case(When(condition, then=Value(1)), default=Cast(Value(0), IntegerField()))


def _on_a_leg(condition: Q) -> Q:
    """Trips with a leg like this. As a list of ids, which Postgres reads once;
    an `Exists` in the ordering is run again for every trip."""

    return Q(pk__in=JourneyLeg.objects.filter(condition).values("journey_id"))


def _stops_at(place_ids: list[int]) -> Q:
    return _on_a_leg(Q(origin_place_id__in=place_ids) | Q(destination_place_id__in=place_ids))


@prepared_read
def _journey_candidates(
    *,
    at,
    pickup_places,
    pickup_country,
    delivery_places,
    delivery_country,
    sender_id,
    target_traveler_id,
    ready_from,
    deadline_at,
    likeliest,
):
    """Ids of the trips to judge for a request, likeliest fits first.

    `ready_from` is when the parcel is ready, `None` once its pickup window has
    passed: no departure fits its dates any more. `likeliest` keeps the head of
    that order: the trips that touch both cities and leave in time.
    """

    legs = JourneyLeg.objects.filter(journey_id=OuterRef("pk"))
    possible_timing_fit = (
        Q(pk__in=[])
        if ready_from is None
        else _on_a_leg(
            Q(depart_at__gt=at, depart_at__gte=ready_from, depart_at__lt=deadline_at)
        )
    )
    found = Journey.objects.all()
    if likeliest:
        # First, so that Postgres starts from the few trips between the two cities.
        found = found.filter(
            _stops_at(pickup_places), _stops_at(delivery_places), possible_timing_fit
        )
    queryset = (
        discoverable(found, at=at)
        # A direct or alternative fit boards and leaves inside the parcel's two
        # countries, so no other journey can carry it.
        .filter(
            Exists(legs.filter(origin_place__country_id__in=pickup_country)),
            Exists(legs.filter(destination_place__country_id__in=delivery_country)),
        )
        .filter(
            current_id_check("traveler_id", at=at),
            traveler__is_active=True,
            traveler__is_banned=False,
            traveler__deletion_confirmed_at__isnull=True,
        )
        .exclude(traveler_id=sender_id)
        .filter(not_blocked_with(sender_id, "traveler_id"))
        .annotate(
            has_exact_pickup_node=_flag(_stops_at(pickup_places)),
            has_exact_delivery_node=_flag(_stops_at(delivery_places)),
            has_possible_timing_fit=_flag(possible_timing_fit),
        )
    )
    if target_traveler_id is not None:
        queryset = queryset.filter(traveler_id=target_traveler_id)
    return queryset.order_by(
        "-has_exact_pickup_node",
        "-has_exact_delivery_node",
        "-has_possible_timing_fit",
        "-published_at",
        "pk",
    ).values_list("pk", flat=True)


#: The best-ranked candidates `count_fits` reads before the rest of the scan.
#: Where many fit, these answer it.
FIRST_LOOK = 10


def _looks(candidates, *, first: int | None, limit: int) -> Iterator[list[int]]:
    """The candidates' ids in their order, up to `limit`.

    With `first`, in up to three parts, each read when asked for: that many of
    the likeliest ones, found without sorting every candidate, then as many of
    the others, then the rest.
    """

    seen = candidates(likeliest=True)[: min(first, limit)] if first else []
    if seen:
        yield seen
    others = [pk for pk in candidates(likeliest=False)[:limit] if pk not in seen]
    yield others[:first]
    if first:
        yield others[first:]


def count_fits(evaluations: Iterator[CandidateEvaluation], *, most: int) -> int:
    """How many of these candidates fit, reading no further than `most`."""

    fits = (row for row in evaluations if row.compatibility.discoverable)
    return sum(1 for _ in islice(fits, most))


def journey_evaluations(
    *,
    delivery_request: DeliveryRequest,
    policy: Phase2Policy,
    at,
    first: int | None = None,
) -> Iterator[CandidateEvaluation]:
    """Every scanned trip, judged for this request, likeliest fits first.

    With `first`, trips are loaded and judged that many at a time to begin with,
    for a caller that may stop early.
    """

    if (
        delivery_request.ready_window_start is None
        or delivery_request.ready_window_end is None
        or delivery_request.deadline_at is None
    ):
        return
    delivery_request.has_active_deal_value = delivery_request.deals.filter(
        status__in=ACTIVE_DEAL_STATUSES
    ).exists()
    route_provider = get_route_provider(
        external_call_budget=settings.ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST
    )
    pickup_locality = delivery_request.pickup_place
    delivery_locality = delivery_request.delivery_place
    if pickup_locality.place_type == Place.PlaceType.AIRPORT:
        mapping = pickup_locality.airport_mappings.filter(
            active=True,
            is_primary=True,
            relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
            locality__active=True,
        ).first()
        pickup_locality = mapping.locality if mapping else None
    if delivery_locality.place_type == Place.PlaceType.AIRPORT:
        mapping = delivery_locality.airport_mappings.filter(
            active=True,
            is_primary=True,
            relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
            locality__active=True,
        ).first()
        delivery_locality = mapping.locality if mapping else None
    if pickup_locality is None or delivery_locality is None:
        return
    places = places_of_localities(pickup_locality.pk, delivery_locality.pk)
    candidates = partial(
        _journey_candidates,
        at=at,
        pickup_places=places[pickup_locality.pk],
        pickup_country=[pickup_locality.country_id],
        delivery_places=places[delivery_locality.pk],
        delivery_country=[delivery_locality.country_id],
        sender_id=delivery_request.sender_id,
        target_traveler_id=delivery_request.target_traveler_id,
        # Preserve room for potential direct fits inside the capped scan.
        ready_from=(
            delivery_request.ready_window_start
            if delivery_request.ready_window_end > at
            else None
        ),
        deadline_at=delivery_request.deadline_at,
    )
    for chunk in _looks(candidates, first=first, limit=policy.candidate_scan_limit):
        journeys = ranked_journeys(chunk, at=at)
        _attach_sea_switch(journeys)
        for journey in journeys:
            yield evaluate_candidate(
                delivery_request=delivery_request,
                journey=journey,
                policy=policy,
                at=at,
                route_provider=route_provider,
                alternatives=True,
            )


def compatible_journeys_for_request(
    *,
    delivery_request: DeliveryRequest,
    policy: Phase2Policy,
    at=None,
) -> list[CandidateEvaluation]:
    evaluations = journey_evaluations(
        delivery_request=delivery_request, policy=policy, at=at or timezone.now()
    )
    discoverable_rows = [row for row in evaluations if row.compatibility.discoverable]
    discoverable_rows.sort(
        key=lambda row: (
            _sort_group(row.compatibility),
            -(row.ranking or {}).get("score", 0),
            row.compatibility.added_distance_meters,
            row.compatibility.covered_legs[0].depart_at,
            row.journey.pk,
        )
    )
    return discoverable_rows[: policy.result_limit]


def _has_active_deal() -> Exists:
    return Exists(
        Deal.objects.filter(
            delivery_request_id=OuterRef("pk"), status__in=ACTIVE_DEAL_STATUSES
        )
    )


@prepared_read
def _request_rows(ids):
    return (
        DeliveryRequest.objects.filter(pk__in=ids)
        .select_related("sender", "pickup_location", "delivery_location")
        .annotate(has_active_deal_value=_has_active_deal())
        .order_by()
    )


@prepared_read
def _request_candidates(
    *,
    at,
    traveler_id,
    boarding_countries,
    arrival_countries,
    route_places,
    first_departure,
    last_departure,
    likeliest,
):
    """Ids of the requests to judge for a trip, likeliest fits first.

    `likeliest` keeps the head of that order: the requests between two of the
    trip's cities, ready in time.
    """

    pickup_on_route = Q(pickup_place_id__in=route_places)
    delivery_on_route = Q(delivery_place_id__in=route_places)
    in_time = Q(
        ready_window_start__lte=last_departure,
        ready_window_end__gt=at,
        deadline_at__gt=first_departure,
    )
    queryset = (
        DeliveryRequest.objects.filter(
            Q(target_traveler__isnull=True) | Q(target_traveler_id=traveler_id),
            not_blocked_with(traveler_id, "sender_id"),
            ~_has_active_deal(),
            status=ParcelRequest.Status.OPEN,
            sender__is_active=True,
            sender__is_banned=False,
            sender__deletion_confirmed_at__isnull=True,
            deadline_at__isnull=False,
            # Dimensions are optional (Phase 8F-B). Filtering on them here
            # would have made every unmeasured request invisible to every
            # traveller — a posted request nobody can find is worse than the
            # bounce the rule was meant to prevent.
            actual_weight_kg__isnull=False,
            pickup_place__country_id__in=boarding_countries,
            delivery_place__country_id__in=arrival_countries,
        )
        .exclude(sender_id=traveler_id)
    )
    if likeliest:
        queryset = queryset.filter(pickup_on_route, delivery_on_route, in_time)
    return queryset.order_by(
        _flag(pickup_on_route).desc(),
        _flag(delivery_on_route).desc(),
        _flag(in_time).desc(),
        "-created_at",
        "pk",
    ).values_list("pk", flat=True)


def request_evaluations(
    *, journey: Journey, policy: Phase2Policy, at, first: int | None = None
) -> Iterator[CandidateEvaluation]:
    """Every scanned request, judged for this trip, as `journey_evaluations`."""

    journey = _matching_journey(journey.pk, at=at)
    route_provider = get_route_provider(
        external_call_budget=settings.ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST
    )
    legs = list(journey._matching_legs)
    future_departures = [leg.depart_at for leg in legs if leg.depart_at > at]
    if not future_departures:
        return
    _attach_sea_switch([journey])
    route_nodes = [legs[0].origin_place, *[leg.destination_place for leg in legs]]
    localities = {_matching_locality_id(place) for place in route_nodes} - {None}
    # A direct or alternative fit boards and leaves inside this trip's own stop
    # countries, so no other request can ride it.
    candidates = partial(
        _request_candidates,
        at=at,
        traveler_id=journey.traveler_id,
        boarding_countries=[leg.origin_place.country_id for leg in legs if leg.origin_place],
        arrival_countries=[
            leg.destination_place.country_id for leg in legs if leg.destination_place
        ],
        route_places=sorted(chain.from_iterable(places_of_localities(*localities).values())),
        first_departure=min(future_departures),
        last_departure=max(future_departures),
    )
    for chunk in _looks(candidates, first=first, limit=policy.candidate_scan_limit):
        requests = {row.pk: row for row in _request_rows(ids=chunk)} if chunk else {}
        attach_places((requests.values(), "pickup_place", "delivery_place"))
        for delivery_request in (requests[pk] for pk in chunk if pk in requests):
            yield evaluate_candidate(
                delivery_request=delivery_request,
                journey=journey,
                policy=policy,
                at=at,
                route_provider=route_provider,
                alternatives=True,
            )


def compatible_requests_for_journey(
    *,
    journey: Journey,
    policy: Phase2Policy,
    at=None,
) -> list[CandidateEvaluation]:
    evaluations = request_evaluations(
        journey=journey, policy=policy, at=at or timezone.now()
    )
    discoverable_rows = [row for row in evaluations if row.compatibility.discoverable]
    discoverable_rows.sort(
        key=lambda row: (
            _sort_group(row.compatibility),
            -(row.ranking or {}).get("score", 0),
            row.compatibility.added_distance_meters,
            row.delivery_request.created_at,
            row.delivery_request.pk,
        )
    )
    return discoverable_rows[: policy.result_limit]


def explain_candidate(*, delivery_request_id: int, journey_id: int, at=None):
    at = at or timezone.now()
    policy = phase2_policy()
    request = (
        DeliveryRequest.objects.select_related(
            "sender",
            "pickup_location",
            "delivery_location",
            "pickup_place",
            "delivery_place",
        )
        .annotate(
            has_active_deal_value=Exists(
                Deal.objects.filter(
                    delivery_request_id=OuterRef("pk"),
                    status__in=ACTIVE_DEAL_STATUSES,
                )
            )
        )
        .get(pk=delivery_request_id)
    )
    journey = _matching_journey(journey_id, at=at)
    route_provider = get_route_provider(
        external_call_budget=settings.ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST
    )
    return evaluate_candidate(
        delivery_request=request,
        journey=journey,
        policy=policy,
        at=at,
        route_provider=route_provider,
        alternatives=True,
    )
