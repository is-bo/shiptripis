"""Chargily: EUR stays canonical, DZD is a settlement representation.

The load-bearing property here is immutability. A Chargily attempt snapshots
the EUR amount, the DZD amount and the exact rate at the moment of checkout.
Changing the admin rate afterwards must be invisible to that payment forever —
its reconciliation, its refund and its reporting all read its own row.

The second property is that disabling Chargily stops *new* checkouts without
stranding money already in flight.
"""

from __future__ import annotations

import hashlib
import hmac
import json
from copy import deepcopy
from datetime import UTC, datetime, timedelta

from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.finance.mode_safety import event_mode_allowed
from apps.finance.models import PaymentOrder
from apps.finance.money import convert_eur_cents, format_rate
from apps.finance.policy import Phase3Policy
from apps.finance.providers import (
    NewCheckoutsDisabled,
    ProviderDisabled,
    resolve_gateway_for_checkout,
)
from apps.finance.providers.base import (
    CHECKOUT_CLOSED,
    CHECKOUT_COLLECTED,
    CheckoutRequest,
    ProviderError,
    ProviderUnavailable,
    ProviderNotConfigured,
    ProviderSignatureError,
    RefundRequest,
)
from apps.finance.providers.chargily import (
    CHECKOUT_LIFETIME,
    TEST_API_BASE,
    ChargilyGateway,
    verify_chargily_signature,
)
from apps.finance.services import chargily_display, start_checkout

from .factories import build_scenario, enable_test_chargily, pending_test_capture, reconcile_test_capture
from .test_stripe import _FakeResponse, _FakeSession

SECRET = "test_sk_chargily_secret"


def chargily_signature(body: bytes, *, secret: str = SECRET) -> str:
    return hmac.new(secret.encode("utf-8"), body, hashlib.sha256).hexdigest()


def _gateway(responses=None) -> ChargilyGateway:
    return ChargilyGateway(
        secret_key=SECRET,
        webhook_secret=SECRET,
        api_base="https://pay.chargily.test/test/api/v2",
        session=_FakeSession(responses or []),
    )


class ChargilySignatureTests(TestCase):
    body = b'{"id":"evt_1","type":"checkout.paid"}'

    def test_a_correct_signature_passes(self):
        verify_chargily_signature(
            raw_body=self.body,
            signature_header=chargily_signature(self.body),
            secret=SECRET,
        )

    def test_a_tampered_body_is_rejected(self):
        with self.assertRaises(ProviderSignatureError):
            verify_chargily_signature(
                raw_body=self.body + b" ",
                signature_header=chargily_signature(self.body),
                secret=SECRET,
            )

    def test_the_wrong_secret_is_rejected(self):
        with self.assertRaises(ProviderSignatureError):
            verify_chargily_signature(
                raw_body=self.body,
                signature_header=chargily_signature(self.body, secret="other"),
                secret=SECRET,
            )

    def test_a_missing_signature_is_rejected(self):
        with self.assertRaises(ProviderSignatureError):
            verify_chargily_signature(
                raw_body=self.body, signature_header="", secret=SECRET
            )

    def test_a_non_ascii_signature_is_a_signature_failure_not_a_crash(self):
        with self.assertRaises(ProviderSignatureError):
            verify_chargily_signature(
                raw_body=self.body,
                signature_header="café",
                secret=SECRET,
            )

    def test_a_non_hex_signature_is_refused(self):
        for bogus in ("!!!", "zz" * 32, "a" * 300):
            with self.assertRaises(ProviderSignatureError):
                verify_chargily_signature(
                    raw_body=self.body, signature_header=bogus, secret=SECRET
                )

    def test_an_unconfigured_secret_refuses_rather_than_accepts(self):
        with self.assertRaises(ProviderNotConfigured):
            verify_chargily_signature(
                raw_body=self.body,
                signature_header=chargily_signature(self.body),
                secret="",
            )


