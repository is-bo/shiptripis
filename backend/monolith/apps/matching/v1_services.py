from __future__ import annotations

from dataclasses import dataclass
from datetime import timedelta
from decimal import Decimal

from django.conf import settings
from django.db import transaction
from django.db.models import Min, Q
from django.utils import timezone

from apps.accounts.models import User
from apps.core import channels, redis_bus
from apps.core.event_resources import deal_resources, match_resources
from apps.core.business_settings import calculate_offer_economics
from apps.deals.models import Deal, DealEvent, DealLegAllocation, DealTermsSnapshot
from apps.kyc.models import KycSubmission
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.routing.geometry import GeoPoint
from apps.routing.providers import (
    GeocodeResult,
    RouteProvider,
    RouteProviderError,
    RouteProviderUnavailable,
    RouteResult,
    get_route_provider,
)
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof
from apps.trips.proofs import leg_requires_proof

from .compatibility import ADJUSTABLE_TIMING_CODES, leg_reservations, request_volume_litres
from .discovery import evaluate_candidate, phase2_policy
from .models import Match, MatchEvent, Offer
from .offer_deadlines import deadline_passed, response_deadline, schedule_deadline_jobs
from .offer_economics import commitment_terms
from .offer_timing import OfferTiming, timing_rejection_codes
from .policy import Phase2Policy


class V1OfferError(RuntimeError):
    """Base for every V1 negotiation failure.

    `code` is the machine contract; the message is presentation text only.
    Subclasses may attach extra structured fields through `details()` so a
    client never has to parse an English sentence.
    """

    code = "offer_error"

    def details(self) -> dict:
        return {}


class OfferAuthorizationError(V1OfferError):
    code = "not_authorized"


class PartiesBlocked(OfferAuthorizationError):
    """One of the two members blocks the other (`apps.accounts.blocks`), so
    neither can propose, counter or accept. A funded Deal goes on."""

    code = "party_blocked"


def _refuse_blocked(first_id: int, second_id: int) -> None:
    from apps.accounts.blocks import blocked_between

    if blocked_between(first_id, second_id):
        raise PartiesBlocked("One of you blocked the other.")


class OfferStateError(V1OfferError):
    """Generic state failure.

    Kept as the shared base so existing `except OfferStateError` handlers still
    catch every state transition, but no code path raises it directly any more:
    each cause has its own subclass and therefore its own machine code.

    Any state failure may also carry the compatibility gate names that produced
    it, so a client learns *which* gate closed without reading the sentence.
    """

    code = "invalid_state"

    def __init__(self, message: str, *, rejection_codes: tuple[str, ...] = ()):
        super().__init__(message)
        self.rejection_codes = tuple(rejection_codes)

    def details(self) -> dict:
        if not self.rejection_codes:
            return {}
        return {"rejection_codes": list(self.rejection_codes)}


class RequestNotOpen(OfferStateError):
    code = "request_not_open"


class RequestAlreadyMatched(OfferStateError):
    code = "request_already_matched"


class JourneyNotActive(OfferStateError):
    code = "journey_not_active"


class JourneyPaused(OfferStateError):
    """The traveler or staff paused the journey; it takes no new offers."""

    code = "journey_paused"


class OfferNotPending(OfferStateError):
    code = "offer_not_pending"


class OfferExpired(OfferStateError):
    """The offer's response deadline has passed (spec 17.1).

    Raised from the deadline on, whether or not the expiry job has run, so an
    answer one second late is refused the same way as one a day late.
    """

    code = "offer_expired"

    def __init__(self, message: str, *, expires_at):
        super().__init__(message)
        self.expires_at = expires_at

    def details(self) -> dict:
        return {"expires_at": self.expires_at.isoformat()}


class MatchNotPending(OfferStateError):
    code = "match_not_pending"


class OfferEconomicsMissing(OfferStateError):
    code = "offer_economics_missing"


class LegacyContractNotSupported(OfferStateError):
    code = "legacy_contract_not_supported"


class RequestWeightInvalid(OfferStateError):
    code = "request_weight_invalid"


class InvalidReservationGrace(OfferStateError):
    code = "invalid_reservation_grace"


class RoutePreflightMissing(OfferStateError):
    code = "route_preflight_missing"


class RouteInputsChanged(OfferStateError):
    code = "route_inputs_changed"


class InvalidLegRange(V1OfferError):
    code = "invalid_leg_range"


class CapacityExceeded(V1OfferError):
    code = "capacity_exceeded"

    def __init__(self, message: str, *, journey_leg_ids: list[int] | None = None):
        super().__init__(message)
        self.journey_leg_ids = journey_leg_ids or []

    def details(self) -> dict:
        return {"journey_leg_ids": list(self.journey_leg_ids)}


class IncompatibleCandidate(OfferStateError):
    """A hard compatibility gate failed with no more specific code.

    The failing gate names travel as `rejection_codes`; revoked traveler KYC is
    `traveler_kyc_current` and a missing/withdrawn ticket proof is
    `flight_proofs_approved` or `sea_proofs_approved`.
    """

    code = "incompatible_candidate"


class ProposalTimingUnavailable(OfferStateError):
    code = "proposal_timing_unavailable"


class ProposalTimingRequired(OfferStateError):
    code = "proposal_timing_required"


class _OfferEconomicsRefusal(OfferStateError):
    """Acceptance refused because the acceptor did not confirm what commits.

    Carries the figures that would have committed, so a client can show them
    at once; it re-reads the offer regardless.
    """

    def __init__(self, message: str, *, current: dict):
        super().__init__(message)
        self.current = dict(current)

    def details(self) -> dict:
        return {"current_economics": dict(self.current)}


class OfferEconomicsChanged(_OfferEconomicsRefusal):
    """The offer's committed economics moved after the acceptor was shown them.

    The usual cause is the sender changing their Boost while the offer was open.
    """

    code = "offer_economics_changed"


