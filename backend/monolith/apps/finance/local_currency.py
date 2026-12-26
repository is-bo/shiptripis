"""Prices in the person's own money, and card payments taken in it.

Euros stay canonical: every price, ledger row, refund and payout is euro cents.
This module answers three questions beside them:

* what a euro price is worth in a local currency (`local_rates`), from Stripe's
  own rate, refreshed by the finance worker and kept in `ExchangeRate`;
* which money a payment is taken in where the payer is (`currency_at`);
* what the payer's card was really charged, which only Stripe knows
  (`PaymentAttempt.charged_minor`).

Two rates per currency. `pay` carries Stripe's conversion fee, because the payer
bears it. `earn` takes the same fee off, because a traveler's bank or Stripe
does when it converts their euros. Both are estimates, shown and never charged:
Stripe converts a payment itself (Adaptive Pricing) and answers with the exact
amount.

Algeria and Tunisia pay in euros (Ismail, 25 December 2026). So does a payer
whose place is unknown: Stripe offers its own currency there, and nobody would
have told them.
"""

from __future__ import annotations

import logging
from datetime import timedelta
from decimal import Decimal, InvalidOperation

from django.db.models import Q
from django.utils import timezone

from apps.locations.time_zones import country_of_zone

from .models import ExchangeRate, PaymentAttempt, PaymentProvider, PaymentRefund
from .money import CANONICAL_CURRENCY, FX_RATE_SCALE

logger = logging.getLogger(__name__)

#: The launch countries that pay in their own money. Every other place pays in euros.
COUNTRY_CURRENCY = {
    "AE": "AED",
    "CA": "CAD",
    "CH": "CHF",
    "CN": "CNY",
    "GB": "GBP",
    "MA": "MAD",
    "QA": "QAR",
    "SA": "SAR",
    "TR": "TRY",
    "US": "USD",
}
LOCAL_CURRENCIES = frozenset(COUNTRY_CURRENCY.values())

#: Shown in cents. An estimate in any other local currency is shown in whole
#: units: one is worth less than half a euro.
_SHOWN_IN_CENTS = frozenset({"CAD", "CHF", "GBP", "USD"})

#: A rate this old is no longer shown: prices go back to euros alone.
RATE_MAX_AGE = timedelta(days=3)
RATE_REFRESH_AFTER = timedelta(hours=1)


def step_minor(currency: str) -> int:
    """The smallest amount an estimate in this currency is rounded to."""

    return 1 if currency in _SHOWN_IN_CENTS else 100


def local_rates() -> dict[str, ExchangeRate]:
    """The rates fresh enough to show, by currency."""

    return {
        rate.currency: rate
        for rate in ExchangeRate.objects.filter(
            quoted_at__gt=timezone.now() - RATE_MAX_AGE
        )
    }


