"""Find Travelers projects direct fits, date conflicts and route alternatives.

The retired J3 `compatible-journeys` endpoint (removed in L1A) answered "which
journeys pass hard compatibility, and what would each cost". It was a correct
diagnostic payload and a poor browse payload: it repeated the sender's own
request on every row, carried pricing vocabulary the sender did not ask about,
named no Traveler at all, and published detour and carried-distance *bands*
that are a straight zero on every canonical V1 candidate. A sender scanning that
list read five facts about geometry and none about the person who would carry
their parcel.

This module is the browse answer. It is a **projection**, not a second matching
engine:

* Eligibility is decided by `apps.matching.compatibility`.
* Direct fits always come first, then exact-route date conflicts, then route
  alternatives (`route_difference`) by the gap they add. The default order comes
  from `apps.matching.discovery.compatible_journeys_for_request`.
* A row the sender can reach by updating their own parcel carries
  `parcel_update` and `differences`, and offers no proposal until they do.
* A row says what the sender already did with that trip for this parcel: a
  waiting offer, a received counter, or a history of declines that caps the
  next amount (`negotiation`).
* Every field here is derived from that verdict, from the published Journey
  schedule, or from the sender's own request. Nothing is recomputed, softened
  or second-guessed.

Two things it deliberately does *not* do.

**It never publishes a detour.** Canonical V1 compatibility is locality
identity: `_canonical_candidate_anchors` matches a request endpoint to a route
node by immutable matching-locality ID and returns a detour of exactly zero. So
`pickup_detour_band`, `delivery_detour_band` and `total_added_distance_band` are
`under_5km` on every canonical candidate — a constant rendered as if it were a
measurement. Repeating it invites the sender to read "2 km away" into a model
that has no such concept. J4 drops the whole vocabulary; section 3 of the phase
brief forbids reintroducing it. The one distance a row carries is
`route_difference.distance_km`: a whole-kilometre straight line between two
catalogue cities both parties already name, never a measurement of a private
handover point.

**It never publishes a score.** `ranking.factors` are documented in
`apps.matching.public_contract` as reversible into corridor geometry and the
ranking weights. Route fit here is a structural classification over facts the
sender can already see — which of the Traveler's own stops are their pickup and
drop-off — and it is computed from the covered-leg set, never from the score.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta

from django.db.models import Count, Q
from django.utils import timezone

from apps.accounts.photos import public_photo
from apps.deals.models import Deal
from apps.locations.city_names import card_place, city_name
from apps.locations.models import AirportLocalityMapping, Place
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.ratings.public import RATING_NEW, rating_summaries
from apps.trips.models import JourneyLeg
from apps.trips.proofs import STATE_APPROVED, leg_proof_state

from .compatibility import ADJUSTABLE_CODES, suggested_parcel_update
from .discovery import CandidateEvaluation, public_route_difference
from .models import Match, Offer
from .offer_deadlines import deadline_passed
from .public_contract import public_compatibility_payload, public_pricing_payload
from .v1_services import decline_history_rows


#: Frozen route-fit vocabulary. Ordered best first. See `classify_route_fit`.
ROUTE_FIT_EXCELLENT = "excellent"
ROUTE_FIT_GOOD = "good"
ROUTE_FIT_COMPATIBLE = "compatible"
ROUTE_FIT_VALUES: tuple[str, ...] = (
    ROUTE_FIT_EXCELLENT,
    ROUTE_FIT_GOOD,
    ROUTE_FIT_COMPATIBLE,
)

#: Frozen timing-fit vocabulary. Ordered best first. See `classify_timing_fit`.
TIMING_FIT_COMFORTABLE = "comfortable"
TIMING_FIT_FITS = "fits"
TIMING_FIT_VALUES: tuple[str, ...] = (
    TIMING_FIT_COMFORTABLE,
    TIMING_FIT_FITS,
)

#: A full day of margin between the carrying route's published arrival and the
#: sender's own deadline. Both numbers are already the sender's to see, so this
#: threshold discloses nothing new; it only saves them the subtraction.
COMFORTABLE_DEADLINE_SLACK = timedelta(hours=24)

#: Frozen sort vocabulary.
SORT_BEST_MATCH = "best_match"
SORT_SOONEST_DEPARTURE = "soonest_departure"
#: L4A. Lowest listed price first; journeys without one keep best-match
#: order after every priced journey.
SORT_LISTED_PRICE = "listed_price"
SORT_VALUES: tuple[str, ...] = (
    SORT_BEST_MATCH,
    SORT_SOONEST_DEPARTURE,
    SORT_LISTED_PRICE,
)

#: Frozen envelope states. All three are HTTP 200 — none of them is a failure,
#: and J5 must not render any of them as one.
STATE_RESULTS = "results"
STATE_NO_CANDIDATES = "no_candidates"
STATE_REQUEST_INELIGIBLE = "request_ineligible"

#: Frozen action vocabulary.
ACTION_VIEW_JOURNEY = "view_journey"
ACTION_PROPOSE_OFFER = "propose_offer"
ACTION_VIEW_OFFER = "view_offer"
ACTION_UPDATE_PARCEL = "update_parcel"

#: Frozen negotiation states: what the sender already did with this trip for
#: this parcel.
NEGOTIATION_OFFER_SENT = "offer_sent"
NEGOTIATION_COUNTER_RECEIVED = "counter_received"
NEGOTIATION_DECLINED = "declined"

#: A bounded first page. Four compact cards fill a 390x844 viewport (measured
#: against the real design system in `docs/PHASE_J4_FIND_TRAVELERS_CONTRACT.md`),
#: so ten rows is a couple of screens of scrolling before the next read.
DEFAULT_PAGE_SIZE = 10


@dataclass(frozen=True, slots=True)
class FindTravelersPage:
    state: str
    reason: str | None
    request_status: str | None
    sort: str
    limit: int
    offset: int
    total: int
    direct_total: int
    results: tuple[dict, ...]

    def as_dict(self, *, request_block: dict | None) -> dict:
        has_more = self.offset + len(self.results) < self.total
        payload: dict = {
            "state": self.state,
            "sort": self.sort,
            "page": {
                "limit": self.limit,
                "offset": self.offset,
                "total": self.total,
                "direct_total": self.direct_total,
                "has_more": has_more,
                "next_offset": (self.offset + len(self.results)) if has_more else None,
            },
            "results": list(self.results),
        }
        if request_block is not None:
            payload["request"] = request_block
        if self.state == STATE_REQUEST_INELIGIBLE:
            payload["reason"] = self.reason
            payload["request_status"] = self.request_status
        return payload


# ---------------------------------------------------------------------------
# Fit classification
# ---------------------------------------------------------------------------


def classify_route_fit(
    *,
    covered_leg_positions: list[int],
    journey_leg_count: int,
) -> str:
    """How much of this Traveler's own trip is the Sender's route.

    The question the owner asked is "is this Traveler going my way", and the
    only honest structural answer V1 holds is *where on their trip the parcel
    joins and leaves*. Canonical matching resolves both endpoints to route
    nodes, so that is exactly what the covered-leg span records.

    * `excellent` — the parcel rides the whole published Journey. The Traveler's
      trip **is** the Sender's route; no part of it can change without the
      Sender already caring about it.
    * `good` — the parcel shares one end of the trip: picked up where the
      Traveler starts, or dropped where the Traveler finishes, but not both.
    * `compatible` — the Traveler passes through. Every hard gate is satisfied
      and neither endpoint is the Traveler's own origin or destination.

    All three are genuinely compatible; ShipTrip returns nothing that is not.
    The gradient describes commitment to the route, never physical closeness,
    and never a kilometre of anything.
    """

    if not covered_leg_positions or journey_leg_count <= 0:
        return ROUTE_FIT_COMPATIBLE
    starts_at_origin = covered_leg_positions[0] == 0
    ends_at_destination = covered_leg_positions[-1] == journey_leg_count - 1
    if starts_at_origin and ends_at_destination:
        return ROUTE_FIT_EXCELLENT
    if starts_at_origin or ends_at_destination:
        return ROUTE_FIT_GOOD
    return ROUTE_FIT_COMPATIBLE


def classify_timing_fit(
    *,
    arrives_at: datetime | None,
    deadline_at: datetime | None,
) -> str | None:
    """Margin between the published arrival and the Sender's own deadline.

    Deliberately computed from the covered legs' **published** `arrive_at`, not
    from `CompatibilityResult.delivery_at`. The latter is interpolated from a
    route position, and `public_contract` keeps it internal for that reason; on
    a canonical candidate the two are the same instant anyway, because every
    anchor lands on a whole node.

    A compatible candidate has already passed `delivery_before_deadline`. Where
    the published arrival is later than the interpolated one — possible only on
    a legacy mid-leg anchor — the gate, not this label, is authoritative, so the
    result floors at `fits` rather than contradicting it.
    """

    if arrives_at is None or deadline_at is None:
        return None
    if deadline_at - arrives_at >= COMFORTABLE_DEADLINE_SLACK:
        return TIMING_FIT_COMFORTABLE
    return TIMING_FIT_FITS


# ---------------------------------------------------------------------------
# Traveler trust signals
# ---------------------------------------------------------------------------


def first_name(full_name: str) -> str:
    """A member's first name, and nothing after it.

    Anyone but the member and staff is given only this (spec 4.2: never a last
    name). It is enough to address someone, not enough to look them up.

    A member with no name on file resolves to an empty string. The local part
    of an email address is not a name and is never published as one.
    """

    cleaned = (full_name or "").strip()
    return cleaned.split()[0] if cleaned else ""


def name_seen_by(viewer, member) -> str:
    """``member``'s name as ``viewer`` may see it: whole to themselves and staff."""

    if viewer is not None and (viewer.pk == member.pk or viewer.is_staff):
        return member.full_name
    return first_name(member.full_name)


