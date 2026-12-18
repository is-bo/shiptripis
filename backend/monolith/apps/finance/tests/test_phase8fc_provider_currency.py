"""Phase 8F-C: the rail decides its settlement currency, and so does nobody else.

Three device-QA findings meet in this file.

**Stripe appeared to offer a dinar payment.** It never could: `_resolve_amounts`
reads `gateway.payment_currency` and the checkout contract refuses a request
that so much as names a currency. What it *did* do was serve a rail list with
no per-rail amount in it, so one euro figure sat under two rows and the second
row said "charged in dinars". The repair is that every rail publishes the amount
it would take, in the currency it settles in, computed by the server.

**Chargily failed with a generic error.** Its key said `test_sk_` and its API
base pointed at live. Chargily answered 401, the adapter raised the catch-all
`ProviderError`, and the payer got "not your fault, try again" for a
configuration fault no retry could fix.

**Chargily was enabled while its environment was unidentifiable.** A rail whose
credentials and API base disagree must not open a checkout at all, and must not
be reported as ready.

The financial locking from Phase 8D-F is untouched here; nothing in this file
takes a lock or moves money.
"""

from __future__ import annotations

from dataclasses import replace
from unittest import mock

from django.test import TestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

import uuid
from copy import deepcopy

from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.finance.money import convert_eur_cents
from apps.finance.policy import phase3_policy
from apps.finance.providers import (
    MODE_TEST,
    MODE_UNKNOWN,
    ProviderConfigurationInvalid,
    ProviderNotConfigured,
    availability,
    resolve_gateway_for_checkout,
)
from apps.finance.providers.chargily import (
    LIVE_API_BASE,
    TEST_API_BASE,
    ChargilyGateway,
)
from apps.finance.providers.stripe import StripeGateway
from apps.finance.services import provider_options, settlement_amounts

from .factories import build_scenario, pay_posting_in_full

STRIPE_TEST = {
    "STRIPE_SECRET_KEY": "sk_test_phase8fc",
    "STRIPE_WEBHOOK_SECRET": "whsec_phase8fc",
}
CHARGILY_TEST = {
    "CHARGILY_SECRET_KEY": "test_sk_phase8fc",
    "CHARGILY_API_BASE": TEST_API_BASE,
}
#: The exact shape that was deployed: a test key against the live API base.
CHARGILY_MISMATCHED = {
    "CHARGILY_SECRET_KEY": "test_sk_phase8fc",
    "CHARGILY_API_BASE": LIVE_API_BASE,
}


def enable_in_active_settings(*, new_checkouts=None, **provider_flags) -> None:
    """Turn a rail on in the *stored* policy the API itself reads.

    `_policy` builds a detached policy object for direct service calls; a view
    reads `phase3_policy()` from the active settings version, so an API test has
    to change the stored one.
    """

    version = get_active_business_settings()
    policy = deepcopy(version.policy)
    policy["payments"]["providers"].update(provider_flags)
    if new_checkouts is not None:
        policy["payments"]["chargily"]["new_checkouts_enabled"] = new_checkouts
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)


def _policy(*, new_checkouts: bool = True, **provider_flags):
    """The active seeded policy with only the provider switches changed.

    `new_checkouts` is explicit because Chargily has two switches that mean
    different things: `providers.chargily_enabled` removes the rail from the
    payer's list, while `chargily.new_checkouts_enabled` stops *new* checkouts
    during an incident and leaves webhooks and refunds working.
    """

    policy = phase3_policy()
    return replace(
        policy,
        providers=replace(policy.providers, **provider_flags),
        chargily=replace(policy.chargily, new_checkouts_enabled=new_checkouts),
    )


class PolicyTestCase(TestCase):
    """Own the policy fixture even when --reuse-db follows a table flush."""

    @classmethod
    def setUpTestData(cls):
        super().setUpTestData()
        from .test_phase8fh3_concurrency import _seed_settings

        _seed_settings()


