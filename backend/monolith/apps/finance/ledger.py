"""Append-only double-entry ledger for V1 money.

Every financial fact is one `LedgerTransaction` holding a balanced set of
`LedgerEntry` rows. Two properties follow, and both are tested rather than
assumed:

*Nothing is created from nothing.* Entries within a transaction sum to zero, so
a bug that funds a Deal without a corresponding capture leaves an unbalanced
transaction that `post` refuses to write.

*History is never rewritten.* Entries and transactions reject `save()` on an
existing row and reject `delete()` outright. A mistake is corrected by posting
a new, linked compensating transaction, so the audit trail shows both the
original fact and its reversal.

`key` is the idempotency handle. A replayed webhook, a re-run scheduled job or
a double-submitted admin action resolves to the same key and is refused by the
unique index — `post` reports that as "already recorded", not as an error.
"""

from __future__ import annotations

from dataclasses import dataclass

from django.core.exceptions import ValidationError
from django.db import IntegrityError, transaction
from django.db.models import Q

from .models import LedgerAccount, LedgerEntry, LedgerTransaction


class UnbalancedLedgerTransaction(RuntimeError):
    """The entries of one transaction do not sum to zero."""

    code = "unbalanced_ledger_transaction"


@dataclass(frozen=True, slots=True)
class Leg:
    """One signed leg of a ledger transaction.

    Positive increases an asset; negative increases a liability or recognises
    revenue. See `LedgerAccount` for the convention.
    """

    account: str
    amount_eur_cents: int
    user_id: int | None = None
    order_id: int | None = None
    attempt_id: int | None = None
    refund_id: int | None = None
    payout_id: int | None = None
    deal_id: int | None = None
    note: str = ""


@dataclass(frozen=True, slots=True)
class PostResult:
    transaction_id: int | None
    created: bool


def post(
    *,
    key: str,
    kind: str,
    legs: list[Leg],
    note: str = "",
    reverses_id: int | None = None,
) -> PostResult:
    """Write one balanced transaction. Idempotent on `key`.

    Returns `created=False` when the key was already recorded, which is the
    normal outcome of a duplicate provider event rather than a failure.
    """

    if not legs:
        raise UnbalancedLedgerTransaction("A ledger transaction needs entries.")
    total = sum(int(leg.amount_eur_cents) for leg in legs)
    if total != 0:
        raise UnbalancedLedgerTransaction(
            f"Ledger transaction {key!r} does not balance: net {total} cents."
        )
    if any(int(leg.amount_eur_cents) == 0 for leg in legs):
        raise UnbalancedLedgerTransaction(
            f"Ledger transaction {key!r} carries a zero-amount entry."
        )

    try:
        with transaction.atomic():
            from .models import PaymentAttempt, Payout

            modes = set(
                PaymentAttempt.objects.filter(
                    pk__in=[leg.attempt_id for leg in legs if leg.attempt_id]
                ).values_list("provider_mode", flat=True)
            )
            modes.update(
                Payout.objects.filter(
                    pk__in=[leg.payout_id for leg in legs if leg.payout_id]
                ).values_list("provider_mode", flat=True)
            )
            if not modes:
                order_ids = [leg.order_id for leg in legs if leg.order_id]
                # An order paid only by a credited posting payment takes that
                # payment's mode: it has no attempt of its own.
                modes.update(
                    PaymentAttempt.objects.filter(
                        Q(order_id__in=order_ids) | Q(order__credited_into__in=order_ids),
                        status="succeeded",
                        is_unapplied=False,
                    ).values_list("provider_mode", flat=True)
                )
            mode = next(iter(modes)) if len(modes) == 1 else "legacy_unknown"
            ledger_transaction = LedgerTransaction.objects.create(
                key=key,
                kind=kind,
                provider_mode=mode,
                note=note[:255],
                reverses_id=reverses_id,
            )
            LedgerEntry.objects.bulk_create(
                [
                    LedgerEntry(
                        transaction=ledger_transaction,
                        account=leg.account,
                        amount_eur_cents=int(leg.amount_eur_cents),
                        user_id=leg.user_id,
                        order_id=leg.order_id,
                        attempt_id=leg.attempt_id,
                        refund_id=leg.refund_id,
                        payout_id=leg.payout_id,
                        deal_id=leg.deal_id,
                        note=leg.note[:255],
                    )
                    for leg in legs
                ]
            )
    except IntegrityError:
        # Replay. The savepoint above isolates the conflict so the caller's
        # surrounding transaction stays usable.
        existing = (
            LedgerTransaction.objects.filter(key=key)
            .values_list("id", flat=True)
            .first()
        )
        return PostResult(transaction_id=existing, created=False)
    return PostResult(transaction_id=ledger_transaction.pk, created=True)


