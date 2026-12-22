"""The sender prepays extra reward plus commission before it counts.

Only provider confirmation writes the reward and ranking. The request lock
serializes it with acceptance, deadline changes, cancellation and expiry.
Compatibility is always checked before ranking.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from datetime import datetime

from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.core import channels, redis_bus
from apps.core.financial_locks import lock_request_graph
from apps.core.phase4_policy import Phase4Policy, phase4_policy
from apps.finance.models import (
    CREDITABLE_POSTING_STATUSES,
    HELD_PAYMENT,
    LIVE_CHECKOUT,
    PaymentAttempt,
    PaymentOrder,
)
from apps.finance.payout_snapshots import source_matches
from apps.parcels.models import DeliveryRequest, ParcelRequest

from .models import BoostIntentEvent


class BoostError(RuntimeError):
    """A boost operation was refused. Carries a stable machine code."""

    code = "boost_error"

    def __init__(self, message: str, *, code: str | None = None, **details):
        super().__init__(message)
        if code:
            self.code = code
        self._details = details

    def details(self) -> dict:
        return dict(self._details)


class NotAuthorized(BoostError):
    code = "not_authorized"


#: The only columns a boost may ever write on a `DeliveryRequest`. Anything a
#: future change wants to add here has to argue with the module docstring first.
BOOST_FIELDS = ("boost_eur_cents", "ranking_boost_weight", "ranking_boost_expires_at")
#: The two ranking columns alone, under the name earlier phases used.
RANKING_FIELDS = ("ranking_boost_weight", "ranking_boost_expires_at")

#: The request statuses before any Traveler is committed: the sender's own
#: unpublished request and the published unmatched one. Boost editing uses
#: `open` alone; these decide when the request is still the sender's to cancel
#: and its terms are still provisional.
PRE_COMMITMENT_STATUSES = (
    ParcelRequest.Status.AWAITING_DEPOSIT,
    ParcelRequest.Status.OPEN,
)

# PostgreSQL BIGINT storage ceiling. A representation guard, not a product
# limit: the product band is `boost.minimum_intent_eur_cents` to
# `boost.maximum_intent_eur_cents` and lives in the settings revision.
MAX_EUR_CENTS = 9_223_372_036_854_775_807


# --- J2 boost economics -------------------------------------------------------


@dataclass(frozen=True, slots=True)
class BoostReward:
    """One Boost amount priced under the J2 additive-commission model.

    The Traveler receives the whole Boost. ShipTrip's commission is charged on
    top of it, so the sender pays `amount + platform_fee` -- structurally the
    same shape as the base reward, where the sender pays reward + commission and
    the Traveler is never quietly shorted what they agreed to carry for.
    """

    amount_eur_cents: int
    commission_rate_bps: int
    traveler_bonus_eur_cents: int
    platform_fee_eur_cents: int

    @property
    def sender_cost_eur_cents(self) -> int:
        return self.amount_eur_cents + self.platform_fee_eur_cents

    def as_dict(self) -> dict:
        return {
            "economics_version": "additive_commission_v2",
            "currency": "EUR",
            "boost_eur_cents": self.amount_eur_cents,
            "boost_commission_rate_bps": self.commission_rate_bps,
            "boost_traveler_bonus_eur_cents": self.traveler_bonus_eur_cents,
            "boost_platform_fee_eur_cents": self.platform_fee_eur_cents,
            "boost_sender_cost_eur_cents": self.sender_cost_eur_cents,
            "rounding_rule": "platform_ceiling_traveler_receives_full_boost",
        }


def calculate_boost_reward(
    *, amount_eur_cents: int, policy: Phase4Policy
) -> BoostReward:
    """Price one Boost amount. Integer cents, ceiling to the platform.

    Deliberately the same rounding rule as `calculate_offer_economics`: the fee
    is `ceil(amount x rate / 10,000)` and the Traveler's side is never reduced
    by a rounding decision. No float ever touches this arithmetic.
    """

    amount = int(amount_eur_cents)
    if amount < 0:
        raise BoostError(
            "A boost cannot be negative.", code="boost_amount_out_of_range"
        )
    rate = int(policy.boost.commission_rate_bps)
    return _price(amount, rate)


def _price(amount: int, rate: int) -> BoostReward:
    if amount == 0:
        return BoostReward(
            amount_eur_cents=0,
            commission_rate_bps=rate,
            traveler_bonus_eur_cents=0,
            platform_fee_eur_cents=0,
        )
    fee = (amount * rate + 9_999) // 10_000
    return BoostReward(
        amount_eur_cents=amount,
        commission_rate_bps=rate,
        traveler_bonus_eur_cents=amount,
        platform_fee_eur_cents=fee,
    )


def validate_boost_amount(*, amount_eur_cents: int, policy: Phase4Policy) -> int:
    """Refuse an amount outside the configured band. Zero is always allowed."""

    amount = int(amount_eur_cents)
    if amount < 0 or amount > MAX_EUR_CENTS:
        raise BoostError(
            "That boost amount cannot be represented in EUR cents.",
            code="boost_amount_out_of_range",
        )
    if amount == 0:
        return 0
    minimum = int(policy.boost.minimum_intent_eur_cents)
    maximum = int(policy.boost.maximum_intent_eur_cents)
    if amount < minimum:
        raise BoostError(
            "That boost is below the minimum.",
            code="boost_amount_below_minimum",
            minimum_boost_eur_cents=minimum,
            maximum_boost_eur_cents=maximum,
        )
    if amount > maximum:
        raise BoostError(
            "That boost is above the maximum.",
            code="boost_amount_above_maximum",
            minimum_boost_eur_cents=minimum,
            maximum_boost_eur_cents=maximum,
        )
    return amount


def boost_policy_payload(policy: Phase4Policy) -> dict:
    """The bounds and the rate a client may show before the sender chooses."""

    return {
        "currency": "EUR",
        "enabled": policy.boost.enabled,
        "minimum_boost_eur_cents": policy.boost.minimum_intent_eur_cents,
        "maximum_boost_eur_cents": policy.boost.maximum_intent_eur_cents,
        "boost_commission_rate_bps": policy.boost.commission_rate_bps,
        "settings_version": policy.settings_version.version,
        "affects_compatibility": False,
        "has_expiry": False,
    }


# --- J2 boost intent ----------------------------------------------------------


def _assert_editable(request, *, actor_id: int) -> None:
    """Refuse every reason this request's Boost may not be changed right now."""

    if request.sender_id != actor_id:
        raise NotAuthorized("Only the sender may change their own request's boost.")
    if request.status != ParcelRequest.Status.OPEN:
        # Boost is offered only once the request is published, and every
        # committed state is refused: the amount the Traveler was shown when
        # they accepted is the amount that binds.
        raise BoostError(
            "This request's boost is no longer editable.",
            code="boost_request_not_active",
            request_status=request.status,
        )
    if request.hidden_at is not None:
        # Neutral refusal: never reveal staff moderation to the sender.
        raise BoostError(
            "Boosts are not available for this parcel.",
            code="boost_request_not_active",
        )
    if request.deadline_at is None or request.deadline_at <= timezone.now():
        raise BoostError(
            "This request has passed its deadline.",
            code="boost_request_expired",
        )