class OfferEconomicsConfirmationRequired(_OfferEconomicsRefusal):
    """The offer commits a Boost, and the acceptor confirmed no total at all.

    Only an API caller that echoes nothing back reaches this: a client written
    before J6.1, which rendered the base reward as the whole reward. Refusing is
    the safe answer, because that client showed a number that is not the one
    that would bind.
    """

    code = "offer_economics_confirmation_required"


class PriceBelowMinimum(OfferStateError):
    code = "reward_below_minimum"

    def __init__(self, message: str, *, minimum_reward_eur_cents: int):
        super().__init__(message)
        self.minimum_reward_eur_cents = minimum_reward_eur_cents

    def details(self) -> dict:
        return {"minimum_reward_eur_cents": self.minimum_reward_eur_cents}


#: Compatibility gates that have a dedicated machine code, in the order a
#: client should be told about them. Everything else collapses to
#: `incompatible_candidate` while still reporting its gate names.
GATE_ERROR_CLASSES: tuple[tuple[str, type], ...] = (
    ("journey_active", JourneyNotActive),
    ("journey_not_paused", JourneyPaused),
    ("request_active", RequestNotOpen),
    ("request_has_no_active_deal", RequestAlreadyMatched),
)


#: Every gate that means "this leg is full", by weight, volume or parcel slots.
CAPACITY_GATES = frozenset(
    {
        "capacity_available_on_every_leg",
        "volume_available_on_every_leg",
        "parcel_slots_available_on_every_leg",
    }
)


class _FrozenRouteReplayMiss(RuntimeError):
    """Raised when locked rows would require route I/O not done in preflight."""


class _RecordingRouteProvider:
    """Record provider outcomes before acquiring database row locks."""

    def __init__(self, provider: RouteProvider) -> None:
        self.provider = provider
        self.name = provider.name
        self._capabilities = provider.capabilities()
        self._outcomes: dict[tuple, list[tuple[bool, object]]] = {}

    def capabilities(self) -> frozenset[str]:
        return self._capabilities

    def _record(self, key: tuple, callback):
        try:
            value = callback()
        except (RouteProviderUnavailable, RouteProviderError) as exc:
            self._outcomes.setdefault(key, []).append((False, exc))
            raise
        self._outcomes.setdefault(key, []).append((True, value))
        return value

    def geocode(
        self,
        query: str,
        *,
        country_code: str | None = None,
    ) -> tuple[GeocodeResult, ...]:
        key = ("geocode", query, country_code)
        return self._record(
            key,
            lambda: self.provider.geocode(query, country_code=country_code),
        )

    def reverse_geocode(self, point: GeoPoint) -> GeocodeResult:
        key = ("reverse_geocode", point)
        return self._record(key, lambda: self.provider.reverse_geocode(point))

    def directions(
        self,
        points,
        *,
        profile: str,
    ) -> RouteResult:
        frozen_points = tuple(points)
        key = ("directions", frozen_points, profile)
        return self._record(
            key,
            lambda: self.provider.directions(frozen_points, profile=profile),
        )

    def replay(self) -> _FrozenRouteProvider:
        return _FrozenRouteProvider(
            name=self.name,
            capabilities=self._capabilities,
            outcomes={key: tuple(values) for key, values in self._outcomes.items()},
        )


class _FrozenRouteProvider:
    """Replay preflight provider outcomes without cache, network, or provider I/O."""

    def __init__(
        self,
        *,
        name: str,
        capabilities: frozenset[str],
        outcomes: dict[tuple, tuple[tuple[bool, object], ...]],
    ) -> None:
        self.name = name
        self._capabilities = capabilities
        self._outcomes = outcomes
        self._positions: dict[tuple, int] = {}

    def capabilities(self) -> frozenset[str]:
        return self._capabilities

    def _replay(self, key: tuple):
        try:
            outcomes = self._outcomes[key]
            position = self._positions.get(key, 0)
            succeeded, value = outcomes[position]
        except (KeyError, IndexError) as exc:
            raise _FrozenRouteReplayMiss(
                "Route inputs changed after provider preflight; retry the operation."
            ) from exc
        self._positions[key] = position + 1
        if succeeded:
            return value
        assert isinstance(value, (RouteProviderUnavailable, RouteProviderError))
        raise value

    def geocode(
        self,
        query: str,
        *,
        country_code: str | None = None,
    ) -> tuple[GeocodeResult, ...]:
        return self._replay(("geocode", query, country_code))

    def reverse_geocode(self, point: GeoPoint) -> GeocodeResult:
        return self._replay(("reverse_geocode", point))

    def directions(
        self,
        points,
        *,
        profile: str,
    ) -> RouteResult:
        return self._replay(("directions", tuple(points), profile))


@dataclass(frozen=True, slots=True)
class AcceptedDeal:
    deal: Deal
    created: bool


@dataclass(frozen=True, slots=True)
class OfferEconomicsConfirmation:
    """The totals an acceptor was shown, checked again under the request lock.

    J6.1. An Offer's Boost is not frozen until acceptance, so a pending offer
    publishes what accepting it *now* would commit -- and the sender may still
    change their Boost. The acceptor echoes the totals they read; acceptance
    re-derives them from locked rows and refuses on any difference rather than
    committing a number nobody confirmed. Either side of a race therefore ends
    one of two ways: the Deal freezes exactly what was shown, or nothing
    commits and the acceptor is shown the new figures.

    A field left `None` is not compared. The API always passes an instance;
    server-side callers with nothing on a screen pass none and are not checked.
    """

    traveler_total_minor: int | None = None
    sender_total_with_boost_minor: int | None = None


