"""Card page: token, view states/headers, Stripe form contract, config rules, privacy and deletion."""

from __future__ import annotations

import json
import logging
import re
from copy import deepcopy
from html import unescape
from unittest import mock
from urllib.parse import parse_qs, urlsplit

import pytest
from django.core.cache import cache
from django.http import HttpResponse
from django.test import Client, RequestFactory, SimpleTestCase, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.deletion import (
    BLOCKER_PAYMENTS,
    AccountDeletionRefused,
    blockers_for,
    delete_account,
)
from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.finance.card_copy import CARD_COPY
from apps.finance.guest_web import COPY as GUEST_COPY
from apps.finance.guest_web import GuestPagePrivacyMiddleware
from apps.finance.models import PaymentAttempt
from apps.finance.providers import (
    ProviderConfigurationInvalid,
    ProviderError,
    ProviderUnavailable,
    availability,
    get_gateway,
    resolve_gateway_for_checkout,
)
from apps.finance.providers.base import CardPageSession, CheckoutRequest, RefundRequest
from apps.finance.providers.stripe import StripeGateway
from apps.finance.policy import phase3_policy
from apps.finance.services import (
    card_page_token,
    create_guest_link,
    resolve_card_page_attempt,
)
from apps.finance.tests.factories import (
    assert_page_withholds,
    build_scenario,
    open_mock_checkout,
    posting_order_for,
    visible_page_text,
)
from apps.finance.tests.test_deployment_safety import PROD_ENTRYPOINT_BOOT, boot_production
from apps.finance.tests.test_stripe import _FakeResponse, _gateway, stripe_signature


