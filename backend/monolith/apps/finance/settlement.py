"""Re-allocating a funded Deal's money: dispute resolution and late cancellation.

Funding split the sender's payment into two liabilities -- the traveler's reward
and the platform's commission. Two Phase 4 events can change that split after
the fact: an administrator resolving a dispute, and a cancellation after the
Deal was funded. Both land here, because both have to satisfy the same
invariant:

    every cent the platform collected is returned to the sender, paid to the
    traveler, or kept as commission. Nothing is created and nothing disappears.

That is checked three times over. `plan_settlement` refuses a split that does
not sum to the collected total; `apps.finance.ledger.post` refuses a transaction
whose entries do not sum to zero; and `disputes_resolution_reconciles` refuses
to store a resolution whose three amounts disagree with the total.

**Idempotency.** Every write is keyed on the caller's `settlement_key`: the
ledger correction, the deposit-credit release and each refund. Two
administrators resolving the same dispute at the same moment serialize on the
Dispute row lock, and a retry of the winner is a no-op rather than a second
refund.

**Payment sources.** A funded Deal's money can sit in its balance order and the
posting-deposit order whose cash was credited into it. A Boost has no order of
its own: it rides inside the balance. Refunds are taken from the balance first,
then the deposit. The one exception is M4: a deposit captured in a currency the
payout rail cannot use returns its credit above the revised fee first, in its
own currency, so what is left on the balance still funds the traveler's award.
The deposit credit is released in *exactly* the amount refunded out of it --
not all of it -- because releasing more would leave a phantom deposit liability
against a sender who is owed nothing.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass, field

from django.db.models import Sum
from django.utils import timezone

from apps.deals.models import Deal, DealTermsSnapshot

from . import ledger
from .models import (
    LedgerAccount,
    LedgerTransaction,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
)

logger = logging.getLogger(__name__)


class SettlementError(RuntimeError):
    """A settlement was refused because it would not reconcile."""

    code = "settlement_error"

    def __init__(self, message: str, *, code: str | None = None, **details):
        super().__init__(message)
        if code:
            self.code = code
        self._details = details

    def details(self) -> dict:
        return dict(self._details)


@dataclass(frozen=True, slots=True)
class DealMoney:
    """What one Deal actually holds, read from locked finance rows."""

    deal_id: int
    balance_order_id: int | None
    deposit_order_id: int | None
    #: Cash captured and applied against the balance order, net of refunds.
    balance_cash_eur_cents: int
    #: Cash captured on the deposit order and credited into this balance.
    deposit_cash_eur_cents: int
    #: How much of the balance obligation the deposit currently discharges.
    credited_eur_cents: int
    base_traveler_reward_eur_cents: int
    #: Wassla's fee on the base reward alone; the Boost commission is separate.
    base_platform_fee_eur_cents: int
    traveler_reward_eur_cents: int
    platform_fee_eur_cents: int
    sender_total_eur_cents: int
    #: Already sent to the traveler, or already committed to an external
    #: instruction whose outcome the platform no longer controls. A settlement
    #: cannot claw a bank transfer back, and it cannot claw back an accepted
    #: Stripe Transfer either — that money has left the platform balance even
    #: though the Traveler has not seen it yet. Both are money this settlement
    #: no longer has to allocate.
    paid_out_eur_cents: int = 0

    @property
    def collected_eur_cents(self) -> int:
        """Everything the platform ever collected for this Deal, in EUR cents."""

        return self.balance_cash_eur_cents + self.deposit_cash_eur_cents

    @property
    def settleable_eur_cents(self) -> int:
        """What the platform can still move.

        Collected money minus anything already paid out. Refunding against
        `collected` after a payout has settled is how a Deal pays the same euro
        to two people, so every bound in `plan_settlement` is against this.
        """

        return max(0, self.collected_eur_cents - int(self.paid_out_eur_cents))


@dataclass(frozen=True, slots=True)
class SettlementPlan:
    money: DealMoney
    sender_refund_eur_cents: int
    traveler_payout_eur_cents: int
    platform_fee_eur_cents: int

    def as_dict(self) -> dict:
        return {
            "collected_eur_cents": self.money.collected_eur_cents,
            "sender_refund_eur_cents": self.sender_refund_eur_cents,
            "traveler_payout_eur_cents": self.traveler_payout_eur_cents,
            "platform_fee_eur_cents": self.platform_fee_eur_cents,
        }


@dataclass(slots=True)
class SettlementResult:
    plan: SettlementPlan
    refund_ids: list[int] = field(default_factory=list)
    ledger_transaction_id: int | None = None
    payout_status: str = ""
    changed: bool = False


# --- reading ------------------------------------------------------------------


def _applied_cash(order_id: int) -> int:
    """Captured, applied, not-yet-refunded cash on one order.

    `is_unapplied` attempts are excluded: that money is real but was never
    applied to this obligation, and Phase 3 already owns refunding it
    separately. Counting it here would let a settlement give the sender back
    money a different refund is already returning.
    """

    captured = int(
        PaymentAttempt.objects.filter(
            order_id=order_id,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        or 0
    )
    refunded = int(
        PaymentRefund.objects.filter(
            order_id=order_id,
            status__in=(
                PaymentRefund.Status.PENDING,
                PaymentRefund.Status.PROCESSING,
                PaymentRefund.Status.SUCCEEDED,
            ),
            attempt__is_unapplied=False,
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        or 0
    )
    return max(0, captured - refunded)


def _externally_committed_cents(deal_id: int) -> int:
    """Traveler money this settlement can no longer reassign.

    Before the Stripe rail existed there was one answer: a `paid` Payout. That
    is no longer sufficient. Between the platform Transfer and the bank payout
    settling there is a window — sometimes days long — in which the money has
    left ShipTrip's Stripe balance, has not reached the Traveler, and cannot be
    refunded to the Sender. Treating that as still-available cash is how the
    same euro gets promised to two people.

    A prepared, cancelled or returned attempt is not committed: nothing left,
    or what left has provably come back.
    """

    from .payout_domain import committed_exposure_cents

    payout = Payout.objects.filter(deal_id=deal_id).first()
    if payout is None:
        return 0
    if payout.status == Payout.Status.PAID:
        return int(payout.amount_eur_cents)
    return committed_exposure_cents(payout)


def read_deal_money(deal: Deal) -> DealMoney:
    """Snapshot the Deal's finances. Call with the Deal aggregate held."""

    terms = DealTermsSnapshot.objects.filter(deal_id=deal.pk).first()
    if terms is None:
        raise SettlementError(
            "This deal has no economic terms snapshot.",
            code="deal_terms_missing",
        )
    balance = (
        PaymentOrder.objects.filter(
            deal_id=deal.pk, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )
        .order_by("-pk")
        .first()
    )
    deposit_id = None
    deposit_cash = 0
    credited = 0
    if balance is not None:
        credited = int(balance.credited_eur_cents)
        if balance.credit_source_id is not None:
            deposit_id = balance.credit_source_id
            deposit_cash = _applied_cash(deposit_id)
    settled_payout = _externally_committed_cents(deal.pk)
    return DealMoney(
        deal_id=deal.pk,
        paid_out_eur_cents=int(settled_payout or 0),
        balance_order_id=balance.pk if balance else None,
        deposit_order_id=deposit_id,
        balance_cash_eur_cents=_applied_cash(balance.pk) if balance else 0,
        deposit_cash_eur_cents=min(deposit_cash, credited) if deposit_id else 0,
        credited_eur_cents=credited,
        base_traveler_reward_eur_cents=int(terms.traveler_reward_minor),
        base_platform_fee_eur_cents=int(terms.platform_fee_minor),
        traveler_reward_eur_cents=terms.traveler_total_minor,
        platform_fee_eur_cents=terms.platform_total_minor,
        sender_total_eur_cents=terms.sender_total_with_boost_minor,
    )