def _confirm_committed_economics(
    terms: DealTermsSnapshot, confirmation: OfferEconomicsConfirmation | None
) -> None:
    if confirmation is None:
        return
    current = {
        "boost_amount_minor": int(terms.boost_amount_minor),
        "traveler_total_minor": terms.traveler_total_minor,
        "sender_total_with_boost_minor": terms.sender_total_with_boost_minor,
    }
    shown = (
        ("traveler_total_minor", confirmation.traveler_total_minor),
        ("sender_total_with_boost_minor", confirmation.sender_total_with_boost_minor),
    )
    for field, value in shown:
        if value is not None and int(value) != current[field]:
            raise OfferEconomicsChanged(
                "This offer's amounts changed. Review them before accepting.",
                current=current,
            )
    has_boost = (
        int(terms.boost_amount_minor) > 0 or int(terms.boost_traveler_bonus_minor) > 0
    )
    if has_boost and confirmation.traveler_total_minor is None:
        raise OfferEconomicsConfirmationRequired(
            "This offer includes a Boost. Confirm the total before accepting.",
            current=current,
        )


def _v1_offer_values(
    traveler_reward_eur_cents: int,
    *,
    evaluation,
    policy,
    timing: OfferTiming | None,
) -> dict:
    settings_version = policy.settings_version
    economics = calculate_offer_economics(traveler_reward_eur_cents, settings_version)
    snapshot = {
        "canonical_currency": "EUR",
        "commission_rate_bps": settings_version.commission_rate_bps,
        "pricing_version": settings_version.pricing_version,
        "business_settings_version": settings_version.version,
        "policy": settings_version.policy,
        "pricing": evaluation.pricing.as_dict(),
        "compatibility": evaluation.compatibility.as_dict(),
        "ranking": evaluation.ranking,
        "reservation": {
            "payment_grace_seconds": policy.payment_grace_seconds,
        },
        # L4A, for audit: the traveler's listed price for this parcel at the
        # moment this offer was made, read under the journey lock, or null.
        # It is a record, never a term: the reward above is what was offered.
        "listed_price": evaluation.listed.as_dict() if evaluation.listed else None,
    }
    if timing is not None:
        snapshot["timing"] = timing.as_dict()
    return {
        **economics,
        "economics_version": Offer.EconomicsVersion.V1_EUR,
        "currency": Offer.Currency.EUR,
        "pricing_version": settings_version.pricing_version,
        "business_settings_version": settings_version,
        "terms_snapshot": snapshot,
        # Required legacy columns remain explicit zeroes and are never read as EUR.
        "base_amount_dzd": 0,
        "base_fee_dzd": 0,
        "commission_dzd": 0,
        "total_dzd": 0,
    }


def _refuse_lapsed(offer: Offer, *, at) -> None:
    if deadline_passed(offer, at=at):
        raise OfferExpired(
            "The response deadline of this offer has passed.",
            expires_at=offer.expires_at,
        )


def _timing_for_acceptance(offer: Offer) -> OfferTiming | None:
    rejection_codes = timing_rejection_codes(offer)
    if rejection_codes:
        raise ProposalTimingRequired(
            "Send a new offer with workable pickup and delivery times.",
            rejection_codes=rejection_codes,
        )
    timing = OfferTiming.from_offer(offer)
    if timing is None and "timing" in offer.terms_snapshot:
        raise ProposalTimingUnavailable("The offer has no valid timing terms.")
    return timing


def _deadline_for(evaluation, *, policy: Phase2Policy, sent_at):
    """Discussion can run up to published departure when pickup is unresolved."""

    return response_deadline(
        sent_at=sent_at,
        pickup_at=(
            evaluation.compatibility.pickup_at
            or evaluation.compatibility.covered_legs[0].depart_at
        ),
        settings_version=policy.settings_version,
    )


def _validate_evaluation(
    *,
    delivery_request: DeliveryRequest,
    journey: Journey,
    traveler_reward_eur_cents: int,
    expected_start_leg_id: int | None = None,
    expected_end_leg_id: int | None = None,
    policy: Phase2Policy | None = None,
    route_provider: RouteProvider | None = None,
    at=None,
    allow_timing_discussion: bool = False,
    timing: OfferTiming | None = None,
):
    policy = policy or phase2_policy()
    if timing is not None:
        if not timing.is_chronological():
            raise ProposalTimingUnavailable("Pickup must be before delivery.")
        delivery_request = timing.apply_to_request(delivery_request)
    try:
        evaluation = evaluate_candidate(
            delivery_request=delivery_request,
            journey=journey,
            policy=policy,
            at=at,
            route_provider=route_provider,
        )
    except _FrozenRouteReplayMiss as exc:
        raise RouteInputsChanged(str(exc)) from exc
    compatible = evaluation.compatibility.compatible
    if allow_timing_discussion and timing is None:
        compatible = evaluation.compatibility.discoverable
    if not compatible:
        rejection_codes = evaluation.compatibility.rejection_codes
        if CAPACITY_GATES.intersection(rejection_codes):
            raise CapacityExceeded(
                "One or more covered journey legs no longer has enough capacity.",
                journey_leg_ids=[
                    leg.pk for leg in evaluation.compatibility.covered_legs
                ],
            )
        reasons = ", ".join(rejection_codes)
        message = f"The request and journey are incompatible: {reasons}."
        for code, error_class in GATE_ERROR_CLASSES:
            if code in rejection_codes:
                raise error_class(message, rejection_codes=rejection_codes)
        if timing is not None and ADJUSTABLE_TIMING_CODES.issuperset(rejection_codes):
            raise ProposalTimingUnavailable(
                "The proposed times do not fit the trip's current schedule.",
                rejection_codes=rejection_codes,
            )
        raise IncompatibleCandidate(message, rejection_codes=rejection_codes)
    covered = evaluation.compatibility.covered_legs
    if not covered:
        raise IncompatibleCandidate(
            "The compatible candidate covers no journey legs.",
            rejection_codes=("covered_legs_empty",),
        )
    if expected_start_leg_id is not None and (
        covered[0].pk != expected_start_leg_id or covered[-1].pk != expected_end_leg_id
    ):
        raise InvalidLegRange(
            "The submitted leg range does not match the server-calculated sub-route."
        )
    if timing is not None and evaluation.compatibility.delivery_at != timing.delivery_at:
        raise ProposalTimingUnavailable(
            "The proposed delivery time must match the trip's current arrival."
        )
    assert evaluation.pricing is not None
    minimum = evaluation.pricing.minimum_reward_eur_cents
    if traveler_reward_eur_cents < minimum:
        raise PriceBelowMinimum(
            f"Traveler reward must be at least {minimum} EUR cents for this match.",
            minimum_reward_eur_cents=minimum,
        )
    return policy, evaluation