def _enable_stripe() -> None:
    version = get_active_business_settings()
    policy = deepcopy(version.policy)
    policy["payments"]["providers"]["stripe_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)


def _extract_page_data(html: str) -> dict:
    match = re.search(
        r'<script id="card-data" type="application/json">(.*?)</script>',
        html,
        flags=re.S,
    )
    assert match is not None, "card-data json_script missing"
    return json.loads(match.group(1))


def _assert_card_headers(response) -> str:
    csp = response["Content-Security-Policy"]
    nonce_match = re.search(r"script-src 'nonce-([A-Za-z0-9_-]+)'", csp)
    assert nonce_match is not None, csp
    nonce = nonce_match.group(1)
    expected_csp = (
        "default-src 'none'; "
        f"script-src 'nonce-{nonce}' https://js.stripe.com https://*.js.stripe.com; "
        "frame-src https://js.stripe.com https://*.js.stripe.com https://hooks.stripe.com; "
        "connect-src https://api.stripe.com; "
        "img-src 'self' data: https://*.stripe.com; "
        "font-src 'self'; "
        "style-src 'self' 'unsafe-inline'; "
        "base-uri 'none'; "
        "form-action 'self'; "
        "frame-ancestors 'none'"
    )
    assert csp == expected_csp
    assert response["Cross-Origin-Opener-Policy"] == "same-origin-allow-popups"
    assert response["Referrer-Policy"] == "strict-origin"
    directives = {part.strip() for part in response["Cache-Control"].split(",")}
    assert {"private", "no-store"} <= directives, response["Cache-Control"]
    assert not response.cookies
    return nonce


class CardPageConfigRulesTests(SimpleTestCase):
    """Part 1: publishable key validation across settings, prod boot, and gateway."""

    def test_production_refuses_partial_stripe_key_sets_and_accepts_complete_or_empty(self):
        complete = {
            "STRIPE_SECRET_KEY": "sk_test_complete",
            "STRIPE_WEBHOOK_SECRET": "whsec_complete",
            "STRIPE_PUBLISHABLE_KEY": "pk_test_complete",
        }
        assert boot_production(PROD_ENTRYPOINT_BOOT).returncode == 0
        assert boot_production(PROD_ENTRYPOINT_BOOT, **complete).returncode == 0

        for missing in complete:
            partial = {k: v for k, v in complete.items() if k != missing}
            with self.subTest(missing=missing):
                res = boot_production(PROD_ENTRYPOINT_BOOT, **partial)
                assert res.returncode != 0
                assert "STRIPE_PUBLISHABLE_KEY" in res.stderr

        for only in complete:
            with self.subTest(only=only):
                res = boot_production(PROD_ENTRYPOINT_BOOT, **{only: complete[only]})
                assert res.returncode != 0
                assert "STRIPE_PUBLISHABLE_KEY" in res.stderr

    def test_production_refuses_mismatched_publishable_key_mode(self):
        res = boot_production(
            PROD_ENTRYPOINT_BOOT,
            PAYMENTS_ENVIRONMENT="test",
            STRIPE_SECRET_KEY="sk_test_ok",
            STRIPE_WEBHOOK_SECRET="whsec_ok",
            STRIPE_PUBLISHABLE_KEY="pk_live_wrong",
        )
        assert res.returncode != 0
        assert "STRIPE_PUBLISHABLE_KEY" in res.stderr

    def test_stripe_gateway_configuration_problem_and_fallback_continuity(self):
        with override_settings(PAYMENTS_ENVIRONMENT="test"):
            missing = StripeGateway(
                secret_key="sk_test_a", webhook_secret="whsec_a", publishable_key=""
            )
            assert missing.is_configured() is True
            assert missing.configuration_problem() == "stripe_publishable_key_missing"

            mismatch = StripeGateway(
                secret_key="sk_test_a",
                webhook_secret="whsec_a",
                publishable_key="pk_live_a",
            )
            assert mismatch.configuration_problem() == "stripe_publishable_key_mismatch"

            bogus = StripeGateway(
                secret_key="sk_test_a",
                webhook_secret="whsec_a",
                publishable_key="not_a_key",
            )
            assert bogus.configuration_problem() == "stripe_publishable_key_mismatch"

            good = StripeGateway(
                secret_key="sk_test_a",
                webhook_secret="whsec_a",
                publishable_key="pk_test_a",
            )
            assert good.configuration_problem() == ""

        with override_settings(PAYMENTS_ENVIRONMENT="live"):
            live_mismatch = StripeGateway(
                secret_key="sk_live_a",
                webhook_secret="whsec_a",
                publishable_key="pk_test_a",
            )
            assert (
                live_mismatch.configuration_problem()
                == "stripe_publishable_key_mismatch"
            )
            live_good = StripeGateway(
                secret_key="sk_live_a",
                webhook_secret="whsec_a",
                publishable_key="pk_live_a",
            )
            assert live_good.configuration_problem() == ""

    def test_card_page_session_and_stripe_form_fields(self):
        gateway = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "cs_test_9",
                        "status": "open",
                        "client_secret": "cs_test_9_secret_xyz",
                    },
                )
            ]
        )
        res = gateway.create_checkout(
            CheckoutRequest(
                reference="ref-9",
                amount_minor=4_000,
                currency="EUR",
                amount_exponent=2,
                idempotency_key="idem-9",
                success_url="https://wassla.test/pay/ref-9/return?result=success",
                failure_url="https://wassla.test/pay/ref-9/return?result=failure",
                webhook_url="https://wassla.test/api/payments/webhooks/stripe",
                description="Wassla delivery",
                metadata={"order_reference": "ref-9", "attempt_id": "9"},
                customer_email="owner@example.com",
                card_page_url="https://wassla.test/pay/card/9.sig",
                local_currency=True,
            )
        )
        form = parse_qs(gateway._session.calls[0]["data"])
        assert form["mode"] == ["payment"]
        assert form["ui_mode"] == ["elements"]
        assert form["return_url"] == ["https://wassla.test/pay/card/9.sig"]
        assert form["payment_method_types[0]"] == ["card"]
        assert form["customer_email"] == ["owner@example.com"]
        assert form["adaptive_pricing[enabled]"] == ["true"]
        assert "success_url" not in form and "cancel_url" not in form
        assert res.checkout_url == "https://wassla.test/pay/card/9.sig"
        assert "cs_test_9_secret_xyz" not in json.dumps(res.raw)

        read_gw = _gateway(
            [
                _FakeResponse(
                    200,
                    {
                        "id": "cs_test_9",
                        "status": "open",
                        "client_secret": "cs_test_9_secret_xyz",
                    },
                )
            ]
        )
        session = read_gw.card_page_session("cs_test_9")
        assert session == CardPageSession(status="open", client_secret="cs_test_9_secret_xyz")
        assert "cs_test_9_secret_xyz" not in repr(session)
        assert read_gw._session.calls[0]["method"] == "GET"
        assert read_gw._session.calls[0]["url"].endswith("/v1/checkout/sessions/cs_test_9")

        with self.assertRaises(ProviderError):
            read_gw.card_page_session("")