def _foreign_credit_cents(money: DealMoney) -> int:
    """The deposit credit the payout's own rail cannot use, if any (M4).

    A posting deposit captured in another currency than the Deal's payout
    currency may pay Wassla's fee and nothing else (`preflight`), and neither
    payout planner accepts it as a funding source. Normally the fee is at least
    that credit, so the balance capture alone still covers the award. When a
    split lowers the fee below it, the excess has to go back to the sender out
    of the deposit itself, or it would strand part of the award.
    """

    if money.deposit_order_id is None or money.credited_eur_cents <= 0:
        return 0
    payout = Payout.objects.filter(deal_id=money.deal_id).first()
    if payout is None or not payout.payout_currency:
        return 0
    capture = (
        PaymentAttempt.objects.filter(
            order_id=money.deposit_order_id,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        )
        .order_by("pk")
        .first()
    )
    if capture is None:
        return 0
    from .payout_snapshots import SETTLEMENT_CURRENCY

    if SETTLEMENT_CURRENCY.get(capture.provider) == payout.payout_currency:
        return 0
    return int(money.credited_eur_cents)


def _require_split_stays_payable(*, plan: SettlementPlan, deposit_share: int) -> None:
    """Refuse a split the balance cannot carry once the award has to stay local.

    With foreign credit X and the sender's refund R, the deposit must return
    `deposit_share = min(R, max(0, X - fee))` so that what remains of the
    balance capture -- the only source the award's own rail accepts -- still
    covers the traveler's outstanding award. Checked after the order locks and
    before any ledger write or refund, so a plan that fails leaves no trace.
    """

    money = plan.money
    balance_refundable = _applied_cash(money.balance_order_id)
    refund_from_balance = plan.sender_refund_eur_cents - deposit_share
    deposit_refundable = (
        _applied_cash(money.deposit_order_id)
        if money.deposit_order_id is not None
        else 0
    )
    award_outstanding = max(
        0, plan.traveler_payout_eur_cents - int(money.paid_out_eur_cents)
    )
    if (
        deposit_share > money.credited_eur_cents
        or deposit_share > deposit_refundable
        or refund_from_balance > balance_refundable
        or balance_refundable - refund_from_balance < award_outstanding
    ):
        raise SettlementError(
            "This split would leave the traveler's award funded by a currency "
            "its payout cannot use.",
            code="settlement_split_not_fundable",
            deposit_share_eur_cents=deposit_share,
            credited_eur_cents=money.credited_eur_cents,
            deposit_refundable_eur_cents=deposit_refundable,
            balance_refundable_eur_cents=balance_refundable,
            balance_refund_eur_cents=refund_from_balance,
            traveler_award_eur_cents=award_outstanding,
        )