class ChargilyCheckoutTests(TestCase):
    def _request(self, **overrides) -> CheckoutRequest:
        base = {
            "reference": "ref-9",
            "amount_minor": 9_375,
            "currency": "DZD",
            "amount_exponent": 0,
            "idempotency_key": "shiptrip-order-9-x",
            "success_url": "https://shiptrip.test/ok",
            "failure_url": "https://shiptrip.test/no",
            "webhook_url": "https://shiptrip.test/api/payments/webhooks/chargily",
            "description": "Waçla delivery payment",
            "metadata": {"order_reference": "ref-9"},
        }
        base.update(overrides)
        return CheckoutRequest(**base)

    def test_the_checkout_charges_exactly_the_amount_the_server_computed(self):
        gateway = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "01checkout",
                        "checkout_url": "https://pay.chargily.test/01checkout",
                        "status": "pending",
                    },
                )
            ]
        )

        result = gateway.create_checkout(self._request())

        call = gateway._session.calls[0]
        payload = json.loads(call["data"])
        assert call["url"].endswith("/checkouts")
        assert call["headers"]["Authorization"] == f"Bearer {SECRET}"
        assert payload["amount"] == 9_375
        assert payload["currency"] == "dzd"
        assert payload["success_url"] == "https://shiptrip.test/ok"
        assert payload["webhook_endpoint"].endswith("/webhooks/chargily")
        assert payload["metadata"] == [{"reference": "ref-9"}]
        assert result.provider_session_id == "01checkout"

    def test_an_http_checkout_url_is_handed_out_over_https(self):
        gateway = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "01checkout",
                        "checkout_url": (
                            "http://pay.chargily.dz/test/checkouts/01checkout/pay"
                        ),
                        "status": "pending",
                    },
                )
            ]
        )

        result = gateway.create_checkout(self._request())

        assert result.checkout_url == (
            "https://pay.chargily.dz/test/checkouts/01checkout/pay"
        )

    def test_a_checkout_url_that_is_not_https_or_has_no_host_is_refused(self):
        for url in (
            "javascript:alert(1)",
            "ftp://pay.chargily.dz/x",
            "https:///no-host",
        ):
            with self.subTest(url), self.assertRaises(ProviderError):
                _gateway(
                    [
                        _FakeResponse(
                            200,
                            {
                                "id": "01checkout",
                                "checkout_url": url,
                                "status": "pending",
                            },
                        )
                    ]
                ).create_checkout(self._request())

    def test_a_checkout_states_when_chargily_stops_it_collecting(self):
        """Chargily expires a checkout 30 minutes after it created it, and
        says so only in its documentation: the adapter states it, so nothing
        offers a checkout its provider has already ended (G1, sixth pass)."""

        created = 1_800_000_000
        gateway = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "01checkout",
                        "checkout_url": "https://pay.chargily.test/01checkout",
                        "status": "pending",
                        "created_at": created,
                    },
                )
            ]
        )

        result = gateway.create_checkout(self._request())

        assert CHECKOUT_LIFETIME == timedelta(minutes=30)
        assert result.expires_at == datetime.fromtimestamp(created, UTC) + timedelta(
            minutes=30
        )

    def test_a_checkout_without_its_creation_time_ends_no_later_than_stated(self):
        gateway = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "01checkout",
                        "checkout_url": "https://pay.chargily.test/01checkout",
                        "status": "pending",
                    },
                )
            ]
        )
        before = timezone.now()

        result = gateway.create_checkout(self._request())

        assert before + CHECKOUT_LIFETIME <= result.expires_at
        assert result.expires_at <= timezone.now() + CHECKOUT_LIFETIME

    def test_a_eur_checkout_is_refused_rather_than_converted_by_the_adapter(self):
        with self.assertRaises(ProviderError):
            _gateway().create_checkout(self._request(currency="EUR"))

    def test_refunds_are_refused_rather_than_faked(self):
        """Chargily Pay v2 has no refund API; pretending otherwise would lie."""

        from apps.finance.providers.base import RefundNotSupported

        with self.assertRaises(RefundNotSupported) as caught:
            _gateway().refund(
                RefundRequest(
                    provider_payment_id="01checkout",
                    provider_session_id="01checkout",
                    amount_minor=9_375,
                    currency="DZD",
                    idempotency_key="k",
                )
            )

        # A distinct type, not a string the caller has to match on.
        assert caught.exception.code == "refund_not_supported"
        assert isinstance(caught.exception, ProviderError)

    def test_a_paid_event_is_a_success_and_carries_our_reference(self):
        body = json.dumps(
            {
                "id": "evt_paid",
                "type": "checkout.paid",
                "data": {
                    "id": "01checkout",
                    "status": "paid",
                    "amount": 9_375,
                    "currency": "dzd",
                    "metadata": [{"reference": "ref-9"}],
                },
            },
            separators=(",", ":"),
        ).encode("utf-8")

        event = _gateway().parse_webhook(
            raw_body=body, headers={"signature": chargily_signature(body)}
        )

        assert event.outcome == "succeeded"
        assert event.provider_session_id == "01checkout"
        assert event.amount_minor == 9_375
        assert event.currency == "DZD"
        assert event.reference == "ref-9"

    @override_settings(SHIPTRIP_ENVIRONMENT="production", PAYMENTS_ENVIRONMENT="test")
    def test_the_published_webhook_shape_passes_the_mode_check_and_keeps_no_url(self):
        """Chargily writes `livemode` as the string "false" at the top of an
        event and as a boolean on its checkout, and puts the checkout's
        hosted URL in it (G1, sixth pass). Once its signature is verified the
        mode reads as a boolean, so enforced mode checks pass a test event and
        refuse a live one, and the URL, which lets whoever holds it pay, is
        not kept."""

        def published(livemode: str) -> bytes:
            return json.dumps(
                {
                    "id": "01event",
                    "entity": "event",
                    "livemode": livemode,
                    "type": "checkout.paid",
                    "data": {
                        "id": "01checkout",
                        "entity": "checkout",
                        "livemode": livemode == "true",
                        "status": "paid",
                        "amount": 9_375,
                        "currency": "dzd",
                        "metadata": [{"reference": "ref-9"}],
                        "url": "https://pay.chargily.test/checkouts/01checkout/pay",
                        "checkout_url": "https://pay.chargily.test/01checkout",
                    },
                },
                separators=(",", ":"),
            ).encode("utf-8")

        test_event = _gateway().parse_webhook(
            raw_body=published("false"),
            headers={"signature": chargily_signature(published("false"))},
        )
        live_event = _gateway().parse_webhook(
            raw_body=published("true"),
            headers={"signature": chargily_signature(published("true"))},
        )

        assert test_event.payload["livemode"] is False
        assert test_event.payload["data"]["livemode"] is False
        assert event_mode_allowed(test_event.payload) is True
        assert event_mode_allowed(live_event.payload) is False
        stored = json.dumps(test_event.payload)
        assert "pay.chargily.test" not in stored
        assert test_event.outcome == "succeeded"

    def test_a_livemode_that_is_neither_true_nor_false_is_left_to_be_refused(self):
        body = json.dumps(
            {
                "id": "01event",
                "livemode": "maybe",
                "type": "checkout.paid",
                "data": {"id": "01checkout", "status": "paid"},
            },
            separators=(",", ":"),
        ).encode("utf-8")

        event = _gateway().parse_webhook(
            raw_body=body, headers={"signature": chargily_signature(body)}
        )

        assert event.payload["livemode"] == "maybe"
        with override_settings(SHIPTRIP_ENVIRONMENT="production"):
            assert event_mode_allowed(event.payload) is False

    def test_only_the_exact_mode_literals_are_read(self):
        """Chargily writes "true" or "false". Another case or padding is not
        one of them, so it is left for the strict mode check to refuse (G1,
        seventh pass)."""

        for written in (" FALSE ", "False", "TRUE", "true "):
            with self.subTest(written=written):
                body = json.dumps(
                    {
                        "id": "01event",
                        "livemode": written,
                        "type": "checkout.paid",
                        "data": {"id": "01checkout", "status": "paid"},
                    },
                    separators=(",", ":"),
                ).encode("utf-8")

                event = _gateway().parse_webhook(
                    raw_body=body, headers={"signature": chargily_signature(body)}
                )

                assert event.payload["livemode"] == written
                with override_settings(SHIPTRIP_ENVIRONMENT="production"):
                    assert event_mode_allowed(event.payload) is False

    def test_a_checkout_chargily_is_settling_is_reported_as_settling(self):
        """`processing`: the payer submitted and Chargily is settling it, so a
        payment is being made through the checkout (G1, seventh pass)."""

        gateway = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "01checkout",
                        "status": "processing",
                        "amount": 6_250,
                        "currency": "dzd",
                        "livemode": False,
                    },
                )
            ]
        )

        snapshot = gateway.fetch_attempt(
            provider_session_id="01checkout", provider_payment_id=""
        )

        assert snapshot.outcome == "processing"
        assert snapshot.raw["livemode"] is False

    def test_a_paid_label_over_an_unpaid_object_is_not_trusted(self):
        body = json.dumps(
            {
                "id": "evt_lying",
                "type": "checkout.paid",
                "data": {"id": "01checkout", "status": "pending"},
            },
            separators=(",", ":"),
        ).encode("utf-8")

        event = _gateway().parse_webhook(
            raw_body=body, headers={"signature": chargily_signature(body)}
        )

        assert event.outcome == "ignored"

    def test_failure_cancellation_and_expiry_map_to_distinct_outcomes(self):
        for event_type, expected in (
            ("checkout.failed", "failed"),
            ("checkout.canceled", "cancelled"),
            ("checkout.expired", "expired"),
        ):
            body = json.dumps(
                {"id": f"evt_{event_type}", "type": event_type, "data": {"id": "c1"}},
                separators=(",", ":"),
            ).encode("utf-8")

            event = _gateway().parse_webhook(
                raw_body=body, headers={"signature": chargily_signature(body)}
            )

            assert event.outcome == expected, event_type