def _empty_trust() -> dict:
    return {
        "rating": {"state": RATING_NEW, "average": None, "count": 0},
        "completed_deliveries": 0,
    }


#: A trust summary of someone *as a Traveler* (the Find Travelers card). The
#: alternative, `None`, is the whole person: every revealed rating they
#: received and every delivery they completed on either side (L2A profile card).
TRUST_AS_TRAVELER = "traveler"


def trust_signals(
    user_ids: list[int], *, at: datetime, side: str | None
) -> dict[int, dict]:
    """Rating and completed-delivery history for a bounded set of people.

    A fixed number of grouped queries, whatever the candidate count: every
    aggregate is keyed by the already-filtered IDs rather than correlated per
    row. A list of one and a list of forty cost the same.

    **Ratings are the countable ones** (`apps.ratings.public.rating_summaries`
    over `countable`, L13A): revealed under the blind rule exactly as the rating
    API reveals them, and not removed by staff. A rating whose comment staff hid
    still counts.

    With `side=TRUST_AS_TRAVELER` only ratings written by a Sender and deals
    the person carried count; with `None`, both sides of every deal do.
    """

    if not user_ids:
        return {}
    if side not in (TRUST_AS_TRAVELER, None):
        raise ValueError(f"Unknown trust side {side!r}.")

    ratings = rating_summaries(user_ids, at=at, side=side)

    # Completed delivery history, and only that. A published Journey, a sent
    # offer and a matched request are all things that have not happened yet.
    deliveries: dict[int, int] = {}
    completed = Deal.objects.filter(status=Deal.Status.COMPLETED)
    parties = ("traveler_id",) if side == TRUST_AS_TRAVELER else ("traveler_id", "sender_id")
    for party in parties:
        rows = (
            completed.filter(**{f"{party}__in": user_ids})
            .values(party)
            .annotate(delivered=Count("id"))
        )
        for row in rows:
            deliveries[row[party]] = deliveries.get(row[party], 0) + row["delivered"]

    signals: dict[int, dict] = {}
    for user_id in user_ids:
        signals[user_id] = {
            "rating": ratings[user_id],
            "completed_deliveries": deliveries.get(user_id, 0),
        }
    return signals