# --- planning -----------------------------------------------------------------


def plan_settlement(
    *,
    money: DealMoney,
    sender_refund_eur_cents: int,
    traveler_payout_eur_cents: int | None = None,
    fee_mode: str = "proportional",
) -> SettlementPlan:
    """Turn an administrator's decision into three amounts that reconcile.

    The caller states what goes back to the sender. What is left is split
    between the traveler and the platform:

    ``proportional``
        in the ratio the parties originally agreed, so a half refund leaves the
        traveler and the platform each with half of what they expected.
    ``platform_waives``
        the traveler is made whole first and the platform absorbs the shortfall.
        This is the mode a late-cancellation compensation uses.

    An explicit `traveler_payout_eur_cents` overrides the mode; the platform
    then keeps whatever remains, and a negative remainder is refused rather
    than quietly turned into a platform loss nobody approved.
    """

    total = money.collected_eur_cents
    already_paid = int(money.paid_out_eur_cents)
    settleable = money.settleable_eur_cents
    refund = int(sender_refund_eur_cents)
    if refund < 0 or refund > settleable:
        # Bounded by what is still here, not by what was once collected. A Deal
        # whose payout has already settled holds less than it collected, and
        # refunding the difference would send the same euro to two people --
        # silently, because each half looks correct on its own.
        raise SettlementError(
            "The sender refund must be between zero and the amount the platform "
            "still holds.",
            code="settlement_refund_out_of_range",
            collected_eur_cents=total,
            settleable_eur_cents=settleable,
            already_paid_out_eur_cents=already_paid,
            requested_eur_cents=refund,
        )
    remaining = total - refund

    if traveler_payout_eur_cents is not None:
        payout = int(traveler_payout_eur_cents)
        if payout < 0 or payout > remaining:
            raise SettlementError(
                "The traveler payout must fit inside what is left after the refund.",
                code="settlement_payout_out_of_range",
                remaining_eur_cents=remaining,
                requested_eur_cents=payout,
            )
        fee = remaining - payout
    elif fee_mode == "platform_waives":
        payout = min(remaining, int(money.traveler_reward_eur_cents))
        fee = remaining - payout
    else:
        reward = int(money.traveler_reward_eur_cents)
        basis = reward + int(money.platform_fee_eur_cents)
        if basis <= 0:
            payout = remaining
        else:
            # Integer arithmetic only. The traveler takes the floor and the
            # platform absorbs the rounding remainder, so the three amounts sum
            # to the total exactly, every time, with no fractional cent.
            payout = (remaining * reward) // basis
        fee = remaining - payout

    if already_paid > payout:
        # Money already in the traveler's hands is part of their share whatever
        # the decision says. Raising the floor and taking the difference out of
        # the platform's fee keeps the three amounts summing to the collected
        # total without inventing cash to cover it.
        shortfall = already_paid - payout
        if fee < shortfall:
            raise SettlementError(
                "This settlement cannot be applied: more has already been paid "
                "to the traveler than the decision leaves them, and the "
                "platform's share cannot cover the difference. Operator "
                "recovery is required.",
                code="settlement_exceeds_paid_out",
                collected_eur_cents=total,
                already_paid_out_eur_cents=already_paid,
                requested_payout_eur_cents=payout,
            )
        payout = already_paid
        fee -= shortfall

    if refund + payout + fee != total:
        raise SettlementError(
            "The settlement does not reconcile.",
            code="settlement_does_not_reconcile",
            collected_eur_cents=total,
        )
    return SettlementPlan(
        money=money,
        sender_refund_eur_cents=refund,
        traveler_payout_eur_cents=payout,
        platform_fee_eur_cents=fee,
    )