def _preflight_evaluation(
    *,
    delivery_request: DeliveryRequest,
    journey: Journey,
    traveler_reward_eur_cents: int,
    expected_start_leg_id: int,
    expected_end_leg_id: int,
    policy: Phase2Policy,
    allow_timing_discussion: bool = False,
    timing: OfferTiming | None = None,
) -> _FrozenRouteProvider:
    """Resolve every possible external route lookup before taking row locks."""

    provider = _RecordingRouteProvider(
        get_route_provider(
            external_call_budget=(
                settings.ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST
            )
        )
    )
    _validate_evaluation(
        delivery_request=delivery_request,
        journey=journey,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        expected_start_leg_id=expected_start_leg_id,
        expected_end_leg_id=expected_end_leg_id,
        policy=policy,
        route_provider=provider,
        allow_timing_discussion=allow_timing_discussion,
        timing=timing,
    )
    return provider.replay()


def _lock_journey_legs(journey: Journey) -> list[JourneyLeg]:
    """Lock every leg of ``journey`` for update and return them in route order.

    ``of=("self",)`` is load-bearing, not cosmetic. Compatibility needs each
    leg's ``origin``/``destination`` row, and both columns became nullable with
    canonical geography, so ``select_related`` compiles to a LEFT OUTER JOIN. A
    bare ``FOR UPDATE`` would then ask PostgreSQL to lock the nullable side of
    that join, which it rejects outright with "FOR UPDATE cannot be applied to
    the nullable side of an outer join". SQLite never sees this: it has no
    ``has_select_for_update``, so the clause is dropped before it is compiled.

    Naming the leg table keeps the lock exactly where the transaction writes —
    the per-segment capacity rows — and leaves the read-only Location rows
    unlocked, which is what every caller already intended.

    Callers must already hold the Journey row lock; legs are always taken after
    their journey and never before it.
    """

    return list(
        JourneyLeg.objects.select_for_update(no_key=True, of=("self",))
        .select_related("origin", "destination")
        .filter(journey=journey)
        .order_by("position", "pk")
    )


def _lock_acceptance_eligibility(
    *,
    delivery_request: DeliveryRequest,
    journey: Journey,
    legs: list[JourneyLeg],
    at,
) -> None:
    """Freeze mutable account, KYC, and ticket-proof gates for acceptance.

    Review transitions update KYC/proof rows before any related User row. Keep
    the same eligibility-witness -> User order here to avoid a User/KYC
    deadlock, and attach the locked result so compatibility performs no later
    unlocked EXISTS read.
    """

    current_kyc = (
        KycSubmission.objects.select_for_update(no_key=True)
        .filter(user_id=journey.traveler_id, status=KycSubmission.Status.APPROVED)
        .filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))
        .order_by("pk")
        .first()
    )
    journey.has_current_kyc_value = current_kyc is not None

    proof_legs = [leg for leg in legs if leg_requires_proof(leg)]
    proof_witness_ids = list(
        JourneyLegProof.objects.filter(
            leg_id__in=[leg.pk for leg in proof_legs],
            status=JourneyLegProof.Status.APPROVED,
        )
        .values("leg_id")
        .annotate(witness_id=Min("pk"))
        .values_list("witness_id", flat=True)
    )
    approved_proof_leg_ids = set(
        JourneyLegProof.objects.select_for_update(no_key=True)
        .filter(pk__in=proof_witness_ids, status=JourneyLegProof.Status.APPROVED)
        .order_by("pk")
        .values_list("leg_id", flat=True)
    )
    for leg in proof_legs:
        leg.has_approved_proof_value = leg.pk in approved_proof_leg_ids

    locked_users = {
        user.pk: user
        for user in User.objects.select_for_update(no_key=True)
        .filter(pk__in={delivery_request.sender_id, journey.traveler_id})
        .order_by("pk")
    }
    delivery_request.sender = locked_users[delivery_request.sender_id]
    journey.traveler = locked_users[journey.traveler_id]


def create_sender_offer(
    *,
    sender: User,
    delivery_request: DeliveryRequest,
    journey: Journey,
    start_leg_id: int,
    end_leg_id: int,
    traveler_reward_eur_cents: int,
    note: str = "",
    timing: OfferTiming | None = None,
) -> Offer:
    request_row = DeliveryRequest.objects.select_related(
        "sender", "pickup_location", "delivery_location"
    ).get(pk=delivery_request.pk)
    journey_row = Journey.objects.select_related("traveler").get(pk=journey.pk)
    if request_row.sender_id != sender.id:
        raise OfferAuthorizationError("Only the request sender may propose first.")
    if journey_row.traveler_id == sender.id:
        raise OfferAuthorizationError("A sender cannot propose to their own journey.")
    if (
        request_row.target_traveler_id is not None
        and request_row.target_traveler_id != journey_row.traveler_id
    ):
        raise OfferAuthorizationError(
            "This private delivery request targets a different traveler."
        )
    _refuse_blocked(sender.id, journey_row.traveler_id)
    journey_row._matching_legs = list(
        JourneyLeg.objects.select_related("origin", "destination")
        .filter(journey=journey_row)
        .order_by("position", "pk")
    )
    replay_provider = _preflight_evaluation(
        delivery_request=request_row,
        journey=journey_row,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        expected_start_leg_id=start_leg_id,
        expected_end_leg_id=end_leg_id,
        policy=phase2_policy(),
        allow_timing_discussion=True,
        timing=timing,
    )
    return _create_sender_offer_locked(
        sender=sender,
        delivery_request_id=delivery_request.pk,
        journey_id=journey.pk,
        start_leg_id=start_leg_id,
        end_leg_id=end_leg_id,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        note=note,
        timing=timing,
        replay_provider=replay_provider,
    )


