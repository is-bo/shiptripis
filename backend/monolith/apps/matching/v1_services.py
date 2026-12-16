from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta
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

from .compatibility import (
    exceeds_leg_capacity,
    leg_reservations,
    request_volume_litres,
)
from .discovery import evaluate_candidate, phase2_policy
from .models import Match, MatchEvent, Offer
from .offer_deadlines import (
    deadline_passed,
    expire_lapsed_offer,
    response_deadline,
    schedule_deadline_jobs,
)
from .offer_economics import commitment_terms, needs_traveler_confirmation, total_change_key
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


class PayoutPreferenceRequired(V1OfferError):
    """The traveler has not chosen a payout currency yet. Asked when the traveler
    counters and at every acceptance, so no price is agreed that nobody can pay."""

    code = "payout_preference_required"


def _refuse_blocked(first_id: int, second_id: int) -> None:
    from apps.accounts.blocks import blocked_between

    if blocked_between(first_id, second_id):
        raise PartiesBlocked("One of you blocked the other.")


def _refuse_without_payout_preference(traveler_id: int) -> None:
    if not settings.PAYOUT_PROFILES_ENABLED:
        return
    from apps.finance.models import TravelerPayoutMethod  # late: matching does not import finance at load

    if not TravelerPayoutMethod.objects.filter(traveler_id=traveler_id, enabled=True).exists():
        raise PayoutPreferenceRequired("The traveler must choose a payout currency first.")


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


class OfferAlreadyPending(OfferStateError):
    """This parcel already has a waiting offer to this trip.

    The sender may raise that offer, not start a second negotiation with it.
    `match_id` tells the client which negotiation to open.
    """

    code = "offer_already_pending"

    def __init__(self, message: str, *, match_id: int):
        super().__init__(message)
        self.match_id = match_id

    def details(self) -> dict:
        return {"match_id": self.match_id}


class OfferNotHigher(OfferStateError):
    """A re-offer or raise that does not beat the amount it follows.

    A raise must beat the waiting offer; an offer after a decline must beat
    the declined amount. `previous_reward_eur_cents` is the amount to beat.
    """

    code = "offer_not_higher"

    def __init__(self, message: str, *, previous_reward_eur_cents: int):
        super().__init__(message)
        self.previous_reward_eur_cents = previous_reward_eur_cents

    def details(self) -> dict:
        return {"previous_reward_eur_cents": self.previous_reward_eur_cents}


class TravelerDeclined(OfferStateError):
    """No further offer to this trip for this parcel (owner decision 2 and 3)."""

    code = "traveler_declined"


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


class OfferTravelerConfirmationRequired(OfferStateError):
    code = "traveler_confirmation_required"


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

#: Owner decision of 2026-12-02: a parcel gets at most two traveler declines per journey.
MAX_TRAVELER_DECLINES = 2


@dataclass(frozen=True, slots=True)
class DeclineHistory:
    """What the traveler already declined for one parcel and one journey."""

    #: Traveler declines of sender offers for this parcel and journey.
    count: int
    #: The highest declined sender reward (each re-offer must be higher, so it is
    #: also the last).
    last_reward_eur_cents: int
    #: `count >= MAX_TRAVELER_DECLINES`, or the traveler ticked "no more offers".
    closed: bool


def decline_histories(*, parcel_id: int, journey_ids) -> dict[int, DeclineHistory]:
    """The decline state of one parcel on each journey, in at most two queries."""

    journey_ids = list(journey_ids)
    if not journey_ids:
        return {}
    declines = Offer.objects.filter(
        match__parcel_id=parcel_id,
        match__journey_id__in=journey_ids,
        proposed_by=Offer.ProposedBy.SENDER,
        status=Offer.Status.DECLINED,
    ).values_list("match__journey_id", "traveler_reward_minor")
    return decline_history_rows(
        parcel_id=parcel_id, journey_ids=journey_ids, declines=declines
    )


