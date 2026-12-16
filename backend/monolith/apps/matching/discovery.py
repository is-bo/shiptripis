from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal

from django.db.models import (
    BooleanField,
    Case,
    Count,
    DecimalField,
    Exists,
    IntegerField,
    OuterRef,
    Prefetch,
    Q,
    Subquery,
    Sum,
    Value,
    When,
)
from django.db.models.functions import Coalesce
from django.utils import timezone
from django.conf import settings

from apps.accounts.blocks import not_blocked_with
from apps.core.business_settings import get_active_business_settings
from apps.deals.models import Deal, DealLegAllocation
from apps.kyc.models import KycSubmission
from apps.locations.city_names import card_place
from apps.locations.models import (
    AirportLocalityMapping,
    Place,
    active_served_mapping_queryset,
)
from apps.locations.serializers import PublicLocationSerializer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.routing.providers import RouteProvider, get_route_provider
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof, JourneyStopDetail
from apps.trips.pricing import traveler_pricing_policy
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
from .listed_price import ListedPrice, listed_reward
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
    #: The traveler's listed price for this parcel (L4A), or `None`.
    listed: ListedPrice | None = None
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
            "actual_weight_kg": str(self.delivery_request.actual_weight_kg),
            "ready_window_start": self.delivery_request.ready_window_start,
            "ready_window_end": self.delivery_request.ready_window_end,
            "pickup_window_passed": self.pickup_window_passed,
            "deadline_at": self.delivery_request.deadline_at,
            "sender_proposed_reward_eur_cents": (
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
        journey screen and "Matches for you") renders this, so every place in
        it, covered legs included, is the card projection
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


def _place_matching_prefetches(*relations: str) -> list[Prefetch]:
    """Prefetch the active served mapping `_matching_locality_id` reads.

    Without it every airport place in a payload costs one mapping query. The
    filter is the same one `_matching_locality_id` falls back to, and at most
    one active primary mapping can exist per airport. `locality__parent` is
    there because a Find Travelers stop is labelled with the served locality's
    `display_label` (K7-E).
    """

    active_mapping = active_served_mapping_queryset()
    return [
        Prefetch(
            f"{relation}__airport_mappings",
            queryset=active_mapping,
            to_attr="_active_matching_mappings",
        )
        for relation in relations
    ]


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


def _matching_leg_queryset(*, at):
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
        # K7-E: `__parent` because `Place.display_label` reads the parent for
        # every leg stop a payload renders (one query per stop otherwise).
        JourneyLeg.objects.select_related(
            "origin",
            "destination",
            "origin_place__parent",
            "destination_place__parent",
        )
        .prefetch_related(
            *_place_matching_prefetches("origin_place", "destination_place")
        )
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