class ChargilyCloseCheckoutTests(TestCase):
    """G1: a checkout is reported closed only once Chargily says it is."""

    URL = "https://pay.chargily.test/test/api/v2/checkouts/01checkout"

    def test_a_pending_checkout_is_expired(self):
        # Chargily answers success only once it expired the checkout.
        gateway = _gateway([_FakeResponse(200, {"id": "01checkout", "status": "pending"})])

        assert gateway.close_checkout(provider_session_id="01checkout") == CHECKOUT_CLOSED

        [call] = gateway._session.calls
        assert (call["method"], call["url"]) == ("POST", f"{self.URL}/expire")
        assert call["headers"]["Authorization"] == f"Bearer {SECRET}"

    def test_a_refused_expiry_is_answered_by_reading_the_checkout(self):
        cases = (
            # Ended before this call: the provider's own outcome, not "closed here".
            (400, "expired", "expired"),
            (403, "failed", "failed"),
            (403, "canceled", "cancelled"),
            (403, "paid", CHECKOUT_COLLECTED),
            (403, "processing", CHECKOUT_COLLECTED),
        )
        for refusal, status, outcome in cases:
            with self.subTest(status):
                gateway = _gateway(
                    [
                        _FakeResponse(refusal, {"message": "refused"}),
                        _FakeResponse(200, {"id": "01checkout", "status": status}),
                    ]
                )

                assert gateway.close_checkout(provider_session_id="01checkout") == outcome

                read = gateway._session.calls[1]
                assert (read["method"], read["url"]) == ("GET", self.URL)

    def test_a_checkout_still_pending_is_not_reported_closed(self):
        gateway = _gateway(
            [
                _FakeResponse(403, {"message": "refused"}),
                _FakeResponse(200, {"id": "01checkout", "status": "pending"}),
            ]
        )

        with self.assertRaises(ProviderError) as caught:
            gateway.close_checkout(provider_session_id="01checkout")

        assert not isinstance(caught.exception, ProviderUnavailable)

    def test_an_outage_is_retryable_and_reads_nothing(self):
        gateway = _gateway([_FakeResponse(503, {"message": "down"})])

        with self.assertRaises(ProviderUnavailable):
            gateway.close_checkout(provider_session_id="01checkout")

        assert len(gateway._session.calls) == 1