class SettlementCurrencyIsTheRailsTests(PolicyTestCase):
    """Stripe settles EUR, Chargily settles DZD, and neither is negotiable."""

    def test_each_rail_publishes_its_own_settlement_currency(self):
        assert StripeGateway().payment_currency == "EUR"
        assert ChargilyGateway().payment_currency == "DZD"

    def test_stripe_refuses_a_dinar_charge_outright(self):
        gateway = StripeGateway(**{
            "secret_key": STRIPE_TEST["STRIPE_SECRET_KEY"],
            "webhook_secret": STRIPE_TEST["STRIPE_WEBHOOK_SECRET"],
        })
        from apps.finance.providers import CheckoutRequest

        request = CheckoutRequest(
            reference="r",
            amount_minor=5_625,
            currency="DZD",
            amount_exponent=0,
            idempotency_key="k",
            success_url="https://x.invalid/s",
            failure_url="https://x.invalid/f",
            webhook_url="https://x.invalid/w",
            description="d",
        )
        with self.assertRaises(Exception) as caught:
            gateway.create_checkout(request)
        assert caught.exception.provider_code == "unsupported_currency"

    def test_stripe_sessions_switch_off_adaptive_pricing(self):
        """The literal cause of "Stripe is showing an option to pay in DZD".

        Adaptive Pricing is a Stripe *Dashboard* setting. With it on, Stripe's
        hosted page shows the payer a "Choose currency" control — on this
        corridor, DZD beside the EUR price — converted at Stripe's own rate
        with a 2-4% fee Stripe charges the customer. Settlement stays EUR, so
        nothing in the ledger moves; what moves is the product rule, because
        DZD is supposed to be a settlement representation at a rate this server
        controls and snapshots onto the attempt.

        Asserted per session rather than left to the Dashboard: a product
        invariant should not depend on a toggle in someone else's console.
        """

        captured = {}

        class _Response:
            status_code = 200

            @staticmethod
            def json():
                return {
                    "id": "cs_test_adaptive",
                    "url": "https://checkout.stripe.invalid/cs_test_adaptive",
                    "status": "open",
                }

        def _capture(method, url, **kwargs):
            captured["data"] = kwargs.get("data", "")
            return _Response()

        session = mock.Mock()
        session.request.side_effect = _capture
        gateway = StripeGateway(
            secret_key="sk_test_x", webhook_secret="whsec_x", session=session
        )
        from apps.finance.providers import CheckoutRequest

        gateway.create_checkout(
            CheckoutRequest(
                reference="r",
                amount_minor=300,
                currency="EUR",
                amount_exponent=2,
                idempotency_key="k",
                success_url="https://x.invalid/s",
                failure_url="https://x.invalid/f",
                webhook_url="https://x.invalid/w",
                description="Waçla posting deposit",
            )
        )

        body = captured["data"]
        assert "adaptive_pricing" in body
        assert "enabled" in body
        # Form-encoded, so the pair arrives as adaptive_pricing[enabled]=false.
        assert "false" in body
        # And the price itself is still stated in euros.
        assert "currency" in body and "eur" in body

    def test_chargily_refuses_a_euro_charge_outright(self):
        from apps.finance.providers import CheckoutRequest

        request = CheckoutRequest(
            reference="r",
            amount_minor=3_750,
            currency="EUR",
            amount_exponent=2,
            idempotency_key="k",
            success_url="https://x.invalid/s",
            failure_url="https://x.invalid/f",
            webhook_url="https://x.invalid/w",
            description="d",
        )
        with self.assertRaises(Exception) as caught:
            ChargilyGateway(secret_key="test_sk_x").create_checkout(request)
        assert caught.exception.provider_code == "unsupported_currency"

    def test_settlement_amounts_takes_a_currency_only_from_a_rail(self):
        policy = phase3_policy()

        euro = settlement_amounts(
            payment_currency="EUR", amount_eur_cents=3_750, policy=policy
        )
        dinar = settlement_amounts(
            payment_currency="DZD", amount_eur_cents=3_750, policy=policy
        )

        # The canonical obligation is the same number in both; only the
        # settlement representation differs.
        assert euro["amount_eur_cents"] == dinar["amount_eur_cents"] == 3_750
        assert euro["payment_currency"] == "EUR"
        assert euro["fx_rate_micros"] is None
        assert dinar["payment_currency"] == "DZD"
        assert dinar["provider_amount_minor"] == convert_eur_cents(
            3_750,
            to_currency="DZD",
            rate_micros=policy.chargily.eur_dzd_rate_micros,
        )
        assert dinar["fx_rate_micros"] == policy.chargily.eur_dzd_rate_micros


@override_settings(**STRIPE_TEST, **CHARGILY_TEST)
class ProviderOptionsCarryAmountsTests(PolicyTestCase):
    """Each rail row says what that rail charges — the whole UI repair."""

    def test_a_rail_row_carries_its_own_amount_and_currency(self):
        policy = _policy(stripe_enabled=True, chargily_enabled=True)

        rows = {
            row["provider"]: row
            for row in provider_options(policy, amount_eur_cents=3_750)
        }

        stripe = rows["stripe"]
        assert stripe["settlement_currency"] == "EUR"
        assert stripe["settlement_amount_minor"] == 3_750
        assert stripe["settlement_amount_exponent"] == 2
        assert stripe["canonical_amount_eur_cents"] == 3_750
        # A euro rail has no rate and needs none.
        assert "eur_dzd_rate" not in stripe

        chargily = rows["chargily"]
        assert chargily["settlement_currency"] == "DZD"
        assert chargily["settlement_amount_exponent"] == 0
        assert chargily["canonical_amount_eur_cents"] == 3_750
        assert chargily["settlement_amount_minor"] == convert_eur_cents(
            3_750,
            to_currency="DZD",
            rate_micros=policy.chargily.eur_dzd_rate_micros,
        )
        assert chargily["eur_dzd_rate"]
        # Today's rate, not a binding one: the attempt freezes its own.
        assert chargily["rate_is_indicative"] is True

    def test_no_row_offers_a_currency_the_rail_does_not_settle_in(self):
        policy = _policy(stripe_enabled=True, chargily_enabled=True)

        for row in provider_options(policy, amount_eur_cents=3_750):
            with self.subTest(provider=row["provider"]):
                expected = {"stripe": "EUR", "chargily": "DZD", "mock": "EUR"}[
                    row["provider"]
                ]
                assert row["settlement_currency"] == expected
                # There is no list of currencies anywhere in the contract for a
                # client to render as a chooser.
                assert "currencies" not in row
                assert "settlement_currencies" not in row

    def test_the_rail_list_without_an_amount_still_names_the_currency(self):
        policy = _policy(stripe_enabled=True, chargily_enabled=True)

        rows = {row["provider"]: row for row in provider_options(policy)}

        assert rows["stripe"]["payment_currency"] == "EUR"
        assert "settlement_amount_minor" not in rows["stripe"]

    def test_a_dinar_total_under_the_provider_floor_is_unavailable_not_broken(self):
        # An *otherwise usable* rail that cannot take this particular amount.
        # The floor is the only thing wrong with it, so the floor is what it
        # reports; a rail that is also switched off says that instead.
        policy = _policy(stripe_enabled=True, chargily_enabled=True)
        policy = replace(
            policy, chargily=replace(policy.chargily, min_amount_dzd=10_000_000)
        )

        rows = {
            row["provider"]: row
            for row in provider_options(policy, amount_eur_cents=100)
        }

        assert rows["chargily"]["available"] is False
        assert rows["chargily"]["unavailable_reason"] == "amount_below_provider_minimum"
        # The euro rail is untouched by a dinar floor.
        assert rows["stripe"]["available"] is True