@transaction.atomic
def _create_sender_offer_locked(
    *,
    sender: User,
    delivery_request_id: int,
    journey_id: int,
    start_leg_id: int,
    end_leg_id: int,
    traveler_reward_eur_cents: int,
    note: str,
    replay_provider: RouteProvider,
    timing: OfferTiming | None,
) -> Offer:
    request_row = (
        DeliveryRequest.objects.select_for_update(
            no_key=True, of=("self", "parcelrequest_ptr")
        )
        .select_related("sender", "pickup_location", "delivery_location")
        .get(pk=delivery_request_id)
    )
    journey_row = (
        Journey.objects.select_for_update(no_key=True)
        .select_related("traveler")
        .get(pk=journey_id)
    )
    if request_row.sender_id != sender.id:
        raise OfferAuthorizationError("Only the request sender may propose first.")
    if request_row.status != ParcelRequest.Status.OPEN:
        raise RequestNotOpen("The delivery request is not open.")
    if journey_row.status not in (Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS):
        raise JourneyNotActive("The journey is not active.")
    if journey_row.traveler_id == sender.id:
        raise OfferAuthorizationError("A sender cannot propose to their own journey.")
    if (
        request_row.target_traveler_id is not None
        and request_row.target_traveler_id != journey_row.traveler_id
    ):
        raise OfferAuthorizationError(
            "This private delivery request targets a different traveler."
        )
    _refuse_blocked(sender.id, journey_row.traveler_id)

    locked_legs = _lock_journey_legs(journey_row)
    journey_row._matching_legs = locked_legs
    sent_at = timezone.now()
    policy, evaluation = _validate_evaluation(
        delivery_request=request_row,
        journey=journey_row,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        expected_start_leg_id=start_leg_id,
        expected_end_leg_id=end_leg_id,
        route_provider=replay_provider,
        at=sent_at,
        allow_timing_discussion=True,
        timing=timing,
    )
    legs = list(evaluation.compatibility.covered_legs)
    offer_values = _v1_offer_values(
        traveler_reward_eur_cents,
        evaluation=evaluation,
        policy=policy,
        timing=timing,
    )
    deadline = _deadline_for(evaluation, policy=policy, sent_at=sent_at)
    match = Match.objects.create(
        parcel=request_row.parcelrequest_ptr,
        journey=journey_row,
        start_leg=legs[0],
        end_leg=legs[-1],
        sender=sender,
        traveler=journey_row.traveler,
        status=Match.Status.PENDING,
        matching_version=evaluation.compatibility.as_dict()["matching_version"],
        matched_distance_meters=evaluation.compatibility.matched_distance_meters,
        compatibility_snapshot=evaluation.compatibility.as_dict(),
        ranking_snapshot=evaluation.ranking or {},
    )
    offer = Offer.objects.create(
        match=match,
        proposed_by=Offer.ProposedBy.SENDER,
        proposer=sender,
        note=note,
        expires_at=deadline.expires_at if deadline else None,
        **offer_values,
    )
    if deadline is not None:
        schedule_deadline_jobs(offer, deadline)
    MatchEvent.objects.create(
        match=match,
        offer=offer,
        actor=sender,
        kind=MatchEvent.Kind.OFFER_CREATED,
        payload={
            "economics_version": Offer.EconomicsVersion.V1_EUR,
            "currency": Offer.Currency.EUR,
            "start_leg_id": legs[0].id,
            "end_leg_id": legs[-1].id,
        },
    )
    redis_bus.publish_after_commit(
        channels.OFFER_CREATED,
        {**match_resources(match), "offer_id": offer.pk},
        targets=[match.sender_id, match.traveler_id],
    )
    return offer


def counter_offer(
    *,
    pending_offer: Offer,
    actor: User,
    traveler_reward_eur_cents: int,
    note: str = "",
    timing: OfferTiming | None = None,
) -> Offer:
    current = Offer.objects.select_related(
        "match", "match__parcel", "match__journey"
    ).get(pk=pending_offer.pk)
    match = current.match
    if actor.id not in (match.sender_id, match.traveler_id):
        raise OfferAuthorizationError("Only a party may counter this offer.")
    if current.proposer_id == actor.id:
        raise OfferAuthorizationError("The proposer cannot counter their own offer.")
    _refuse_blocked(match.sender_id, match.traveler_id)
    _refuse_lapsed(current, at=timezone.now())
    if current.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    if current.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported(
            "Use the legacy counter path for a legacy DZD offer."
        )
    request_row = DeliveryRequest.objects.select_related(
        "sender", "pickup_location", "delivery_location"
    ).get(pk=match.parcel_id)
    journey = Journey.objects.select_related("traveler").get(pk=match.journey_id)
    journey._matching_legs = list(
        JourneyLeg.objects.select_related("origin", "destination")
        .filter(journey=journey)
        .order_by("position", "pk")
    )
    replay_provider = _preflight_evaluation(
        delivery_request=request_row,
        journey=journey,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        expected_start_leg_id=match.start_leg_id,
        expected_end_leg_id=match.end_leg_id,
        policy=phase2_policy(),
        allow_timing_discussion=True,
        timing=timing,
    )
    return _counter_offer_locked(
        pending_offer_id=pending_offer.pk,
        actor=actor,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        note=note,
        timing=timing,
        replay_provider=replay_provider,
    )