# ---------------------------------------------------------------------------
# Route projection
# ---------------------------------------------------------------------------


def _isoformat(value) -> str | None:
    return value.isoformat() if isinstance(value, datetime) else value


def _locality_of(place: Place | None) -> Place | None:
    """The canonical locality a route node resolves to, without a new query.

    `_matching_journey_queryset` already prefetches each leg place's active
    primary served mapping with `select_related("locality__parent")`, so an
    airport's city and its public name are in memory by the time a candidate
    is projected. The fallback read
    exists only so a caller that assembled legs some other way still gets a
    correct answer instead of a blank stop.
    """

    if place is None:
        return None
    if place.place_type == Place.PlaceType.LOCALITY:
        return place if place.active else None
    prefetched = getattr(place, "_active_matching_mappings", None)
    if prefetched is not None:
        return prefetched[0].locality if prefetched else None
    mapping = (
        place.airport_mappings.filter(
            active=True,
            is_primary=True,
            relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
            locality__active=True,
        )
        .select_related("locality__parent")
        .first()
    )
    return mapping.locality if mapping else None


def _stop(
    *,
    arriving_place: Place | None,
    departing_place: Place | None,
    arrive_at,
    depart_at,
) -> dict:
    """One public stop on the carrying route.

    The spec's locked route UX is "airports are a facet of a stop": a node
    reads `Alger · ALG`, never `Houari Boumediene`, because an airport and
    the city it serves are the same stop. So the label is the locality's
    public city name (`apps.locations.city_names`) and the airport rides
    alongside it as an IATA code.

    Which airport: the one the parcel *arrives* on, if any, otherwise the one
    it leaves on. Both sides of a node resolve to the same matching locality by
    construction — that is the continuity rule — so this only ever chooses
    between two spellings of one place.

    Catalogue identity, label and the city's time zone (so each time reads on
    the clock of its own city) only. No coordinates: a `Place` summary has
    never carried them pre-funding, and a browse card is not the place to
    start.
    """

    locality = _locality_of(arriving_place) or _locality_of(departing_place)
    airport = next(
        (
            place
            for place in (arriving_place, departing_place)
            if place is not None and place.place_type == Place.PlaceType.AIRPORT
        ),
        None,
    )
    label = city_name(locality) if locality else ""
    # A stop that names no city (an airport that lost its served mapping) stays
    # unnamed rather than borrowing a preferred point's label.
    country_code = locality.country_id if locality else None
    return {
        "place_id": locality.pk if locality else None,
        "label": label,
        "country_code": country_code,
        "airport_iata": (airport.iata_code or None) if airport else None,
        "time_zone": locality.time_zone if locality else None,
        "arrive_at": _isoformat(arrive_at),
        "depart_at": _isoformat(depart_at),
    }