# --- applying -----------------------------------------------------------------


def apply_settlement(
    *,
    plan: SettlementPlan,
    settlement_key: str,
    refund_reason: str,
    note: str,
    actor_id: int | None,
) -> SettlementResult:
    """Move the money. Call inside the caller's transaction, aggregate held.

    Order of operations matters and is fixed:

    0. check that the split keeps the award payable from the payout's own
       currency (no write yet),
    1. re-recognise the liabilities at the resolved split (one correction),
    2. release only the deposit credit that is about to be refunded,
    3. raise the refunds: a foreign-currency deposit share first, then the
       balance,
    4. set the traveler's payout to what they are actually owed.

    Doing (1) first means the ledger never briefly shows a refund against funds
    that are still recognised as the traveler's.
    """

    money = plan.money
    result = SettlementResult(plan=plan)
    if money.balance_order_id is None:
        raise SettlementError(
            "This deal has no balance obligation to settle.",
            code="deal_balance_order_missing",
        )

    # A funded Deal may hold cash in its balance and its credited deposit.
    # Acquire every PaymentOrder in canonical ascending id order before any
    # helper re-locks an individual row, so settlement, cancellation and
    # provider reconciliation cannot form a lock cycle.
    order_ids = sorted(
        {
            money.balance_order_id,
            *([money.deposit_order_id] if money.deposit_order_id is not None else []),
        }
    )
    tuple(
        PaymentOrder.objects.select_for_update(no_key=True)
        .filter(pk__in=order_ids)
        .order_by("pk")
    )

    versioned_payout = Payout.objects.filter(
        deal_id=money.deal_id, snapshot_version__gt=0
    ).first()
    if versioned_payout:
        from .payout_domain import require_uncommitted

        require_uncommitted(versioned_payout)
    deposit_share = 0
    foreign_credit = _foreign_credit_cents(money)
    if foreign_credit > 0:
        # M4: the owner's rule -- the sender's refund takes the foreign credit
        # above the revised fee out of the deposit first, in its own currency.
        deposit_share = min(
            plan.sender_refund_eur_cents,
            max(0, foreign_credit - plan.platform_fee_eur_cents),
        )
        _require_split_stays_payable(plan=plan, deposit_share=deposit_share)
    result.ledger_transaction_id = _post_reallocation(
        plan=plan, settlement_key=settlement_key, note=note
    )
    if plan.sender_refund_eur_cents > 0:
        result.refund_ids = _refund_sender_share(
            plan=plan,
            settlement_key=settlement_key,
            refund_reason=refund_reason,
            actor_id=actor_id,
            deposit_share=deposit_share,
        )
    result.payout_status = _apply_payout_share(
        plan=plan,
        settlement_key=settlement_key,
        note=note,
        actor_id=actor_id,
        ledger_transaction_id=result.ledger_transaction_id,
    )
    result.changed = True
    return result