class ChargilyEnvironmentContractTests(TestCase):
    """A key and an API base that disagree are a stop condition, not a guess."""

    def test_the_deployed_mismatch_is_reported_as_unidentified(self):
        gateway = ChargilyGateway(
            secret_key="test_sk_deployed", api_base=LIVE_API_BASE
        )

        assert gateway.credential_mode() == MODE_UNKNOWN
        assert gateway.configuration_problem() == "chargily_environment_unidentified"

    def test_a_live_key_against_the_test_base_is_equally_refused(self):
        gateway = ChargilyGateway(
            secret_key="live_sk_deployed", api_base=TEST_API_BASE
        )

        assert gateway.credential_mode() == MODE_UNKNOWN
        assert gateway.configuration_problem() == "chargily_environment_unidentified"

    def test_agreeing_halves_and_explicit_payment_intent_are_accepted(self):
        for key, base, mode in (
            ("test_sk_x", TEST_API_BASE, "test"),
            ("live_sk_x", LIVE_API_BASE, "live"),
        ):
            with self.subTest(mode=mode), override_settings(PAYMENTS_ENVIRONMENT=mode):
                gateway = ChargilyGateway(secret_key=key, api_base=base)
                assert gateway.credential_mode() == mode
                assert gateway.configuration_problem() == ""

    def test_live_credentials_require_explicit_live_payment_intent(self):
        with override_settings(PAYMENTS_ENVIRONMENT="test"):
            gateway = ChargilyGateway(secret_key="live_sk_x", api_base=LIVE_API_BASE)
            assert gateway.credential_mode() == "live"
            assert gateway.configuration_problem() == "payment_environment_mismatch"

    def test_an_unrecognised_key_prefix_is_never_guessed_into_test(self):
        gateway = ChargilyGateway(secret_key="sk_mystery", api_base=TEST_API_BASE)

        assert gateway.credential_mode() == MODE_UNKNOWN
        assert gateway.configuration_problem() == "chargily_environment_unidentified"

    def test_an_unconfigured_rail_reports_no_configuration_problem(self):
        # "No key" is a different, earlier answer than "a key we cannot place".
        assert ChargilyGateway(secret_key="").configuration_problem() == ""


@override_settings(**CHARGILY_MISMATCHED, **STRIPE_TEST)
class MisconfiguredRailCannotTransactTests(PolicyTestCase):
    """The owner enabled Chargily while its environment was unknown."""

    def test_it_is_not_reported_as_available(self):
        policy = _policy(chargily_enabled=True, stripe_enabled=True)

        row = availability(policy, "chargily")

        assert row.enabled is True
        assert row.configured is True
        assert row.configuration_valid is False
        assert row.available is False
        assert row.unavailable_reason == "provider_configuration_invalid"

    def test_the_operator_view_separates_enabled_from_usable(self):
        policy = _policy(chargily_enabled=True)

        row = availability(policy, "chargily").as_operator_dict()

        assert row["enabled"] is True
        assert row["configured"] is True
        assert row["configuration_valid"] is False
        assert row["configuration_problem"] == "chargily_environment_unidentified"
        assert row["credential_mode"] == MODE_UNKNOWN

    def test_new_checkout_creation_is_refused_before_any_provider_call(self):
        policy = _policy(chargily_enabled=True)

        with self.assertRaises(ProviderConfigurationInvalid) as caught:
            resolve_gateway_for_checkout(policy, "chargily")

        assert caught.exception.code == "provider_configuration_invalid"
        assert caught.exception.provider_code == "chargily_environment_unidentified"

    def test_repairing_the_api_base_alone_makes_the_rail_usable(self):
        # The whole Phase 8F-C Chargily repair, in one assertion: the key was
        # never wrong, only the base URL it was being presented to.
        policy = _policy(chargily_enabled=True)

        with override_settings(CHARGILY_API_BASE=TEST_API_BASE):
            row = availability(policy, "chargily")
            gateway = resolve_gateway_for_checkout(policy, "chargily")

        assert row.available is True
        assert row.credential_mode == MODE_TEST
        assert gateway.payment_currency == "DZD"

    def test_webhooks_and_refunds_still_reach_a_misconfigured_rail(self):
        # Refusing new checkouts must not strand money already in flight.
        from apps.finance.providers import get_gateway

        gateway = get_gateway("chargily")

        assert gateway.configuration_problem()
        assert gateway.webhook_secret  # still able to verify an inbound event