def project_route(
    covered_legs: list[JourneyLeg],
    *,
    journey_leg_count: int,
    first_covered_position: int | None,
    last_covered_position: int | None,
) -> dict:
    """The carrying sub-route, ordered, with the surrounding trip acknowledged.

    Only the legs that carry this parcel are projected. The rest of the
    Traveler's itinerary is not secret — `GET /api/journeys/{id}` serves the
    whole published Journey to any authenticated user — but it is not the
    Sender's business on a browse row, and dumping it is what makes a card too
    tall to scan. `continues_before`/`continues_after` say the trip is longer
    without saying where, so J5 can draw the ellipsis the owner's sketch
    implies.
    """

    stops: list[dict] = []
    segments: list[dict] = []
    for index, leg in enumerate(covered_legs):
        previous = covered_legs[index - 1] if index else None
        stops.append(
            _stop(
                arriving_place=previous.destination_place if previous else None,
                departing_place=leg.origin_place,
                arrive_at=previous.arrive_at if previous else None,
                depart_at=leg.depart_at,
            )
        )
        segments.append(
            {
                "journey_leg_id": leg.pk,
                "mode": leg.mode,
                "depart_at": _isoformat(leg.depart_at),
                "arrive_at": _isoformat(leg.arrive_at),
            }
        )
    if covered_legs:
        last = covered_legs[-1]
        stops.append(
            _stop(
                arriving_place=last.destination_place,
                departing_place=None,
                arrive_at=last.arrive_at,
                depart_at=None,
            )
        )
    return {
        "stops": stops,
        "segments": segments,
        "continues_before": bool(first_covered_position),
        "continues_after": (
            last_covered_position is not None
            and journey_leg_count > 0
            and last_covered_position < journey_leg_count - 1
        ),
    }


def primary_mode(segments: list[dict]) -> str | None:
    """`FLIGHT` when any covered leg flies, then `SEA` when any sails.

    Not the longest leg and not the first: if this parcel gets on a plane or a
    ferry, that is the fact that decides everything else about the trip — the
    ticket, the customs, the schedule the Sender cannot influence. A plane
    outranks a ferry because it is the stricter of the two.
    """

    modes = [segment.get("mode") for segment in segments if segment.get("mode")]
    if not modes:
        return None
    for mode in (JourneyLeg.Mode.FLIGHT, JourneyLeg.Mode.SEA):
        if mode in modes:
            return mode
    return modes[0]


#: "Ticket approved" reasons, in the order a Sender reads them.
_TICKET_REASONS = (
    (JourneyLeg.Mode.FLIGHT, "flight_proof_approved"),
    (JourneyLeg.Mode.SEA, "sea_proof_approved"),
)


# ---------------------------------------------------------------------------
# Match explanation
# ---------------------------------------------------------------------------


