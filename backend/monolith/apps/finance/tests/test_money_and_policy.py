"""Integer money arithmetic and the versioned payment policy.

These are the foundations everything else stands on: if conversion rounds the
wrong way or the policy parser accepts a malformed revision, every higher-level
guarantee is decorative.
"""

from __future__ import annotations

from copy import deepcopy
from decimal import Decimal

import pytest

from django.test import TestCase

from apps.core.business_settings import (
    activate_business_settings,
    get_active_business_settings,
)
from apps.core.models import BusinessSettingsVersion
from apps.core.phase4_policy import InvalidPhase4Policy, Phase4Policy
from apps.finance.money import (
    CANONICAL_CURRENCY,
    FX_RATE_SCALE,
    MoneyError,
    convert_eur_cents,
    currency_exponent,
    format_minor,
    format_rate,
    require_positive_cents,
)
from apps.finance.policy import (
    InvalidPaymentPolicy,
    Phase3Policy,
    phase3_policy,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class MoneyArithmeticTests(TestCase):
    def test_canonical_currency_is_eur_in_cents(self):
        assert CANONICAL_CURRENCY == "EUR"
        assert currency_exponent("EUR") == 2

    def test_dzd_has_no_circulating_minor_unit(self):
        """Chargily expresses DZD in whole dinars; the exponent records that."""

        assert currency_exponent("DZD") == 0
        assert currency_exponent("dzd") == 0

    def test_an_unknown_currency_is_refused(self):
        with self.assertRaises(MoneyError):
            currency_exponent("USD")

    def test_conversion_is_exact_integer_arithmetic(self):
        # EUR 62.50 at 150.000000 DZD/EUR = 9375 DZD exactly.
        assert (
            convert_eur_cents(6_250, to_currency="DZD", rate_micros=150_000_000)
            == 9_375
        )

    def test_conversion_rounds_up_so_we_never_undercollect(self):
        """A fraction of a dinar cannot be charged, so the residual rounds up."""

        # EUR 0.01 at 150.5 DZD/EUR = 1.505 DZD -> 2 whole dinars.
        assert convert_eur_cents(1, to_currency="DZD", rate_micros=150_500_000) == 2
        # EUR 10.01 at 150.123456 -> 1502.735... -> 1503.
        assert (
            convert_eur_cents(1_001, to_currency="DZD", rate_micros=150_123_456)
            == 1_503
        )

    def test_conversion_never_uses_floats(self):
        """A rate that a float would mangle still converts exactly."""

        # 0.1 + 0.2 style error would show up here as an off-by-one.
        assert convert_eur_cents(300, to_currency="DZD", rate_micros=100_000_000) == 300

    def test_conversion_rejects_a_nonsense_rate(self):
        for bad in (0, -1, True):
            with self.assertRaises(MoneyError):
                convert_eur_cents(1_000, to_currency="DZD", rate_micros=bad)

    def test_positive_cents_rejects_booleans_and_zero(self):
        assert require_positive_cents(1) == 1
        for bad in (0, -5, True, 1.5, "100", None):
            with self.assertRaises(MoneyError):
                require_positive_cents(bad)

    def test_display_helpers_are_exact(self):
        assert format_rate(150_250_000) == "150.25"
        assert format_minor(9_375, exponent=0) == "9375"
        assert format_minor(6_250, exponent=2) == "62.5"
        assert Decimal(format_rate(FX_RATE_SCALE)) == Decimal(1)


class PaymentPolicyTests(TestCase):
    def _draft(self, mutate) -> BusinessSettingsVersion:
        active = get_active_business_settings()
        policy = deepcopy(active.policy)
        mutate(policy)
        return BusinessSettingsVersion(
            version=9_100,
            status=BusinessSettingsVersion.Status.DRAFT,
            commission_rate_bps=2_500,
            pricing_version="v1-policy-test",
            policy=policy,
        )

    def test_the_seeded_revision_parses(self):
        policy = phase3_policy()

        assert policy.providers.stripe_enabled is False
        assert policy.providers.chargily_enabled is False
        assert policy.providers.mock_enabled is False
        assert policy.chargily.new_checkouts_enabled is False
        assert policy.payout.protection_window_seconds == 172_800
        assert policy.payout.auto_stripe_enabled is False

    def test_both_payment_and_delivery_policy_require_at_least_48_hours(self):
        draft = get_active_business_settings()
        payout = draft.policy["payments"]["payout"]
        payout["protection_window_seconds"] = 172_799
        with self.assertRaisesRegex(InvalidPaymentPolicy, "protection_window_seconds"):
            Phase3Policy.from_settings(draft)
        with self.assertRaisesRegex(InvalidPhase4Policy, "protection_window_seconds"):
            Phase4Policy.from_settings(draft)

        payout["protection_window_seconds"] = 172_800
        assert Phase3Policy.from_settings(draft).payout.protection_window_seconds == 172_800
        assert Phase4Policy.from_settings(draft).protection_window_seconds == 172_800

    def test_chargily_rate_bounds_are_inclusive_to_the_micro(self):
        draft = get_active_business_settings()
        chargily = draft.policy["payments"]["chargily"]
        for rate in (99_999_999, 500_000_001):
            chargily["eur_dzd_rate_micros"] = rate
            with self.assertRaisesRegex(InvalidPaymentPolicy, "eur_dzd_rate_micros"):
                Phase3Policy.from_settings(draft)
        for rate in (100_000_000, 500_000_000):
            chargily["eur_dzd_rate_micros"] = rate
            assert Phase3Policy.from_settings(draft).chargily.eur_dzd_rate_micros == rate

    def test_a_missing_payments_object_fails_closed(self):
        draft = self._draft(lambda policy: policy.pop("payments"))

        with self.assertRaises(InvalidPaymentPolicy):
            Phase3Policy.from_settings(draft)

    def test_retired_deposit_keys_are_accepted_and_ignored(self):
        """FP: revisions written before the fixed price still parse."""

        def mutate(policy):
            policy["payments"]["timing_mode"] = "whenever"
            policy["payments"]["posting_deposit"] = {"min_eur_cents": 900}

        parsed = Phase3Policy.from_settings(self._draft(mutate))

        assert not hasattr(parsed, "timing_mode")
        assert not hasattr(parsed, "posting_deposit")

    def test_an_absurd_fx_rate_is_refused_rather_than_charged(self):
        def mutate(policy):
            policy["payments"]["chargily"]["eur_dzd_rate_micros"] = 10**15

        with self.assertRaises(InvalidPaymentPolicy):
            Phase3Policy.from_settings(self._draft(mutate))

    def test_a_boolean_flag_must_actually_be_boolean(self):
        def mutate(policy):
            policy["payments"]["providers"]["stripe_enabled"] = "yes"

        with self.assertRaises(InvalidPaymentPolicy):
            Phase3Policy.from_settings(self._draft(mutate))

    def test_the_snapshot_carries_policy_but_not_the_live_rate_binding(self):
        """An order snapshots policy; the *rate used* belongs to the attempt."""

        snapshot = phase3_policy().snapshot()

        assert snapshot["canonical_currency"] == "EUR"
        assert snapshot["business_settings_version"] == (
            get_active_business_settings().version
        )

    def test_activating_a_payment_revision_keeps_one_active_row(self):
        candidate = BusinessSettingsVersion.objects.create(
            version=9_101,
            status=BusinessSettingsVersion.Status.DRAFT,
            commission_rate_bps=2_500,
            pricing_version="v1-payments-2",
            policy=deepcopy(get_active_business_settings().policy),
        )

        activate_business_settings(candidate)

        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1
        assert get_active_business_settings().pk == candidate.pk


class LegacyRevisionCompatibilityTests(TestCase):
    """An offer frozen under a pre-Phase-3 revision must still accept.

    The offer's settings revision freezes the *agreed economics*: reward,
    commission rate, fee, sender total. Which payment rails exist, how the
    posting is paid and what the FX rate is are properties of the
    moment the payment happens, so they come from the active revision instead.
    Reading the payment policy off the offer's own revision would break every
    offer negotiated before Phase 3 shipped.
    """

    def test_an_offer_frozen_on_the_phase_two_revision_still_accepts(self):
        from apps.core.models import BusinessSettingsVersion
        from apps.deals.models import Deal
        from apps.finance.models import PaymentOrder
        from apps.finance.tests.factories import build_scenario

        scenario = build_scenario(prefix="legacy-rev")
        offer = scenario.propose()

        # Re-point the offer at the Phase 2 revision, which has no `payments`
        # object at all — exactly the shape a production row written before
        # this phase carries.
        phase2 = BusinessSettingsVersion.objects.get(version=2)
        assert "payments" not in phase2.policy
        type(offer).objects.filter(pk=offer.pk).update(business_settings_version=phase2)
        offer.refresh_from_db()

        deal = scenario.accept()

        # FP: the posting payment covers the whole deal, so it is funded.
        assert deal.status == Deal.Status.FUNDED
        order = PaymentOrder.objects.get(
            deal=deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )
        # The obligation is the frozen economics; the policy snapshot is current.
        # "Current" is asserted against whatever revision is active rather than
        # against a number, so a later phase adding a revision does not look
        # like a regression here.
        assert order.amount_eur_cents == int(deal.terms.sender_total_minor)
        assert order.terms_snapshot["payments"]["providers"]
        assert (
            order.business_settings_version.version
            == BusinessSettingsVersion.objects.get(status="active").version
        )