def _post_reallocation(
    *, plan: SettlementPlan, settlement_key: str, note: str
) -> int | None:
    """Undo the funded split and recognise the resolved one. Idempotent on key.

    Funding recognised the whole sender payment as `traveler_payable` plus
    `platform_commission`. This moves whatever is no longer theirs back into
    `deal_funds`, which is the account the refunds then draw down. It is a
    compensating transaction: the original funding entry is never edited.
    """

    money = plan.money
    # Derived from the ledger's current position, not from the price frozen at
    # acceptance. Those two agree on a Deal's first settlement and diverge on
    # every one after it -- a second settlement computed from the frozen price
    # re-releases liabilities that the first one already released, and the
    # books end up claiming a pool twice the size of anything ever collected.
    # Recomputing instead of incrementing is the same discipline
    # `_recompute_order_money` applies to an order's cash.
    recognised_traveler = -ledger.deal_balance(
        money.deal_id, LedgerAccount.TRAVELER_PAYABLE
    )
    recognised_platform = -ledger.deal_balance(
        money.deal_id, LedgerAccount.PLATFORM_COMMISSION
    )
    # What the traveler should still be owed, as opposed to what they have
    # already been sent.
    outstanding_traveler = plan.traveler_payout_eur_cents - int(
        money.paid_out_eur_cents
    )
    delta_traveler = recognised_traveler - outstanding_traveler
    delta_platform = recognised_platform - plan.platform_fee_eur_cents
    released = delta_traveler + delta_platform
    if delta_traveler == 0 and delta_platform == 0:
        return None

    deal = Deal.objects.get(pk=money.deal_id)
    legs = []
    if delta_traveler:
        legs.append(
            ledger.Leg(
                account=LedgerAccount.TRAVELER_PAYABLE,
                amount_eur_cents=delta_traveler,
                user_id=deal.traveler_id,
                order_id=money.balance_order_id,
                deal_id=deal.pk,
                note="Traveler liability re-recognised at settlement",
            )
        )
    if delta_platform:
        legs.append(
            ledger.Leg(
                account=LedgerAccount.PLATFORM_COMMISSION,
                amount_eur_cents=delta_platform,
                order_id=money.balance_order_id,
                deal_id=deal.pk,
                note="Commission re-recognised at settlement",
            )
        )
    if released:
        legs.append(
            ledger.Leg(
                account=LedgerAccount.DEAL_FUNDS,
                amount_eur_cents=-released,
                order_id=money.balance_order_id,
                deal_id=deal.pk,
                note="Funds returned to the deal pool for settlement",
            )
        )
    original = LedgerTransaction.objects.filter(
        key=f"deal_funding:deal:{deal.pk}"
    ).first()
    posted = ledger.record_correction(
        key=f"settlement:{settlement_key}",
        legs=legs,
        note=note[:255],
        reverses_id=original.pk if original is not None else None,
    )
    return posted.transaction_id


def _refund_sender_share(
    *,
    plan: SettlementPlan,
    settlement_key: str,
    refund_reason: str,
    actor_id: int | None,
    deposit_share: int = 0,
) -> list[int]:
    """Return the sender's share as cash, balance order first.

    The orders are closed to further collection before anything is refunded.
    Releasing deposit credit restores its outstanding amount, and an order that
    is both settled and collectable would let a stray provider success re-fund
    a Deal that has just been unwound.

    `deposit_share` is the M4 part: foreign-currency credit above the revised
    fee must go back on the deposit itself, so the refund takes it first and
    then the rest from the balance. Its ledger release is one correction per
    settlement key, which is why the fallback below never runs after it.
    """

    from .services import close_order_to_collection

    money = plan.money
    outstanding_refund = plan.sender_refund_eur_cents
    refund_ids: list[int] = []

    close_order_to_collection(
        order_id=money.balance_order_id, reason=refund_reason[:64]
    )

    if deposit_share > 0 and money.deposit_order_id is not None:
        released = _release_deposit_credit_share(
            plan=plan,
            settlement_key=settlement_key,
            amount=deposit_share,
        )
        if released > 0:
            close_order_to_collection(
                order_id=money.deposit_order_id, reason=refund_reason[:64]
            )
            taken = min(deposit_share, released)
            remaining_from_deposit, ids = _refund_from_order(
                order_id=money.deposit_order_id,
                amount=taken,
                settlement_key=settlement_key,
                refund_reason=refund_reason,
                actor_id=actor_id,
            )
            refund_ids.extend(ids)
            outstanding_refund -= taken - remaining_from_deposit

    outstanding_refund, ids = _refund_from_order(
        order_id=money.balance_order_id,
        amount=outstanding_refund,
        settlement_key=settlement_key,
        refund_reason=refund_reason,
        actor_id=actor_id,
    )
    refund_ids.extend(ids)

    if (
        outstanding_refund > 0
        and money.deposit_order_id is not None
        and deposit_share == 0
    ):
        released = _release_deposit_credit_share(
            plan=plan,
            settlement_key=settlement_key,
            amount=min(outstanding_refund, int(money.credited_eur_cents)),
        )
        if released > 0:
            close_order_to_collection(
                order_id=money.deposit_order_id, reason=refund_reason[:64]
            )
            outstanding_refund, ids = _refund_from_order(
                order_id=money.deposit_order_id,
                amount=min(outstanding_refund, released),
                settlement_key=settlement_key,
                refund_reason=refund_reason,
                actor_id=actor_id,
            )
            refund_ids.extend(ids)

    if outstanding_refund > 0:
        # Reachable only if captured cash disagrees with the terms snapshot,
        # which means something upstream is already wrong. Refuse loudly rather
        # than resolving a dispute with money that is not there.
        raise SettlementError(
            "The deal does not hold enough refundable cash for this settlement.",
            code="settlement_insufficient_cash",
            shortfall_eur_cents=outstanding_refund,
        )
    return refund_ids