def match_reasons(
    *,
    route: dict,
    route_fit: str,
    timing_fit: str | None,
    arrives_at,
    deadline_at,
    weight_kg,
    approved_ticket_modes: frozenset[str],
) -> list[dict]:
    """"Why this trip fits", as codes the client localises.

    Every entry is backed by a gate that actually passed or by a published
    schedule value. There is no formula here and no score: a Sender is told what
    is true about the trip, not how ShipTrip arrived at the order.
    """

    stops = route.get("stops") or []
    reasons: list[dict] = []
    if stops:
        reasons.append({"code": "picks_up_in", "params": {"place": stops[0]["label"]}})
        reasons.append({"code": "arrives_in", "params": {"place": stops[-1]["label"]}})
    transfers = max(0, len(route.get("segments") or []) - 1)
    reasons.append(
        {"code": "direct_leg", "params": {}}
        if transfers == 0
        else {"code": "transfers", "params": {"count": transfers}}
    )
    if route_fit == ROUTE_FIT_EXCELLENT:
        reasons.append({"code": "whole_trip_matches", "params": {}})
    if timing_fit is not None and arrives_at and deadline_at:
        reasons.append(
            {
                "code": "arrives_before_deadline",
                "params": {"arrives_at": arrives_at, "deadline_at": deadline_at},
            }
        )
    if weight_kg is not None:
        reasons.append({"code": "has_room_for", "params": {"weight_kg": weight_kg}})
    # KYC is a hard gate, so this is true of every candidate in the list. It is
    # stated here, once, inside the explanation — not badged on every row, where
    # a universal truth reads as a distinction.
    reasons.append({"code": "identity_verified", "params": {}})
    for mode, code in _TICKET_REASONS:
        if mode in approved_ticket_modes:
            reasons.append({"code": code, "params": {}})
    return reasons


# ---------------------------------------------------------------------------
# Candidate projection
# ---------------------------------------------------------------------------


def _parse(value) -> datetime | None:
    if isinstance(value, datetime):
        return value
    if isinstance(value, str) and value:
        return datetime.fromisoformat(value)
    return None


def _negotiations(
    *, delivery_request: DeliveryRequest, journey_ids: list[int], at: datetime
) -> dict[int, dict]:
    """What the sender already did with each journey for this parcel.

    A waiting offer or a received counter blocks a second proposal; a decline
    history caps the next amount. Two queries at most for the whole page — the
    waiting and declined offers in one read, then the "no more offers" flags
    only when something was declined — never one per row.
    """

    if not journey_ids:
        return {}
    offers = Offer.objects.filter(
        Q(status=Offer.Status.PENDING, match__status=Match.Status.PENDING)
        | Q(status=Offer.Status.DECLINED, proposed_by=Offer.ProposedBy.SENDER),
        match__parcel_id=delivery_request.pk,
        match__journey_id__in=journey_ids,
    ).select_related("match")
    negotiations: dict[int, dict] = {}
    declines: list[tuple[int, int | None]] = []
    for offer in offers:
        if offer.status == Offer.Status.DECLINED:
            declines.append((offer.match.journey_id, offer.traveler_reward_minor))
            continue
        if deadline_passed(offer, at=at):
            continue
        negotiations[offer.match.journey_id] = {
            "match_id": offer.match_id,
            "state": (
                NEGOTIATION_OFFER_SENT
                if offer.proposed_by == Offer.ProposedBy.SENDER
                else NEGOTIATION_COUNTER_RECEIVED
            ),
            "amount_eur_cents": offer.traveler_reward_minor,
            "can_offer_again": False,
        }
    for journey_id, history in decline_history_rows(
        parcel_id=delivery_request.pk, journey_ids=journey_ids, declines=declines
    ).items():
        if journey_id in negotiations:
            continue
        negotiations[journey_id] = {
            "match_id": None,
            "state": NEGOTIATION_DECLINED,
            "amount_eur_cents": history.last_reward_eur_cents,
            "can_offer_again": not history.closed,
        }
    return negotiations