def _matching_journey_queryset(*, at):
    approved_kyc = KycSubmission.objects.filter(
        user_id=OuterRef("traveler_id"),
        status=KycSubmission.Status.APPROVED,
    ).filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))
    return (
        Journey.objects.select_related(
            "traveler",
            # The traveler's photo rides on the same row (spec 21), so a card
            # or a Find Travelers row publishes it without a query of its own.
            "traveler__profile_photo",
            "start_location",
            "destination_location",
            "start_place__parent",
            "destination_place__parent",
        )
        .annotate(has_current_kyc_value=Exists(approved_kyc))
        .prefetch_related(
            Prefetch(
                "legs",
                queryset=_matching_leg_queryset(at=at),
                to_attr="_matching_legs",
            )
        )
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


def _adopt_leg_place_mappings(journey: Journey) -> None:
    """Give the Journey's endpoints the served mappings its legs already hold.

    A Journey's `start_place`/`destination_place` is normally the same catalogue
    row as a leg's origin or destination, whose active served mapping the leg
    prefetch has loaded. Reusing it avoids one mapping query per airport
    endpoint per candidate (K7-E) without a Journey-level prefetch, which would
    cost two fixed queries on every Find Travelers read. An endpoint that is not
    a leg place keeps `_matching_locality_id`'s direct lookup. The prefetch
    filter is the one that lookup runs, so the resolved locality is identical.
    """

    loaded = {}
    for leg in getattr(journey, "_matching_legs", ()):
        for place in (leg.origin_place, leg.destination_place):
            if place is not None and hasattr(place, "_active_matching_mappings"):
                loaded[place.pk] = place._active_matching_mappings
    for place in (journey.start_place, journey.destination_place):
        if (
            place is not None
            and place.pk in loaded
            and not hasattr(place, "_active_matching_mappings")
        ):
            place._active_matching_mappings = loaded[place.pk]


def _load_endpoint_mappings(journeys: list[Journey]) -> None:
    """Load, in one query, the served mappings no leg could lend an endpoint.

    A Journey may name one airport in its header and another serving the same
    city on its first leg (ORY and CDG both serve Paris), so
    `_adopt_leg_place_mappings` has nothing to lend and each such endpoint
    would cost its own mapping query per candidate. The filter is the one
    `_place_matching_prefetches` applies, so the resolved locality is the same.
    """

    pending: dict[int, list[Place]] = {}
    for journey in journeys:
        for place in (journey.start_place, journey.destination_place):
            if (
                place is not None
                and place.place_type == Place.PlaceType.AIRPORT
                and not hasattr(place, "_active_matching_mappings")
            ):
                pending.setdefault(place.pk, []).append(place)
    if not pending:
        return
    found: dict[int, list[AirportLocalityMapping]] = {pk: [] for pk in pending}
    for mapping in AirportLocalityMapping.objects.filter(
        airport_id__in=pending,
        active=True,
        is_primary=True,
        relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
        locality__active=True,
    ).select_related("locality__parent"):
        found[mapping.airport_id].append(mapping)
    for pk, places in pending.items():
        for place in places:
            place._active_matching_mappings = found[pk]


def _canonical_node_mapping_q(*, relation: str, locality_id: int) -> Q:
    """Match an airport node only through its active primary served mapping."""

    mapping = f"{relation}__airport_mappings"
    return Q(
        **{
            f"{mapping}__locality_id": locality_id,
            f"{mapping}__active": True,
            f"{mapping}__is_primary": True,
            f"{mapping}__relationship_type": AirportLocalityMapping.RelationshipType.SERVED,
            f"{mapping}__locality__active": True,
        }
    )


def _canonical_place_in_localities_q(
    *, field: str, locality_ids: set[int]
) -> Q:
    """Match a canonical place directly or through an active served airport map."""

    return Q(**{f"{field}_id__in": locality_ids}) | Q(
        **{
            f"{field}__airport_mappings__locality_id__in": locality_ids,
            f"{field}__airport_mappings__active": True,
            f"{field}__airport_mappings__is_primary": True,
            f"{field}__airport_mappings__relationship_type": AirportLocalityMapping.RelationshipType.SERVED,
            f"{field}__airport_mappings__locality__active": True,
        }
    )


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
    listed = None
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
        if journey.has_price:
            # The switch comes from the revision that priced this match, so a
            # listed price never mixes two revisions. Parsed, not queried.
            listed = listed_reward(
                journey,
                pricing,
                enabled=traveler_pricing_policy(policy.settings_version) is not None,
            )
    return CandidateEvaluation(
        delivery_request=delivery_request,
        journey=journey,
        compatibility=compatibility,
        pricing=pricing,
        ranking=ranking,
        listed=listed,
        pickup_window_passed=(
            delivery_request.ready_window_end is not None
            and delivery_request.ready_window_end <= at
        ),
    )


def compatible_journeys_for_request(
    *,
    delivery_request: DeliveryRequest,
    policy: Phase2Policy,
    at=None,
) -> list[CandidateEvaluation]:
    at = at or timezone.now()
    if (
        delivery_request.ready_window_start is None
        or delivery_request.ready_window_end is None
        or delivery_request.deadline_at is None
    ):
        return []
    delivery_request.has_active_deal_value = delivery_request.deals.filter(
        status__in=ACTIVE_DEAL_STATUSES
    ).exists()
    route_provider = get_route_provider(
        external_call_budget=settings.ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST
    )
    # Preserve room for potential direct fits inside the capped scan.
    possible_timing_fit = (
        Exists(
            JourneyLeg.objects.filter(
                journey_id=OuterRef("pk"),
                depart_at__gt=at,
                depart_at__gte=delivery_request.ready_window_start,
                depart_at__lt=delivery_request.deadline_at,
            )
        )
        if delivery_request.ready_window_end > at
        else Value(False)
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
        return []
    pickup_node = JourneyLeg.objects.filter(journey_id=OuterRef("pk")).filter(
        _canonical_node_mapping_q(relation="origin_place", locality_id=pickup_locality.pk)
        | _canonical_node_mapping_q(
            relation="destination_place", locality_id=pickup_locality.pk
        )
        | Q(origin_place_id=pickup_locality.pk)
        | Q(destination_place_id=pickup_locality.pk)
    )
    delivery_node = JourneyLeg.objects.filter(journey_id=OuterRef("pk")).filter(
        _canonical_node_mapping_q(
            relation="origin_place", locality_id=delivery_locality.pk
        )
        | _canonical_node_mapping_q(
            relation="destination_place", locality_id=delivery_locality.pk
        )
        | Q(origin_place_id=delivery_locality.pk)
        | Q(destination_place_id=delivery_locality.pk)
    )
    # A direct or alternative fit boards and leaves inside the parcel's two
    # countries, so no other journey can carry it.
    pickup_country_leg = JourneyLeg.objects.filter(
        journey_id=OuterRef("pk"),
        origin_place__country_id=pickup_locality.country_id,
    )
    delivery_country_leg = JourneyLeg.objects.filter(
        journey_id=OuterRef("pk"),
        destination_place__country_id=delivery_locality.country_id,
    )
    from apps.trips.lifecycle import discoverable
    queryset = (
        discoverable(_matching_journey_queryset(at=at), at=at)
        .filter(
            Exists(pickup_country_leg),
            Exists(delivery_country_leg),
        )
        .filter(
            traveler__is_active=True,
            traveler__is_banned=False,
            has_current_kyc_value=True,
        )
        .exclude(traveler_id=delivery_request.sender_id)
        .filter(not_blocked_with(delivery_request.sender_id, "traveler_id"))
        .annotate(
            has_exact_pickup_node=Exists(pickup_node),
            has_exact_delivery_node=Exists(delivery_node),
            has_possible_timing_fit=possible_timing_fit,
        )
    )
    if delivery_request.target_traveler_id is not None:
        queryset = queryset.filter(traveler_id=delivery_request.target_traveler_id)
    queryset = queryset.order_by(
        "-has_exact_pickup_node",
        "-has_exact_delivery_node",
        "-has_possible_timing_fit",
        "-published_at",
        "pk",
    )[: policy.candidate_scan_limit]
    journeys = list(queryset)
    for journey in journeys:
        _adopt_leg_place_mappings(journey)
    _load_endpoint_mappings(journeys)
    _attach_sea_switch(journeys)
    evaluations = [
        evaluate_candidate(
            delivery_request=delivery_request,
            journey=journey,
            policy=policy,
            at=at,
            route_provider=route_provider,
            alternatives=True,
        )
        for journey in journeys
    ]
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


def compatible_requests_for_journey(
    *,
    journey: Journey,
    policy: Phase2Policy,
    at=None,
) -> list[CandidateEvaluation]:
    at = at or timezone.now()
    journey = _matching_journey_queryset(at=at).get(pk=journey.pk)
    route_provider = get_route_provider(
        external_call_budget=settings.ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST
    )
    legs = list(journey._matching_legs)
    future_departures = [leg.depart_at for leg in legs if leg.depart_at > at]
    if not future_departures:
        return []
    _attach_sea_switch([journey])
    route_nodes = [legs[0].origin_place, *[leg.destination_place for leg in legs]]
    route_localities = {
        locality_id
        for locality_id in (_matching_locality_id(place) for place in route_nodes)
        if locality_id is not None
    }
    active_deal = Deal.objects.filter(
        delivery_request_id=OuterRef("pk"),
        status__in=ACTIVE_DEAL_STATUSES,
    )
    # A direct or alternative fit boards and leaves inside this trip's own stop
    # countries, so no other request can ride it.
    boarding_countries = {
        leg.origin_place.country_id for leg in legs if leg.origin_place is not None
    }
    arrival_countries = {
        leg.destination_place.country_id
        for leg in legs
        if leg.destination_place is not None
    }
    queryset = (
        # K7-E: the places (with parents and served mappings) are read for
        # every candidate by compatibility and by the request block.
        DeliveryRequest.objects.select_related(
            "sender",
            "pickup_location",
            "delivery_location",
            "pickup_place__parent",
            "delivery_place__parent",
        )
        .prefetch_related(*_place_matching_prefetches("pickup_place", "delivery_place"))
        .filter(
            status=ParcelRequest.Status.OPEN,
            sender__is_active=True,
            sender__is_banned=False,
            deadline_at__isnull=False,
            # Dimensions are optional (Phase 8F-B). Filtering on them here
            # would have made every unmeasured request invisible to every
            # traveller — a posted request nobody can find is worse than the
            # bounce the rule was meant to prevent.
            actual_weight_kg__isnull=False,
            pickup_place__country_id__in=boarding_countries,
            delivery_place__country_id__in=arrival_countries,
        )
        .filter(
            Q(target_traveler__isnull=True) | Q(target_traveler_id=journey.traveler_id)
        )
        .exclude(sender_id=journey.traveler_id)
        .filter(not_blocked_with(journey.traveler_id, "sender_id"))
        .annotate(has_active_deal_value=Exists(active_deal))
        .filter(has_active_deal_value=False)
        .annotate(
            has_possible_timing_fit=Case(
                When(
                    ready_window_start__lte=max(future_departures),
                    ready_window_end__gt=at,
                    deadline_at__gt=min(future_departures),
                    then=Value(1),
                ),
                default=Value(0),
                output_field=IntegerField(),
            ),
            has_exact_pickup_node=Case(
                When(
                    _canonical_place_in_localities_q(
                        field="pickup_place", locality_ids=route_localities
                    ),
                    then=Value(1),
                ),
                default=Value(0),
                output_field=IntegerField(),
            ),
            has_exact_delivery_node=Case(
                When(
                    _canonical_place_in_localities_q(
                        field="delivery_place", locality_ids=route_localities
                    ),
                    then=Value(1),
                ),
                default=Value(0),
                output_field=IntegerField(),
            ),
        )
        .order_by(
            "-has_exact_pickup_node",
            "-has_exact_delivery_node",
            "-has_possible_timing_fit",
            "-created_at",
            "pk",
        )[: policy.candidate_scan_limit]
    )
    evaluations = [
        evaluate_candidate(
            delivery_request=delivery_request,
            journey=journey,
            policy=policy,
            at=at,
            route_provider=route_provider,
            alternatives=True,
        )
        for delivery_request in queryset
    ]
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
    journey = _matching_journey_queryset(at=at).get(pk=journey_id)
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