def decline_history_rows(
    *, parcel_id: int, journey_ids, declines
) -> dict[int, DeclineHistory]:
    """Fold declined `(journey_id, reward)` rows into one history per journey.

    One query, for the "no more offers" flags, and only when something was
    declined. `decline_histories` reads its own rows; Find Travelers passes the
    declined offers it already fetched, so a page never pays for a second read.
    """

    counts: dict[int, int] = {}
    last_rewards: dict[int, int] = {}
    for journey_id, reward in declines:
        counts[journey_id] = counts.get(journey_id, 0) + 1
        # As SQL `Max`: a null reward is counted but never the amount to beat.
        if reward is not None and (
            last_rewards.get(journey_id) is None or reward > last_rewards[journey_id]
        ):
            last_rewards[journey_id] = reward
    if not counts:
        # "No more offers" is only ever recorded on a decline of a sender
        # offer, so there is nothing for the second query to find.
        return {}
    no_more = set(
        MatchEvent.objects.filter(
            kind=MatchEvent.Kind.OFFER_DECLINED,
            payload__no_more_offers=True,
            match__parcel_id=parcel_id,
            match__journey_id__in=journey_ids,
        ).values_list("match__journey_id", flat=True)
    )
    return {
        journey_id: DeclineHistory(
            count=count,
            last_reward_eur_cents=last_rewards.get(journey_id),
            closed=count >= MAX_TRAVELER_DECLINES or journey_id in no_more,
        )
        for journey_id, count in counts.items()
    }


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


def _deadline_for(evaluation, *, policy: Phase2Policy, sent_at):
    """The response deadline of an offer written from this evaluation.

    The pickup time is the engine's own, from the evaluation that just passed;
    the revision is the one the offer is priced under.
    """

    return response_deadline(
        sent_at=sent_at,
        pickup_at=evaluation.compatibility.pickup_at,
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
):
    policy = policy or phase2_policy()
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
    if not evaluation.compatibility.compatible:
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
) -> datetime:
    """Freeze mutable account, KYC, and ticket-proof gates for acceptance.

    Review transitions update KYC/proof rows before any related User row. Keep
    the same eligibility-witness -> User order here to avoid a User/KYC
    deadlock, and attach the locked result so compatibility performs no later
    unlocked EXISTS read.
    """

    at = timezone.now()
    current_kyc = (
        KycSubmission.objects.select_for_update(no_key=True)
        .filter(user_id=journey.traveler_id, status=KycSubmission.Status.APPROVED)
        .filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))
        .order_by("pk")
        .first()
    )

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

    # Time can advance while any of the eligibility rows are locked elsewhere.
    at = timezone.now()
    journey.has_current_kyc_value = current_kyc is not None and (
        current_kyc.expires_at is None or current_kyc.expires_at > at
    )
    return at


def create_sender_offer(
    *,
    sender: User,
    delivery_request: DeliveryRequest,
    journey: Journey,
    start_leg_id: int,
    end_leg_id: int,
    traveler_reward_eur_cents: int,
    note: str = "",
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
    )
    return _create_sender_offer_locked(
        sender=sender,
        delivery_request_id=delivery_request.pk,
        journey_id=journey.pk,
        start_leg_id=start_leg_id,
        end_leg_id=end_leg_id,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        note=note,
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

    # The request row is locked, so this also serializes competing creates for
    # the same request. A waiting offer may be raised, never duplicated; a
    # lapsed one is ended here so the fresh offer replaces it at once.
    # Every create holds the request lock first, so Match -> Offer cannot cycle.
    pending_match = (
        Match.objects.select_for_update(no_key=True)
        .filter(
            parcel_id=request_row.parcelrequest_ptr_id,
            journey_id=journey_row.pk,
            status=Match.Status.PENDING,
        )
        .first()
    )
    if pending_match is not None:
        pending_offer = (
            Offer.objects.select_for_update(no_key=True)
            .filter(match=pending_match, status=Offer.Status.PENDING)
            .first()
        )
        now = timezone.now()
        if pending_offer is not None and deadline_passed(pending_offer, at=now):
            expire_lapsed_offer(pending_match, pending_offer, now=now)
        else:
            raise OfferAlreadyPending(
                "An offer to this trip for this parcel is already waiting.",
                match_id=pending_match.pk,
            )
    history = decline_histories(
        parcel_id=request_row.parcelrequest_ptr_id, journey_ids=[journey_row.pk]
    ).get(journey_row.pk)
    if history is not None:
        if history.closed:
            raise TravelerDeclined(
                "The traveler declined this parcel for this trip too many times."
            )
        if traveler_reward_eur_cents <= history.last_reward_eur_cents:
            raise OfferNotHigher(
                "A new offer after a decline must be higher than the declined one.",
                previous_reward_eur_cents=history.last_reward_eur_cents,
            )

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
    )
    legs = list(evaluation.compatibility.covered_legs)
    offer_values = _v1_offer_values(
        traveler_reward_eur_cents,
        evaluation=evaluation,
        policy=policy,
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
        actor_id=sender.pk,
    )
    return offer


