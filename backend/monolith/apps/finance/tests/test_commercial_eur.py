"""Synthetic Stripe events only. No provider credentials or external I/O."""

from types import SimpleNamespace
from unittest.mock import patch

import pytest
from django.test import TestCase, override_settings

from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance import providers
from apps.finance.models import PaymentAttempt
from apps.finance.payout_profiles import dzd_preference_available
from apps.finance.policy import phase3_policy
from apps.finance.services import (
    FundingRefused,
    create_guest_link,
    order_payment_options,
    recover_checkout_attempt,
    start_checkout,
)
from apps.finance.tests.factories import (
    build_scenario,
    deliver_mock_webhook,
    open_mock_checkout,
    succeed_attempt,
)
from config.settings.payments import (
    PaymentConfigurationError,
    commercial_rail_allowed,
    stripe_configuration_digest,
    validate_payment_configuration,
)

from .test_h8a_guards import config

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def test_switch_defaults_off_and_preserves_sandbox():
    deployment = config()
    assert commercial_rail_allowed(deployment, "chargily", "DZD")
    assert commercial_rail_allowed(deployment, "mock", "EUR")
    validate_payment_configuration(deployment)


@pytest.mark.parametrize(
    "conflict",
    [
        {"CHARGILY_SECRET_KEY": "test_sk_synthetic"},
        {"STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED": True},
        {"PAYOUT_DZD_EXECUTION_ENABLED": True},
    ],
)
def test_mixed_configuration_refused(conflict):
    deployment = config(COMMERCIAL_EUR_ONLY=True, CHARGILY_SECRET_KEY="")
    validate_payment_configuration(deployment)
    for name, value in conflict.items():
        setattr(deployment, name, value)
    with pytest.raises(PaymentConfigurationError, match="Commercial"):
        validate_payment_configuration(deployment)


def test_approval_matches_every_input_and_cannot_authorize_dinars():
    deployment = SimpleNamespace(
        COMMERCIAL_EUR_ONLY=True,
        PAYMENTS_ENVIRONMENT="live",
        STRIPE_CONNECT_ENABLED=True,
        STRIPE_CONNECT_PAYOUTS_ENABLED=True,
        STRIPE_CONNECT_PLATFORM_ACCOUNT_ID="fixture-platform",
        STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"],
        STRIPE_CONNECT_API_VERSION="fixture-version",
        STRIPE_SECRET_KEY="fixture-placeholder",
        STRIPE_WEBHOOK_SECRET="fixture-one",
        STRIPE_CONNECT_WEBHOOK_SECRET="fixture-two",
    )
    assert not commercial_rail_allowed(deployment, "stripe", "EUR")
    deployment.STRIPE_APPROVED_CONFIGURATION_SHA256 = stripe_configuration_digest(
        deployment
    )
    assert commercial_rail_allowed(deployment, "stripe", "EUR")
    for rail in (("stripe", "DZD"), ("chargily", "EUR"), ("mock", "EUR")):
        assert not commercial_rail_allowed(deployment, *rail)
    for name in (
        "STRIPE_CONNECT_PLATFORM_ACCOUNT_ID",
        "STRIPE_SECRET_KEY",
        "STRIPE_CONNECT_WEBHOOK_SECRET",
        "STRIPE_WEBHOOK_SECRET",
        "STRIPE_CONNECT_API_VERSION",
    ):
        before = getattr(deployment, name)
        setattr(deployment, name, "rotated")
        assert not commercial_rail_allowed(deployment, "stripe", "EUR")
        setattr(deployment, name, before)
    deployment.STRIPE_CONNECT_ALLOWED_COUNTRIES.append("DZ")
    assert not commercial_rail_allowed(deployment, "stripe", "EUR")


@override_settings(COMMERCIAL_EUR_ONLY=True)
class CommercialPaymentsTests(TestCase):
    def setUp(self):
        enable_mock_rail()
        self.world = build_scenario(prefix="commercial")
        self.world.accept()
        self.order = self.world.balance_order()

    def test_direct_and_guest_only_see_stripe_and_can_settle_once(self):
        link = create_guest_link(
            order_id=self.order.pk, actor_id=self.world.sender.pk
        ).link
        for guest in (False, True):
            options = order_payment_options(self.order, guest_only=guest)
            assert len(options.providers) == 1
            assert options.providers[0]["provider"] == "stripe"
            assert options.providers[0]["payment_currency"] == "EUR"
            for provider in ("mock", "chargily"):
                with self.assertRaises(providers.ProviderDisabled):
                    start_checkout(
                        order_id=self.order.pk,
                        provider=provider,
                        actor_id=None if guest else self.world.sender.pk,
                        guest_link=link if guest else None,
                    )
        assert not dzd_preference_available()
        assert not PaymentAttempt.objects.exists()
        attempt = open_mock_checkout(self.order, actor_id=None, guest_link=link)
        body = succeed_attempt(attempt)
        for _ in range(2):
            assert deliver_mock_webhook(self.client, body).status_code == 200
        self.order.refresh_from_db()
        assert self.order.paid_eur_cents == self.order.amount_eur_cents

    def test_changed_country_is_checked_again_before_charge(self):
        assert order_payment_options(self.order).providers
        with override_settings(STRIPE_CONNECT_ALLOWED_COUNTRIES=["BE"]):
            assert not order_payment_options(self.order, guest_only=True).providers
            with self.assertRaises(FundingRefused):
                open_mock_checkout(self.order)
        assert not PaymentAttempt.objects.exists()

    def test_wrong_gateway_currency_is_never_selectable(self):
        with patch.object(providers.StripeGateway, "payment_currency", "DZD"):
            assert not order_payment_options(self.order).providers
            with self.assertRaises(providers.ProviderDisabled):
                providers.resolve_gateway_for_checkout(phase3_policy(), "stripe")

    def test_unapproved_worker_and_manual_execution_stay_blocked(self):
        from django.core.exceptions import PermissionDenied
        from apps.finance.payout_execution import execution_enabled
        from apps.finance.payout_manual import authorize

        with override_settings(
            PAYMENTS_ENVIRONMENT="live", STRIPE_APPROVED_CONFIGURATION_SHA256=""
        ):
            assert execution_enabled() == (False, "commercial_configuration_unapproved")
        with (
            override_settings(PAYOUT_DZD_EXECUTION_ENABLED=True),
            patch("apps.finance.payout_manual.require_capabilities"),
        ):
            with self.assertRaises(PermissionDenied):
                authorize(self.world.admin)

    def test_worker_cannot_recreate_disabled_checkout(self):
        attempt = open_mock_checkout(self.order)
        PaymentAttempt.objects.filter(pk=attempt.pk).update(
            provider="chargily", provider_session_id="", status="created"
        )
        with patch("apps.finance.services.get_gateway") as gateway:
            with self.assertRaises(FundingRefused):
                recover_checkout_attempt(attempt_id=attempt.pk)
            gateway.assert_not_called()