class PublishableKeyStopsOnlyNewCheckoutsTests(TestCase):
    """Missing/mismatched publishable key stops new checkouts; webhooks/refunds/reconcile stay up."""

    def test_missing_publishable_key_blocks_new_checkout_only(self):
        _enable_stripe()
        policy = phase3_policy()
        with override_settings(
            PAYMENTS_ENVIRONMENT="test",
            STRIPE_SECRET_KEY="sk_test_only",
            STRIPE_WEBHOOK_SECRET="whsec_test_only",
            STRIPE_PUBLISHABLE_KEY="",
        ):
            row = availability(policy, "stripe")
            assert row.configured is True
            assert row.available is False
            assert row.unavailable_reason == "provider_configuration_invalid"
            assert row.configuration_problem == "stripe_publishable_key_missing"

            with self.assertRaises(ProviderConfigurationInvalid) as caught:
                resolve_gateway_for_checkout(policy, "stripe")
            assert caught.exception.provider_code == "stripe_publishable_key_missing"

            # Existing operations through get_gateway keep working.
            gw = get_gateway("stripe")
            body = json.dumps(
                {
                    "id": "evt_1",
                    "type": "checkout.session.expired",
                    "data": {"object": {"object": "checkout.session", "id": "cs_1"}},
                }
            ).encode()
            event = gw.parse_webhook(
                raw_body=body,
                headers={"stripe-signature": stripe_signature(body, secret="whsec_test_only")},
            )
            assert event.outcome == "expired"

            gw._session = mock.Mock(
                request=mock.Mock(
                    side_effect=[
                        _FakeResponse(200, {"id": "re_1", "status": "succeeded"}),
                        _FakeResponse(
                            200,
                            {
                                "id": "cs_1",
                                "status": "complete",
                                "payment_status": "paid",
                                "payment_intent": "pi_1",
                                "amount_total": 4000,
                                "currency": "eur",
                            },
                        ),
                    ]
                )
            )
            refund = gw.refund(
                RefundRequest(
                    provider_payment_id="pi_1",
                    provider_session_id="cs_1",
                    amount_minor=4000,
                    currency="EUR",
                    idempotency_key="ref-1",
                )
            )
            assert refund.succeeded is True
            snap = gw.fetch_attempt(provider_session_id="cs_1", provider_payment_id="pi_1")
            assert snap.outcome == "succeeded"