def paid_rate(request) -> int:
    """The first payment locks the rate, including for subsequent increases."""

    return request.boost_intent_events.get(
        reason=BoostIntentEvent.Reason.SENDER_SET
    ).commission_rate_bps


def _request_policy(request) -> Phase4Policy:
    policy = phase4_policy()
    if not request.boost_eur_cents:
        return policy
    return replace(policy, boost=replace(policy.boost, commission_rate_bps=paid_rate(request)))


def boost_increase(terms):
    """The saved increase, when both historical amounts are available."""
    previous = terms.get("previous_eur_cents")
    target = terms.get("boost_eur_cents")
    return target - previous if isinstance(previous, int) and isinstance(target, int) else None


def pending_boost(request):
    return PaymentOrder.objects.filter(
        delivery_request_id=request.pk, purpose=PaymentOrder.Purpose.BOOST,
        status__in=PaymentOrder.COLLECTABLE_STATUSES,
    ).first()


def close_pending_boost(request):
    from apps.finance.services import cancel_order

    pending = pending_boost(request)
    if pending:
        cancel_order(order_id=pending.pk, reason="boost_closed")


def _posting_source(request):
    source = PaymentAttempt.objects.filter(
        order__delivery_request_id=request.pk, order__owner_id=request.sender_id,
        order__purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        order__status__in=CREDITABLE_POSTING_STATUSES,
        status=PaymentAttempt.Status.SUCCEEDED, is_unapplied=False,
        succeeded_at__isnull=False,
    ).first()
    if source is None or not source_matches(
        source, currency=source.payment_currency, mode=source.provider_mode,
    ):
        raise BoostError("A verified posting payment is required.", code="boost_request_not_active")
    return source