def account_balance(account: str, *, user_id: int | None = None) -> int:
    """Sum one account, optionally for one user. Always computed, never stored."""

    from django.db.models import Sum

    queryset = LedgerEntry.objects.filter(account=account)
    if user_id is not None:
        queryset = queryset.filter(user_id=user_id)
    return int(queryset.aggregate(total=Sum("amount_eur_cents"))["total"] or 0)


def deal_balance(deal_id: int, account: str) -> int:
    from django.db.models import Sum

    return int(
        LedgerEntry.objects.filter(deal_id=deal_id, account=account).aggregate(
            total=Sum("amount_eur_cents")
        )["total"]
        or 0
    )


# --- the six facts the V1 ledger records -------------------------------------


def record_customer_payment(
    *,
    attempt_id: int,
    order_id: int,
    owner_id: int,
    amount_eur_cents: int,
    purpose: str,
    deal_id: int | None = None,
) -> PostResult:
    """Cash arrived at the provider against an obligation.

    Debit the provider clearing asset, credit the liability the money is held
    against: a posting deposit is owed back to the sender until it is credited
    or refunded; a deal balance is held pending delivery.
    """

    holding_account = (
        LedgerAccount.SENDER_DEPOSIT
        if purpose in ("posting_deposit", "boost")
        else LedgerAccount.DEAL_FUNDS
    )
    return post(
        key=f"customer_payment:attempt:{attempt_id}",
        kind=LedgerTransaction.Kind.CUSTOMER_PAYMENT,
        note=f"Capture for order #{order_id} ({purpose})",
        legs=[
            Leg(
                account=LedgerAccount.PROVIDER_CLEARING,
                amount_eur_cents=amount_eur_cents,
                order_id=order_id,
                attempt_id=attempt_id,
                deal_id=deal_id,
                note="Provider capture",
            ),
            Leg(
                account=holding_account,
                amount_eur_cents=-amount_eur_cents,
                user_id=owner_id,
                order_id=order_id,
                attempt_id=attempt_id,
                deal_id=deal_id,
                note="Funds held",
            ),
        ],
    )


def request_credit_legs(deposit_id, boosts, credited, owner_id, deal_id, *, release=False):
    amounts = {b.pk: b.paid_eur_cents for b in boosts}
    amounts[deposit_id] = credited - sum(amounts.values())
    return [
        Leg(
            account=LedgerAccount.SENDER_DEPOSIT,
            amount_eur_cents=-amount if release else amount,
            user_id=owner_id,
            order_id=order_id,
            deal_id=deal_id,
            note="Request credit released" if release else "Request payment credited",
        )
        for order_id, amount in amounts.items() if amount
    ]


def record_deposit_credit(
    *,
    deposit_order_id: int,
    balance_order_id: int,
    owner_id: int,
    amount_eur_cents: int,
    deal_id: int,
    boosts=(),
) -> PostResult:
    """A paid posting deposit is applied to the accepted Deal's balance.

    No cash moves: the deposit liability is discharged and the deal-funds
    liability grows by the same amount. This is why the deposit is a credit and
    not a second charge.
    """

    return post(
        key=f"deposit_credit:order:{balance_order_id}",
        kind=LedgerTransaction.Kind.DEPOSIT_CREDIT,
        note=f"Posting payment #{deposit_order_id} credited to balance #{balance_order_id}",
        legs=[
            *request_credit_legs(deposit_order_id, boosts, amount_eur_cents, owner_id, deal_id),
            Leg(
                account=LedgerAccount.DEAL_FUNDS,
                amount_eur_cents=-amount_eur_cents,
                user_id=owner_id,
                order_id=balance_order_id,
                deal_id=deal_id,
                note="Credited to deal balance",
            ),
        ],
    )