@transaction.atomic
def _counter_offer_locked(
    *,
    pending_offer_id: int,
    actor: User,
    traveler_reward_eur_cents: int,
    note: str,
    replay_provider: RouteProvider,
    timing: OfferTiming | None,
) -> Offer:
    # Every V1 negotiation write locks in request -> Match -> Offer order.
    # Locking the request first also serializes acceptance against counters and
    # against acceptance of a competing Match for the same request.
    snapshot = Offer.objects.values("match_id", "match__parcel_id").get(
        pk=pending_offer_id
    )
    DeliveryRequest.objects.select_for_update(
        no_key=True, of=("self", "parcelrequest_ptr")
    ).get(pk=snapshot["match__parcel_id"])
    match = Match.objects.select_for_update(no_key=True).get(pk=snapshot["match_id"])
    current = Offer.objects.select_for_update(no_key=True).get(pk=pending_offer_id)
    if actor.id not in (match.sender_id, match.traveler_id):
        raise OfferAuthorizationError("Only a party may counter this offer.")
    if current.proposer_id == actor.id:
        raise OfferAuthorizationError("The proposer cannot counter their own offer.")
    _refuse_blocked(match.sender_id, match.traveler_id)
    _refuse_lapsed(current, at=timezone.now())
    if current.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    if current.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported(
            "Use the legacy counter path for a legacy DZD offer."
        )

    request_row = DeliveryRequest.objects.select_related(
        "sender", "pickup_location", "delivery_location"
    ).get(pk=snapshot["match__parcel_id"])
    journey = (
        Journey.objects.select_for_update(no_key=True)
        .select_related("traveler")
        .get(pk=match.journey_id)
    )
    journey._matching_legs = _lock_journey_legs(journey)
    sent_at = timezone.now()
    _refuse_lapsed(current, at=sent_at)
    policy, evaluation = _validate_evaluation(
        delivery_request=request_row,
        journey=journey,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        expected_start_leg_id=match.start_leg_id,
        expected_end_leg_id=match.end_leg_id,
        route_provider=replay_provider,
        at=sent_at,
        allow_timing_discussion=True,
        timing=timing,
    )
    deadline = _deadline_for(evaluation, policy=policy, sent_at=sent_at)
    current.status = Offer.Status.COUNTERED
    current.responded_at = sent_at
    current.save(update_fields=["status", "responded_at", "updated_at"])
    side = (
        Offer.ProposedBy.SENDER
        if actor.id == match.sender_id
        else Offer.ProposedBy.TRAVELER
    )
    child = Offer.objects.create(
        match=match,
        parent_offer=current,
        proposed_by=side,
        proposer=actor,
        note=note,
        expires_at=deadline.expires_at if deadline else None,
        **_v1_offer_values(
            traveler_reward_eur_cents,
            evaluation=evaluation,
            policy=policy,
            timing=timing,
        ),
    )
    if deadline is not None:
        schedule_deadline_jobs(child, deadline)
    MatchEvent.objects.create(
        match=match,
        offer=child,
        actor=actor,
        kind=MatchEvent.Kind.OFFER_COUNTERED,
        payload={
            "parent_offer_id": current.id,
            "economics_version": Offer.EconomicsVersion.V1_EUR,
            "currency": Offer.Currency.EUR,
        },
    )
    redis_bus.publish_after_commit(
        channels.OFFER_UPDATED,
        {**match_resources(match), "offer_id": child.pk},
        targets=[match.sender_id, match.traveler_id],
    )
    return child


def accept_offer(
    *,
    pending_offer: Offer,
    actor: User,
    confirmation: OfferEconomicsConfirmation | None = None,
) -> AcceptedDeal:
    current = Offer.objects.select_related(
        "match", "match__parcel", "business_settings_version"
    ).get(pk=pending_offer.pk)
    match = current.match
    if actor.id not in (match.sender_id, match.traveler_id):
        raise OfferAuthorizationError("Only a party may accept this offer.")
    if current.proposer_id == actor.id:
        raise OfferAuthorizationError("The proposer cannot accept their own offer.")
    if current.status == Offer.Status.ACCEPTED:
        return _accept_offer_locked(
            pending_offer_id=pending_offer.pk,
            actor=actor,
            replay_provider=None,
            confirmation=confirmation,
        )
    if current.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported(
            "Use the legacy acceptance path for a legacy DZD offer."
        )
    _refuse_lapsed(current, at=timezone.now())
    if current.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    _refuse_blocked(match.sender_id, match.traveler_id)
    timing = _timing_for_acceptance(current)
    if (
        current.traveler_reward_minor is None
        or current.business_settings_version is None
    ):
        raise OfferEconomicsMissing(
            "The V1 offer has no valid economic settings snapshot."
        )
    request_row = DeliveryRequest.objects.select_related(
        "sender", "pickup_location", "delivery_location"
    ).get(pk=match.parcel_id)
    journey = Journey.objects.select_related("traveler").get(pk=match.journey_id)
    journey._matching_legs = list(
        JourneyLeg.objects.select_related("origin", "destination")
        .filter(journey=journey)
        .order_by("position", "pk")
    )
    replay_provider = _preflight_evaluation(
        delivery_request=request_row,
        journey=journey,
        traveler_reward_eur_cents=current.traveler_reward_minor,
        expected_start_leg_id=match.start_leg_id,
        expected_end_leg_id=match.end_leg_id,
        policy=Phase2Policy.from_settings(current.business_settings_version),
        timing=timing,
    )
    return _accept_offer_locked(
        pending_offer_id=pending_offer.pk,
        actor=actor,
        replay_provider=replay_provider,
        confirmation=confirmation,
    )