def _check_other_attempts(attempts, *, include_live: bool = False) -> None:
    if attempts.filter(HELD_PAYMENT).exists():
        raise BoostError(
            "A payment for this boost is under review.", code="payment_under_review"
        )
    in_flight = Q(status=PaymentAttempt.Status.PROCESSING)
    if include_live:
        in_flight |= LIVE_CHECKOUT
    if attempts.filter(in_flight).exists():
        raise BoostError(
            "A boost checkout is still in progress.", code="checkout_in_progress"
        )


@transaction.atomic
def set_boost_intent(
    *, delivery_request_id: int, actor_id: int, amount_eur_cents: int,
) -> dict:
    """Quote one increase. Repeated requests resume the same obligation."""

    try:
        request = lock_request_graph(delivery_request_id, include_negotiation=False).request
    except DeliveryRequest.DoesNotExist as exc:
        raise BoostError(
            "Only delivery requests carry a boost.", code="boost_request_not_eligible",
        ) from exc
    _assert_editable(request, actor_id=actor_id)
    policy = _request_policy(request)
    if not policy.boost.enabled:
        raise BoostError("Boosts are not available at the moment.", code="boost_disabled")
    previous = request.boost_eur_cents
    if amount_eur_cents <= previous:
        raise BoostError("Choose a higher boost.", code="boost_increase_required")
    amount = validate_boost_amount(amount_eur_cents=amount_eur_cents, policy=policy)
    source = _posting_source(request)
    pending = pending_boost(request)
    if pending and pending.terms_snapshot["boost_eur_cents"] == amount:
        return boost_state(delivery_request=request, viewer_id=actor_id)
    if pending:
        _check_other_attempts(pending.attempts)
        close_pending_boost(request)

    before = calculate_boost_reward(amount_eur_cents=previous, policy=policy)
    after = calculate_boost_reward(amount_eur_cents=amount, policy=policy)
    PaymentOrder.objects.create(
        owner_id=actor_id,
        delivery_request=request,
        purpose=PaymentOrder.Purpose.BOOST,
        amount_eur_cents=after.sender_cost_eur_cents - before.sender_cost_eur_cents,
        business_settings_version=policy.settings_version,
        terms_snapshot={
            "previous_eur_cents": previous,
            "boost_eur_cents": amount,
            "commission_rate_bps": after.commission_rate_bps,
            "platform_fee_eur_cents": after.platform_fee_eur_cents - before.platform_fee_eur_cents,
            "payment_currency": source.payment_currency,
            "posting_attempt_id": source.pk,
        },
    )
    return boost_state(delivery_request=request, viewer_id=actor_id)


def boost_payment_source(order, request, *, incoming=None):
    """The same posting capture must still back this increase at collection."""

    terms = order.terms_snapshot
    _assert_editable(request, actor_id=order.owner_id)
    if not phase4_policy().boost.enabled:
        raise BoostError("Boosts are not available at the moment.", code="boost_disabled")
    source = _posting_source(request)
    if (
        not order.is_collectable
        or order.cancelled_at is not None
        or terms["previous_eur_cents"] != request.boost_eur_cents
        or terms["posting_attempt_id"] != source.pk
        or incoming is not None and (
            incoming.amount_eur_cents != order.amount_eur_cents
            or not source_matches(
                incoming, currency=source.payment_currency,
                mode=source.provider_mode, rate=source.fx_rate_micros,
            )
        )
    ):
        raise BoostError("This boost payment is no longer usable.", code="boost_request_not_active")
    others = PaymentAttempt.objects.filter(
        order__delivery_request_id=request.pk,
        order__purpose=PaymentOrder.Purpose.BOOST,
    ).exclude(order_id=order.pk)
    _check_other_attempts(others, include_live=True)
    return source


def activate_boost(order, request):
    """Called under the aggregate lock for the one applied capture."""

    terms = order.terms_snapshot
    record_boost_transition(
        delivery_request=request,
        actor_id=order.owner_id,
        reason=(BoostIntentEvent.Reason.SENDER_INCREASED if request.boost_eur_cents
                else BoostIntentEvent.Reason.SENDER_SET),
        amount_eur_cents=terms["boost_eur_cents"],
        commission_rate_bps=terms["commission_rate_bps"],
        settings_version_id=order.business_settings_version_id,
    )
    _signal_open_offer_economics(request, actor_id=order.owner_id)