def candidate_payload(
    evaluation: CandidateEvaluation,
    *,
    trust: dict,
    public_compatibility: dict,
    public_pricing: dict | None,
    negotiation: dict | None,
    at: datetime,
) -> dict:
    """One browse row. Route and fit first, person second, money last.

    Everything a J5 card and the propose sheet behind it need, and nothing that
    would cost the sender a second request. The privacy allowlist *is* this
    function's shape: a field not built here cannot be published here.
    `negotiation` says what the sender already did with this trip for this
    parcel; it is the only new source of truth and comes from the page's
    negotiation read, never from a per-row read.
    """

    journey = evaluation.journey
    traveler = journey.traveler
    legs = list(getattr(journey, "_matching_legs", ()) or ())
    # The leg *models* the verdict was computed over, not their public dicts.
    # A stop has to name the locality behind an airport, and that locality is
    # already in memory on the prefetched mapping — resolving it from a summary
    # dict would cost a query per stop to recover data the scan already read.
    covered_legs = list(evaluation.compatibility.covered_legs)
    covered_positions = [leg.position for leg in covered_legs]
    route = project_route(
        covered_legs,
        journey_leg_count=len(legs),
        first_covered_position=covered_positions[0] if covered_positions else None,
        last_covered_position=covered_positions[-1] if covered_positions else None,
    )
    arrival = covered_legs[-1].arrive_at if covered_legs else None
    departs_at = _isoformat(covered_legs[0].depart_at) if covered_legs else None
    arrives_at = _isoformat(arrival)
    deadline_at = evaluation.delivery_request.deadline_at
    route_fit = classify_route_fit(
        covered_leg_positions=covered_positions,
        journey_leg_count=len(legs),
    )
    timing_fit = (
        classify_timing_fit(arrives_at=arrival, deadline_at=deadline_at)
        if evaluation.compatibility.compatible
        else None
    )
    # A reason is stated only for a ticket that was actually approved, which
    # `apps.trips.proofs` decides; the mode only names which ticket it is.
    approved_ticket_modes = frozenset(
        leg.mode for leg in covered_legs if leg_proof_state(leg) == STATE_APPROVED
    )
    start_leg_id = public_compatibility.get("start_leg_id")
    end_leg_id = public_compatibility.get("end_leg_id")
    compatible = evaluation.compatibility.compatible
    can_propose = (
        compatible and start_leg_id is not None and end_leg_id is not None
    )
    has_open_negotiation = negotiation is not None and negotiation["state"] in (
        NEGOTIATION_OFFER_SENT,
        NEGOTIATION_COUNTER_RECEIVED,
    )
    if has_open_negotiation:
        propose_reason = "offer_pending"
    elif negotiation is not None and not negotiation["can_offer_again"]:
        propose_reason = "traveler_declined"
    elif not compatible:
        propose_reason = "parcel_update_required"
    elif not can_propose:
        propose_reason = "leg_range_unresolved"
    else:
        propose_reason = None
    # Documents carry the pricing step, not a weight the sender gave, so "has
    # room for" would quote a number nobody entered.
    weight_kg = (
        None
        if evaluation.delivery_request.category == ParcelRequest.ItemType.DOCUMENTS
        else evaluation.delivery_request.actual_weight_kg
    )
    route_difference = public_route_difference(evaluation.compatibility)
    parcel_update = suggested_parcel_update(
        delivery_request=evaluation.delivery_request,
        journey=journey,
        compatibility=evaluation.compatibility,
        at=at,
    )
    differences = [
        code
        for code in public_compatibility.get("rejection_codes") or ()
        if code in ADJUSTABLE_CODES
    ]

    return {
        "journey_id": journey.pk,
        "traveler": {
            "id": traveler.pk,
            "display_name": first_name(traveler.full_name),
            # Spec 21. Loaded with the journey (`_matching_journey_queryset`).
            "photo": public_photo(traveler),
            # True of every returned candidate: `traveler_kyc_current` is a hard
            # gate. Published because it is the authoritative answer, not
            # because it distinguishes one row from another — see
            # `match_reasons`.
            "identity_verified": True,
            **trust,
        },
        "route": route,
        "route_fit": route_fit,
        "timing_fit": timing_fit,
        "differences": differences,
        "route_difference": route_difference,
        "departs_at": departs_at,
        "arrives_at": arrives_at,
        "transfers": max(0, len(route["segments"]) - 1),
        "primary_mode": primary_mode(route["segments"]),
        "match_reasons": match_reasons(
            route=route,
            route_fit=route_fit,
            timing_fit=timing_fit,
            arrives_at=arrives_at,
            deadline_at=deadline_at.isoformat() if deadline_at else None,
            weight_kg=str(weight_kg) if weight_kg is not None else None,
            approved_ticket_modes=approved_ticket_modes,
        ),
        "caveats": list(public_compatibility.get("limitations") or []),
        # The propose sheet's own inputs. Deliberately four numbers and not the
        # whole pricing block: bands, precision tags, version strings and
        # adjustment flags are diagnostics, and a sheet that asks "how much are
        # you offering" renders none of them. `listed` (L4A) is the traveler's
        # price for this parcel, the sheet's pre-filled amount, or null.
        "economics": (
            None
            if public_pricing is None
            else {
                "currency": public_pricing.get("currency", "EUR"),
                "minimum_reward_eur_cents": public_pricing.get(
                    "minimum_reward_eur_cents"
                ),
                "minimum_economics": public_pricing.get("minimum_economics"),
                "recommended_reward_eur_cents": public_pricing.get(
                    "recommended_reward_eur_cents"
                ),
                "recommended_economics": public_pricing.get("recommended_economics"),
                "listed": evaluation.listed.as_dict() if evaluation.listed else None,
            }
        ),
        # The sender's own parcel fields that would make this row a direct fit.
        "parcel_update": parcel_update,
        # Echoed back unchanged by `POST /api/matches/propose`. A recomputed
        # range is refused with `invalid_leg_range`. Proposing is exact-only,
        # so a row that needs a parcel update carries no proposal yet.
        "proposal": (
            {
                "journey_id": journey.pk,
                "start_leg_id": start_leg_id,
                "end_leg_id": end_leg_id,
            }
            if can_propose
            else None
        ),
        "negotiation": negotiation,
        "actions": [
            {"code": ACTION_VIEW_JOURNEY, "available": True, "reason": None},
            {
                "code": ACTION_PROPOSE_OFFER,
                "available": propose_reason is None,
                "reason": propose_reason,
            },
            {
                "code": ACTION_VIEW_OFFER,
                "available": has_open_negotiation,
                "reason": None if has_open_negotiation else "no_offer",
            },
            {
                "code": ACTION_UPDATE_PARCEL,
                "available": parcel_update is not None,
                "reason": (
                    None if parcel_update is not None else "no_update_available"
                ),
            },
        ],
    }