class ProviderAuthFailuresAreNotGenericTests(TestCase):
    """The 401 the deployed mismatch produced must not read as 'try again'."""

    class _Response:
        def __init__(self, status_code, payload):
            self.status_code = status_code
            self._payload = payload

        def json(self):
            return self._payload

    def test_chargily_401_is_a_configuration_answer_not_a_transient_one(self):
        session = mock.Mock()
        session.request.return_value = self._Response(401, {"message": "Unauthorized"})
        gateway = ChargilyGateway(
            secret_key="test_sk_x", api_base=LIVE_API_BASE, session=session
        )

        with self.assertRaises(ProviderNotConfigured) as caught:
            gateway._request("GET", "/checkouts/abc")

        assert caught.exception.code == "provider_not_configured"

    def test_a_definite_chargily_rejection_says_the_checkout_failed(self):
        from apps.finance.providers import ProviderCheckoutRejected

        session = mock.Mock()
        session.request.return_value = self._Response(
            422, {"message": "amount too small", "code": "amount_invalid"}
        )
        gateway = ChargilyGateway(
            secret_key="test_sk_x", api_base=TEST_API_BASE, session=session
        )

        with self.assertRaises(ProviderCheckoutRejected) as caught:
            gateway._request("POST", "/checkouts", payload={})

        assert caught.exception.code == "provider_checkout_failed"
        assert caught.exception.provider_code == "amount_invalid"

    def test_stripe_401_is_a_configuration_answer_too(self):
        session = mock.Mock()
        session.request.return_value = self._Response(
            401, {"error": {"message": "Invalid API Key"}}
        )
        gateway = StripeGateway(
            secret_key="sk_test_x", webhook_secret="whsec_x", session=session
        )

        with self.assertRaises(ProviderNotConfigured) as caught:
            gateway._request("GET", "/v1/checkout/sessions/cs_x")

        assert caught.exception.code == "provider_not_configured"

    def test_no_provider_secret_appears_in_a_raised_message(self):
        session = mock.Mock()
        session.request.return_value = self._Response(401, {"message": "no"})
        secret = "test_sk_supersecretvalue"
        gateway = ChargilyGateway(
            secret_key=secret, api_base=LIVE_API_BASE, session=session
        )

        with self.assertRaises(ProviderNotConfigured) as caught:
            gateway._request("GET", "/checkouts/abc")

        assert secret not in str(caught.exception)
        assert secret not in repr(caught.exception)