def _refund_from_order(
    *,
    order_id: int,
    amount: int,
    settlement_key: str,
    refund_reason: str,
    actor_id: int | None,
) -> tuple[int, list[int]]:
    """Spend `amount` across one order's captures, ascending attempt id."""

    from .services import request_refund

    remaining = amount
    refund_ids: list[int] = []
    if remaining <= 0:
        return remaining, refund_ids

    attempts = list(
        PaymentAttempt.objects.filter(
            order_id=order_id,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        ).order_by("pk")
    )
    for attempt in attempts:
        if remaining <= 0:
            break
        already = int(
            PaymentRefund.objects.filter(
                attempt=attempt,
                status__in=(
                    PaymentRefund.Status.PENDING,
                    PaymentRefund.Status.PROCESSING,
                    PaymentRefund.Status.SUCCEEDED,
                ),
            ).aggregate(total=Sum("amount_eur_cents"))["total"]
            or 0
        )
        available = int(attempt.amount_eur_cents) - already
        if available <= 0:
            continue
        chunk = min(available, remaining)
        refund = request_refund(
            order_id=order_id,
            attempt_id=attempt.pk,
            amount_eur_cents=chunk,
            reason=refund_reason,
            requested_by_id=actor_id,
            idempotency_key=f"settlement:{settlement_key}:attempt:{attempt.pk}",
        )
        refund_ids.append(refund.pk)
        remaining -= chunk
    return remaining, refund_ids


def _release_deposit_credit_share(
    *, plan: SettlementPlan, settlement_key: str, amount: int
) -> int:
    """Hand back exactly the deposit credit that is about to be refunded.

    Releasing the whole credit when only part is refunded would leave the
    ledger claiming a deposit liability to a sender who is owed nothing, and a
    matching phantom balance in `deal_funds`. So this releases `amount` and no
    more, and only ever runs once per settlement key.
    """

    money = plan.money
    if amount <= 0 or money.deposit_order_id is None:
        return 0

    posted = ledger.record_correction(
        key=f"settlement_deposit_release:{settlement_key}",
        note=f"Deposit credit released for settlement of deal #{money.deal_id}",
        legs=[
            ledger.Leg(
                account=LedgerAccount.DEAL_FUNDS,
                amount_eur_cents=amount,
                order_id=money.balance_order_id,
                deal_id=money.deal_id,
                note="Deal funds released for deposit refund",
            ),
            ledger.Leg(
                account=LedgerAccount.SENDER_DEPOSIT,
                amount_eur_cents=-amount,
                order_id=money.deposit_order_id,
                deal_id=money.deal_id,
                note="Deposit liability restored",
            ),
        ],
    )
    if not posted.created:
        # A retry. The credit was already reduced by the winning run; reducing
        # it again would let the same cents be refunded twice.
        return amount

    order = PaymentOrder.objects.select_for_update(no_key=True).get(
        pk=money.balance_order_id
    )
    order.credited_eur_cents = max(0, int(order.credited_eur_cents) - amount)
    fields = ["credited_eur_cents", "updated_at"]
    if order.credited_eur_cents == 0:
        order.credit_source = None
        fields.append("credit_source")
    order.save(update_fields=fields)
    return amount