def record_deal_funding(
    *,
    deal_id: int,
    order_id: int,
    traveler_id: int,
    traveler_reward_eur_cents: int,
    platform_fee_eur_cents: int,
) -> PostResult:
    """The Deal is fully funded: split the held funds into what they now owe.

    The pooled deal-funds liability is released and re-recognised as a traveler
    payable plus platform commission. No money leaves the platform here — the
    payout is a separate, Phase 4-gated fact.
    """

    total = traveler_reward_eur_cents + platform_fee_eur_cents
    legs = [
        Leg(
            account=LedgerAccount.DEAL_FUNDS,
            amount_eur_cents=total,
            order_id=order_id,
            deal_id=deal_id,
            note="Deal funded",
        ),
        Leg(
            account=LedgerAccount.TRAVELER_PAYABLE,
            amount_eur_cents=-traveler_reward_eur_cents,
            user_id=traveler_id,
            order_id=order_id,
            deal_id=deal_id,
            note="Traveler liability recognised",
        ),
    ]
    if platform_fee_eur_cents:
        legs.append(
            Leg(
                account=LedgerAccount.PLATFORM_COMMISSION,
                amount_eur_cents=-platform_fee_eur_cents,
                order_id=order_id,
                deal_id=deal_id,
                note="Commission recognised",
            )
        )
    return post(
        key=f"deal_funding:deal:{deal_id}",
        kind=LedgerTransaction.Kind.DEAL_FUNDING,
        note=f"Deal #{deal_id} funded",
        legs=legs,
    )


def record_deal_boost_allocation(
    *,
    deal_id: int,
    order_id: int,
    traveler_id: int,
    traveler_boost_eur_cents: int,
    platform_boost_eur_cents: int,
) -> PostResult:
    """Recognise a J2 Boost and its commission out of the funded deal balance.

    The paid Boost has been credited to the Deal. This releases exactly that portion and splits it
    the way J2 defines: the Traveler receives the whole Boost as a bonus, and
    ShipTrip's Boost commission -- a separately configured rate, charged on top
    -- is recognised as platform revenue.

    Kept as its own transaction rather than folded into `deal_funding` for one
    reason: H5 has to be able to say how much of the platform's commission came
    from delivery and how much from Boost, and a merged entry cannot answer
    that. Keyed per Deal, so a replayed funding recognises it once.
    """

    total = int(traveler_boost_eur_cents) + int(platform_boost_eur_cents)
    legs = [
        Leg(
            account=LedgerAccount.DEAL_FUNDS,
            amount_eur_cents=total,
            order_id=order_id,
            deal_id=deal_id,
            note="Boost reward released from funded deal balance",
        ),
        Leg(
            account=LedgerAccount.TRAVELER_PAYABLE,
            amount_eur_cents=-int(traveler_boost_eur_cents),
            user_id=traveler_id,
            order_id=order_id,
            deal_id=deal_id,
            note="Traveler boost bonus recognised",
        ),
    ]
    if platform_boost_eur_cents:
        legs.append(
            Leg(
                account=LedgerAccount.PLATFORM_COMMISSION,
                amount_eur_cents=-int(platform_boost_eur_cents),
                order_id=order_id,
                deal_id=deal_id,
                note="Platform boost commission recognised",
            )
        )
    return post(
        key=f"deal_boost_allocation:deal:{deal_id}",
        kind=LedgerTransaction.Kind.BOOST_ALLOCATION,
        note=f"Deal #{deal_id} boost reward allocated",
        legs=legs,
    )