@transaction.atomic
def _accept_offer_locked(
    *,
    pending_offer_id: int,
    actor: User,
    replay_provider: RouteProvider | None,
    confirmation: OfferEconomicsConfirmation | None = None,
) -> AcceptedDeal:
    snapshot = Offer.objects.values("match_id", "match__parcel_id").get(
        pk=pending_offer_id
    )
    request_row = (
        DeliveryRequest.objects.select_for_update(
            no_key=True, of=("self", "parcelrequest_ptr")
        )
        .select_related("sender", "pickup_location", "delivery_location")
        .get(pk=snapshot["match__parcel_id"])
    )
    request_matches = list(
        Match.objects.select_for_update(no_key=True)
        .filter(parcel_id=request_row.pk)
        .order_by("pk")
    )
    match_by_id = {row.pk: row for row in request_matches}
    match = match_by_id.get(snapshot["match_id"])
    if match is None:
        raise OfferNotPending("The offer no longer belongs to this request.")
    request_offers = list(
        Offer.objects.select_for_update(no_key=True)
        .filter(match_id__in=[row.pk for row in request_matches])
        .order_by("pk")
    )
    current = next((row for row in request_offers if row.pk == pending_offer_id), None)
    if current is None:
        raise OfferNotPending("The offer no longer belongs to this request.")
    if actor.id not in (match.sender_id, match.traveler_id):
        raise OfferAuthorizationError("Only a party may accept this offer.")
    if current.proposer_id == actor.id:
        raise OfferAuthorizationError("The proposer cannot accept their own offer.")
    if current.status == Offer.Status.ACCEPTED:
        existing = Deal.objects.filter(accepted_offer=current).first()
        if existing is not None:
            return AcceptedDeal(deal=existing, created=False)
    if current.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported(
            "Use the legacy acceptance path for a legacy DZD offer."
        )
    _refuse_lapsed(current, at=timezone.now())
    if current.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    _refuse_blocked(match.sender_id, match.traveler_id)
    timing = _timing_for_acceptance(current)

    if request_row.status != ParcelRequest.Status.OPEN:
        raise RequestAlreadyMatched(
            "The delivery request is already matched or closed."
        )
    journey = (
        Journey.objects.select_for_update(no_key=True, of=("self",))
        .select_related("traveler")
        .get(pk=match.journey_id)
    )
    if journey.status not in (Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS):
        raise JourneyNotActive("The journey is no longer active.")

    locked_legs = _lock_journey_legs(journey)
    journey._matching_legs = locked_legs
    eligibility_at = timezone.now()
    _lock_acceptance_eligibility(
        delivery_request=request_row,
        journey=journey,
        legs=locked_legs,
        at=eligibility_at,
    )
    if (
        current.traveler_reward_minor is None
        or current.business_settings_version is None
    ):
        raise OfferEconomicsMissing(
            "The V1 offer has no valid economic settings snapshot."
        )
    offer_policy = Phase2Policy.from_settings(current.business_settings_version)
    if replay_provider is None:
        raise RoutePreflightMissing(
            "The pending offer has no route preflight snapshot."
        )
    policy, evaluation = _validate_evaluation(
        delivery_request=request_row,
        journey=journey,
        traveler_reward_eur_cents=current.traveler_reward_minor,
        expected_start_leg_id=match.start_leg_id,
        expected_end_leg_id=match.end_leg_id,
        policy=offer_policy,
        route_provider=replay_provider,
        at=eligibility_at,
        timing=timing,
    )
    legs = list(evaluation.compatibility.covered_legs)
    weight = getattr(request_row, "actual_weight_kg", None)
    if weight is None or weight <= 0:
        raise RequestWeightInvalid(
            "The delivery request has no valid V1 actual weight."
        )
    weight = Decimal(weight)
    volume = request_volume_litres(request_row)
    # Belt and braces after the locked evaluation: weight, volume and parcel
    # slots are re-read together, after the leg locks, from the rows a
    # competing acceptance may just have committed (spec 5.5).
    reserved_by_leg = leg_reservations(legs)
    for leg in legs:
        reserved = reserved_by_leg[leg.id]
        full = reserved.weight_kg + weight > leg.capacity_kg
        if leg.capacity_volume_l is not None and volume is not None:
            full = full or reserved.volume_l + volume > leg.capacity_volume_l
        if leg.capacity_parcels is not None:
            full = full or reserved.parcels + 1 > leg.capacity_parcels
        if full:
            raise CapacityExceeded(
                f"Journey leg {leg.id} no longer has enough capacity.",
                journey_leg_ids=[leg.id],
            )

    # --- Boost freezes here, and only here --------------------------------
    #
    # This is the commitment boundary. The Boost amount and its rate are
    # copied onto the Deal now, so a later Admin change to the Boost commission
    # cannot reach a Deal that already exists.
    #
    # The terms are resolved *before* the Deal exists, from the request row this
    # transaction holds locked, because the acceptor's confirmation has to be
    # checked against exactly what will be written (J6.1). The Offer projection
    # builds the same unsaved row through the same two functions, which is what
    # makes "the figure shown" and "the figure frozen" one computation.
    from apps.boosts.services import resolve_committed_boost  # noqa: WPS433
    from apps.boosts.models import BoostIntentEvent  # noqa: WPS433

    boost = resolve_committed_boost(
        boost_intent_eur_cents=request_row.boost_eur_cents,
    )
    terms = commitment_terms(current, boost)
    _confirm_committed_economics(terms, confirmation)

    now = timezone.now()
    _refuse_lapsed(current, at=now)
    pickup_at = evaluation.compatibility.pickup_at
    assert pickup_at is not None
    if pickup_at <= now:
        raise IncompatibleCandidate(
            "The feasible pickup window has closed.",
            rejection_codes=("pickup_within_ready_window",),
        )
    deal = Deal.objects.create(
        accepted_offer=current,
        match=match,
        delivery_request=request_row,
        journey=journey,
        sender_id=match.sender_id,
        traveler_id=match.traveler_id,
        status=Deal.Status.PAYMENT_REQUIRED,
        agreed_pickup_at=pickup_at,
    )
    terms.deal = deal
    terms.save(force_insert=True)
    grace_seconds = current.terms_snapshot.get("reservation", {}).get(
        "payment_grace_seconds",
        policy.payment_grace_seconds,
    )
    if (
        isinstance(grace_seconds, bool)
        or not isinstance(grace_seconds, int)
        or grace_seconds <= 0
    ):
        raise InvalidReservationGrace(
            "The offer has an invalid reservation grace snapshot."
        )
    reservation_expires_at = min(now + timedelta(seconds=grace_seconds), pickup_at)
    DealLegAllocation.objects.bulk_create(
        [
            DealLegAllocation(
                deal=deal,
                journey_leg=leg,
                allocated_weight_kg=weight,
                allocated_volume_l=volume,
                status=DealLegAllocation.Status.PENDING_PAYMENT,
                expires_at=reservation_expires_at,
            )
            for leg in legs
        ]
    )
    DealEvent.objects.create(
        deal=deal,
        actor=actor,
        kind=DealEvent.Kind.CREATED,
        payload={"offer_id": current.id, "status": deal.status},
    )
    DealEvent.objects.create(
        deal=deal,
        actor=actor,
        kind=DealEvent.Kind.CAPACITY_RESERVED,
        payload={"leg_ids": [leg.id for leg in legs], "weight_kg": str(weight)},
    )

    # The Deal's balance obligation is created in the same transaction as the
    # Deal itself, so an accepted offer can never exist without something to
    # pay. Any eligible posting deposit is credited here and only here; the
    # credit link is one-to-one, so the same deposit cannot discount a second
    # balance. Imported lazily to keep `apps.matching` free of an import-time
    # dependency on the finance app.
    from apps.finance.models import ScheduledJob  # noqa: WPS433 (late import)
    from apps.finance.policy import phase3_policy  # noqa: WPS433
    from apps.finance.services import (  # noqa: WPS433
        create_deal_balance_order,
        schedule_job,
    )

    # Payment policy comes from the *currently active* revision, not the
    # offer's frozen one. The offer froze the agreed economics — reward, fee,
    # total — and those are what the order charges. Which rails exist, how the
    # deposit is priced and what the FX rate is are properties of the moment
    # the payment happens, so an offer negotiated under an older revision still
    # accepts cleanly after a policy change.
    payment_policy = phase3_policy()
    # The balance is what the sender owes *in total*: the agreed reward, its
    # commission, and the Boost with its own commission. A Boost has no payment
    # order of its own, so if it were left out of this number the Traveler
    # would be promised a bonus nobody was ever charged for.
    boost_due = boost.amount_eur_cents + boost.platform_fee_eur_cents
    create_deal_balance_order(
        deal=deal,
        sender_total_eur_cents=int(current.sender_total_minor) + boost_due,
        policy=payment_policy,
        at=now,
    )
    # Durable companion to the reservation sweep: the release obligation exists
    # in the database from the moment capacity is reserved, so it survives a
    # process or Redis restart even if the sweep daemon is down.
    schedule_job(
        kind=ScheduledJob.Kind.PAYMENT_GRACE_RELEASE,
        key=f"payment_grace_release:deal:{deal.pk}",
        run_at=reservation_expires_at,
        payload={"deal_id": deal.pk},
    )

    current.status = Offer.Status.ACCEPTED
    current.responded_at = now
    current.save(update_fields=["status", "responded_at", "updated_at"])
    match.status = Match.Status.ACCEPTED
    match.save(update_fields=["status", "updated_at"])
    request_row.status = ParcelRequest.Status.MATCHED
    request_row.save(update_fields=["status", "updated_at"])
    if boost.reward is not None and boost.amount_eur_cents > 0:
        from apps.boosts.services import record_boost_transition  # noqa: WPS433

        # Recorded after the status flip so the audit row says what the request
        # actually became. The amount itself does not move: it is the request's
        # own and it stays there, so an unfunded release returns it to the open
        # pool intact. What this row records is that it is no longer the
        # sender's to change.
        record_boost_transition(
            delivery_request=request_row,
            reason=BoostIntentEvent.Reason.FROZEN_INTO_DEAL,
            deal_id=deal.pk,
            actor_id=getattr(actor, "pk", None),
            commission_rate_bps=boost.commission_rate_bps,
        )
    MatchEvent.objects.create(
        match=match,
        offer=current,
        actor=actor,
        kind=MatchEvent.Kind.OFFER_ACCEPTED,
        payload={"deal_id": deal.id, "currency": current.currency},
    )

    competing_ids = [
        row.pk
        for row in request_matches
        if row.pk != match.pk and row.status == Match.Status.PENDING
    ]
    if competing_ids:
        Offer.objects.filter(
            match_id__in=competing_ids, status=Offer.Status.PENDING
        ).update(status=Offer.Status.EXPIRED, responded_at=now)
        Match.objects.filter(pk__in=competing_ids).update(status=Match.Status.EXPIRED)

        # The losing traveler is entitled only to their own negotiation's
        # identity, never the winning Deal or the other traveler's offer.
        competing_id_set = set(competing_ids)
        for competing in request_matches:
            if competing.pk in competing_id_set:
                redis_bus.publish_after_commit(
                    channels.OFFER_UPDATED,
                    match_resources(competing),
                    targets=[competing.sender_id, competing.traveler_id],
                )

    redis_bus.publish_after_commit(
        channels.OFFER_ACCEPTED,
        {**deal_resources(deal), "offer_id": current.pk},
        targets=[deal.sender_id, deal.traveler_id],
    )

    return AcceptedDeal(deal=deal, created=True)