@override_settings(PAYOUT_PROFILES_ENABLED=True)
class ChargilyFxSnapshotTests(TestCase):
    """The rate an attempt used is frozen on that attempt, forever."""

    def setUp(self):
        settings_version = get_active_business_settings()
        policy = deepcopy(settings_version.policy)
        policy["payments"]["providers"]["mock_enabled"] = True
        BusinessSettingsVersion.objects.filter(pk=settings_version.pk).update(
            policy=policy
        )
        enable_test_chargily()
        self.scenario = build_scenario(prefix="fx")
        # The traveler chooses a payout currency before any acceptance (O-01).
        self.select_dzd(self.scenario)
        self.scenario.accept(reward_eur_cents=3_200)
        self.order = self.scenario.balance_order()

    def select_dzd(self, scenario):
        from apps.finance.payout_profiles import set_preference

        set_preference(actor=scenario.traveler, currency="DZD", enabled=True, expected_revision=0)

    def _policy_at_rate(self, rate_micros: int) -> Phase3Policy:
        settings_version = get_active_business_settings()
        policy = deepcopy(settings_version.policy)
        policy["payments"]["chargily"]["eur_dzd_rate_micros"] = rate_micros
        settings_version.policy = policy
        return Phase3Policy.from_settings(settings_version)

    def test_the_display_figures_are_all_server_calculated(self):
        display = chargily_display(
            amount_eur_cents=6_250, policy=self._policy_at_rate(150_000_000)
        )

        assert display["canonical_currency"] == "EUR"
        assert display["canonical_amount_eur_cents"] == 6_250
        assert display["payment_currency"] == "DZD"
        assert display["payment_amount_dzd"] == 9_375
        assert display["eur_dzd_rate"] == "150"

    def test_an_attempt_snapshots_the_eur_amount_dzd_amount_and_rate(self):
        gateway_responses = [
            _FakeResponse(
                200,
                {
                    "id": "chk_A",
                    "checkout_url": "https://pay.chargily.test/chk_A",
                    "status": "pending",
                },
            )
        ]
        attempt = self._checkout(150_000_000, gateway_responses)

        expected_dzd = convert_eur_cents(
            self.order.outstanding_eur_cents,
            to_currency="DZD",
            rate_micros=150_000_000,
        )
        assert attempt.payment_currency == "DZD"
        assert attempt.amount_eur_cents == self.order.outstanding_eur_cents
        assert attempt.provider_amount_minor == expected_dzd
        assert attempt.provider_amount_exponent == 0
        assert attempt.fx_rate_micros == 150_000_000
        assert attempt.fx_settings_version_id is not None
        assert attempt.fx_snapshot_at is not None
        assert "eur_dzd_rate_micros" in attempt.fx_source

    def test_changing_the_admin_rate_does_not_change_an_existing_payment(self):
        """Payment A at rate X; admin moves to Y; A still reads X."""

        first = self._checkout(
            150_000_000,
            [
                _FakeResponse(
                    200,
                    {
                        "id": "chk_A",
                        "checkout_url": "https://pay.chargily.test/chk_A",
                        "status": "pending",
                    },
                )
            ],
        )
        first_rate = first.fx_rate_micros
        first_amount = first.provider_amount_minor

        # An operator publishes a new rate.
        settings_version = get_active_business_settings()
        policy = deepcopy(settings_version.policy)
        policy["payments"]["chargily"]["eur_dzd_rate_micros"] = 200_000_000
        BusinessSettingsVersion.objects.filter(pk=settings_version.pk).update(
            policy=policy
        )

        first.refresh_from_db()
        assert first.fx_rate_micros == first_rate == 150_000_000
        assert first.provider_amount_minor == first_amount

        # A new attempt on a fresh order picks up the new rate.
        other = build_scenario(prefix="fx-second")
        self.select_dzd(other)
        other.accept(reward_eur_cents=3_200)
        second = self._checkout(
            200_000_000,
            [
                _FakeResponse(
                    200,
                    {
                        "id": "chk_B",
                        "checkout_url": "https://pay.chargily.test/chk_B",
                        "status": "pending",
                    },
                )
            ],
            order=other.balance_order(),
        )

        assert second.fx_rate_micros == 200_000_000
        assert second.provider_amount_minor > first_amount
        first.refresh_from_db()
        assert first.fx_rate_micros == 150_000_000

    def test_a_refund_uses_the_attempts_own_rate_not_todays(self):
        from apps.finance.services import _refund_provider_amount
        from apps.finance.models import PaymentRefund

        attempt = self._checkout(
            150_000_000,
            [
                _FakeResponse(
                    200,
                    {
                        "id": "chk_C",
                        "checkout_url": "https://pay.chargily.test/chk_C",
                        "status": "pending",
                    },
                )
            ],
        )
        refund = PaymentRefund(
            order=self.order,
            attempt=attempt,
            amount_eur_cents=attempt.amount_eur_cents,
            provider="chargily",
            idempotency_key="k",
            reason=PaymentRefund.Reason.ADMIN,
        )

        # A full refund returns exactly the dinars that were charged.
        assert _refund_provider_amount(refund, attempt) == attempt.provider_amount_minor

        # A partial refund converts at the attempt's frozen rate, not today's.
        refund.amount_eur_cents = attempt.amount_eur_cents // 2
        assert _refund_provider_amount(refund, attempt) == convert_eur_cents(
            refund.amount_eur_cents, to_currency="DZD", rate_micros=150_000_000
        )

    def _checkout(self, rate_micros, responses, order: PaymentOrder | None = None):
        from unittest.mock import patch

        order = order or self.order
        gateway = ChargilyGateway(
            secret_key=SECRET,
            webhook_secret=SECRET,
            api_base=TEST_API_BASE,
            session=_FakeSession(responses),
        )
        with patch(
            "apps.finance.services.resolve_gateway_for_checkout", return_value=gateway
        ):
            session = start_checkout(
                order_id=order.pk,
                provider="chargily",
                actor_id=order.owner_id,
                policy=self._policy_at_rate(rate_micros),
            )
        return session.attempt