def record_refund(
    *,
    refund_id: int,
    order_id: int,
    owner_id: int,
    amount_eur_cents: int,
    purpose: str,
    deal_id: int | None = None,
    sequence: int = 0,
) -> PostResult:
    """Money returned to the payer. The original capture is never touched.

    `sequence` is how many times this refund's posting was reversed before
    this one: the first posting is `refund:{id}`, a settlement after a reversal
    is `refund:{id}:1`, and so on.
    """

    holding_account = (
        LedgerAccount.SENDER_DEPOSIT
        if purpose in ("posting_deposit", "boost")
        else LedgerAccount.DEAL_FUNDS
    )
    key = f"refund:{refund_id}" if sequence == 0 else f"refund:{refund_id}:{sequence}"
    return post(
        key=key,
        kind=LedgerTransaction.Kind.REFUND,
        note=f"Refund #{refund_id} on order #{order_id}",
        legs=[
            Leg(
                account=holding_account,
                amount_eur_cents=amount_eur_cents,
                user_id=owner_id,
                order_id=order_id,
                refund_id=refund_id,
                deal_id=deal_id,
                note="Held funds released",
            ),
            Leg(
                account=LedgerAccount.PROVIDER_CLEARING,
                amount_eur_cents=-amount_eur_cents,
                order_id=order_id,
                refund_id=refund_id,
                deal_id=deal_id,
                note="Returned through provider",
            ),
        ],
    )


def record_refund_reversal(
    *,
    refund_id: int,
    order_id: int,
    owner_id: int,
    amount_eur_cents: int,
    purpose: str,
    deal_id: int | None = None,
) -> PostResult:
    """The provider refused a refund we had booked as money returned.

    `record_refund`'s two legs, negated, under a key that numbers every
    reversal of this refund so a later re-settlement never hits an old key.
    """

    holding_account = (
        LedgerAccount.SENDER_DEPOSIT
        if purpose in ("posting_deposit", "boost")
        else LedgerAccount.DEAL_FUNDS
    )
    earlier = LedgerTransaction.objects.filter(
        key__startswith=f"refund_reversal:{refund_id}:"
    ).count()
    return post(
        key=f"refund_reversal:{refund_id}:{earlier + 1}",
        kind=LedgerTransaction.Kind.CORRECTION,
        note=f"Refund #{refund_id} failed at the provider",
        legs=[
            Leg(
                account=holding_account,
                amount_eur_cents=-amount_eur_cents,
                user_id=owner_id,
                order_id=order_id,
                refund_id=refund_id,
                deal_id=deal_id,
                note="Refund no longer returned",
            ),
            Leg(
                account=LedgerAccount.PROVIDER_CLEARING,
                amount_eur_cents=amount_eur_cents,
                order_id=order_id,
                refund_id=refund_id,
                deal_id=deal_id,
                note="Provider returned no money",
            ),
        ],
    )


_MANUAL_REVERSAL_EVENTS = {
    "cancelled": "manual_transfer_cancelled",
    "returned": "manual_transfer_returned",
}


def _proven_manual_reversal(payout_id, original, reversals):
    """True when `original` was reversed by an attested manual cancel or bank return."""

    from .models import PayoutAttempt, PayoutEvent

    if len(reversals) != 1:
        return False
    reversal = reversals[0]
    prefix = f"payout_reversal:{payout_id}:"
    if (
        reversal.kind != LedgerTransaction.Kind.CORRECTION
        or reversal.reverses_id != original.pk
        or reversal.provider_mode != original.provider_mode
        or not reversal.key.startswith(prefix)
        or not reversal.key[len(prefix) :].isascii()
        or not reversal.key[len(prefix) :].isdigit()
    ):
        return False
    attempt = PayoutAttempt.objects.filter(
        pk=int(reversal.key[len(prefix) :]),
        payout_id=payout_id,
        rail="manual",
        status__in=tuple(_MANUAL_REVERSAL_EVENTS),
    ).first()
    if attempt is None:
        return False

    def shape(entry):
        return (
            entry.account,
            entry.amount_eur_cents,
            entry.user_id,
            entry.order_id,
            entry.attempt_id,
            entry.refund_id,
            entry.payout_id,
            entry.deal_id,
        )

    original_entries = list(original.entries.all())
    reversal_entries = list(reversal.entries.all())
    if sorted(
        (account, -amount, user, order, attempt, refund, payout, deal)
        for account, amount, user, order, attempt, refund, payout, deal in map(
            shape, original_entries
        )
    ) != sorted(shape(entry) for entry in reversal_entries):
        return False
    reversal_events = PayoutEvent.objects.filter(
        payout_id=payout_id,
        payout__method="manual",
        payout__provider_mode=original.provider_mode,
        reason_code=_MANUAL_REVERSAL_EVENTS[attempt.status],
        previous_state="paid",
        new_state="failed",
        ledger_transaction_id=reversal.pk,
    )
    if attempt.status == "returned":
        reversal_events = reversal_events.filter(evidence__isnull=False)
    return (
        PayoutEvent.objects.filter(
            payout_id=payout_id,
            payout__method="manual",
            payout__provider_mode=original.provider_mode,
            reason_code="manual_transfer_settled",
            previous_state="sent",
            new_state="paid",
            ledger_transaction_id=original.pk,
        ).exists()
        and reversal_events.exists()
    )