def _apply_payout_share(
    *,
    plan: SettlementPlan,
    settlement_key: str,
    note: str,
    actor_id=None,
    ledger_transaction_id=None,
) -> str:
    """Set the traveler's payout to what the settlement says they are owed.

    Versioned awards retain original funding economics and the delivery
    protection window. An explicit zero award records a cancellation revision.
    Legacy payouts retain their historical positive-amount representation.
    """

    payout = (
        Payout.objects.select_for_update(no_key=True)
        .filter(deal_id=plan.money.deal_id)
        .first()
    )
    if payout is None:
        return "no_payout"
    if payout.status == Payout.Status.PAID:
        # The money has left. A settlement cannot claw it back automatically;
        # that is an operator recovery, and the dispute record says so.
        logger.warning(
            "finance.settlement_after_payout_paid deal=%s payout=%s",
            plan.money.deal_id,
            payout.pk,
        )
        return Payout.Status.PAID

    if (
        payout.snapshot_version
        and payout.status == Payout.Status.CANCELLED
        and payout.amount_eur_cents == plan.traveler_payout_eur_cents == 0
    ):
        return Payout.Status.CANCELLED

    now = timezone.now()
    if payout.snapshot_version:
        from .payout_domain import revise_amount_locked, append_event_locked
        from apps.accounts.models import User

        actor = User.objects.get(pk=actor_id) if actor_id else None
        revise_amount_locked(
            payout,
            amount=plan.traveler_payout_eur_cents,
            settlement_reference=settlement_key,
            reason_code="settlement_award",
            actor=actor,
            ledger_transaction_id=ledger_transaction_id,
        )
        if payout.amount_eur_cents == 0:
            return payout.status
        previous = payout.status
        deal = payout.deal
        payout.eligibility_basis = (
            "dispute_settlement"
            if deal.disputes.exists()
            else "cancellation_compensation"
        )
        if deal.delivery_confirmed_at and (
            not deal.protection_ends_at or now < deal.protection_ends_at
        ):
            payout.status = "not_eligible"
        else:
            payout.eligible_at = payout.eligible_at or now
            payout.status = "blocked" if payout.block_reason else "eligible"
        payout.save(
            update_fields=["status", "eligible_at", "eligibility_basis", "updated_at"]
        )
        append_event_locked(
            payout,
            previous=previous,
            reason="settlement_eligibility",
            actor=actor,
            ledger_transaction_id=ledger_transaction_id,
        )
        if payout.status == "eligible" and payout.method == "stripe_transfer":
            # Automatic from here, like every released EUR payout: the award is
            # being granted and nothing else will pick it up.
            from .payout_release import _arm_execution

            _arm_execution(payout)
        return payout.status
    if plan.traveler_payout_eur_cents <= 0:
        payout.status = Payout.Status.CANCELLED
        payout.notes = f"{note}"[:2000]
        payout.save(update_fields=["status", "notes", "updated_at"])
        return payout.status

    payout.amount_eur_cents = plan.traveler_payout_eur_cents
    payout.status = Payout.Status.ELIGIBLE
    payout.eligible_at = payout.eligible_at or now
    payout.scheduled_for = now
    payout.notes = f"{note}"[:2000]
    payout.save(
        update_fields=[
            "amount_eur_cents",
            "status",
            "eligible_at",
            "scheduled_for",
            "notes",
            "updated_at",
        ]
    )
    return payout.status


def assert_deal_reconciles(deal_id: int) -> dict:
    """Sum every ledger account for one Deal. Used by tests and admin checks.

    After a settled Deal has had its refunds succeed, every account except
    `provider_clearing` (which nets the cash that came in and went back out)
    should be exactly the amounts the settlement decided.
    """

    balances = {
        account: ledger.deal_balance(deal_id, account)
        for account in (
            LedgerAccount.PROVIDER_CLEARING,
            LedgerAccount.SENDER_DEPOSIT,
            LedgerAccount.DEAL_FUNDS,
            LedgerAccount.TRAVELER_PAYABLE,
            LedgerAccount.PLATFORM_COMMISSION,
        )
    }
    balances["net"] = sum(balances.values())
    return balances