def counter_offer(
    *,
    pending_offer: Offer,
    actor: User,
    traveler_reward_eur_cents: int,
    shown_traveler_total_minor: int | None = None,
) -> Offer:
    return _replace_pending_offer(
        pending_offer=pending_offer,
        actor=actor,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        note="",
        raising=False,
        shown_traveler_total_minor=shown_traveler_total_minor,
    )


def raise_offer(
    *,
    pending_offer: Offer,
    actor: User,
    traveler_reward_eur_cents: int,
    note: str = "",
) -> Offer:
    """The sender replaces their own waiting offer with a strictly higher one."""

    return _replace_pending_offer(
        pending_offer=pending_offer,
        actor=actor,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        note=note,
        raising=True,
        shown_traveler_total_minor=None,
    )


def _current_terms(offer: Offer, request_row: DeliveryRequest) -> DealTermsSnapshot:
    from apps.boosts.services import resolve_committed_boost

    return commitment_terms(
        offer,
        resolve_committed_boost(boost_intent_eur_cents=request_row.boost_eur_cents),
    )


def _refuse_unauthorized_replacement(
    current: Offer,
    match: Match,
    actor: User,
    *,
    raising: bool,
    traveler_reward_eur_cents: int,
    shown_traveler_total_minor: int | None,
) -> None:
    if raising:
        if (
            current.proposer_id != actor.id
            or current.proposed_by != Offer.ProposedBy.SENDER
        ):
            raise OfferAuthorizationError(
                "Only the sender may raise their own waiting offer."
            )
    elif actor.id not in (match.sender_id, match.traveler_id):
        raise OfferAuthorizationError("Only a party may counter this offer.")

    _refuse_blocked(match.sender_id, match.traveler_id)
    _refuse_lapsed(current, at=timezone.now())
    if raising:
        return
    own = current.proposer_id == actor.id
    if (
        actor.id == match.traveler_id
        and (own or shown_traveler_total_minor is not None)
        and current.economics_version == Offer.EconomicsVersion.V1_EUR
        and current.status == Offer.Status.PENDING
        and match.status == Match.Status.PENDING
        and match.parcel.status == ParcelRequest.Status.OPEN
    ):
        # The sheet displays the previous offer and its Boost. Do not
        # silently replace it with a counter based on a different Boost.
        terms = _current_terms(current, match.parcel.deliveryrequest)
        if shown_traveler_total_minor is not None:
            _confirm_committed_economics(
                terms, OfferEconomicsConfirmation(
                    traveler_total_minor=shown_traveler_total_minor
                ),
            )
        # Withdrawal closes the match. Only a cut permits the traveler
        # to replace their own counter, and only at a different price.
        if (
            own
            and current.traveler_reward_minor != traveler_reward_eur_cents
            and needs_traveler_confirmation(current, terms.traveler_total_minor)
        ):
            return
    if own:
        raise OfferAuthorizationError("The proposer cannot counter their own offer.")


def _refuse_not_higher(current: Offer, reward_eur_cents: int) -> None:
    if reward_eur_cents <= current.traveler_reward_minor:
        raise OfferNotHigher(
            "A raise must be strictly higher than the waiting offer.",
            previous_reward_eur_cents=current.traveler_reward_minor,
        )


def _replace_pending_offer(
    *,
    pending_offer: Offer,
    actor: User,
    traveler_reward_eur_cents: int,
    note: str,
    raising: bool,
    shown_traveler_total_minor: int | None,
) -> Offer:
    current = Offer.objects.select_related(
        "match", "match__parcel", "match__journey"
    ).get(pk=pending_offer.pk)
    match = current.match
    _refuse_unauthorized_replacement(
        current, match, actor,
        raising=raising,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        shown_traveler_total_minor=shown_traveler_total_minor,
    )
    if current.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    if current.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported(
            "Use the legacy counter path for a legacy DZD offer."
        )
    if raising:
        # Also refused before the route preflight, so a refused raise costs no lookup.
        _refuse_not_higher(current, traveler_reward_eur_cents)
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
    )
    return _replace_pending_offer_locked(
        pending_offer_id=pending_offer.pk,
        actor=actor,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        note=note,
        raising=raising,
        shown_traveler_total_minor=shown_traveler_total_minor,
        replay_provider=replay_provider,
    )