def record_payout(
    *,
    payout_id: int,
    deal_id: int,
    traveler_id: int,
    amount_eur_cents: int,
) -> PostResult:
    """Traveler earnings actually sent. Phase 4 owns when this may happen.

    An existing unreversed settlement is returned. A later key is posted only
    after a proven manual cancellation or return reversal and a fresh committed
    settlement; any other reversal keeps the ordinary `payout:{id}` key.
    """

    from .models import ManualPayoutReceipt, Payout, PayoutAttempt

    def write(key):
        return post(
            key=key,
            kind=LedgerTransaction.Kind.PAYOUT,
            note=f"Payout #{payout_id} for deal #{deal_id}",
            legs=[
                Leg(
                    account=LedgerAccount.TRAVELER_PAYABLE,
                    amount_eur_cents=amount_eur_cents,
                    user_id=traveler_id,
                    payout_id=payout_id,
                    deal_id=deal_id,
                    note="Payable discharged",
                ),
                Leg(
                    account=LedgerAccount.PROVIDER_CLEARING,
                    amount_eur_cents=-amount_eur_cents,
                    payout_id=payout_id,
                    deal_id=deal_id,
                    note="Funds sent",
                ),
            ],
        )

    prior = list(
        LedgerTransaction.objects.filter(
            kind=LedgerTransaction.Kind.PAYOUT,
            entries__payout_id=payout_id,
        )
        .distinct()
        .order_by("pk")
    )
    if not prior:
        return write(f"payout:{payout_id}")
    reversed_by = {}
    for row in LedgerTransaction.objects.filter(
        reverses_id__in=[item.pk for item in prior]
    ).order_by("pk"):
        reversed_by.setdefault(row.reverses_id, []).append(row)
    unreversed = [row for row in prior if row.pk not in reversed_by]
    if len(unreversed) > 1:
        raise ValidationError("Multiple unreversed payout settlements exist.")
    if unreversed:
        return PostResult(transaction_id=unreversed[0].pk, created=False)
    if not all(
        _proven_manual_reversal(payout_id, row, reversed_by[row.pk])
        for row in prior
    ):
        return write(f"payout:{payout_id}")
    payout = Payout.objects.filter(pk=payout_id).first()
    latest = (
        PayoutAttempt.objects.filter(payout_id=payout_id)
        .order_by("-sequence")
        .first()
    )
    if (
        payout is None
        or payout.status != "paid"
        or payout.deal_id != deal_id
        or payout.traveler_id != traveler_id
        or latest is None
        or latest.rail != "manual"
        or latest.status != "succeeded"
        or latest.committed_at is None
        or latest.amount_eur_cents != amount_eur_cents
        or not ManualPayoutReceipt.objects.filter(
            attempt=latest, completed_attested=True
        ).exists()
    ):
        raise ValidationError("No committed settlement to record for this payout.")
    return write(f"payout:{payout_id}:{len(prior) + 1}")


def record_correction(
    *,
    key: str,
    legs: list[Leg],
    note: str,
    reverses_id: int | None = None,
) -> PostResult:
    """Post a compensating transaction. The only way to change the past."""

    return post(
        key=key,
        kind=LedgerTransaction.Kind.CORRECTION,
        legs=legs,
        note=note,
        reverses_id=reverses_id,
    )