class ChargilyAvailabilityTests(TestCase):
    """Disabling Chargily must not strand money already in flight."""

    def setUp(self):
        self.settings_version = get_active_business_settings()

    def _policy(self, mutate) -> Phase3Policy:
        settings_version = get_active_business_settings()
        policy = deepcopy(settings_version.policy)
        policy["payments"]["providers"]["chargily_enabled"] = True
        policy["payments"]["chargily"]["new_checkouts_enabled"] = True
        mutate(policy)
        settings_version.policy = policy
        return Phase3Policy.from_settings(settings_version)

    def test_disabling_new_checkouts_refuses_a_new_checkout(self):
        policy = self._policy(
            lambda p: p["payments"]["chargily"].__setitem__(
                "new_checkouts_enabled", False
            )
        )

        with self.assertRaises(NewCheckoutsDisabled):
            resolve_gateway_for_checkout(policy, "chargily")

    def test_disabling_the_provider_entirely_refuses_a_new_checkout(self):
        policy = self._policy(
            lambda p: p["payments"]["providers"].__setitem__("chargily_enabled", False)
        )

        with self.assertRaises(ProviderDisabled):
            resolve_gateway_for_checkout(policy, "chargily")

    def test_webhook_processing_never_consults_business_availability(self):
        """A disabled provider still reconciles money that already exists."""

        from apps.finance.providers import get_gateway

        # `get_gateway` is what the webhook path uses; it takes no policy at all.
        gateway = get_gateway("chargily")
        assert gateway.name == "chargily"

        body = json.dumps(
            {
                "id": "evt_after_disable",
                "type": "checkout.paid",
                "data": {
                    "id": "c9",
                    "status": "paid",
                    "amount": 100,
                    "currency": "dzd",
                },
            },
            separators=(",", ":"),
        ).encode("utf-8")
        parsed = ChargilyGateway(
            secret_key=SECRET, webhook_secret=SECRET, session=_FakeSession([])
        ).parse_webhook(raw_body=body, headers={"signature": chargily_signature(body)})

        assert parsed.outcome == "succeeded"

    def test_an_unconfigured_chargily_is_reported_unavailable_not_substituted(self):
        from apps.finance.providers import availability

        policy = self._policy(lambda p: p)
        with self.settings(CHARGILY_SECRET_KEY=""):
            row = availability(policy, "chargily")

        assert row.configured is False
        assert row.as_dict()["available"] is False
        assert row.unavailable_reason == "provider_not_configured"