@override_settings(**STRIPE_TEST, **CHARGILY_TEST, PAYOUT_PROFILES_ENABLED=True, STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"])
class CheckoutContractRefusesAClientCurrencyTests(PolicyTestCase):
    """A stale or hostile client cannot request Stripe-in-dinars."""

    def setUp(self):
        self.scenario = build_scenario(prefix="p8fc-currency")
        from .factories import ready_for_test_eur

        ready_for_test_eur(self.scenario.traveler)
        self.scenario.accept_with_balance_due()
        enable_in_active_settings(stripe_enabled=True)
        self.order = self.scenario.balance_order()
        self.client = APIClient()
        self.client.force_authenticate(self.scenario.sender)
        self.url = reverse(
            "finance-order-checkout", args=(self.order.public_reference,)
        )

    def test_a_supplied_currency_is_rejected_rather_than_ignored(self):
        for field in ("currency", "payment_currency", "amount_eur_cents", "fx_rate"):
            with self.subTest(field=field):
                response = self.client.post(
                    self.url, {"provider": "stripe", field: "DZD"}, format="json"
                )
                assert response.status_code == 400
                # DRF wraps a `validate()` ValidationError dict's values in
                # lists; the code is what matters, not the shape it arrives in.
                body = response.json()
                assert "client_supplied_amount_rejected" in str(body["code"])

    def test_the_attempt_records_the_rails_currency_not_a_requested_one(self):
        with mock.patch(
            "apps.finance.providers.stripe.StripeGateway.create_checkout"
        ) as create:
            from apps.finance.providers import CheckoutResult

            create.return_value = CheckoutResult(
                provider_session_id="cs_test_x",
                checkout_url="https://checkout.stripe.invalid/cs_test_x",
            )
            response = self.client.post(
                self.url, {"provider": "stripe"}, format="json"
            )

        assert response.status_code in (200, 201), response.json()
        body = response.json()
        assert body["payment_currency"] == "EUR"
        # And the provider was asked for euros, in the amount the server owns.
        charged = create.call_args.args[0]
        assert charged.currency == "EUR"
        assert charged.amount_minor == self.order.outstanding_eur_cents


class HostedCheckoutReturnTests(PolicyTestCase):
    """Where a provider sends the payer back after a hosted checkout.

    `_checkout_urls` has always built this URL and nothing served it, so a
    completed Stripe or Chargily checkout ended on a bare 404 — which for a
    guest payer with no app is the entire end of the payment.

    J7D replaced the page that said the same thing whatever happened with one
    that reads the order's own state. The rule these tests keep is the one that
    mattered then: the redirect is not evidence, so the query string never
    produces an outcome. The J7D suite covers every state.
    """

    def test_an_unknown_reference_is_public_and_states_no_outcome(self):
        response = self.client.get(
            f"/pay/{uuid.uuid4()}/return", {"result": "success"}
        )

        assert response.status_code == 404
        body = response.content.decode()
        assert "no longer active" in body
        for claim in (
            "Payment successful",
            "Payment complete",
            "successfully",
            "Payment failed",
            "was received",
        ):
            assert claim not in body

    def test_the_query_string_never_claims_an_outcome(self):
        reference = uuid.uuid4()
        success = self.client.get(f"/pay/{reference}/return", {"result": "success"})
        failure = self.client.get(f"/pay/{reference}/return", {"result": "failure"})
        forged = self.client.get(f"/pay/{reference}/return", {"result": "anything"})

        for response in (success, failure, forged):
            assert response.status_code == 404
            assert "Payment complete" not in response.content.decode()

    @override_settings(
        PAYOUT_PROFILES_ENABLED=True, STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"]
    )
    def test_it_discloses_nothing_about_the_parties(self):
        from apps.finance.payout_profiles import set_preference

        scenario = build_scenario(prefix="p8fc-return", reward_eur_cents=1_500)
        set_preference(
            actor=scenario.traveler,
            currency="EUR",
            enabled=True,
            country="FR",
            expected_revision=0,
        )
        scenario.accept_with_balance_due()
        order = scenario.balance_order()

        body = self.client.get(
            f"/pay/{order.public_reference}/return"
        ).content.decode()

        # No party, no deal, no request, and no outcome for an order nobody
        # has started paying.
        assert scenario.sender.email not in body
        assert scenario.traveler.email not in body
        assert "Payment complete" not in body


@override_settings(**STRIPE_TEST, **CHARGILY_TEST, PAYOUT_PROFILES_ENABLED=True)
class FrozenFxSnapshotTests(PolicyTestCase):
    """Changing the admin rate must not move an attempt that already exists."""

    def setUp(self):
        from apps.finance.payout_profiles import set_preference
        from .factories import enable_test_chargily

        enable_test_chargily()
        self.scenario = build_scenario(prefix="p8fc-fx", open_request=False)
        # The traveler chooses a payout currency before any acceptance (O-01);
        # the posting payment settled in that currency (Chargily, DZD).
        set_preference(actor=self.scenario.traveler, currency="DZD", enabled=True, expected_revision=0)
        pay_posting_in_full(
            self.scenario.delivery_request,
            provider="chargily",
            rate=phase3_policy().chargily.eur_dzd_rate_micros,
        )
        self.scenario.accept_with_balance_due()
        self.order = self.scenario.balance_order()

    def _open_chargily_attempt(self, policy):
        from apps.finance.providers import CheckoutResult
        from apps.finance.services import start_checkout

        with mock.patch(
            "apps.finance.providers.chargily.ChargilyGateway.create_checkout"
        ) as create:
            create.return_value = CheckoutResult(
                provider_session_id="chk_test_x",
                checkout_url="https://pay.chargily.invalid/chk_test_x",
            )
            session = start_checkout(
                order_id=self.order.pk,
                provider="chargily",
                actor_id=self.scenario.sender.pk,
                policy=policy,
            )
        return session.attempt, create.call_args.args[0]

    def test_the_attempt_freezes_the_rate_and_the_dinar_amount(self):
        policy = _policy(chargily_enabled=True)
        attempt, charged = self._open_chargily_attempt(policy)

        assert attempt.payment_currency == "DZD"
        assert attempt.fx_rate_micros == policy.chargily.eur_dzd_rate_micros
        assert attempt.fx_snapshot_at is not None
        assert attempt.amount_eur_cents == self.order.outstanding_eur_cents
        assert attempt.provider_amount_minor == convert_eur_cents(
            self.order.outstanding_eur_cents,
            to_currency="DZD",
            rate_micros=policy.chargily.eur_dzd_rate_micros,
        )
        # Chargily was told an amount, never a rate.
        assert charged.currency == "DZD"
        assert charged.amount_minor == attempt.provider_amount_minor

    def test_a_later_rate_change_does_not_move_the_existing_attempt(self):
        policy = _policy(chargily_enabled=True)
        attempt, _ = self._open_chargily_attempt(policy)
        original_rate = attempt.fx_rate_micros
        original_amount = attempt.provider_amount_minor

        doubled = replace(
            policy, chargily=replace(policy.chargily, eur_dzd_rate_micros=original_rate * 2)
        )
        # The preview a *new* screen would show moves...
        preview = {
            row["provider"]: row
            for row in provider_options(
                doubled, amount_eur_cents=self.order.outstanding_eur_cents
            )
        }["chargily"]
        assert preview["fx_rate_micros"] == original_rate * 2

        # ...and the attempt already created does not.
        attempt.refresh_from_db()
        assert attempt.fx_rate_micros == original_rate
        assert attempt.provider_amount_minor == original_amount
        assert attempt.amount_eur_cents == self.order.outstanding_eur_cents


@override_settings(**STRIPE_TEST, **CHARGILY_MISMATCHED)
class GuestPayerRailsTests(PolicyTestCase):
    """Guest payment keeps Stripe and never gains Chargily by accident."""

    def test_chargily_declares_it_cannot_take_a_third_party_payment(self):
        assert ChargilyGateway().supports_guest_payment is False
        assert StripeGateway().supports_guest_payment is True

    def test_the_guest_rail_list_offers_only_stripe(self):
        policy = _policy(stripe_enabled=True, chargily_enabled=True)

        rows = [
            row
            for row in provider_options(
                policy, amount_eur_cents=3_750, guest_only=True
            )
            # The mock rail is a local fixture; production refuses to boot with
            # it and it is never a real guest option.
            if row["provider"] != "mock"
        ]

        assert [row["provider"] for row in rows] == ["stripe"]
        assert rows[0]["settlement_currency"] == "EUR"
        assert rows[0]["settlement_amount_minor"] == 3_750

    def test_a_guest_checkout_on_chargily_is_refused(self):
        policy = _policy(stripe_enabled=True, chargily_enabled=True)

        with override_settings(CHARGILY_API_BASE=TEST_API_BASE):
            with self.assertRaises(Exception) as caught:
                resolve_gateway_for_checkout(policy, "chargily", guest=True)

        assert caught.exception.code == "provider_disabled"

@override_settings(
    **STRIPE_TEST, **CHARGILY_TEST, PAYOUT_PROFILES_ENABLED=True,
    STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"],
)
class TravelerCurrencyTests(PolicyTestCase):
    DZD_RATE = 260_123_456

    def setUp(self):
        from apps.finance.payout_profiles import set_preference

        enable_in_active_settings(stripe_enabled=True, chargily_enabled=True, new_checkouts=True)
        version = get_active_business_settings()
        policy = deepcopy(version.policy)
        policy["payments"]["chargily"]["eur_dzd_rate_micros"] = self.DZD_RATE
        BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)
        self.world = build_scenario(
            prefix="c1", open_request=False, reward_eur_cents=5_500
        )
        # The traveler chooses a payout currency before any acceptance (O-01).
        self.dzd = set_preference(
            actor=self.world.traveler, currency="DZD", enabled=True, expected_revision=0,
        )
        self.posting = pay_posting_in_full(
            self.world.delivery_request, provider="chargily", rate=self.DZD_RATE
        )
        self.posting_capture = self.posting.attempts.get(
            status="succeeded"
        )
        self.world.accept_with_balance_due()
        self.order = self.world.balance_order()
        self.owner = APIClient()
        self.owner.force_authenticate(self.world.sender)
        self.detail = reverse("finance-order-detail", args=[self.order.public_reference])
        self.checkout = reverse("finance-order-checkout", args=[self.order.public_reference])

    def test_dzd_only_screen_and_direct_checkout_agree(self):
        with mock.patch.object(StripeGateway, "create_checkout", side_effect=AssertionError("Ineligible Stripe checkout")) as create:
            response = self.owner.post(self.checkout, {"provider": "stripe"}, format="json")
        assert response.status_code == 409, response.data
        assert response.data["code"] == "payment_currency_not_accepted"
        create.assert_not_called()
        assert not self.order.attempts.exists()
        detail = self.owner.get(self.detail).data
        deal = self.owner.get(reverse("finance-deal-payment", args=[self.world.deal.pk])).data
        for payload in (detail, deal["order"]):
            assert [row["provider"] for row in payload["providers"]] == ["chargily"]
            assert payload["chargily_quote"]["payment_amount_dzd"] == payload["providers"][0][
                "settlement_amount_minor"
            ]

    @override_settings(PAYOUT_PROFILES_ENABLED=False)
    def test_profiles_off_pauses_deal_payment(self):
        detail = self.owner.get(self.detail).data
        assert detail["providers"] == []
        assert detail["payment_options_reason"] == "payout_profiles_disabled"
        assert "chargily_quote" not in detail
        with mock.patch.object(ChargilyGateway, "create_checkout") as create:
            response = self.owner.post(self.checkout, {"provider": "chargily"}, format="json")
        assert response.status_code == 409, response.data
        assert response.data["code"] == "payout_profiles_disabled"
        create.assert_not_called()

    def test_stale_capture_is_refunded_on_its_rail_once(self):
        from apps.deals.models import Deal
        from apps.finance.models import PaymentAttempt, PaymentRefund, Payout
        from apps.finance.services import reconcile_attempt

        amount = self.order.outstanding_eur_cents
        attempt = PaymentAttempt.objects.create(
            order=self.order, provider="stripe", provider_mode="test",
            amount_eur_cents=amount, payment_currency="EUR",
            provider_amount_minor=amount, provider_amount_exponent=2,
            idempotency_key="c1-old-eur", status="checkout_pending",
        )
        event = dict(
            attempt_id=attempt.pk, outcome="succeeded", provider_payment_id="pi_c1",
            provider_amount_minor=amount, provider_currency="EUR",
        )
        assert reconcile_attempt(**event) == "unapplied_payment_refunded"
        assert reconcile_attempt(**event) == "already_succeeded"
        attempt.refresh_from_db()
        self.world.deal.refresh_from_db()
        self.order.refresh_from_db()
        assert attempt.is_unapplied
        assert self.world.deal.status == Deal.Status.PAYMENT_REQUIRED
        assert self.order.outstanding_eur_cents == amount
        assert PaymentRefund.objects.filter(
            attempt=attempt, amount_eur_cents=amount, reason="unapplied_payment",
        ).count() == 1
        assert not Payout.objects.filter(deal=self.world.deal).exists()


    def test_dzd_is_hidden_as_a_new_preference_when_the_rail_is_off(self):
        enable_in_active_settings(chargily_enabled=False)
        member = APIClient()
        member.force_authenticate(self.world.traveler)
        url = reverse("payout-methods")
        read = member.get(url)
        assert read.status_code == 200
        assert "dzd_only" not in read.data["setup"]["preference_options"]
        assert "both" not in read.data["setup"]["preference_options"]
        assert read.data["dzd"]["selectable"] is False
        denied = member.post(url, {
            "currency": "DZD", "enabled": True,
            "expected_revision": self.dzd.revision, "consent_policy": "payout_profile_v1",
        }, format="json")
        assert denied.status_code == 409, denied.data
        assert denied.data["code"] == "payout_dzd_unavailable"
        self.dzd.refresh_from_db()
        assert self.dzd.enabled

    def test_mobile_preference_patch_refuses_dzd_when_the_rail_is_off(self):
        from apps.finance.models import TravelerPayoutMethod

        enable_in_active_settings(chargily_enabled=False)
        member = APIClient()
        member.force_authenticate(self.world.traveler)
        url = reverse("payout-methods")
        read = member.get(url)
        assert read.status_code == 200
        assert read.data["dzd"]["supported"] is False
        revisions = read.data["revisions"]
        for preference in ("dzd_only", "both"):
            denied = member.patch(url, {
                "preference": preference,
                "eur_revision": revisions["EUR"],
                "dzd_revision": revisions["DZD"],
                "country": "FR",
                "consent_policy": "payout_profile_v1",
            }, format="json")
            assert denied.status_code == 409, denied.data
            assert denied.data["code"] == "payout_dzd_unavailable"
        self.dzd.refresh_from_db()
        assert self.dzd.enabled and self.dzd.revision == revisions["DZD"]
        assert not TravelerPayoutMethod.objects.filter(
            traveler=self.world.traveler, currency="EUR"
        ).exists()


    def test_existing_guest_link_hides_unaccepted_rail_and_remains_revocable(self):
        from apps.finance.payout_profiles import set_preference

        scenario = build_scenario(
            prefix="c1-guest", open_request=False, reward_eur_cents=1_500
        )
        set_preference(
            actor=scenario.traveler, currency="DZD", enabled=True,
            expected_revision=0,
        )
        eur = set_preference(
            actor=scenario.traveler, currency="EUR", enabled=True,
            expected_revision=0, country="FR",
        )
        pay_posting_in_full(scenario.delivery_request)
        scenario.accept_with_balance_due()
        order = scenario.balance_order()
        owner = APIClient()
        owner.force_authenticate(scenario.sender)
        link_url = reverse("finance-order-guest-link", args=[order.public_reference])
        issued = owner.post(link_url, {}, format="json")
        assert issued.status_code == 201, issued.data
        token = issued.data["token"]
        browser = APIClient()
        page = f"/pay/guest/{token}"
        assert browser.get(page).status_code == 200
        set_preference(
            actor=scenario.traveler, currency="EUR", enabled=False,
            expected_revision=eur.revision,
        )

        old_api = browser.get(reverse("finance-guest-payment", args=[token]))
        shared_json = browser.get(page + "?format=json")
        assert old_api.json() == shared_json.json()
        assert shared_json.json()["providers"] == []
        assert shared_json.json()["payment_options_reason"] == "payment_unavailable"
        assert set(shared_json.json()) == {
            "amount_eur_cents", "currency", "purpose", "description", "expires_at",
            "receipt_email_required", "providers", "checkout_state", "payment_options_reason",
        }
        for lang, title, action in (
            ("en", "Payment is unavailable for this link", "Check again"),
            ("fr", "Le paiement n’est pas disponible via ce lien", "Vérifier à nouveau"),
            ("ar", "الدفع غير متاح عبر هذا الرابط", "تحقّق مرة أخرى"),
        ):
            unavailable = browser.get(page, {"lang": lang})
            assert unavailable.status_code == 503
            html = unavailable.content.decode()
            assert title in html and action in html
            assert 'name="provider"' not in html
            assert unavailable["Referrer-Policy"] == "no-referrer"
        with mock.patch.object(StripeGateway, "create_checkout") as create:
            denied = browser.post(
                reverse("finance-guest-checkout", args=[token]), {"accept_terms": "1", "provider": "stripe"},
                format="json",
            )
        assert denied.status_code == 409
        assert denied.data["code"] == "payment_currency_not_accepted"
        create.assert_not_called()
        assert owner.get(link_url).data["can_create"] is False
        assert owner.post(link_url, {}, format="json").status_code == 409
        assert owner.post(
            reverse("finance-order-guest-link-revoke", args=[order.public_reference]),
            {}, format="json",
        ).data["revoked"] == 1
        assert browser.get(page).status_code == 404

    def test_bad_frozen_resume_does_not_hide_an_eligible_fresh_rail(self):
        from .factories import pending_test_capture

        attempt = pending_test_capture(self.order, provider="chargily")
        attempt.provider_amount_exponent = 2
        attempt.payer = self.world.sender
        attempt.checkout_url = "https://pay.chargily.invalid/old"
        attempt.provider_session_id = "chk_bad_frozen_resume"
        attempt.save(update_fields=[
            "provider_amount_exponent", "payer", "checkout_url", "provider_session_id",
        ])
        with mock.patch.object(ChargilyGateway, "create_checkout") as create:
            detail = self.owner.get(self.detail).data
        create.assert_not_called()
        assert [row["provider"] for row in detail["providers"]] == ["chargily"]
        assert detail["resume_provider"] is None
        assert attempt.checkout_url not in str(detail)

    def test_hosted_checkout_is_kept_for_closure_if_preference_changes_during_open(self):
        from apps.finance.payout_profiles import set_preference
        from apps.finance.providers import CheckoutResult

        def preference_changes(request):
            set_preference(
                actor=self.world.traveler, currency="DZD", enabled=False,
                expected_revision=self.dzd.revision,
            )
            return CheckoutResult(
                provider_session_id="chk_c1_superseded",
                checkout_url="https://pay.chargily.invalid/c1-superseded",
            )

        with mock.patch.object(ChargilyGateway, "create_checkout", side_effect=preference_changes) as create:
            result = self.owner.post(self.checkout, {"provider": "chargily"}, format="json")
        create.assert_called_once()
        assert result.status_code == 409
        assert result.data["code"] == "payout_preference_required"
        attempt = self.order.attempts.get()
        assert attempt.provider_session_id == "chk_c1_superseded"
        assert attempt.close_requested_at is not None
        assert self.owner.get(self.detail).data["resume_provider"] is None

    def test_captured_rate_survives_dzd_intake_shutdown_and_preference_changes(self):
        from apps.finance.models import Payout
        from apps.finance.payout_profiles import set_preference
        from apps.finance.payout_snapshots import create_snapshot
        from .factories import pending_test_capture, reconcile_test_capture

        attempt = pending_test_capture(
            self.order, provider="chargily", rate=self.DZD_RATE
        )
        enable_in_active_settings(chargily_enabled=False, new_checkouts=False)
        assert reconcile_test_capture(attempt) == "applied"
        payout = Payout.objects.get(deal=self.world.deal)
        assert payout.payout_currency == "DZD"
        assert payout.funding_attempt_id == attempt.pk
        assert payout.fx_source_attempt_id == self.posting_capture.pk
        assert payout.fx_rate_micros == self.DZD_RATE
        # No bonus now: the 5500-cent reward is 14307 dinars at this rate.
        assert payout.payout_amount_minor == 14307
        set_preference(
            actor=self.world.traveler, currency="DZD", enabled=False,
            expected_revision=self.dzd.revision,
        )
        assert reconcile_test_capture(attempt) == "already_succeeded"
        assert create_snapshot(
            deal_id=self.world.deal.pk, traveler_id=self.world.traveler.pk, amount_eur_cents=6000,
        ).pk == payout.pk
        payout.refresh_from_db()
        assert payout.payout_currency == "DZD"
        assert payout.fx_rate_micros == 260123456
        assert payout.payout_amount_minor == 14307


    def test_verified_capture_during_refund_is_returned_without_funding(self):
        from apps.finance.models import PaymentRefund, Payout
        from apps.finance.services import request_refund
        from .factories import pending_test_capture, reconcile_test_capture

        first = pending_test_capture(
            self.order, provider="chargily", rate=self.DZD_RATE
        )
        first.amount_eur_cents = 500
        first.provider_amount_minor = 1301
        first.save(update_fields=["amount_eur_cents", "provider_amount_minor"])
        assert reconcile_test_capture(first) == "applied"
        self.order.refresh_from_db()
        later = pending_test_capture(
            self.order, provider="chargily", rate=self.DZD_RATE
        )
        request_refund(
            order_id=self.order.pk, attempt_id=first.pk, amount_eur_cents=500,
            reason=PaymentRefund.Reason.ADMIN, requested_by_id=self.world.admin.pk,
        )

        assert reconcile_test_capture(later) == "unapplied_payment_refunded"
        later.refresh_from_db()
        assert later.is_unapplied
        refund = later.refunds.get()
        assert refund.provider == "chargily"
        assert refund.amount_eur_cents == later.amount_eur_cents
        assert not Payout.objects.filter(deal=self.world.deal).exists()