def pay_estimate(amount_eur_cents: int, rate: ExchangeRate) -> int:
    """About what a payer will be charged, in minor units, rounded up."""

    step = step_minor(rate.currency)
    scale = FX_RATE_SCALE * step
    return -(-int(amount_eur_cents) * rate.pay_rate_micros // scale) * step


def currency_at(time_zone: str, rates: dict[str, ExchangeRate]) -> str:
    """The money a card payment is taken in at a device's place."""

    currency = COUNTRY_CURRENCY.get(country_of_zone(time_zone) or "")
    return currency if currency in rates else CANONICAL_CURRENCY


def charges_locally(*, provider: str, time_zone: str) -> bool:
    """Whether Stripe may offer this payer their own currency."""

    return (
        provider == PaymentProvider.STRIPE
        and currency_at(time_zone, local_rates()) != CANONICAL_CURRENCY
    )


def charged_fields(charge) -> dict:
    """What an attempt charged, or a refund gave back, in the payer's own money.

    Empty when it was euros. Only the payer may read it: a guest's currency says
    where they are, and the order's owner is not told that.

    A full refund answers before Stripe has: the payer gets back exactly what
    they were charged.
    """

    source = charge
    if isinstance(charge, PaymentRefund):
        # A manual refund leaves Wassla in euros; never quote a converted card
        # amount that the bank may not deliver.
        if (
            charge.settled_by_id is not None
            or charge.requires_manual_action
            or charge.provider_status == "by_hand"
        ):
            return {}
        if (
            not charge.charged_currency
            and charge.amount_eur_cents == charge.attempt.amount_eur_cents
        ):
            source = charge.attempt
    if not source.charged_currency:
        return {}
    return {
        "charged_minor": int(source.charged_minor),
        "charged_currency": source.charged_currency,
    }


def card_charge(*, delivery_request_id: int, sender_id: int) -> dict | None:
    """What the sender's card was charged for this delivery, beside its euros.

    What they paid, and any part that comes back, is shown at this rate and no
    longer at today's: Stripe refunds at the rate of the payment. None unless
    every payment was the sender's own and in one local currency.
    """

    payments = list(
        PaymentAttempt.objects.filter(
            Q(order__delivery_request_id=delivery_request_id)
            | Q(order__deal__delivery_request_id=delivery_request_id),
            order__owner_id=sender_id,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        ).values_list(
            "charged_currency", "guest_link_id", "charged_minor", "amount_eur_cents"
        )
    )
    if len({(currency, guest) for currency, guest, _, _ in payments}) != 1:
        return None
    currency, guest, _, _ = payments[0]
    if not currency or guest is not None:
        return None
    return {
        "amount_minor": sum(row[2] for row in payments),
        "currency": currency,
        "amount_eur_cents": sum(row[3] for row in payments),
    }


def cancellation_card_amounts(deal, *, sender_refund_eur_cents: int) -> dict | None:
    """What cancelling gives back and keeps, in the money the sender's card paid.

    A refund draws on one payment after another, and each was charged at its own
    rate, so every part is counted at the rate of its payment. Stripe's own
    rounding may differ by a cent. None where `card_charge` has no figure.
    """

    from .settlement import read_deal_money, refund_parts

    paid = card_charge(
        delivery_request_id=deal.delivery_request_id, sender_id=deal.sender_id
    )
    if paid is None:
        return None
    money = read_deal_money(deal)

    def charged(amount: int) -> int:
        return sum(
            (2 * attempt.charged_minor * cents + attempt.amount_eur_cents)
            // (2 * attempt.amount_eur_cents)
            for _, slices in refund_parts(money, amount)
            for attempt, cents in slices
        )

    collected = charged(money.collected_eur_cents)
    refund = charged(sender_refund_eur_cents)
    return {
        "currency": paid["currency"],
        "collected_minor": collected,
        "sender_refund_minor": refund,
        "not_refunded_minor": collected - refund,
    }


def format_local(amount_minor: int, currency: str, lang: str) -> str:
    """`136.41 AED`, `$39.60`, `39,60 $`: as the app writes it.

    A round amount shows no cents.
    """

    units, cents = divmod(int(amount_minor), 100)
    number = f"{units:,}" + (f".{cents:02d}" if cents else "")
    symbol = {"USD": "$", "GBP": "£", "CAD": "CA$"}.get(currency, currency)
    if lang != "en":
        number = number.translate({ord(","): "\u202f", ord("."): ","})
        return f"{number}\u00a0{symbol}"
    return f"{number}\u00a0{currency}" if symbol == currency else f"{symbol}{number}"


def _micros(value: Decimal) -> int:
    return int((value * FX_RATE_SCALE).to_integral_value())


def refresh_exchange_rates() -> int:
    """Read Stripe's current rates when ours are due. Returns how many were stored.

    A currency Stripe leaves out or answers with nonsense keeps its last rate,
    which stops being shown at `RATE_MAX_AGE`.
    """

    from .providers import get_gateway

    now = timezone.now()
    fresh = ExchangeRate.objects.filter(quoted_at__gt=now - RATE_REFRESH_AFTER)
    if fresh.count() >= len(LOCAL_CURRENCIES):
        return 0
    gateway = get_gateway(PaymentProvider.STRIPE)
    if not gateway.is_configured():
        return 0

    stored = 0
    for currency, quote in gateway.euro_rates(sorted(LOCAL_CURRENCIES)).items():
        try:
            # Euros per local unit, as Stripe quotes them: without and with its fee.
            base = Decimal(str(quote["rate_details"]["base_rate"]))
            charged = Decimal(str(quote["exchange_rate"]))
            if not (base.is_finite() and 0 < charged <= base):
                raise ValueError("implausible rate")
            pay, earn = 1 / charged, charged / base / base
        except (KeyError, TypeError, ValueError, InvalidOperation):
            logger.warning("finance.exchange_rate_unusable currency=%s", currency)
            continue
        ExchangeRate.objects.update_or_create(
            currency=currency,
            defaults={
                "pay_rate_micros": _micros(pay),
                "earn_rate_micros": _micros(earn),
                "quoted_at": now,
            },
        )
        stored += 1
    return stored