@pytest.mark.usefixtures("simulated_stripe")
class CardPageViewTests(TestCase):
    def setUp(self):
        cache.clear()
        self.addCleanup(cache.clear)
        _enable_stripe()
        self.scenario = build_scenario(prefix="cardp", open_request=False, reward_eur_cents=3_000)
        self.order = posting_order_for(self.scenario.delivery_request)

    def _open_owner_attempt(self, *, local_currency: bool = False) -> PaymentAttempt:
        return open_mock_checkout(self.order, local_currency=local_currency)

    def _open_guest_attempt(
        self, *, lang: str = "fr", email: str = "relative@example.com", local_currency: bool = True
    ) -> PaymentAttempt:
        issued = create_guest_link(
            order_id=self.order.pk,
            actor_id=self.scenario.sender.pk,
            communication_language=lang,
        )
        with override_settings(TRANSACTIONAL_EMAIL_ENABLED=bool(email)):
            return open_mock_checkout(
                self.order,
                actor_id=None,
                guest_link=issued.link,
                guest_email=email,
                local_currency=local_currency,
            )

    def test_token_round_trip_and_rejection_of_tampered_or_unknown(self):
        attempt = self._open_owner_attempt()
        token = card_page_token(attempt)
        assert "." in token
        assert resolve_card_page_attempt(token).pk == attempt.pk

        for bad in (
            "",
            "not-a-token",
            f"{attempt.pk}.tampered",
            f"{attempt.pk + 9999}.{token.split('.', 1)[1]}",
            card_page_token(999_999_999),
            token[:-1] + ("A" if token[-1] != "A" else "B"),
            "x" * 300,
        ):
            with self.subTest(bad=bad[:30]):
                assert resolve_card_page_attempt(bad) is None
                resp = Client().get(reverse("payment-card-page", args=[bad or "empty"]))
                assert resp.status_code == 404
                _assert_card_headers(resp)
                assert CARD_COPY["en"]["inactive_title"] in unescape(
                    visible_page_text(resp.content.decode())
                )

    def test_open_owner_card_page_renders_pay_state_headers_and_withholds_secrets(self):
        self.scenario.sender.preferred_language = "en"
        self.scenario.sender.save(update_fields=["preferred_language"])
        attempt = self._open_owner_attempt(local_currency=True)
        assert attempt.checkout_url.endswith(f"/pay/card/{card_page_token(attempt)}")
        assert attempt.checkout_request["customer_email"] == self.scenario.sender.email
        assert attempt.checkout_request["card_page_url"] == attempt.checkout_url

        path = urlsplit(attempt.checkout_url).path
        resp = Client().get(path)
        assert resp.status_code == 200
        nonce = _assert_card_headers(resp)
        html = resp.content.decode()
        # No card saved in Google Pay yet must not hide its button.
        assert 'googlePay: "always"' in html
        assert '<meta name="referrer" content="strict-origin">' in html
        assert f'<script nonce="{nonce}" src="https://js.stripe.com/dahlia/stripe.js"></script>' in html
        assert html.count(f'nonce="{nonce}"') >= 2

        data = _extract_page_data(html)
        assert data["key"] == "pk_test_simulated"
        assert data["client_secret"] == f"{attempt.provider_session_id}_secret_sim"
        assert data["locale"] == "en"
        assert data["local"] is True
        assert data["done"] == f"{attempt.checkout_request['success_url']}&lang=en"
        assert data["notes"] == {
            "Africa/Algiers": GUEST_COPY["en"]["euros_DZ"],
            "Africa/Tunis": GUEST_COPY["en"]["euros_TN"],
        }
        assert all(f["family"] == "DM Sans" and "/assets/fonts/dmsans.woff2" in f["src"] for f in data["fonts"])
        assert data["texts"]["refused_title"] == CARD_COPY["en"]["refused_title"]

        # Fresh nonce on every response.
        resp2 = Client().get(path)
        assert _assert_card_headers(resp2) != nonce

        # Owner's email and parcel/party details never appear on the card page.
        assert_page_withholds(
            html,
            self.scenario.sender.email,
            self.scenario.traveler.email,
            self.scenario.delivery_request.title,
            self.scenario.delivery_request.tracking_number,
        )

    def test_guest_card_page_shows_receipt_email_uses_link_language_and_hides_owner(self):
        attempt = self._open_guest_attempt(lang="ar", email="aunt@example.com")
        assert attempt.checkout_request["customer_email"] == "aunt@example.com"
        path = urlsplit(attempt.checkout_url).path

        resp = Client().get(path)
        assert resp.status_code == 200
        _assert_card_headers(resp)
        html = resp.content.decode()
        assert 'lang="ar" dir="rtl"' in html
        assert "aunt@example.com" in visible_page_text(html)
        data = _extract_page_data(html)
        assert data["locale"] == "ar"
        assert all(
            f["family"] == "Noto Sans Arabic" and "/assets/fonts/notosansarabic.woff2" in f["src"]
            for f in data["fonts"]
        )
        assert "&payer=" in data["done"] and data["done"].endswith("&lang=ar")
        assert_page_withholds(
            html,
            self.scenario.sender.email,
            self.scenario.traveler.email,
            self.scenario.delivery_request.title,
            self.scenario.delivery_request.tracking_number,
        )

        # ?lang= and Accept-Language override the link's default language.
        fr = Client().get(path, {"lang": "fr"})
        assert 'lang="fr" dir="ltr"' in fr.content.decode()
        assert _extract_page_data(fr.content.decode())["locale"] == "fr"
        en_browser = Client().get(path, HTTP_ACCEPT_LANGUAGE="en-US,en;q=0.9")
        assert 'lang="en"' in en_browser.content.decode()

    def test_post_method_is_refused(self):
        attempt = self._open_owner_attempt()
        resp = Client().post(urlsplit(attempt.checkout_url).path)
        assert resp.status_code == 405
        assert resp["Referrer-Policy"] == "strict-origin"
        assert "no-store" in resp["Cache-Control"]

    def test_step_1_throttled_returns_unavailable_429_with_headers(self):
        attempt = self._open_owner_attempt()
        with mock.patch("apps.finance.card_web._throttled", return_value=True):
            resp = Client().get(urlsplit(attempt.checkout_url).path)
        assert resp.status_code == 429
        _assert_card_headers(resp)
        html = resp.content.decode()
        assert CARD_COPY["en"]["unavailable_title"] in unescape(visible_page_text(html))
        assert 'href="?lang=en"' in html

    def test_step_4_only_a_payment_that_may_have_moved_money_goes_to_the_return_page(self):
        attempt = self._open_owner_attempt()
        path = urlsplit(attempt.checkout_url).path
        done = f"{attempt.checkout_request['success_url']}&lang=fr"
        held = {"status": PaymentAttempt.Status.FAILED, "failure_code": "amount_mismatch"}

        for label, update, location in (
            ("succeeded", {"status": PaymentAttempt.Status.SUCCEEDED}, done),
            ("processing", {"status": PaymentAttempt.Status.PROCESSING}, done),
            ("held", held, done),
            ("failed", {"status": PaymentAttempt.Status.FAILED}, None),
            ("expired", {"status": PaymentAttempt.Status.EXPIRED}, None),
            ("cancelled", {"status": PaymentAttempt.Status.CANCELLED}, None),
            ("created", {"status": PaymentAttempt.Status.CREATED}, None),
            ("closing", {"close_requested_at": timezone.now()}, None),
            ("chargily", {"provider": "chargily"}, None),
        ):
            with self.subTest(case=label):
                PaymentAttempt.objects.filter(pk=attempt.pk).update(
                    provider="stripe",
                    status=PaymentAttempt.Status.CHECKOUT_PENDING,
                    close_requested_at=None,
                    failure_code="",
                )
                PaymentAttempt.objects.filter(pk=attempt.pk).update(**update)
                resp = Client().get(path, {"lang": "fr"})
                assert resp.status_code == (302 if location else 404)
                assert resp.get("Location") == location
                assert "card-data" not in resp.content.decode()
                _assert_card_headers(resp)

    def test_a_checkout_paid_while_it_was_being_closed_goes_to_the_return_page(self):
        attempt = self._open_owner_attempt()
        PaymentAttempt.objects.filter(pk=attempt.pk).update(close_requested_at=timezone.now())
        paid = mock.Mock(
            publishable_key="pk_test_simulated",
            card_page_session=mock.Mock(return_value=CardPageSession(status="complete")),
        )
        with mock.patch("apps.finance.card_web.get_gateway", return_value=paid):
            resp = Client().get(urlsplit(attempt.checkout_url).path)
        assert resp.status_code == 302

    def test_step_5_mode_mismatch_and_provider_error_render_unavailable_503(self):
        attempt = self._open_owner_attempt()
        path = urlsplit(attempt.checkout_url).path

        # Mode mismatch under production enforcement stops before calling Stripe.
        PaymentAttempt.objects.filter(pk=attempt.pk).update(provider_mode="live")
        with (
            override_settings(SHIPTRIP_ENVIRONMENT="production", PAYMENTS_ENVIRONMENT="test"),
            mock.patch("apps.finance.card_web.get_gateway") as get_gw,
        ):
            resp = Client().get(path)
        assert resp.status_code == 503
        _assert_card_headers(resp)
        get_gw.assert_not_called()
        html = resp.content.decode()
        assert CARD_COPY["en"]["unavailable_title"] in unescape(visible_page_text(html))
        assert 'href="?lang=en"' in html

        # ProviderError never leaks provider message text and never 500s.
        PaymentAttempt.objects.filter(pk=attempt.pk).update(provider_mode="test")
        failing = mock.Mock(
            publishable_key="pk_test_simulated",
            card_page_session=mock.Mock(
                side_effect=ProviderUnavailable("secret-provider-stacktrace-detail")
            ),
        )
        with mock.patch("apps.finance.card_web.get_gateway", return_value=failing):
            resp = Client().get(path)
        assert resp.status_code == 503
        _assert_card_headers(resp)
        assert "secret-provider-stacktrace-detail" not in resp.content.decode()
        assert 'href="?lang=en"' in resp.content.decode()

        # Missing publishable key also answers 503 unavailable.
        no_pk = mock.Mock(publishable_key="")
        with mock.patch("apps.finance.card_web.get_gateway", return_value=no_pk):
            resp = Client().get(path)
        assert resp.status_code == 503
        _assert_card_headers(resp)

    def test_step_6_session_statuses_complete_expired_and_other(self):
        attempt = self._open_owner_attempt()
        path = urlsplit(attempt.checkout_url).path

        for session, expected_status, marker in (
            (CardPageSession(status="complete"), 302, None),
            (CardPageSession(status="expired"), 404, CARD_COPY["en"]["inactive_title"]),
            (CardPageSession(status="weird"), 503, CARD_COPY["en"]["unavailable_title"]),
            (CardPageSession(status="open", client_secret=""), 503, CARD_COPY["en"]["unavailable_title"]),
        ):
            with self.subTest(session_status=session.status):
                gw = mock.Mock(
                    publishable_key="pk_test_simulated",
                    card_page_session=mock.Mock(return_value=session),
                )
                with mock.patch("apps.finance.card_web.get_gateway", return_value=gw):
                    resp = Client().get(path)
                assert resp.status_code == expected_status
                _assert_card_headers(resp)
                if expected_status == 302:
                    assert resp["Location"] == f"{attempt.checkout_request['success_url']}&lang=en"
                else:
                    assert marker in unescape(visible_page_text(resp.content.decode()))

    def test_client_secret_and_token_never_enter_logs(self):
        attempt = self._open_owner_attempt()
        token = card_page_token(attempt)
        path = f"/pay/card/{token}"
        secret = "cs_test_secret_NEVER_LOG_THIS_VALUE"
        gw = mock.Mock(
            publishable_key="pk_test_simulated",
            card_page_session=mock.Mock(
                return_value=CardPageSession(status="open", client_secret=secret)
            ),
        )
        records: list[str] = []

        class _Capture(logging.Handler):
            def emit(self, record):
                records.append(self.format(record) + " " + repr(record.__dict__))

        handler = _Capture()
        root = logging.getLogger()
        root.addHandler(handler)
        try:
            with mock.patch("apps.finance.card_web.get_gateway", return_value=gw):
                assert Client().get(path).status_code == 200
        finally:
            root.removeHandler(handler)
        combined = "\n".join(records)
        assert secret not in combined
        assert token not in combined

    def test_owner_payloads_never_expose_a_guest_attempts_checkout_url_or_token(self):
        guest_attempt = self._open_guest_attempt(lang="en", email="friend@example.com")
        guest_token = card_page_token(guest_attempt)
        guest_url = guest_attempt.checkout_url
        assert guest_token in guest_url

        owner = APIClient()
        owner.force_authenticate(self.scenario.sender)
        ref = str(self.order.public_reference)
        for url in (
            reverse("finance-order-detail", args=[ref]),
            reverse("finance-order-guest-link", args=[ref]),
            f"/api/parcels/{self.scenario.delivery_request.pk}/posting-deposit",
        ):
            res = owner.get(url)
            assert res.status_code == 200, (url, res.content)
            body = json.dumps(res.json(), default=str)
            assert guest_url not in body
            assert guest_token not in body
            assert "friend@example.com" not in body

        # Starting checkout as owner settles/replaces the guest attempt and returns
        # only the owner's own attempt's URL, never the guest's.
        own_res = owner.post(
            reverse("finance-order-checkout", args=[ref]),
            {"provider": "stripe"},
            format="json",
        )
        assert own_res.status_code == 201
        assert own_res.data["checkout_url"] != guest_url
        assert guest_token not in json.dumps(own_res.data, default=str)

    def test_privacy_middleware_protects_card_path_even_on_500(self):
        middleware = GuestPagePrivacyMiddleware(lambda req: HttpResponse("boom", status=500))
        req = RequestFactory().get("/pay/card/1.secret")
        resp = middleware(req)
        assert resp.status_code == 500
        assert resp["Referrer-Policy"] == "strict-origin"
        assert {"private", "no-store"} <= {
            part.strip() for part in resp["Cache-Control"].split(",")
        }


