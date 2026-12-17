"""Versioned Phase 3 payment policy.

Everything commercially tunable about payments lives in the immutable
`BusinessSettingsVersion.policy["payments"]` object, and is read through this
validating parser rather than off raw dictionaries. The parser is strict on
purpose: a malformed or missing payment policy raises, and every money-moving
entry point fails closed rather than guessing a default.

The seeded shape is::

    "payments": {
      "providers": {
        "stripe_enabled": true,
        "chargily_enabled": true,
        "mock_enabled": false
      },
      "chargily": {
        "eur_dzd_rate_micros": 150000000,
        "new_checkouts_enabled": true,
        "min_amount_dzd": 75
      },
      "checkout": {"attempt_ttl_seconds": 3600},
      "guest": {"link_ttl_seconds": 259200},
      "payout": {
        "protection_window_seconds": 172800,
        "auto_stripe_enabled": false,
        "manual_eur_enabled": true    (absent reads as true)
      }
    }

Older revisions also carry ``timing_mode`` and ``posting_deposit``. Since the
fixed price (FP, 2026-12-17) the sender always pays the full amount before
posting, so neither is read.

Two Chargily switches exist deliberately and mean different things.
``providers.chargily_enabled`` removes Chargily from the client's provider list.
``chargily.new_checkouts_enabled`` stops *new* checkouts while leaving webhook
processing, reconciliation, refunds and history fully operational — that is the
switch an operator reaches for during an incident.
"""

from __future__ import annotations

from copy import deepcopy
from dataclasses import dataclass

from apps.core.models import BusinessSettingsVersion
from apps.core.phase4_policy import MIN_PROTECTION_WINDOW_SECONDS
from apps.finance.money import FX_RATE_SCALE

# The console and every policy writer must accept the same DZD per euro band.
MIN_EUR_DZD_RATE = 100
MAX_EUR_DZD_RATE = 500


def requires_fx_confirmation(current_micros: int, proposed_micros: int) -> bool:
    """Compare to 10% exactly, including changes of a single micro."""
    return abs(proposed_micros - current_micros) * 10 > current_micros


class InvalidPaymentPolicy(RuntimeError):
    """The active settings revision cannot drive payments."""

    code = "invalid_payment_policy"


def _object(value: object, name: str) -> dict:
    if not isinstance(value, dict):
        raise InvalidPaymentPolicy(f"Business setting '{name}' must be an object.")
    return value


def _int(value: object, name: str, *, minimum: int = 0, maximum: int | None = None) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise InvalidPaymentPolicy(f"Business setting '{name}' must be an integer.")
    if value < minimum:
        raise InvalidPaymentPolicy(
            f"Business setting '{name}' must be at least {minimum}."
        )
    if maximum is not None and value > maximum:
        raise InvalidPaymentPolicy(
            f"Business setting '{name}' must not exceed {maximum}."
        )
    return value


def _bool(value: object, name: str) -> bool:
    if not isinstance(value, bool):
        raise InvalidPaymentPolicy(f"Business setting '{name}' must be boolean.")
    return value


@dataclass(frozen=True, slots=True)
class ChargilyPolicy:
    eur_dzd_rate_micros: int
    new_checkouts_enabled: bool
    min_amount_dzd: int


@dataclass(frozen=True, slots=True)
class ProviderPolicy:
    stripe_enabled: bool
    chargily_enabled: bool
    mock_enabled: bool


@dataclass(frozen=True, slots=True)
class PayoutPolicy:
    protection_window_seconds: int
    auto_stripe_enabled: bool
    manual_eur_enabled: bool


@dataclass(frozen=True, slots=True)
class Phase3Policy:
    settings_version: BusinessSettingsVersion
    providers: ProviderPolicy
    chargily: ChargilyPolicy
    payout: PayoutPolicy
    attempt_ttl_seconds: int
    guest_link_ttl_seconds: int

    @classmethod
    def from_settings(cls, settings_version: BusinessSettingsVersion) -> "Phase3Policy":
        policy = _object(settings_version.policy, "policy")
        payments = _object(policy.get("payments"), "payments")

        providers = _object(payments.get("providers"), "payments.providers")
        provider_policy = ProviderPolicy(
            stripe_enabled=_bool(
                providers.get("stripe_enabled"), "payments.providers.stripe_enabled"
            ),
            chargily_enabled=_bool(
                providers.get("chargily_enabled"),
                "payments.providers.chargily_enabled",
            ),
            mock_enabled=_bool(
                providers.get("mock_enabled", False),
                "payments.providers.mock_enabled",
            ),
        )

        chargily = _object(payments.get("chargily"), "payments.chargily")
        chargily_policy = ChargilyPolicy(
            eur_dzd_rate_micros=_int(
                chargily.get("eur_dzd_rate_micros"),
                "payments.chargily.eur_dzd_rate_micros",
                minimum=MIN_EUR_DZD_RATE * FX_RATE_SCALE,
                maximum=MAX_EUR_DZD_RATE * FX_RATE_SCALE,
            ),
            new_checkouts_enabled=_bool(
                chargily.get("new_checkouts_enabled"),
                "payments.chargily.new_checkouts_enabled",
            ),
            min_amount_dzd=_int(
                chargily.get("min_amount_dzd", 75),
                "payments.chargily.min_amount_dzd",
                minimum=1,
                maximum=1_000_000,
            ),
        )

        payout = _object(payments.get("payout"), "payments.payout")
        payout_policy = PayoutPolicy(
            protection_window_seconds=_int(
                payout.get("protection_window_seconds"),
                "payments.payout.protection_window_seconds",
                minimum=MIN_PROTECTION_WINDOW_SECONDS,
                maximum=30 * 24 * 3_600,
            ),
            auto_stripe_enabled=_bool(
                payout.get("auto_stripe_enabled", False),
                "payments.payout.auto_stripe_enabled",
            ),
            # On unless staff switch it off: no money moves on this rail
            # without a staff review and a staff-sent transfer.
            manual_eur_enabled=_bool(
                payout.get("manual_eur_enabled", True),
                "payments.payout.manual_eur_enabled",
            ),
        )

        checkout = _object(payments.get("checkout", {}), "payments.checkout")
        guest = _object(payments.get("guest", {}), "payments.guest")

        return cls(
            settings_version=settings_version,
            providers=provider_policy,
            chargily=chargily_policy,
            payout=payout_policy,
            attempt_ttl_seconds=_int(
                checkout.get("attempt_ttl_seconds", 3_600),
                "payments.checkout.attempt_ttl_seconds",
                minimum=300,
                maximum=7 * 24 * 3_600,
            ),
            guest_link_ttl_seconds=_int(
                guest.get("link_ttl_seconds", 3 * 24 * 3_600),
                "payments.guest.link_ttl_seconds",
                minimum=600,
                maximum=30 * 24 * 3_600,
            ),
        )

    def snapshot(self) -> dict:
        """The immutable record copied onto an order's terms_snapshot.

        The Chargily rate is deliberately *not* here: an order is a canonical
        EUR obligation, and the rate belongs to the individual attempt that
        used it.
        """

        return {
            "business_settings_version": self.settings_version.version,
            "pricing_version": self.settings_version.pricing_version,
            "canonical_currency": "EUR",
            "commission_rate_bps": self.settings_version.commission_rate_bps,
            "payments": deepcopy(
                self.settings_version.policy.get("payments", {})
            ),
        }


def phase3_policy() -> Phase3Policy:
    """Load the Phase 3 policy from the single active settings revision."""

    from apps.core.business_settings import get_active_business_settings

    return Phase3Policy.from_settings(get_active_business_settings())