# ---------------------------------------------------------------------------
# The page
# ---------------------------------------------------------------------------


def _listed_price_key(row: dict, *, direct: bool) -> tuple[bool, bool, int]:
    """Direct fits before every non-direct row, then price, priced before unpriced."""

    listed = (row.get("economics") or {}).get("listed")
    if listed is None:
        return (not direct, True, 0)
    return (not direct, False, listed["reward_eur_cents"])


def request_block(delivery_request: DeliveryRequest, *, pricing: dict | None) -> dict:
    """The Sender's own request, sent once per page instead of once per row.

    The retired `compatible-journeys` endpoint repeated this block on every
    candidate, which on a fifty-row answer was fifty copies of facts the Sender
    typed themselves.
    """

    quote = pricing or {}
    return {
        "id": delivery_request.pk,
        "actual_weight_kg": (
            str(delivery_request.actual_weight_kg)
            if delivery_request.actual_weight_kg is not None
            else None
        ),
        "volumetric_weight_kg": quote.get("volumetric_weight_kg"),
        "chargeable_weight_kg": quote.get("chargeable_weight_kg"),
        "ready_window_start": _isoformat(delivery_request.ready_window_start),
        "ready_window_end": _isoformat(delivery_request.ready_window_end),
        "deadline_at": _isoformat(delivery_request.deadline_at),
        # The cities a `parcel_update` would replace, named as the rows name theirs.
        "pickup_place": card_place(delivery_request.pickup_place),
        "delivery_place": card_place(delivery_request.delivery_place),
        # The Sender's own posted economics. Present for the propose sheet, not
        # for the browse row: a Sender already knows what they offered, and
        # repeating it on every card is the density the owner objected to.
        "chosen_reward_eur_cents": int(delivery_request.traveler_reward_eur_cents or 0),
        "boost_eur_cents": int(delivery_request.boost_eur_cents or 0),
        "total_offered_reward_eur_cents": (
            int(delivery_request.traveler_reward_eur_cents or 0)
            + int(delivery_request.boost_eur_cents or 0)
        ),
    }


def request_ineligibility(delivery_request: DeliveryRequest) -> str | None:
    """Why this request cannot be matched at all, or `None` when it can.

    Until J4 this was invisible. A cancelled request and a route nobody travels
    both produced an empty list, because every candidate simply failed the
    `request_active` gate one by one. They are different screens, and the server
    is the only party that can tell them apart.
    """

    status = delivery_request.status
    if status == ParcelRequest.Status.OPEN:
        return None
    if status == ParcelRequest.Status.AWAITING_DEPOSIT:
        return "awaiting_deposit"
    if status == ParcelRequest.Status.MATCHED:
        return "already_matched"
    if status in (ParcelRequest.Status.CANCELLED, ParcelRequest.Status.EXPIRED):
        return "closed"
    return "in_progress"