def _signal_open_offer_economics(request, *, actor_id: int) -> None:
    """Tell affected travelers to refresh their pending offer after payment."""

    from apps.matching.models import Match, Offer  # noqa: WPS433

    open_offers = (
        Offer.objects.filter(
            match__parcel_id=request.pk,
            match__status=Match.Status.PENDING,
            status=Offer.Status.PENDING,
            economics_version=Offer.EconomicsVersion.V1_EUR,
        )
        .filter(Q(expires_at__isnull=True) | Q(expires_at__gt=timezone.now()))
        .order_by("match_id", "pk")
        .values_list("pk", "match_id", "match__traveler_id")
    )
    for offer_id, match_id, traveler_id in open_offers:
        redis_bus.publish_after_commit(
            channels.OFFER_ECONOMICS_CHANGED,
            {"match_id": match_id, "offer_id": offer_id},
            targets=[traveler_id],
            actor_id=actor_id,
        )


def record_boost_transition(
    *,
    delivery_request,
    reason: str,
    amount_eur_cents: int | None = None,
    deal_id: int | None = None,
    actor_id: int | None = None,
    commission_rate_bps: int = 0,
    settings_version_id: int | None = None,
) -> None:
    """Append one platform-driven Boost transition. Caller holds the request.

    Used by the commitment, funding and closure boundaries. `amount_eur_cents`
    is the value the column is being moved to; omit it to record the current
    value without changing it, which is what a freeze does.
    """

    previous = int(delivery_request.boost_eur_cents)
    amount = previous if amount_eur_cents is None else int(amount_eur_cents)
    if amount != previous:
        DeliveryRequest.objects.filter(pk=delivery_request.pk).update(
            boost_eur_cents=amount
        )
        delivery_request.boost_eur_cents = amount
    # Unconditionally, even when the amount did not move. The ranking columns
    # are derived, and a transition that leaves the amount alone can still
    # change what it is worth -- a reservation release puts the request back in
    # the pool, and the deadline it is paired with may have moved on since.
    recompute_request_boost(delivery_request)
    BoostIntentEvent.objects.create(
        delivery_request_id=delivery_request.pk,
        actor_id=actor_id,
        deal_id=deal_id,
        reason=reason,
        previous_eur_cents=previous,
        amount_eur_cents=amount,
        commission_rate_bps=commission_rate_bps,
        business_settings_version_id=settings_version_id,
        ranking_weight=int(delivery_request.ranking_boost_weight),
        request_status=delivery_request.status,
    )


@dataclass(frozen=True, slots=True)
class CommittedBoost:
    """The Boost an acceptance commits right now.

    `resolve_committed_boost` is the only place that decides it. Acceptance
    freezes its result into `DealTermsSnapshot`, and the Offer projection
    publishes the same result before acceptance, so the two cannot disagree
    about what it costs.
    """

    economics_version: str
    amount_eur_cents: int
    traveler_bonus_eur_cents: int
    platform_fee_eur_cents: int
    commission_rate_bps: int
    snapshot: dict
    #: The J2 reward when one was priced; `None` for no Boost.
    reward: BoostReward | None


def resolve_committed_boost(request, *, rate=None) -> CommittedBoost:
    """Acceptance and offer previews share the confirmed payment terms."""

    from apps.deals.models import DealTermsSnapshot

    amount = int(getattr(request, "boost_eur_cents", 0) or 0)
    reward = None
    if amount:
        reward = _price(amount, paid_rate(request) if rate is None else rate)
    return CommittedBoost(
        economics_version=DealTermsSnapshot.BoostEconomics.ADDITIVE_COMMISSION_V2,
        amount_eur_cents=reward.amount_eur_cents if reward else 0,
        traveler_bonus_eur_cents=reward.traveler_bonus_eur_cents if reward else 0,
        platform_fee_eur_cents=reward.platform_fee_eur_cents if reward else 0,
        commission_rate_bps=reward.commission_rate_bps if reward else 0,
        snapshot=(
            reward.as_dict()
            if reward
            else {"economics_version": "additive_commission_v2", "boost_eur_cents": 0}
        ),
        reward=reward,
    )


def close_request_boost(*, delivery_request, actor_id: int | None = None) -> None:
    """End ranking when the request closes. The caller refunds its orders."""

    if int(delivery_request.boost_eur_cents or 0) > 0:
        record_boost_transition(
            delivery_request=delivery_request,
            reason=BoostIntentEvent.Reason.REQUEST_CLOSED,
            amount_eur_cents=0,
            actor_id=actor_id,
        )
    else:
        recompute_request_boost(delivery_request)


# --- the ranking columns ------------------------------------------------------


