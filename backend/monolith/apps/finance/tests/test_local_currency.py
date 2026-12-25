"""Prices in the person's own money, and card payments taken in it.

Euros stay the only money booked. What is tested here is what sits beside them:
which currency a place uses, how fresh a rate must be, when Stripe is allowed to
offer another currency, who may read what a card was charged, and that nothing
of it moves a euro.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import time
import uuid
from datetime import timedelta
from unittest import mock
from urllib.parse import parse_qs, urlsplit

import pytest
from django.core.cache import cache
from django.test import Client, SimpleTestCase, TestCase, override_settings
from django.utils import timezone
from rest_framework.test import APIClient

from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance import jobs
from apps.finance.local_currency import (
    COUNTRY_CURRENCY,
    LOCAL_CURRENCIES,
    RATE_MAX_AGE,
    card_charge,
    charges_locally,
    country_of_zone,
    currency_at,
    format_local,
    local_rates,
    pay_estimate,
    refresh_exchange_rates,
)
from apps.finance.models import (
    ExchangeRate,
    FinanceHold,
    LedgerEntry,
    PaymentAttempt,
    PaymentOrder,
    PaymentProviderEvent,
    PaymentRefund,
    ProviderDispute,
)
from apps.finance.payout_provider_events import handle_platform_event
from apps.finance.providers.base import CheckoutRequest, ProviderUnavailable, RefundResult
from apps.finance.providers.stripe import FX_QUOTES_API_VERSION, StripeGateway
from apps.finance.providers.stripe_connect import StripeConnectGateway
from apps.finance.serializers import PaymentRefundSerializer, payment_settlement_payload
from apps.finance.services import (
    apply_refund_observation,
    create_guest_link,
    reconcile_attempt,
    request_refund,
)
from apps.finance.tests.factories import (
    build_scenario,
    open_mock_checkout,
    pay_boost,
    posting_order_for,
    visible_page_text,
)
from apps.finance.tests.test_stripe import _FakeResponse, _gateway
from apps.locations.time_zones import _COUNTRY_ZONES, _SOURCE_ZONES
from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import _amount_fact

pytestmark = pytest.mark.usefixtures("simulated_stripe")

DUBAI = "Asia/Dubai"
NEW_YORK = "America/New_York"
ALGIERS = "Africa/Algiers"
TUNIS = "Africa/Tunis"


def set_rates(**rates) -> None:
    """Fresh rates: local units a payer pays per euro."""

    for currency, pay in (rates or {"AED": 4.0, "USD": 1.09}).items():
        ExchangeRate.objects.update_or_create(
            currency=currency,
            defaults={
                "pay_rate_micros": round(pay * 1_000_000),
                "earn_rate_micros": round(pay * 960_000),
                "quoted_at": timezone.now(),
            },
        )


def quote(base: str, charged: str) -> dict:
    return {"exchange_rate": charged, "rate_details": {"base_rate": base}}


# --- places -----------------------------------------------------------------------


class PlaceTests(TestCase):
    def test_every_launch_country_has_its_money_and_only_ten_are_local(self):
        set_rates(**{code: 2.0 for code in LOCAL_CURRENCIES})
        rates = local_rates()
        expected = {
            "AE": "AED", "CA": "CAD", "CH": "CHF", "CN": "CNY", "GB": "GBP",
            "MA": "MAD", "QA": "QAR", "SA": "SAR", "TR": "TRY", "US": "USD",
            # Ismail, 25 December 2026: Algeria and Tunisia stay in euros.
            "DZ": "EUR", "TN": "EUR",
            "FR": "EUR", "ES": "EUR", "DE": "EUR", "PT": "EUR",
            "BE": "EUR", "NL": "EUR", "IT": "EUR",
        }  # fmt: skip
        zones = {**_COUNTRY_ZONES, "US": NEW_YORK, "CA": "America/Toronto"}
        assert set(zones) == set(expected)
        for country, zone in zones.items():
            with self.subTest(country=country):
                assert country_of_zone(zone) == country
                assert currency_at(zone, rates) == expected[country]
        assert set(COUNTRY_CURRENCY) == {c for c, m in expected.items() if m != "EUR"}

    def test_every_american_clock_is_in_the_united_states(self):
        for zone in _SOURCE_ZONES["US"]:
            assert country_of_zone(zone) == "US", zone

    def test_an_unknown_place_or_a_missing_rate_is_euros(self):
        set_rates(AED=4.0)
        rates = local_rates()
        for zone in ("", "UTC", "Etc/GMT+4", "Asia/Tokyo", "nonsense", "\x00", NEW_YORK):
            with self.subTest(zone=zone):
                assert currency_at(zone, rates) == "EUR"
        assert currency_at(DUBAI, rates) == "AED"

    def test_only_a_card_through_stripe_is_charged_locally(self):
        set_rates()
        assert charges_locally(provider="stripe", time_zone=DUBAI)
        assert not charges_locally(provider="chargily", time_zone=DUBAI)
        assert not charges_locally(provider="stripe", time_zone=ALGIERS)
        assert not charges_locally(provider="stripe", time_zone=TUNIS)
        assert not charges_locally(provider="stripe", time_zone="Europe/Paris")


class AmountTests(SimpleTestCase):
    def test_an_estimate_is_rounded_up_to_what_the_currency_shows(self):
        def rate(code, pay):
            return ExchangeRate(currency=code, pay_rate_micros=pay, earn_rate_micros=1)

        # 33.55 x 4.0001 = 134.20...: whole dirhams, up.
        assert pay_estimate(3_355, rate("AED", 4_000_100)) == 13_500
        # Exactly whole stays whole.
        assert pay_estimate(2_500, rate("AED", 4_000_000)) == 10_000
        # Dollars keep their cents.
        assert pay_estimate(3_630, rate("USD", 1_091_000)) == 3_961
        assert pay_estimate(1, rate("USD", 1_000_000)) == 1

    def test_amounts_read_as_the_app_writes_them(self):
        cases = {
            (13_641, "AED", "en"): "136.41\u00a0AED",
            (13_500, "AED", "en"): "135\u00a0AED",
            (3_960, "USD", "en"): "$39.60",
            (3_960, "GBP", "en"): "£39.60",
            (3_960, "CAD", "en"): "CA$39.60",
            (123_456, "MAD", "en"): "1,234.56\u00a0MAD",
            (3_960, "USD", "fr"): "39,60\u00a0$",
            (13_641, "AED", "ar"): "136,41\u00a0AED",
            (123_456, "MAD", "fr"): "1\u202f234,56\u00a0MAD",
        }
        for (amount, currency, lang), expected in cases.items():
            with self.subTest(currency=currency, lang=lang):
                assert format_local(amount, currency, lang) == expected


# --- rates ------------------------------------------------------------------------


class RateTests(TestCase):
    def refresh(self, answer):
        gateway = mock.Mock()
        gateway.is_configured.return_value = True
        if isinstance(answer, Exception):
            gateway.euro_rates.side_effect = answer
        else:
            gateway.euro_rates.return_value = answer
        with mock.patch("apps.finance.providers.get_gateway", return_value=gateway):
            return refresh_exchange_rates(), gateway

    def test_a_payer_bears_the_fee_and_a_traveler_loses_it(self):
        # One dirham is worth 0.25 EUR; Stripe gives 0.245 after its 2%.
        stored, _ = self.refresh({"AED": quote("0.25", "0.245")})
        assert stored == 1
        rate = ExchangeRate.objects.get(currency="AED")
        assert rate.pay_rate_micros == 4_081_633
        assert rate.earn_rate_micros == 3_920_000

    def test_fresh_rates_are_not_asked_for_again(self):
        everything = {code: quote("0.25", "0.245") for code in LOCAL_CURRENCIES}
        stored, _ = self.refresh(everything)
        assert stored == len(LOCAL_CURRENCIES)
        stored, gateway = self.refresh(everything)
        assert stored == 0
        gateway.euro_rates.assert_not_called()
        ExchangeRate.objects.update(quoted_at=timezone.now() - timedelta(hours=2))
        stored, _ = self.refresh(everything)
        assert stored == len(LOCAL_CURRENCIES)

    def test_a_bad_answer_keeps_the_last_good_rate(self):
        set_rates(AED=4.0)
        ExchangeRate.objects.update(quoted_at=timezone.now() - timedelta(hours=2))
        bad = [
            {}, None, "x", quote("0", "0"), quote("0.25", "0"), quote("0.25", "-1"),
            quote("0.25", "0.3"), quote("NaN", "NaN"), quote("0.25", "NaN"),
            quote("Infinity", "0.2"), quote("a", "b"), {"exchange_rate": "0.2"},
        ]  # fmt: skip
        for answer in bad:
            with self.subTest(answer=answer):
                stored, _ = self.refresh({"AED": answer})
                assert stored == 0
                assert ExchangeRate.objects.get().pay_rate_micros == 4_000_000

    def test_an_old_rate_is_no_longer_shown_nor_charged(self):
        set_rates(AED=4.0)
        ExchangeRate.objects.update(
            quoted_at=timezone.now() - RATE_MAX_AGE - timedelta(seconds=1)
        )
        assert local_rates() == {}
        assert not charges_locally(provider="stripe", time_zone=DUBAI)

    def test_without_a_stripe_key_nothing_is_asked(self):
        gateway = mock.Mock()
        gateway.is_configured.return_value = False
        with mock.patch("apps.finance.providers.get_gateway", return_value=gateway):
            assert refresh_exchange_rates() == 0
        gateway.euro_rates.assert_not_called()

    def test_the_worker_looks_every_five_minutes_and_survives_an_outage(self):
        with (
            mock.patch.object(jobs, "_rates_last_check", None),
            mock.patch(
                "apps.finance.local_currency.refresh_exchange_rates",
                side_effect=ProviderUnavailable("down"),
            ) as refresh,
        ):
            jobs.run_due_jobs()
            jobs.run_due_jobs()
        assert refresh.call_count == 1

    def test_stripe_is_asked_for_free_quotes_on_the_preview_version(self):
        gateway = _gateway(
            [_FakeResponse(200, {"rates": {"aed": quote("0.25", "0.245")}})]
        )
        assert gateway.euro_rates(["AED", "USD"]) == {"AED": quote("0.25", "0.245")}
        call = gateway._session.calls[0]
        assert call["url"].endswith("/v1/fx_quotes")
        assert call["headers"]["Stripe-Version"] == FX_QUOTES_API_VERSION
        body = parse_qs(call["data"])
        assert body["to_currency"] == ["eur"]
        assert body["lock_duration"] == ["none"]
        assert body["from_currencies[]"] == ["aed", "usd"]


# --- the app's reads --------------------------------------------------------------


class CurrenciesEndpointTests(TestCase):
    url = "/api/payments/currencies"

    def test_a_visitor_reads_the_rates_and_nothing_else(self):
        set_rates(AED=4.0)
        res = APIClient().get(self.url, {"time_zone": DUBAI})
        assert res.status_code == 200, res.data
        assert res.json() == {
            "here": "AED",
            "here_country": "AE",
            "currencies": [
                {
                    "code": "AED",
                    "pay_rate_micros": 4_000_000,
                    "earn_rate_micros": 3_840_000,
                    "step_minor": 100,
                }
            ],
        }

    def test_algeria_tunisia_and_nowhere_read_euros(self):
        set_rates()
        for zone, country in ((ALGIERS, "DZ"), (TUNIS, "TN"), ("", None), ("x" * 900, None)):
            with self.subTest(zone=zone[:20]):
                body = APIClient().get(self.url, {"time_zone": zone}).json()
                assert (body["here"], body["here_country"]) == ("EUR", country)
        assert APIClient().get(self.url).json()["here"] == "EUR"


# --- checkout ---------------------------------------------------------------------


class _PostingCase(TestCase):
    prefix = "loccur"

    def setUp(self):
        cache.clear()
        enable_mock_rail()
        set_rates()
        self.scenario = build_scenario(prefix=self.prefix, open_request=False)
        self.order = posting_order_for(self.scenario.delivery_request)
        self.sender = APIClient()
        self.sender.force_authenticate(self.scenario.sender)

    def checkout(self, **body):
        return self.sender.post(
            f"/api/payments/orders/{self.order.public_reference}/checkout",
            {"provider": "stripe", **body},
            format="json",
        )

    def newest(self) -> PaymentAttempt:
        return self.order.attempts.order_by("-pk").first()

    def pay(self, attempt, **charged):
        return reconcile_attempt(
            attempt_id=attempt.pk,
            outcome="succeeded",
            provider_payment_id=f"pi_{attempt.pk}",
            provider_amount_minor=attempt.provider_amount_minor,
            provider_currency="EUR",
            **charged,
        )

    def stripe_event(self, attempt, **session):
        """A signed Stripe event through the real adapter and the real endpoint."""

        secret = "whsec_local"
        body = json.dumps(
            {
                "id": f"evt_{uuid.uuid4().hex}",
                "type": "checkout.session.completed",
                "livemode": False,
                "data": {
                    "object": {
                        "object": "checkout.session",
                        "id": attempt.provider_session_id,
                        "payment_status": "paid",
                        "payment_intent": f"pi_{attempt.pk}",
                        "client_reference_id": str(self.order.public_reference),
                        "amount_total": attempt.provider_amount_minor,
                        "currency": "eur",
                        **session,
                    }
                },
            }
        ).encode()
        stamp = int(time.time())
        digest = hmac.new(
            secret.encode(), f"{stamp}.".encode() + body, hashlib.sha256
        ).hexdigest()
        gateway = StripeGateway(secret_key="sk_test_local", webhook_secret=secret)
        with mock.patch("apps.finance.webhooks.get_gateway", return_value=gateway):
            response = self.client.post(
                "/api/payments/webhooks/stripe",
                data=body,
                content_type="application/json",
                HTTP_STRIPE_SIGNATURE=f"t={stamp},v1={digest}",
            )
        assert response.status_code == 200, response.content
        attempt.refresh_from_db()
        self.order.refresh_from_db()

    def guest_attempt(self) -> PaymentAttempt:
        issued = create_guest_link(
            order_id=self.order.pk, actor_id=self.scenario.sender.pk
        )
        return open_mock_checkout(
            self.order,
            actor_id=None,
            guest_link=issued.link,
            guest_email="payer@example.com",
            local_currency=True,
        )


class CheckoutTests(_PostingCase):
    def test_where_the_payer_is_decides(self):
        cases = [
            ({"time_zone": DUBAI}, True),
            ({"time_zone": DUBAI, "pay_in_euros": True}, False),
            ({"time_zone": ALGIERS}, False),
            ({"time_zone": TUNIS}, False),
            ({"time_zone": "Europe/Paris"}, False),
            ({"time_zone": "somewhere"}, False),
            ({}, False),
        ]
        for body, local in cases:
            with self.subTest(body=body):
                res = self.checkout(**body)
                assert res.status_code in (200, 201), res.data
                attempt = self.newest()
                assert attempt.checkout_request["local_currency"] is local
                # The obligation never leaves euros.
                assert attempt.payment_currency == "EUR"
                assert attempt.provider_amount_minor == attempt.amount_eur_cents

    def test_an_open_checkout_is_reused_only_for_the_same_money(self):
        first = self.checkout(time_zone=DUBAI)
        assert self.checkout(time_zone=DUBAI).data == first.data
        assert self.order.attempts.count() == 1

        # The same sender lands in Algiers with the dirham page still open.
        self.checkout(time_zone=ALGIERS)
        assert self.order.attempts.count() == 2
        old = self.order.attempts.order_by("pk").first()
        assert old.status in (
            PaymentAttempt.Status.CANCELLED,
            PaymentAttempt.Status.EXPIRED,
        )
        assert self.newest().checkout_request["local_currency"] is False

    def test_a_client_cannot_state_a_currency_or_an_amount(self):
        for extra in ({"currency": "AED"}, {"amount_eur_cents": 1}):
            with self.subTest(extra=extra):
                assert self.checkout(time_zone=DUBAI, **extra).status_code == 400

    def test_the_switch_reaches_stripe_and_the_price_stays_in_euros(self):
        for local, sent in ((True, "true"), (False, "false")):
            with self.subTest(local=local):
                gateway = _gateway(
                    [_FakeResponse(200, {"id": "cs_1", "url": "https://x.invalid"})]
                )
                gateway.create_checkout(
                    CheckoutRequest(
                        reference="r",
                        amount_minor=3_355,
                        currency="EUR",
                        amount_exponent=2,
                        idempotency_key="k",
                        success_url="https://x.invalid/s",
                        failure_url="https://x.invalid/f",
                        webhook_url="https://x.invalid/w",
                        description="d",
                        card_page_url="https://x.invalid/pay/card/1.sig",
                        local_currency=local,
                    )
                )
                body = parse_qs(gateway._session.calls[0]["data"])
                assert body["adaptive_pricing[enabled]"] == [sent]
                assert body["line_items[0][price_data][currency]"] == ["eur"]
                assert body["line_items[0][price_data][unit_amount]"] == ["3355"]


# --- what was charged -------------------------------------------------------------


class ChargedTests(_PostingCase):
    prefix = "loccur-paid"

    def test_the_webhook_records_the_card_amount_and_books_euros(self):
        attempt = open_mock_checkout(self.order, local_currency=True)
        self.stripe_event(
            attempt,
            presentment_details={
                "presentment_amount": 13_641,
                "presentment_currency": "aed",
            },
        )
        assert self.order.status == PaymentOrder.Status.PAID
        assert (attempt.charged_minor, attempt.charged_currency) == (13_641, "AED")
        assert self.order.paid_eur_cents == attempt.amount_eur_cents

        block = payment_settlement_payload(self.order)
        assert block["charged"] == {"amount_minor": 13_641, "currency": "AED"}

    def test_a_payer_who_kept_euros_has_no_other_amount(self):
        attempt = open_mock_checkout(self.order, local_currency=True)
        self.stripe_event(attempt)
        assert self.order.status == PaymentOrder.Status.PAID
        assert (attempt.charged_minor, attempt.charged_currency) == (None, "")
        assert payment_settlement_payload(self.order)["charged"] is None

    def test_a_malformed_or_foreign_amount_never_stops_the_payment(self):
        for number, details in enumerate(
            (
                "x",
                {},
                {"presentment_amount": -5, "presentment_currency": "aed"},
                {"presentment_amount": "13641", "presentment_currency": "aed"},
                {"presentment_amount": True, "presentment_currency": "aed"},
                {"presentment_amount": 9_000, "presentment_currency": "jpy"},
                {"presentment_amount": 3_355, "presentment_currency": "eur"},
            )
        ):
            with self.subTest(details=details):
                scenario = build_scenario(
                    prefix=f"loccur-bad{number}", open_request=False
                )
                self.order = posting_order_for(scenario.delivery_request)
                attempt = open_mock_checkout(self.order, local_currency=True)
                self.stripe_event(attempt, presentment_details=details)
                assert self.order.status == PaymentOrder.Status.PAID
                assert attempt.charged_currency == ""
                assert attempt.charged_minor is None

    @override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
    def test_a_guests_currency_is_never_told_to_the_owner(self):
        attempt = self.guest_attempt()
        self.stripe_event(
            attempt,
            presentment_details={
                "presentment_amount": 13_641,
                "presentment_currency": "aed",
            },
        )
        assert self.order.status == PaymentOrder.Status.PAID

        res = self.sender.get(f"/api/payments/orders/{self.order.public_reference}")
        assert res.status_code == 200
        text = json.dumps(res.json())
        assert "AED" not in text and "13641" not in text
        assert res.json()["settlement"]["charged"] is None

        # The guest's own receipt does say it.
        receipt = OutboundMessage.objects.get(
            key=f"guest_payment:attempt:{attempt.pk}:succeeded"
        )
        assert receipt.context["charged_currency"] == "AED"

    def test_the_owner_reads_their_own_card_amount(self):
        attempt = open_mock_checkout(self.order, local_currency=True)
        self.pay(attempt, charged_minor=13_641, charged_currency="AED")
        body = self.sender.get(
            f"/api/payments/orders/{self.order.public_reference}"
        ).json()
        assert body["attempts"][0]["charged"] == {
            "amount_minor": 13_641,
            "currency": "AED",
        }
        assert body["settlement"]["charged"]["currency"] == "AED"

    def test_the_books_are_the_same_in_every_currency(self):
        books = []
        for number, charged in enumerate(
            ({}, {"charged_minor": 13_641, "charged_currency": "AED"})
        ):
            scenario = build_scenario(prefix=f"loccur-bk{number}", open_request=False)
            order = posting_order_for(scenario.delivery_request)
            self.pay(open_mock_checkout(order, local_currency=bool(charged)), **charged)
            books.append(
                sorted(
                    LedgerEntry.objects.filter(order=order).values_list(
                        "account", "amount_eur_cents", "currency"
                    )
                )
            )
        assert books[0] and books[0] == books[1]


class RefundTests(_PostingCase):
    prefix = "loccur-refund"

    def refund(self, attempt, amount) -> PaymentRefund:
        return request_refund(
            order_id=attempt.order_id,
            requested_by_id=self.scenario.admin.pk,
            attempt_id=attempt.pk,
            amount_eur_cents=amount,
            reason=PaymentRefund.Reason.ADMIN,
            idempotency_key=f"local:{attempt.pk}:{amount}",
        )

    def observe(self, refund, **charged):
        apply_refund_observation(
            refund_id=refund.pk,
            result=RefundResult(
                provider_refund_id=f"re_{refund.pk}",
                succeeded=True,
                status="succeeded",
                amount_minor=refund.provider_amount_minor,
                currency="EUR",
                **charged,
            ),
        )
        refund.refresh_from_db()

    def paid(self, attempt=None) -> PaymentAttempt:
        attempt = attempt or open_mock_checkout(self.order, local_currency=True)
        self.pay(attempt, charged_minor=13_641, charged_currency="AED")
        attempt.refresh_from_db()
        return attempt

    def charged(self, refund):
        refund = PaymentRefund.objects.select_related("attempt").get(pk=refund.pk)
        return PaymentRefundSerializer(refund).data["charged"]

    def test_a_full_refund_returns_exactly_what_was_charged(self):
        attempt = self.paid()
        refund = self.refund(attempt, attempt.amount_eur_cents)
        expected = {"amount_minor": 13_641, "currency": "AED"}
        # Said before Stripe answers, and the same after.
        assert self.charged(refund) == expected
        self.observe(refund, charged_minor=13_641, charged_currency="AED")
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert self.charged(refund) == expected

    def test_a_partial_refund_waits_for_stripes_own_figure(self):
        attempt = self.paid()
        refund = self.refund(attempt, 100)
        assert self.charged(refund) is None
        self.observe(refund, charged_minor=407, charged_currency="AED")
        assert self.charged(refund) == {"amount_minor": 407, "currency": "AED"}
        assert refund.amount_eur_cents == 100

    def provider_event(self, kind, body):
        """A platform event, read back through the real Connect adapter."""

        gateway = StripeConnectGateway(
            secret_key="sk_test_local",
            platform_account_id="acct_local",
            session=mock.Mock(request=mock.Mock(return_value=_FakeResponse(200, body))),
        )
        with mock.patch(
            "apps.finance.payout_provider_events.get_connect_gateway",
            return_value=gateway,
        ):
            return handle_platform_event(
                PaymentProviderEvent(
                    event_type=kind, payload={"data": {"object": {"id": body["id"]}}}
                )
            )

    def test_a_refund_settled_by_an_event_keeps_stripes_own_figure(self):
        attempt = self.paid()
        refund = self.refund(attempt, 100)
        PaymentRefund.objects.filter(pk=refund.pk).update(provider_refund_id="re_1")
        self.provider_event(
            "refund.updated",
            {
                "id": "re_1",
                "payment_intent": attempt.provider_payment_id,
                "amount": 100,
                "currency": "eur",
                "status": "succeeded",
                "presentment_details": {
                    "presentment_amount": 407,
                    "presentment_currency": "aed",
                },
            },
        )
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert self.charged(refund) == {"amount_minor": 407, "currency": "AED"}

    def test_a_bank_dispute_in_dirhams_holds_the_euros(self):
        attempt = self.paid()
        for number, (amount, currency, held) in enumerate(
            (
                (13_641, "aed", attempt.amount_eur_cents),
                (900, "eur", 900),
            )
        ):
            with self.subTest(currency=currency):
                self.provider_event(
                    "charge.dispute.created",
                    {
                        "id": f"dp_{number}",
                        "payment_intent": attempt.provider_payment_id,
                        "amount": amount,
                        "currency": currency,
                        "status": "needs_response",
                    },
                )
                dispute = ProviderDispute.objects.get(provider_object_id=f"dp_{number}")
                assert (dispute.amount_minor, dispute.currency) == (held, "EUR")
                hold = FinanceHold.objects.get(
                    source_reference=f"stripe_dispute:dp_{number}"
                )
                assert hold.amount_exposure_eur_cents == held

    @override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
    def test_the_guest_and_not_the_owner_reads_the_guests_refund(self):
        attempt = self.paid(self.guest_attempt())
        refund = self.refund(attempt, attempt.amount_eur_cents)
        self.observe(refund, charged_minor=13_641, charged_currency="AED")
        assert self.charged(refund) is None
        messages = OutboundMessage.objects.filter(
            key__startswith=f"refund_status:refund:{refund.pk}:succeeded"
        )
        contexts = {message.to_email or "owner": message.context for message in messages}
        guest = contexts.pop("payer@example.com")
        assert (guest["charged_minor"], guest["charged_currency"]) == (13_641, "AED")
        assert contexts
        for context in contexts.values():
            assert "charged_currency" not in context


class PaidAmountTests(_PostingCase):
    """Once a card has paid, the sender's amounts stop following today's rate."""

    prefix = "loccur-paid"

    def test_the_sender_reads_what_the_card_paid_and_the_traveler_does_not(self):
        scenario = build_scenario(prefix="loccur-deal")
        request = scenario.delivery_request
        pay_boost(request.pk, scenario.sender.pk, 500)
        payments = PaymentAttempt.objects.filter(order__delivery_request=request)
        assert payments.count() == 2
        euros = sum(payments.values_list("amount_eur_cents", flat=True))
        as_sender, as_traveler = APIClient(), APIClient()
        as_sender.force_authenticate(scenario.sender)
        as_traveler.force_authenticate(scenario.traveler)

        def pricing():
            url = f"/api/parcels/{request.pk}/pricing"
            return as_sender.get(url).data["payment"]["card_charge"]

        assert pricing() is None
        payments.update(charged_minor=10_000, charged_currency="AED")
        expected = {
            "amount_minor": 20_000,
            "currency": "AED",
            "amount_eur_cents": euros,
        }
        assert pricing() == expected

        deal = scenario.accept()
        url = f"/api/deals/{deal.pk}"
        assert as_sender.get(url).data["card_charge"] == expected
        assert "card_charge" not in as_traveler.get(url).data

        # Two currencies, or euros beside dirhams, have no single figure.
        for currency in ("USD", ""):
            payments.filter(order__purpose=PaymentOrder.Purpose.BOOST).update(
                charged_currency=currency
            )
            assert pricing() is None

    def test_a_guests_payment_is_not_the_senders(self):
        self.pay(self.guest_attempt(), charged_minor=13_641, charged_currency="AED")
        assert (
            card_charge(
                delivery_request_id=self.order.delivery_request_id,
                sender_id=self.scenario.sender.pk,
            )
            is None
        )


class EmailTests(SimpleTestCase):
    def test_the_amount_reads_in_the_payers_money_then_euros(self):
        context = {"amount_eur_cents": 3_355, "currency": "EUR"}
        assert _amount_fact(context)[1] == "\u2066€33.55\u2069"
        context |= {"charged_minor": 13_641, "charged_currency": "AED"}
        assert _amount_fact(context)[1] == "\u2066136.41\u00a0AED (€33.55)\u2069"


# --- the public pages -------------------------------------------------------------


class GuestPageTests(_PostingCase):
    prefix = "loccur-page"

    def setUp(self):
        super().setUp()
        PaymentOrder.objects.filter(pk=self.order.pk).update(amount_eur_cents=3_630)
        issued = create_guest_link(
            order_id=self.order.pk, actor_id=self.scenario.sender.pk
        )
        self.path = f"/pay/guest/{issued.token}"

    def page(self, **query):
        html = Client().get(self.path, query).content.decode()
        return html, visible_page_text(html)

    def test_the_browser_is_asked_for_its_clock_once(self):
        html, text = self.page(lang="en")
        assert "Intl.DateTimeFormat" in html
        # Without scripts the page is complete, in euros.
        assert "Pay €36.30" in text
        for zone in (NEW_YORK, ""):
            html, _ = self.page(lang="en", tz=zone)
            assert "<script" not in html

    def test_new_york_reads_dollars_first_then_euros(self):
        html, text = self.page(lang="en", tz=NEW_YORK)
        assert text.index("$39.57") < text.index("€36.30")
        assert "exact amount in dollars" in text
        assert "Pay by card" in text and "Pay €" not in text
        assert f'name="time_zone" value="{NEW_YORK}"' in html

    def test_it_speaks_three_languages(self):
        for lang, words in {
            "fr": ("39,57 $", "en dollars", "Payer par carte"),
            "ar": ("39,57 $", "بالدولار", "ادفع بالبطاقة"),
        }.items():
            _, text = self.page(lang=lang, tz=NEW_YORK)
            for word in words:
                assert word in text, (lang, word)

    def test_algeria_and_tunisia_are_told_they_pay_in_euros(self):
        for zone, words in ((ALGIERS, "from Algeria"), (TUNIS, "from Tunisia")):
            _, text = self.page(lang="en", tz=zone)
            assert words in text and "are in euros" in text
            assert "Pay €36.30" in text
        _, text = self.page(lang="en", tz="Europe/Paris")
        assert "Payments made from" not in text and "exact amount" not in text

    def test_the_zone_is_escaped_and_bounded(self):
        html, _ = self.page(lang="en", tz='"><script>alert(1)</script>' + "x" * 500)
        assert "<script" not in html and "x" * 100 not in html

    def tap(self, **data):
        return Client().post(
            self.path,
            {"accept_terms": "1", "provider": "stripe", "lang": "en", **data},
        )

    def test_the_tap_opens_the_checkout_the_page_described(self):
        for zone, local in ((NEW_YORK, True), (ALGIERS, False), ("", False)):
            with self.subTest(zone=zone):
                assert self.tap(time_zone=zone).status_code == 302
                assert self.newest().checkout_request["local_currency"] is local
                assert self.newest().amount_eur_cents == 3_630

    def test_an_unticked_box_keeps_the_payers_money(self):
        response = self.tap(time_zone=NEW_YORK, accept_terms="")
        assert response.status_code == 400
        html = response.content.decode()
        assert "$39.57" in html
        assert "<script" not in html


class ReturnPageTests(_PostingCase):
    prefix = "loccur-return"

    def page(self, lang):
        html = (
            Client()
            .get(
                f"/pay/{self.order.public_reference}/return",
                {"result": "success", "lang": lang},
            )
            .content.decode()
        )
        return visible_page_text(html)

    def test_it_shows_the_exact_card_amount_and_what_a_refund_returns(self):
        self.pay(
            open_mock_checkout(self.order, local_currency=True),
            charged_minor=13_641,
            charged_currency="AED",
        )
        for lang, amount, back in (
            ("en", "136.41 AED", "You get 136.41 AED back"),
            ("fr", "136,41 AED", "Vous récupérez 136,41 AED"),
            ("ar", "136,41 AED", "يعود إليك 136,41 AED"),
        ):
            with self.subTest(lang=lang):
                text = self.page(lang)
                assert amount in text and back in text and "€" in text

    def test_only_the_guests_own_browser_reads_the_guests_currency(self):
        attempt = self.guest_attempt()
        self.pay(attempt, charged_minor=13_641, charged_currency="AED")
        back = urlsplit(attempt.checkout_request["success_url"])
        html = Client().get(f"{back.path}?{back.query}&lang=en").content.decode()
        assert "136.41 AED" in visible_page_text(html)
        # Changing the language keeps it.
        proof = parse_qs(back.query)["payer"][0]
        assert f"lang=fr&amp;payer={proof}" in html

        # The owner knows the page's address, and not the proof.
        for payer in ("", "x", "\u00e9"):
            html = Client().get(back.path, {"payer": payer, "lang": "en"}).content.decode()
            text = visible_page_text(html)
            assert "Payment complete" in text and "€" in text
            assert "AED" not in text
        res = self.sender.get(f"/api/payments/orders/{self.order.public_reference}")
        assert proof not in json.dumps(res.json())

    def test_a_euro_payment_reads_as_before(self):
        self.pay(open_mock_checkout(self.order))
        text = self.page("en")
        assert "You paid" in text and "full refund" not in text