def find_travelers(
    *,
    delivery_request: DeliveryRequest,
    candidates: list[CandidateEvaluation],
    sort: str = SORT_BEST_MATCH,
    limit: int = DEFAULT_PAGE_SIZE,
    offset: int = 0,
    at: datetime | None = None,
) -> tuple[FindTravelersPage, dict | None]:
    """Page and project an already-ranked candidate list.

    `candidates` arrives in ShipTrip's authoritative best-fit order from
    `compatible_journeys_for_request`. This function never re-filters it and
    never reorders it except for an explicit alternative sort. Every row also
    carries what the sender already did with that journey for this parcel,
    read once for the whole page.
    """

    at = at or timezone.now()
    reason = request_ineligibility(delivery_request)
    if reason is not None:
        return (
            FindTravelersPage(
                state=STATE_REQUEST_INELIGIBLE,
                reason=reason,
                request_status=delivery_request.status,
                sort=sort,
                limit=limit,
                offset=offset,
                total=0,
                direct_total=0,
                results=(),
            ),
            None,
        )

    # One candidate per journey, so the direct fits are also the direct count.
    direct_journeys = {
        evaluation.journey.pk
        for evaluation in candidates
        if evaluation.compatibility.compatible
    }
    direct_total = len(direct_journeys)

    projections: list[tuple[CandidateEvaluation, dict, dict | None]] = []
    for evaluation in candidates:
        compatibility = public_compatibility_payload(evaluation.compatibility.as_dict())
        assert compatibility is not None
        pricing = public_pricing_payload(
            evaluation.pricing.as_dict() if evaluation.pricing else None,
            # The caller owns the request, so the detour-bearing recommendation
            # is about their own parcel and may be returned.
            include_recommendation=True,
        )
        projections.append((evaluation, compatibility, pricing))

    # Weight figures are a property of the parcel, identical on every row, so
    # the first candidate's quote is as good as any for the shared block.
    block = request_block(
        delivery_request, pricing=projections[0][2] if projections else None
    )

    traveler_ids = list(
        dict.fromkeys(
            evaluation.journey.traveler_id for evaluation, _, _ in projections
        )
    )
    signals = trust_signals(traveler_ids, at=at, side=TRUST_AS_TRAVELER)
    negotiations = _negotiations(
        delivery_request=delivery_request,
        journey_ids=[evaluation.journey.pk for evaluation, _, _ in projections],
        at=at,
    )

    rows = [
        candidate_payload(
            evaluation,
            trust=signals.get(evaluation.journey.traveler_id) or _empty_trust(),
            public_compatibility=compatibility,
            public_pricing=pricing,
            negotiation=negotiations.get(evaluation.journey.pk),
            at=at,
        )
        for evaluation, compatibility, pricing in projections
    ]

    if sort == SORT_SOONEST_DEPARTURE:
        # Stable and total: `journey_id` is the same last-resort tiebreak the
        # best-match order uses, so a page boundary can never duplicate or drop
        # a row. A leg with no published departure sorts last rather than
        # crashing the comparison. Every direct fit stays before every
        # non-direct row.
        rows.sort(
            key=lambda row: (
                row["journey_id"] not in direct_journeys,
                _parse(row.get("departs_at")) is None,
                _parse(row.get("departs_at")) or at,
                row["journey_id"],
            )
        )
    elif sort == SORT_LISTED_PRICE:
        # Python's sort is stable and `rows` arrive in the authoritative
        # best-match order, so equal prices, and every unpriced journey, keep
        # that order. The page is therefore as deterministic as best match.
        rows.sort(
            key=lambda row: _listed_price_key(
                row, direct=row["journey_id"] in direct_journeys
            )
        )

    total = len(rows)
    window = tuple(rows[offset : offset + limit])
    return (
        FindTravelersPage(
            state=STATE_RESULTS if total else STATE_NO_CANDIDATES,
            reason=None,
            request_status=delivery_request.status,
            sort=sort,
            limit=limit,
            offset=offset,
            total=total,
            direct_total=direct_total,
            results=window,
        ),
        block,
    )