def recompute_request_boost(
    delivery_request: DeliveryRequest | None,
    *,
    at: datetime | None = None,
    policy: Phase4Policy | None = None,
) -> None:
    """Derive the request's two ranking columns from its J2 Boost.

    Derived, never incremented. The weight is what the Boost amount is worth
    and the expiry is the request's own deadline. With no Boost, or a deadline
    already passed, both columns are cleared together, which is what
    `parcels_ranking_boost_pair` requires.

    The Boost deliberately has no expiry of its own: `deadline_at` is the
    instant the request stops being matchable at all, so pairing the weight with
    it is the honest way to say "this lasts as long as the request does" inside
    a constraint that demands a pair. It is not a Boost timer, and no job
    retires it.

    Reading policy is optional so the closure and release paths can call this
    while a settings revision is unparseable: without it the J2 weight falls
    back to the last one recorded, which never invents a weight nobody chose.

    The write goes through `QuerySet.update` on purpose. `DeliveryRequest.save`
    calls `full_clean`, so saving the instance would re-validate the whole V1
    contract -- and a boost has no business failing because some unrelated field
    on a months-old request no longer validates.
    """

    if delivery_request is None:
        return
    at = at or timezone.now()

    intent = int(delivery_request.boost_eur_cents or 0)
    deadline = delivery_request.deadline_at
    weight = 0
    if (
        intent > 0
        and deadline is not None
        and deadline > at
        and delivery_request.status == ParcelRequest.Status.OPEN
    ):
        if policy is None:
            try:
                policy = phase4_policy()
            except Exception:  # noqa: BLE001 - a broken revision must not strand
                policy = None
        weight = (
            policy.boost.ranking_weight_for(intent)
            if policy is not None
            else int(delivery_request.ranking_boost_weight or 0)
        )
    expires_at = deadline if weight else None

    DeliveryRequest.objects.filter(pk=delivery_request.pk).update(
        ranking_boost_weight=weight, ranking_boost_expires_at=expires_at
    )
    # Keep the in-memory row in step with the columns just written, so a caller
    # that goes on to serialise it does not report the previous state.
    delivery_request.ranking_boost_weight = weight
    delivery_request.ranking_boost_expires_at = expires_at


# --- read model ---------------------------------------------------------------


def boost_state(*, delivery_request: DeliveryRequest, viewer_id: int) -> dict:
    """Owner-only. Pending payment terms remain separate from the paid total."""

    at = timezone.now()
    amount = int(delivery_request.boost_eur_cents or 0)
    is_owner = delivery_request.sender_id == viewer_id
    editable_status = (
        delivery_request.status == ParcelRequest.Status.OPEN
        and delivery_request.hidden_at is None
    )
    deadline = delivery_request.deadline_at

    economics: dict | None = None
    policy_payload: dict | None = None
    try:
        policy = _request_policy(delivery_request)
    except Exception:  # noqa: BLE001 - history must survive a bad revision
        policy = None
    if policy is not None:
        economics = calculate_boost_reward(
            amount_eur_cents=amount, policy=policy
        ).as_dict()
        policy_payload = boost_policy_payload(policy)

    can_edit = bool(
        is_owner
        and editable_status
        and deadline is not None
        and deadline > at
        and policy is not None
        and policy.boost.enabled
    )
    pending = pending_boost(delivery_request) if can_edit else None
    payment = None
    if pending:
        terms = pending.terms_snapshot
        payment = {
            "public_reference": str(pending.public_reference),
            "boost_eur_cents": terms["boost_eur_cents"],
            "increase_eur_cents": boost_increase(terms),
            "platform_fee_eur_cents": terms["platform_fee_eur_cents"],
            "amount_eur_cents": pending.amount_eur_cents,
            "payment_currency": terms["payment_currency"],
            "traveler_total_eur_cents": delivery_request.traveler_reward_eur_cents + terms["boost_eur_cents"],
        }
    events = list(
        BoostIntentEvent.objects.filter(
            delivery_request_id=delivery_request.pk
        ).order_by("-created_at", "-id")[:50]
    )
    return {
        "delivery_request_id": delivery_request.pk,
        "request_status": delivery_request.status,
        "is_owner": is_owner,
        "pending_payment": payment,
        "boost_eur_cents": amount,
        "economics": economics,
        "policy": policy_payload,
        "can_edit": can_edit,
        # Boost has no timer. It lasts exactly as long as the request can still
        # be matched, which is what this instant is.
        "eligible_until": deadline,
        "ranking_boost_active": delivery_request.is_ranking_boost_active(at=at),
        "ranking_boost_weight": int(delivery_request.ranking_boost_weight),
        "ranking_boost_expires_at": delivery_request.ranking_boost_expires_at,
        "affects_compatibility": False,
        "history": [
            {
                "reason": row.reason,
                "previous_eur_cents": int(row.previous_eur_cents),
                "amount_eur_cents": int(row.amount_eur_cents),
                "created_at": row.created_at,
            }
            for row in events
        ],
    }