@override_settings(PAYOUT_PROFILES_ENABLED=True)
class ChargilyFundingPayoutTests(TestCase):
    def test_a_chargily_funded_deal_enters_the_manual_payout_queue(self):
        from apps.finance.models import Payout
        from apps.finance.payout_profiles import set_preference

        enable_test_chargily()
        self.scenario = build_scenario(prefix="chg-payout")
        # The traveler chooses a payout currency before any acceptance (O-01).
        set_preference(actor=self.scenario.traveler, currency="DZD", enabled=True, expected_revision=0)
        self.scenario.accept(reward_eur_cents=3_200)
        attempt = pending_test_capture(self.scenario.balance_order(), provider="chargily")
        assert reconcile_test_capture(attempt) == "applied"

        payout = Payout.objects.get(deal=self.scenario.deal)

        assert payout.method == Payout.Method.MANUAL
        assert payout.status == Payout.Status.NOT_ELIGIBLE
        assert payout.amount_eur_cents == int(
            self.scenario.deal.terms.traveler_reward_minor
        )


class ChargilyRateDisplayTests(TestCase):
    def test_the_rate_is_rendered_exactly_from_its_stored_micros(self):
        assert format_rate(150_250_000) == "150.25"
        assert format_rate(1_000_000) == "1"

    def test_the_provider_list_publishes_the_active_rate(self):
        from rest_framework.test import APIClient

        settings_version = get_active_business_settings()
        policy = deepcopy(settings_version.policy)
        policy["payments"]["providers"]["chargily_enabled"] = True
        policy["payments"]["chargily"]["new_checkouts_enabled"] = True
        BusinessSettingsVersion.objects.filter(pk=settings_version.pk).update(
            policy=policy
        )
        scenario = build_scenario(prefix="rate-display")
        client = APIClient()
        client.force_authenticate(user=scenario.sender)
        response = client.get(reverse("finance-providers"))

        assert response.status_code == 200, response.content
        body = json.loads(response.content)
        assert body["canonical_currency"] == "EUR"
        assert "chargily_rate" in body