def _lock_pending_offer(pending_offer_id: int) -> tuple[DeliveryRequest, Match, Offer]:
    # Every V1 negotiation write locks in request -> Match -> Offer order.
    # Locking the request first also serializes acceptance against counters and
    # against acceptance of a competing Match for the same request.
    snapshot = Offer.objects.values("match_id", "match__parcel_id").get(
        pk=pending_offer_id
    )
    request_row = (
        DeliveryRequest.objects.select_for_update(no_key=True, of=("self", "parcelrequest_ptr"))
        .select_related("sender", "pickup_location", "delivery_location")
        .get(pk=snapshot["match__parcel_id"])
    )
    match = Match.objects.select_for_update(no_key=True).get(pk=snapshot["match_id"])
    current = Offer.objects.select_for_update(no_key=True).get(pk=pending_offer_id)
    return request_row, match, current


@transaction.atomic
def confirm_traveler_total(*, pending_offer_id: int, actor: User, traveler_total_minor: int) -> Offer:
    request_row, match, offer = _lock_pending_offer(pending_offer_id)
    if (
        actor.pk != match.traveler_id
        or actor.pk != offer.proposer_id
        or offer.proposed_by != Offer.ProposedBy.TRAVELER
    ):
        raise OfferAuthorizationError("Only the traveler who proposed this price can confirm it.")
    _refuse_blocked(match.sender_id, match.traveler_id)
    _refuse_lapsed(offer, at=timezone.now())
    if offer.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    if offer.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported("Only euro offers carry a projected total.")
    if request_row.status != ParcelRequest.Status.OPEN:
        raise RequestNotOpen("The parcel is no longer open.")

    terms = _current_terms(offer, request_row)
    _confirm_committed_economics(
        terms, OfferEconomicsConfirmation(traveler_total_minor=traveler_total_minor)
    )
    if offer.traveler_seen_total_minor != terms.traveler_total_minor:
        offer.traveler_seen_total_minor = terms.traveler_total_minor
        offer.save(update_fields=["traveler_seen_total_minor", "updated_at"])
        redis_bus.publish_after_commit(
            channels.OFFER_ECONOMICS_CHANGED,
            {"match_id": match.pk, "offer_id": offer.pk},
            targets=[match.sender_id],
            actor_id=actor.pk,
        )
    return offer