@pytest.mark.usefixtures("simulated_stripe")
class CardPageAccountDeletionTests(TestCase):
    """Owner email frozen in PaymentAttempt.checkout_request is erased on account deletion."""

    def setUp(self):
        cache.clear()
        self.addCleanup(cache.clear)
        _enable_stripe()
        self.scenario = build_scenario(prefix="carddel", open_request=False)
        self.order = posting_order_for(self.scenario.delivery_request)

    def test_open_checkout_blocks_deletion_so_recoverable_request_stays_intact(self):
        attempt = open_mock_checkout(self.order)
        PaymentAttempt.objects.filter(pk=attempt.pk).update(
            status=PaymentAttempt.Status.CREATED,
            provider_session_id="",
            checkout_url="",
        )
        assert BLOCKER_PAYMENTS in blockers_for(self.scenario.sender)

        # Without finish_open, deletion is refused with pending_payments.
        with self.assertRaises(AccountDeletionRefused) as refused:
            delete_account(self.scenario.sender, password="Sup3rStrongPass!")
        assert BLOCKER_PAYMENTS in refused.exception.fields["blockers"]
        attempt.refresh_from_db()
        assert attempt.checkout_request["customer_email"] == self.scenario.sender.email

        # Even with finish_open=True, a settling payment blocks erasure and keeps
        # its checkout_request intact until it finishes.
        PaymentAttempt.objects.filter(pk=attempt.pk).update(
            status=PaymentAttempt.Status.PROCESSING,
        )
        erased = delete_account(
            self.scenario.sender, password="Sup3rStrongPass!", finish_open=True
        )
        assert erased is False
        attempt.refresh_from_db()
        assert attempt.checkout_request["customer_email"] == self.scenario.sender.email

    def test_erasing_account_wipes_owner_email_from_terminal_checkout_requests_only(self):
        owner_email = self.scenario.sender.email
        owner_attempt = open_mock_checkout(self.order)
        assert owner_attempt.checkout_request["customer_email"] == owner_email
        PaymentAttempt.objects.filter(pk=owner_attempt.pk).update(
            status=PaymentAttempt.Status.EXPIRED,
            checkout_final_at=timezone.now(),
        )

        # Also record a terminal guest attempt on the same order: its guest email
        # belongs to the guest, not the deleted owner.
        issued = create_guest_link(
            order_id=self.order.pk, actor_id=self.scenario.sender.pk
        )
        with override_settings(TRANSACTIONAL_EMAIL_ENABLED=True):
            guest_attempt = open_mock_checkout(
                self.order,
                actor_id=None,
                guest_link=issued.link,
                guest_email="relative@example.com",
            )
        PaymentAttempt.objects.filter(pk=guest_attempt.pk).update(
            status=PaymentAttempt.Status.FAILED,
            checkout_final_at=timezone.now(),
        )

        # Close the parcel request so the member has no remaining blockers.
        from apps.parcels.services import cancel_delivery_request

        cancel_delivery_request(
            request_id=self.scenario.delivery_request.pk,
            actor_id=self.scenario.sender.pk,
        )
        assert blockers_for(self.scenario.sender) == ()

        erased = delete_account(self.scenario.sender, password="Sup3rStrongPass!")
        assert erased is True

        owner_attempt.refresh_from_db()
        guest_attempt.refresh_from_db()
        assert owner_attempt.checkout_request["customer_email"] == ""
        assert owner_email not in json.dumps(owner_attempt.checkout_request)
        # Guest's email is untouched.
        assert guest_attempt.checkout_request["customer_email"] == "relative@example.com"