@transaction.atomic
def _replace_pending_offer_locked(
    *,
    pending_offer_id: int,
    actor: User,
    traveler_reward_eur_cents: int,
    note: str,
    raising: bool,
    shown_traveler_total_minor: int | None,
    replay_provider: RouteProvider,
) -> Offer:
    request_row, match, current = _lock_pending_offer(pending_offer_id)
    _refuse_unauthorized_replacement(
        current, match, actor,
        raising=raising,
        traveler_reward_eur_cents=traveler_reward_eur_cents,
        shown_traveler_total_minor=shown_traveler_total_minor,
    )
    if current.status != Offer.Status.PENDING:
        raise OfferNotPending("The offer is no longer pending.")
    if match.status != Match.Status.PENDING:
        raise MatchNotPending("The negotiation is no longer pending.")
    if current.economics_version != Offer.EconomicsVersion.V1_EUR:
        raise LegacyContractNotSupported(
            "Use the legacy counter path for a legacy DZD offer."
        )
    if raising:
        _refuse_not_higher(current, traveler_reward_eur_cents)
    if not raising and actor.id == match.traveler_id:
        _refuse_without_payout_preference(match.traveler_id)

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
    )
    deadline = _deadline_for(evaluation, policy=policy, sent_at=sent_at)
    current.status = (
        Offer.Status.SUPERSEDED if raising else Offer.Status.COUNTERED
    )
    current.responded_at = sent_at
    current.save(update_fields=["status", "responded_at", "updated_at"])
    offer_values = _v1_offer_values(
        traveler_reward_eur_cents,
        evaluation=evaluation,
        policy=policy,
    )
    expires_at = deadline.expires_at if deadline else None
    if raising:
        event_kind = MatchEvent.Kind.OFFER_RAISED
        event_payload = {
            "superseded_offer_id": current.id,
            "previous_reward_eur_cents": current.traveler_reward_minor,
            "economics_version": Offer.EconomicsVersion.V1_EUR,
            "currency": Offer.Currency.EUR,
        }
    else:
        event_kind = MatchEvent.Kind.OFFER_COUNTERED
        event_payload = {
            "parent_offer_id": current.id,
            "economics_version": Offer.EconomicsVersion.V1_EUR,
            "currency": Offer.Currency.EUR,
        }
    child = Offer(
        match=match,
        parent_offer=None if raising else current,
        proposed_by=(
            Offer.ProposedBy.SENDER
            if raising or actor.id == match.sender_id
            else Offer.ProposedBy.TRAVELER
        ),
        proposer=actor,
        note=note,
        expires_at=expires_at,
        **offer_values,
    )
    if child.proposed_by == Offer.ProposedBy.TRAVELER:
        child.traveler_seen_total_minor = _current_terms(child, request_row).traveler_total_minor
    child.save(force_insert=True)
    if deadline is not None:
        schedule_deadline_jobs(child, deadline)
    MatchEvent.objects.create(
        match=match,
        offer=child,
        actor=actor,
        kind=event_kind,
        payload=event_payload,
    )
    if raising:
        # The sender acted on their own offer, so only the traveler is told.
        redis_bus.publish_after_commit(
            channels.OFFER_UPDATED,
            {
                **match_resources(match),
                "offer_id": child.pk,
                "status": "raised",
                "recipient_id": match.traveler_id,
            },
            targets=[match.traveler_id],
            actor_id=actor.pk,
        )
    else:
        redis_bus.publish_after_commit(
            channels.OFFER_UPDATED,
            {**match_resources(match), "offer_id": child.pk},
            targets=[match.sender_id, match.traveler_id],
            actor_id=actor.pk,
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
    )
    result = _accept_offer_locked(
        pending_offer_id=pending_offer.pk,
        actor=actor,
        replay_provider=replay_provider,
        confirmation=confirmation,
    )
    # Raise outside the atomic block so the reminder survives the refusal.
    if isinstance(result, OfferTravelerConfirmationRequired):
        raise result
    return result


@transaction.atomic
def _accept_offer_locked(
    *,
    pending_offer_id: int,
    actor: User,
    replay_provider: RouteProvider | None,
    confirmation: OfferEconomicsConfirmation | None = None,
) -> AcceptedDeal | OfferTravelerConfirmationRequired:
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
    _refuse_without_payout_preference(match.traveler_id)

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
    eligibility_at = _lock_acceptance_eligibility(
        delivery_request=request_row,
        journey=journey,
        legs=locked_legs,
    )
    _refuse_lapsed(current, at=eligibility_at)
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
        if exceeds_leg_capacity(
            leg,
            weight_kg=reserved.weight_kg + weight,
            volume_l=(reserved.volume_l + volume) if volume is not None else None,
            parcels=reserved.parcels + 1,
        ):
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
    if needs_traveler_confirmation(current, terms.traveler_total_minor):
        redis_bus.publish_after_commit(
            channels.OFFER_UPDATED,
            {
                "match_id": match.pk,
                "offer_id": current.pk,
                "kind": "offer_total_changed",
                "status": "offer_total_changed",
            },
            targets=[match.traveler_id],
            actor_id=actor.pk,
            idempotency_key=total_change_key(current.pk, terms.traveler_total_minor),
        )
        return OfferTravelerConfirmationRequired(
            "The traveler must confirm the new total first."
        )

    deal = Deal.objects.create(
        accepted_offer=current,
        # The immutable Match describes the proposal. These locked legs and
        # the ready window were just checked again for the commitment.
        agreed_pickup_at=evaluation.compatibility.pickup_at,
        match=match,
        delivery_request=request_row,
        journey=journey,
        sender_id=match.sender_id,
        traveler_id=match.traveler_id,
        status=Deal.Status.PAYMENT_REQUIRED,
    )
    terms.deal = deal
    terms.save(force_insert=True)
    now = timezone.now()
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
    reservation_expires_at = now + timedelta(seconds=grace_seconds)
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
                    actor_id=actor.pk,
                )

    redis_bus.publish_after_commit(
        channels.OFFER_ACCEPTED,
        {**deal_resources(deal), "offer_id": current.pk},
        targets=[deal.sender_id, deal.traveler_id],
        actor_id=actor.pk,
    )

    return AcceptedDeal(deal=deal, created=True)
