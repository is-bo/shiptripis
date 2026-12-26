"""Tests for payout account setup and management fully inside Wassla.

Covers every section of the inside-Wassla payout account specification:
1. Pre-creation setup link and browser-token account creation on the setup page.
2. Server-decided embedded form session (`setup`, `needs_info`, `manage`).
3. Wassla email confirmation code (`EmailChallenge` purpose `payout`) and
   15-minute signed confirmation binding.
4. Bank-account change detection, audit, notification, email, concurrency and
   destination review interaction.
5. Stored requirement errors and future requirements, post-setup notices,
   persistent reminder jobs and notification resolution.
6. Plain-language requirement guide, mobile read-model allowlist/privacy, staff
   console wording and all three languages (EN/FR/AR).
7. Removal of Express dashboard surfaces and retirement of old-kind accounts.
"""

from __future__ import annotations

import html as html_lib
import json
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from urllib.parse import parse_qs, urlparse

import pytest
from django.core.cache import cache
from django.db import connection, connections
from django.test import Client, TransactionTestCase, override_settings
from django.urls import NoReverseMatch, reverse
from django.utils import timezone

from apps.accounts.email_challenge import (
    can_deliver_challenge,
    confirm_email_code,
)
from apps.accounts.models import EmailChallenge, PasswordResetCode
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance import jobs as finance_jobs
from apps.finance import payout_account_api
from apps.finance import payout_accounts as accounts
from apps.finance import payout_destination
from apps.finance import payout_requirements as req_guide
from apps.finance.models import (
    FinanceHold,
    PayoutProviderOperation,
    ScheduledJob,
    StripePayoutAccount,
)
from apps.finance.payout_accounts import (
    STATE_OPEN,
    STATE_PAGE,
    STRIPE_CONNECTED_ACCOUNT_AGREEMENT_URL,
    ChangeConfirmationRequired,
    FormUnavailable,
    PreferenceChanged,
    decide_form_session,
    ensure_account,
    evaluate_readiness,
    refresh_account,
    resolve_state,
    retire_account,
    setup_form_session,
    sign_change_confirmation,
    sign_onboarding_state,
)
from apps.finance.payout_mobile import payout_summary
from apps.finance.payout_profiles import set_preference
from apps.finance.payout_setup_web import SETUP_COOKIE_NAME, SETUP_COPY
from apps.finance.providers import stripe_connect
from apps.finance.providers.base import ProviderCheckoutRejected, ProviderUnavailable
from apps.notifications import backlog, outbox, resolution, wording
from apps.notifications.models import Notification, OutboundMessage

from .factories import enable_test_chargily, make_user
from .payout_execution_harness import H3_SETTINGS, build_stripe_payout
from .test_f1_setup_freeze import in_own_connection
from .test_phase8fh2_accounts import (
    H2,
    PLATFORM,
    FakeGateway,
    bind_version,
    make_account,
    method_of,
    ready_snapshot,
    snapshot,
)
from .test_phase8fh2_adapter import FakeResponse, FakeSession, account_body
from .test_phase8fh3_concurrency import _seed_admin_roles, _seed_settings
from .test_phase8fh6a_mobile import FlakyGateway, HookedGateway, client_for, preference

SETUP_URL = "/payouts/stripe/setup"
ONBOARDING_URL = "/api/payouts/methods/stripe/onboarding"


@pytest.fixture(autouse=True)
def _clean_cache():
    cache.clear()
    yield
    cache.clear()


@pytest.fixture
def configured(db):
    enable_test_chargily()
    with override_settings(**{**H2, "STRIPE_CONNECT_ALLOWED_COUNTRIES": ["FR", "DE", "GB", "CH", "US", "CA"]}):
        yield


@pytest.fixture
def traveler(configured):
    user = make_user("inside-traveler@example.com", is_email_verified=True)
    set_preference(actor=user, currency="EUR", enabled=True, country="FR", expected_revision=0)
    return user


def _patch_gateway(monkeypatch, gateway):
    monkeypatch.setattr(accounts, "get_connect_gateway", lambda **kw: gateway)
    monkeypatch.setattr(payout_account_api, "get_connect_gateway", lambda **kw: gateway)
    return gateway


def _open_page_browser(user, *, api_client=None, lang="en"):
    api = api_client or client_for(user)
    linked = api.post(ONBOARDING_URL, {}, format="json")
    assert linked.status_code == 201, linked.data
    browser = Client()
    url = linked.data["onboarding_url"]
    opened = browser.get(url)
    assert opened.status_code == 302
    return browser, linked.data["onboarding_url"], opened["Location"]


def _post_json(browser, payload):
    return browser.post(
        SETUP_URL,
        json.dumps(payload),
        content_type="application/json",
    )


def _latest_plaintext_code(user, *, purpose="payout") -> str:
    row = (
        EmailChallenge.objects.filter(user=user, purpose=purpose)
        .order_by("-sent_at", "-pk")
        .first()
    )
    assert row is not None
    msg = OutboundMessage.objects.get(key=f"account_challenge:{row.pk}")
    return outbox.resolve_secret(msg)


# ---------------------------------------------------------------------------
# Section 1: Account creation moves to the setup page
# ---------------------------------------------------------------------------


class TestSection1AccountCreationOnPage:
    def test_onboarding_post_checks_gates_and_creates_no_account(self, traveler, monkeypatch):
        gateway = _patch_gateway(monkeypatch, FakeGateway())
        api = client_for(traveler)
        response = api.post(ONBOARDING_URL, {}, format="json")
        assert response.status_code == 201, response.data
        assert gateway.calls == []
        assert not StripePayoutAccount.objects.exists()
        assert not PayoutProviderOperation.objects.exists()
        state = parse_qs(urlparse(response.data["onboarding_url"]).query)["state"][0]
        payload = accounts.read_onboarding_state(state, purpose=STATE_OPEN)
        method = method_of(traveler)
        assert payload["u"] == traveler.pk
        assert payload["m"] == str(method.public_reference)
        assert payload["v"] == str(method.current_version.public_reference)
        assert payload["a"] == ""
        assert payload["p"] == PLATFORM
        assert payload["d"] == "test"

    @pytest.mark.parametrize("lang", ["en", "fr", "ar"])
    def test_pre_creation_start_screen_shows_agreement_and_stripe_js(self, traveler, lang):
        traveler.preferred_language = lang
        traveler.save(update_fields=["preferred_language"])
        browser, _, location = _open_page_browser(traveler)
        page = browser.get(location)
        assert page.status_code == 200
        body = page.content.decode()
        text = html_lib.unescape(body)
        assert STRIPE_CONNECTED_ACCOUNT_AGREEMENT_URL in body
        assert SETUP_COPY[lang]["agreement_link"] in text
        assert SETUP_COPY[lang]["start_continue"] in text
        assert 'id="stripe-js"' in body and "https://js.stripe.com/v3/" in body
        assert 'id="stripe-connect-js"' in body and "https://connect-js.stripe.com/v1.0/connect.js" in body
        assert "connect-src 'self' https://api.stripe.com" in page["Content-Security-Policy"]
        assert page.get("Cross-Origin-Opener-Policy") != "unsafe-none"

    @pytest.mark.parametrize(
        "payload",
        [
            {"action": "create_account", "account_token": ""},
            {"action": "create_account", "account_token": "   "},
            {"action": "create_account", "account_token": "tok_123456"},
            {"action": "create_account", "account_token": "acct_123456"},
            {"action": "create_account", "account_token": "ct_"},
            {"action": "create_account", "account_token": "ct_bad-char"},
            {"action": "create_account", "account_token": "ct_" + "a" * 201},
            {"action": "create_account", "account_token": "ct_valid1", "extra": "no"},
            {"action": "unknown_action"},
        ],
    )
    def test_invalid_account_token_or_payload_is_refused_before_stripe(
        self, traveler, monkeypatch, payload
    ):
        gateway = _patch_gateway(monkeypatch, FakeGateway())
        browser, _, _ = _open_page_browser(traveler)
        response = _post_json(browser, payload)
        assert response.status_code == 400
        assert response.json() == {"code": "invalid_request"}
        assert gateway.calls == []
        assert not StripePayoutAccount.objects.exists()
        assert not PayoutProviderOperation.objects.exists()
        assert not AdminAuditLog.objects.filter(action="payout_account.agreement_accepted").exists()

    def test_malformed_and_oversized_post_bodies_are_refused(self, traveler, monkeypatch):
        gateway = _patch_gateway(monkeypatch, FakeGateway())
        browser, _, _ = _open_page_browser(traveler)
        bad_json = browser.post(SETUP_URL, "{not-json", content_type="application/json")
        assert bad_json.status_code == 400 and bad_json.json() == {"code": "invalid_request"}
        too_big = browser.post(
            SETUP_URL,
            json.dumps({"action": "create_account", "account_token": "ct_" + "a" * 5000}),
            content_type="application/json",
        )
        assert too_big.status_code == 400 and too_big.json() == {"code": "invalid_request"}
        assert gateway.calls == []

    def test_valid_token_creates_account_audits_agreement_provisions_schedule_and_advances_cookie(
        self, traveler, monkeypatch, caplog
    ):
        token = "ct_1TESTacceptagreement123"
        _patch_gateway(
            monkeypatch,
            FakeGateway(
                create=snapshot(payout_schedule_interval="daily"),
                retrieve=snapshot(payout_schedule_interval="manual"),
            ),
        )
        browser, _, _ = _open_page_browser(traveler)
        with caplog.at_level("DEBUG"):
            response = _post_json(
                browser, {"action": "create_account", "account_token": token}
            )
        assert response.status_code == 200, response.json()
        assert response.json() == {
            "client_secret": "accs_secret_x",
            "component": "account-onboarding",
        }
        account = StripePayoutAccount.objects.get(traveler=traveler)
        assert account.payout_schedule_interval == "manual"
        op = PayoutProviderOperation.objects.get(kind="account_create")
        assert op.status == "accepted" and op.account_token == ""

        # Cookie moved forward to name the newly created account.
        cookie_val = response.cookies[SETUP_COOKIE_NAME].value
        cookie_payload = accounts.read_onboarding_state(cookie_val, purpose=STATE_PAGE)
        assert cookie_payload["a"] == str(account.public_reference)

        # Agreement acceptance audit row records URL and mode, never the token.
        audit = AdminAuditLog.objects.get(
            actor=traveler, action="payout_account.agreement_accepted"
        )
        assert audit.after["agreement_url"] == STRIPE_CONNECTED_ACCOUNT_AGREEMENT_URL
        assert audit.after["mode"] == "test"
        assert audit.after["country"] == "FR"
        assert token not in json.dumps(audit.after)
        assert token not in caplog.text

        # Creating a second time on the advanced cookie is refused (account already exists).
        second = _post_json(
            browser, {"action": "create_account", "account_token": "ct_1TESTsecond"}
        )
        assert second.status_code == 400 and second.json() == {"code": "setup_link_expired"}

    def test_replay_inside_window_sends_stored_token_never_newer_one(self, traveler, monkeypatch):
        first_token = "ct_1TESTstoredtoken"
        newer_token = "ct_1TESTnewertoken"
        browser, _, _ = _open_page_browser(traveler)

        down = _patch_gateway(monkeypatch, FakeGateway(create=ProviderUnavailable("timeout")))
        first = _post_json(
            browser, {"action": "create_account", "account_token": first_token}
        )
        assert first.status_code == 502 and first.json() == {"code": "stripe_unavailable"}
        op = PayoutProviderOperation.objects.get(kind="account_create")
        assert op.status == "unknown" and op.account_token == first_token

        up = _patch_gateway(monkeypatch, FakeGateway(create=snapshot()))
        second = _post_json(
            browser, {"action": "create_account", "account_token": newer_token}
        )
        assert second.status_code == 200, second.json()
        sent_first = [kw for name, kw in down.calls if name == "create_account"][0]
        sent_second = [kw for name, kw in up.calls if name == "create_account"][0]
        assert sent_second["idempotency_key"] == sent_first["idempotency_key"]
        assert sent_second["account_token"] == first_token
        assert newer_token not in json.dumps(up.calls, default=str)
        op.refresh_from_db()
        assert op.status == "accepted" and op.account_token == ""

    def test_refused_token_marks_attempt_failed_clears_token_and_uses_new_attempt(
        self, traveler, monkeypatch
    ):
        expired_token = "ct_1TESTexpiredtoken"
        fresh_token = "ct_1TESTfreshtoken"
        browser, _, _ = _open_page_browser(traveler)

        _patch_gateway(
            monkeypatch,
            FakeGateway(
                create=ProviderCheckoutRejected(
                    "Token already used or expired", provider_code="token_already_used"
                )
            ),
        )
        first = _post_json(
            browser, {"action": "create_account", "account_token": expired_token}
        )
        assert first.status_code == 502 and first.json() == {"code": "stripe_unavailable"}
        v1 = PayoutProviderOperation.objects.get(kind="account_create")
        assert v1.status == "failed" and v1.account_token == ""

        up = _patch_gateway(monkeypatch, FakeGateway(create=snapshot()))
        second = _post_json(
            browser, {"action": "create_account", "account_token": fresh_token}
        )
        assert second.status_code == 200, second.json()
        v2 = PayoutProviderOperation.objects.exclude(pk=v1.pk).get(kind="account_create")
        assert v2.idempotency_key != v1.idempotency_key
        assert v2.status == "accepted" and v2.account_token == ""
        sent = [kw for name, kw in up.calls if name == "create_account"][0]
        assert sent["account_token"] == fresh_token

    def test_country_changed_before_and_during_creation(self, traveler, monkeypatch):
        gateway = _patch_gateway(monkeypatch, FakeGateway(create=snapshot(country="FR")))
        browser, _, _ = _open_page_browser(traveler)

        # Country changed before clicking Continue -> old page cookie is stale.
        api = client_for(traveler)
        revs = api.get("/api/payouts/methods").json()["revisions"]
        assert preference(api, "eur_only", eur=revs["EUR"], dzd=revs["DZD"], country="DE").status_code == 200
        stale = _post_json(
            browser, {"action": "create_account", "account_token": "ct_1TESTstale"}
        )
        assert stale.status_code == 400 and stale.json() == {"code": "setup_link_expired"}
        assert gateway.calls == []

        # New link for DE; attempt to switch back to FR while creation is in flight -> 409.
        browser2, _, _ = _open_page_browser(traveler, api_client=api)
        in_flight_answers = []

        def switch_country():
            cur = api.get("/api/payouts/methods").json()["revisions"]
            in_flight_answers.append(
                preference(api, "eur_only", eur=cur["EUR"], dzd=cur["DZD"], country="FR")
            )

        _patch_gateway(
            monkeypatch,
            HookedGateway(
                during="create_account",
                hook=switch_country,
                create=snapshot(country="DE"),
            ),
        )
        created = _post_json(
            browser2, {"action": "create_account", "account_token": "ct_1TESTde"}
        )
        assert created.status_code == 200
        assert in_flight_answers[0].status_code == 409
        assert in_flight_answers[0].data["code"] == "payout_setup_in_progress"
        assert StripePayoutAccount.objects.get(traveler=traveler).declared_country == "DE"

    def test_another_travelers_state_cannot_be_used(self, traveler, monkeypatch):
        other = make_user("inside-other@example.com", is_email_verified=True)
        set_preference(actor=other, currency="EUR", enabled=True, country="FR", expected_revision=0)
        gateway = _patch_gateway(monkeypatch, FakeGateway())
        browser, _, _ = _open_page_browser(traveler)

        # Swap the user id in the cookie payload -> signature fails, refused.
        other_method = method_of(other)
        bad_cookie = sign_onboarding_state(
            user=traveler, method=other_method, purpose=STATE_PAGE
        )
        browser.cookies[SETUP_COOKIE_NAME] = bad_cookie
        resp = _post_json(
            browser, {"action": "create_account", "account_token": "ct_1TESTother"}
        )
        assert resp.status_code == 400 and resp.json() == {"code": "setup_link_expired"}
        assert gateway.calls == []

    def test_schedule_failure_after_creation_still_advances_cookie(self, traveler, monkeypatch):
        browser, _, _ = _open_page_browser(traveler)
        _patch_gateway(
            monkeypatch,
            FlakyGateway(
                failing="schedule", create=snapshot(payout_schedule_interval="daily")
            ),
        )
        failed = _post_json(
            browser, {"action": "create_account", "account_token": "ct_1TESTschedfail"}
        )
        assert failed.status_code == 502 and failed.json() == {"code": "stripe_unavailable"}
        account = StripePayoutAccount.objects.get(traveler=traveler)
        advanced = accounts.read_onboarding_state(
            failed.cookies[SETUP_COOKIE_NAME].value, purpose=STATE_PAGE
        )
        assert advanced["a"] == str(account.public_reference)

        # Next form_secret request on the same browser finishes schedule provisioning.
        ok_gw = _patch_gateway(
            monkeypatch, FakeGateway(retrieve=snapshot(payout_schedule_interval="manual"))
        )
        retry = _post_json(browser, {"action": "form_secret"})
        assert retry.status_code == 200
        assert ("set_payout_schedule", (account.provider_account_id, "manual")) in ok_gw.calls

    def test_lost_response_during_creation_recovers_on_reload_and_refuses_other_declaration_or_country(
        self, traveler, monkeypatch
    ):
        # 1. Open setup page: browser cookie names declaration_1 and no account.
        browser, _, _ = _open_page_browser(traveler)
        old_cookie = browser.cookies[SETUP_COOKIE_NAME].value
        old_payload = accounts.read_onboarding_state(old_cookie, purpose=STATE_PAGE)
        assert old_payload["a"] == ""

        # Account is created and bound server-side, but the HTTP response never reaches the phone.
        account = ensure_account(
            actor=traveler,
            country="FR",
            account_token="ct_1TESTlostresp",
            gateway=FakeGateway(create=snapshot(country="FR")),
        )
        # Reloading with the old cookie resolves to that bound account, continues without agreement
        # and advances the cookie so form_secret succeeds.
        gw = _patch_gateway(monkeypatch, FakeGateway(retrieve=snapshot(country="FR")))
        reloaded = browser.get(SETUP_URL)
        assert reloaded.status_code == 200
        body = reloaded.content.decode()
        assert SETUP_COPY["en"]["start_title"] in html_lib.unescape(body)
        assert 'id="agreement-step"' not in body
        assert SETUP_COOKIE_NAME in reloaded.cookies
        upgraded = accounts.read_onboarding_state(
            reloaded.cookies[SETUP_COOKIE_NAME].value, purpose=STATE_PAGE
        )
        assert upgraded["a"] == str(account.public_reference)
        secret_resp = _post_json(browser, {"action": "form_secret"})
        assert secret_resp.status_code == 200
        assert secret_resp.json()["client_secret"] == "accs_secret_x"
        assert gw.calls

        # Even without GET reload, POST form_secret with the old cookie also resolves to that account.
        raw_browser = Client()
        raw_browser.cookies[SETUP_COOKIE_NAME] = old_cookie
        assert _post_json(raw_browser, {"action": "form_secret"}).status_code == 200

        # Changing the declared country afterwards invalidates the old cookie.
        api = client_for(traveler)
        revs = api.get("/api/payouts/methods").json()["revisions"]
        assert (
            preference(api, "eur_only", eur=revs["EUR"], dzd=revs["DZD"], country="DE").status_code
            == 200
        )
        assert raw_browser.get(SETUP_URL).status_code == 400
        with pytest.raises(Exception) as exc:
            resolve_state(old_payload)
        assert exc.type.__name__ == "ValidationError"

    def test_lost_response_recovery_refuses_another_declaration_or_changed_country_creation(
        self, configured, monkeypatch
    ):
        # Case A: Another declaration for the same country (FR -> DE -> FR creates a new version).
        user_a = make_user("lost-decl-a@example.com", is_email_verified=True)
        set_preference(actor=user_a, currency="EUR", enabled=True, country="FR", expected_revision=0)
        decl1 = method_of(user_a).current_version
        browser_a, _, _ = _open_page_browser(user_a)
        stale_cookie_a = browser_a.cookies[SETUP_COOKIE_NAME].value
        set_preference(actor=user_a, currency="EUR", enabled=True, country="DE", expected_revision=1)
        set_preference(actor=user_a, currency="EUR", enabled=True, country="FR", expected_revision=2)
        decl3 = method_of(user_a).current_version
        assert decl3.public_reference != decl1.public_reference
        ensure_account(
            actor=user_a,
            country="FR",
            account_token="ct_1TESTotherdecl",
            gateway=FakeGateway(create=snapshot(account_id="acct_1TESTotherdecl", country="FR")),
        )
        _patch_gateway(
            monkeypatch,
            FakeGateway(retrieve=snapshot(account_id="acct_1TESTotherdecl", country="FR")),
        )
        resp_a = browser_a.get(SETUP_URL)
        assert resp_a.status_code == 400
        assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(resp_a.content.decode())
        assert browser_a.cookies[SETUP_COOKIE_NAME].value == stale_cookie_a

        # Case B: Country changed before creation (FR cookie, DE account created).
        user_b = make_user("lost-country-b@example.com", is_email_verified=True)
        set_preference(actor=user_b, currency="EUR", enabled=True, country="FR", expected_revision=0)
        browser_b, _, _ = _open_page_browser(user_b)
        set_preference(actor=user_b, currency="EUR", enabled=True, country="DE", expected_revision=1)
        ensure_account(
            actor=user_b,
            country="DE",
            account_token="ct_1TESTchangedcountry",
            gateway=FakeGateway(create=snapshot(account_id="acct_1TESTchangedcountry", country="DE")),
        )
        _patch_gateway(
            monkeypatch,
            FakeGateway(retrieve=snapshot(account_id="acct_1TESTchangedcountry", country="DE")),
        )
        resp_b = browser_b.get(SETUP_URL)
        assert resp_b.status_code == 400
        assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(resp_b.content.decode())

    @pytest.mark.parametrize(
        ("country", "expect_card_payments", "expect_mcc"),
        [
            ("FR", False, None),
            ("GB", False, None),
            ("CH", False, None),
            ("US", True, "4215"),
            ("CA", True, "4215"),
        ],
    )
    def test_country_capabilities_and_mcc_end_to_end(
        self, configured, country, expect_card_payments, expect_mcc
    ):
        user = make_user(f"inside-{country.lower()}@example.com", is_email_verified=True)
        set_preference(actor=user, currency="EUR", enabled=True, country=country, expected_revision=0)
        session = FakeSession(
            FakeResponse(body={"id": PLATFORM, "country": "FR", "default_currency": "eur"}),
            FakeResponse(body=account_body(country=country)),
        )
        gw = stripe_connect.StripeConnectGateway(
            secret_key="sk_test_inside",
            api_base="https://api.stripe.test",
            api_version="2026-03-25.dahlia",
            platform_account_id=PLATFORM,
            session=session,
        )
        ensure_account(actor=user, account_token=f"ct_1TEST{country}", gateway=gw)
        post = session.calls[1]["data"]
        assert post["capabilities[transfers][requested]"] == ["true"]
        assert "business_type" not in post
        assert post["account_token"] == [f"ct_1TEST{country}"]
        assert ("capabilities[card_payments][requested]" in post) is expect_card_payments
        if expect_mcc:
            assert post["business_profile[mcc]"] == [expect_mcc]
        else:
            assert "business_profile[mcc]" not in post


# ---------------------------------------------------------------------------
# Section 2: Which form opens, decided on the server at each secret request
# ---------------------------------------------------------------------------


class TestSection2FormModeDecision:
    def test_decide_form_session_matrix(self, traveler):
        # 1. Setup: details not submitted, no bank -> onboarding, bank on, no code.
        a1 = make_account(
            traveler,
            provider_account_id="acct_d1",
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
            requirement_codes=["external_account"],
        )
        d1 = decide_form_session(a1)
        assert (d1.mode, d1.component, d1.collect_external_account, d1.requires_code, d1.allowed) == (
            "setup", "account_onboarding", True, False, True
        )

        # 2a. Unfinished first setup with bank ALREADY on file (bank NOT due) ->
        #     bank collection OFF, no code.
        a1.eur_bank_present = True
        a1.external_account_id = "ba_1TESTexisting"
        a1.requirement_codes = ["individual.verification.document"]
        d2a = decide_form_session(a1, code_confirmed=False)
        assert (d2a.mode, d2a.component, d2a.collect_external_account, d2a.requires_code, d2a.allowed) == (
            "setup", "account_onboarding", False, False, True
        )

        # 2b. Unfinished first setup with bank ALREADY on file AND bank IS due ->
        #     bank collection ON, requires code (invariant: changing a bank on file needs a code).
        a1.requirement_codes = ["external_account"]
        d2b = decide_form_session(a1, code_confirmed=False)
        assert (d2b.mode, d2b.component, d2b.collect_external_account, d2b.requires_code, d2b.allowed) == (
            "setup", "account_onboarding", True, True, False
        )
        assert decide_form_session(a1, code_confirmed=True).allowed is True

        # 3. Details submitted, no bank on file -> setup, onboarding, bank on, no code.
        a1.details_submitted = True
        a1.eur_bank_present = False
        a1.external_account_id = ""
        d3 = decide_form_session(a1)
        assert (d3.mode, d3.component, d3.collect_external_account, d3.requires_code, d3.allowed) == (
            "setup", "account_onboarding", True, False, True
        )

        # 4. Needs info (non-bank due, bank on file) -> onboarding, bank OFF, no code.
        a1.eur_bank_present = True
        a1.external_account_id = "ba_1TESTexisting"
        a1.requirement_codes = ["individual.verification.document"]
        d4 = decide_form_session(a1)
        assert (
            d4.mode,
            d4.component,
            d4.collect_external_account,
            d4.requires_code,
            d4.allowed,
            d4.include_future_requirements,
        ) == ("needs_info", "account_onboarding", False, False, True, False)

        # 4b. Needs info for future-only codes -> onboarding, bank OFF, no code, future collection ON.
        a1.requirement_codes = []
        a1.future_requirement_codes = ["individual.address.line1"]
        d4b = decide_form_session(a1)
        assert (
            d4b.mode,
            d4b.component,
            d4b.collect_external_account,
            d4b.requires_code,
            d4b.allowed,
            d4b.include_future_requirements,
        ) == ("needs_info", "account_onboarding", False, False, True, True)

        # 4c. Needs info for future-only bank code -> bank ON, requires code.
        a1.future_requirement_codes = ["external_account"]
        d4c = decide_form_session(a1, code_confirmed=False)
        assert (
            d4c.mode,
            d4c.collect_external_account,
            d4c.requires_code,
            d4c.allowed,
            d4c.include_future_requirements,
        ) == ("needs_info", True, True, False, True)
        assert decide_form_session(a1, code_confirmed=True).allowed is True
        a1.future_requirement_codes = []

        # 5. Needs info (bank due, bank on file) -> onboarding, bank ON, requires code.
        a1.requirement_codes = ["external_account"]
        d5 = decide_form_session(a1, code_confirmed=False)
        assert (d5.mode, d5.component, d5.collect_external_account, d5.requires_code, d5.allowed) == (
            "needs_info", "account_onboarding", True, True, False
        )
        assert decide_form_session(a1, code_confirmed=True).allowed is True

        # 6. Explicit manage view from needs_info -> management, bank ON, requires code.
        a1.requirement_codes = ["individual.id_number"]
        d6 = decide_form_session(a1, requested_view="manage", code_confirmed=False)
        assert (d6.mode, d6.component, d6.collect_external_account, d6.requires_code, d6.allowed) == (
            "manage", "account_management", True, True, False
        )
        assert decide_form_session(a1, requested_view="manage", code_confirmed=True).allowed is True

        # 7. Ready account -> management, bank ON, requires code.
        a1.requirement_codes = []
        d7 = decide_form_session(a1, code_confirmed=False)
        assert (d7.mode, d7.component, d7.collect_external_account, d7.requires_code, d7.allowed) == (
            "manage", "account_management", True, True, False
        )

        # 8. Manage refused when details not submitted; disabled/hold/old controller refused.
        a1.details_submitted = False
        with pytest.raises(FormUnavailable):
            decide_form_session(a1, requested_view="manage", code_confirmed=True)
        a1.details_submitted = True
        a1.disabled_reason = "rejected.fraud"
        with pytest.raises(FormUnavailable):
            decide_form_session(a1, code_confirmed=True)
        a1.disabled_reason = ""
        FinanceHold.objects.create(
            account=a1, kind="compliance", reason_code="review", source_reference="x"
        )
        with pytest.raises(FormUnavailable):
            decide_form_session(a1, code_confirmed=True)

    def test_needs_info_and_ready_offer_manage_path_and_enforce_code_on_server(
        self, traveler, monkeypatch
    ):
        account = make_account(
            traveler,
            requirement_codes=["individual.verification.document"],
            requirement_errors=[
                {
                    "requirement": "individual.verification.document",
                    "code": "verification_document_blurry",
                }
            ],
        )
        method = bind_version(traveler, account)
        snap = ready_snapshot(
            requirement_codes=["individual.verification.document"],
            requirement_errors=(
                {
                    "requirement": "individual.verification.document",
                    "code": "verification_document_blurry",
                },
            ),
        )
        gw = _patch_gateway(monkeypatch, FakeGateway(retrieve=snap))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_PAGE
        )

        # Missing screen: shows plain-language guide + link into manage; form_secret has bank OFF.
        page = browser.get(SETUP_URL)
        assert page.status_code == 200
        text = html_lib.unescape(page.content.decode())
        assert SETUP_COPY["en"]["missing_title"] in text
        assert "Your ID document" in text
        assert "Not clear enough to read" in text
        assert "individual.verification.document" not in text
        assert "?view=manage&amp;lang=en" in page.content.decode()
        assert SETUP_COPY["en"]["change_details"] in text

        secret_resp = _post_json(browser, {"action": "form_secret"})
        assert secret_resp.status_code == 200
        assert secret_resp.json()["component"] == "account-onboarding"
        assert gw.calls[-1] == (
            "create_setup_form_session",
            {
                "account_id": account.provider_account_id,
                "component": "account_onboarding",
                "collect_external_account": False,
            },
        )

        # Trying to request manage without code -> 403 code_required and GET shows confirm_code.
        gw.calls.clear()
        blocked = _post_json(browser, {"action": "form_secret", "view": "manage"})
        assert blocked.status_code == 403 and blocked.json() == {"code": "code_required"}
        assert gw.calls == []
        manage_gate = browser.get(SETUP_URL, {"view": "manage"})
        assert manage_gate.status_code == 200
        assert SETUP_COPY["en"]["confirm_code_title"] in html_lib.unescape(
            manage_gate.content.decode()
        )
        assert "connect-js.stripe.com" not in manage_gate.content.decode()

        # Ready screen also offers the link into manage.
        cache.clear()
        _patch_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        ready_page = browser.get(SETUP_URL)
        assert ready_page.status_code == 200
        assert SETUP_COPY["en"]["change_details"] in html_lib.unescape(ready_page.content.decode())
        assert "?view=manage&amp;lang=en" in ready_page.content.decode()

    def test_ready_account_with_future_only_items_opens_missing_with_future_collection_and_then_ready(
        self, traveler, monkeypatch
    ):
        account = make_account(
            traveler,
            requirement_codes=[],
            future_requirement_codes=["individual.address.line1"],
            future_requirements_deadline=timezone.now() + timedelta(days=30),
        )
        method = bind_version(traveler, account)
        future_snap = ready_snapshot(
            requirement_codes=[],
            future_requirement_codes=("individual.address.line1",),
            future_current_deadline=int((timezone.now() + timedelta(days=30)).timestamp()),
        )
        gw = _patch_gateway(monkeypatch, FakeGateway(retrieve=future_snap))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_PAGE
        )

        # Ready with future-only item opens missing screen with form (bank hidden, no code)
        # and configures futureRequirements: "include".
        page = browser.get(SETUP_URL)
        assert page.status_code == 200
        html = page.content.decode()
        text = html_lib.unescape(html)
        assert SETUP_COPY["en"]["missing_title"] in text
        assert "Your address" in text
        assert 'id="payout-form"' in html
        assert '"include_future_requirements": true' in html
        assert 'setCollectionOptions({ fields: "currently_due", futureRequirements: "include" })' in html

        secret_resp = _post_json(browser, {"action": "form_secret"})
        assert secret_resp.status_code == 200
        assert secret_resp.json()["component"] == "account-onboarding"
        assert gw.calls[-1] == (
            "create_setup_form_session",
            {
                "account_id": account.provider_account_id,
                "component": "account_onboarding",
                "collect_external_account": False,
            },
        )

        # Leaving after everything is submitted and nothing is due any more -> ready.
        cache.clear()
        _patch_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        after = browser.get(SETUP_URL, {"left": "1"})
        assert after.status_code == 200
        after_text = html_lib.unescape(after.content.decode())
        assert SETUP_COPY["en"]["ready_title"] in after_text
        assert 'id="payout-form"' not in after.content.decode()

    def test_unfinished_first_setup_with_bank_already_on_file_opens_without_code_unless_bank_due(
        self, traveler, monkeypatch
    ):
        account = make_account(
            traveler,
            status="setup_required",
            details_submitted=False,
            payouts_enabled=False,
            eur_bank_present=True,
            external_account_id="ba_1TESTtypediban",
            requirement_codes=["individual.verification.document"],
            readiness_checked_at=timezone.now() - timedelta(minutes=5),
        )
        method = bind_version(traveler, account)
        snap_non_bank = snapshot(
            details_submitted=False,
            eur_bank_present=True,
            eur_bank_account_id="ba_1TESTtypediban",
            requirement_codes=["individual.verification.document"],
        )
        gw = _patch_gateway(monkeypatch, FakeGateway(retrieve=snap_non_bank))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_PAGE
        )

        # No code asked; bank collection is OFF.
        page = browser.get(SETUP_URL)
        assert page.status_code == 200
        text = html_lib.unescape(page.content.decode())
        assert SETUP_COPY["en"]["start_title"] in text
        assert SETUP_COPY["en"]["confirm_code_title"] not in text
        secret = _post_json(browser, {"action": "form_secret"})
        assert secret.status_code == 200
        assert gw.calls[-1] == (
            "create_setup_form_session",
            {
                "account_id": account.provider_account_id,
                "component": "account_onboarding",
                "collect_external_account": False,
            },
        )

        # When the bank itself is due while a bank is on file, a code IS still required.
        cache.clear()
        snap_bank_due = snapshot(
            details_submitted=False,
            eur_bank_present=True,
            eur_bank_account_id="ba_1TESTtypediban",
            requirement_codes=["external_account"],
        )
        gw2 = _patch_gateway(monkeypatch, FakeGateway(retrieve=snap_bank_due))
        gated = browser.get(SETUP_URL)
        assert gated.status_code == 200
        assert SETUP_COPY["en"]["confirm_code_title"] in html_lib.unescape(gated.content.decode())
        gw2.calls.clear()
        blocked = _post_json(browser, {"action": "form_secret"})
        assert blocked.status_code == 403 and blocked.json() == {"code": "code_required"}
        assert gw2.calls == []

    def test_bank_added_during_session_call_refuses_secret_under_lock(self, traveler):
        account = make_account(
            traveler,
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
            requirement_codes=["external_account"],
        )
        method = bind_version(traveler, account)
        payload = accounts.read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )

        class BankAddedMidCall(FakeGateway):
            def create_setup_form_session(
                self, *, account_id, component="account_onboarding", collect_external_account=True
            ):
                StripePayoutAccount.objects.filter(pk=account.pk).update(
                    eur_bank_present=True,
                    external_account_id="ba_1TESTaddedmidcall",
                )
                return super().create_setup_form_session(
                    account_id=account_id,
                    component=component,
                    collect_external_account=collect_external_account,
                )

        with pytest.raises(ChangeConfirmationRequired):
            setup_form_session(payload, gateway=BankAddedMidCall())
        assert not AdminAuditLog.objects.filter(
            action="payout_account.setup_form_opened"
        ).exists()

        # Also when the bank is added AND external_account clears mid-call: the
        # bank-collecting session created before the change is refused.
        StripePayoutAccount.objects.filter(pk=account.pk).update(
            eur_bank_present=False, external_account_id=""
        )

        class BankAddedAndClearedMidCall(FakeGateway):
            def create_setup_form_session(
                self, *, account_id, component="account_onboarding", collect_external_account=True
            ):
                StripePayoutAccount.objects.filter(pk=account.pk).update(
                    eur_bank_present=True,
                    external_account_id="ba_1TESTaddedmidcall2",
                    requirement_codes=["individual.verification.document"],
                )
                return super().create_setup_form_session(
                    account_id=account_id,
                    component=component,
                    collect_external_account=collect_external_account,
                )

        with pytest.raises(PreferenceChanged):
            setup_form_session(payload, gateway=BankAddedAndClearedMidCall())
        assert not AdminAuditLog.objects.filter(
            action="payout_account.setup_form_opened"
        ).exists()


# ---------------------------------------------------------------------------
# Section 3: Wassla's email confirmation code
# ---------------------------------------------------------------------------


class TestSection3WasslaCode:
    def test_send_confirm_audit_use_manage_and_expire_after_15_minutes(
        self, traveler, monkeypatch, caplog
    ):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        gw = _patch_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_PAGE
        )

        now = time.time()
        monkeypatch.setattr("django.core.signing.time.time", lambda: now)
        monkeypatch.setattr("apps.finance.payout_accounts.time.time", lambda: now)

        sent = _post_json(browser, {"action": "send_code"})
        assert sent.status_code == 200 and sent.json() == {"code": "code_sent"}
        code = _latest_plaintext_code(traveler, purpose="payout")

        # Outbound message renders cleanly with the payout verification copy.
        msg = OutboundMessage.objects.get(
            recipient_user_id=traveler.pk,
            kind=OutboundMessage.Kind.EMAIL_VERIFICATION,
            context__challenge="payout",
        )
        subject, body = outbox.render(msg)
        assert "payout" in subject.lower() and code in body

        with caplog.at_level("DEBUG"):
            confirmed = _post_json(browser, {"action": "confirm_code", "code": code})
        assert confirmed.status_code == 200 and confirmed.json() == {"confirmed": True}
        assert SETUP_COOKIE_NAME in confirmed.cookies
        assert code not in caplog.text

        audit = AdminAuditLog.objects.get(
            actor=traveler, action="payout_account.change_confirmed"
        )
        assert audit.target_id == str(account.pk)
        assert code not in json.dumps(audit.after, default=str)

        # Manage page and secret now succeed with account_management + bank collection ON.
        manage_page = browser.get(SETUP_URL, {"view": "manage"})
        assert manage_page.status_code == 200
        assert SETUP_COPY["en"]["manage_title"] in html_lib.unescape(manage_page.content.decode())
        secret = _post_json(browser, {"action": "form_secret", "view": "manage"})
        assert secret.status_code == 200
        assert secret.json() == {
            "client_secret": "accs_secret_x",
            "component": "account-management",
        }
        assert gw.calls[-1] == (
            "create_setup_form_session",
            {
                "account_id": account.provider_account_id,
                "component": "account_management",
                "collect_external_account": True,
            },
        )

        # Past 15 minutes -> confirmation expires and page asks again.
        later = now + 15 * 60 + 2
        monkeypatch.setattr("django.core.signing.time.time", lambda: later)
        monkeypatch.setattr("apps.finance.payout_accounts.time.time", lambda: later)
        expired_secret = _post_json(browser, {"action": "form_secret", "view": "manage"})
        assert expired_secret.status_code == 403
        assert expired_secret.json() == {"code": "code_required"}
        ask_again = browser.get(SETUP_URL, {"view": "manage"})
        assert SETUP_COPY["en"]["confirm_code_title"] in html_lib.unescape(ask_again.content.decode())

    def test_wrong_purpose_and_wrong_account_codes_are_isolated(self, traveler):
        account = make_account(traveler)
        bind_version(traveler, account)

        # Login code never confirms payout.
        confirm_email_code(traveler, "", purpose="login")
        login_code = _latest_plaintext_code(traveler, purpose="login")
        assert (
            confirm_email_code(
                traveler,
                login_code,
                purpose="payout",
                account_ref=str(account.public_reference),
            )
            is False
        )

        # Reset code never confirms payout.
        reset_row = PasswordResetCode.objects.create(
            user=traveler,
            code_hash="dummy",
            expires_at=timezone.now() + timedelta(minutes=10),
        )
        confirm_email_code(traveler, "", reset=reset_row, purpose="reset")
        reset_code = _latest_plaintext_code(traveler, purpose="reset")
        assert (
            confirm_email_code(
                traveler,
                reset_code,
                purpose="payout",
                account_ref=str(account.public_reference),
            )
            is False
        )

        # Payout code never confirms login or reset, nor another account reference.
        confirm_email_code(
            traveler, "", purpose="payout", account_ref=str(account.public_reference)
        )
        payout_code = _latest_plaintext_code(traveler, purpose="payout")
        assert confirm_email_code(traveler, payout_code, purpose="login") is False
        assert (
            confirm_email_code(traveler, payout_code, reset=reset_row, purpose="reset")
            is False
        )
        assert (
            confirm_email_code(
                traveler,
                payout_code,
                purpose="payout",
                account_ref="00000000-0000-0000-0000-000000000000",
            )
            is False
        )
        # Valid payout code still works for its exact purpose and account.
        assert (
            confirm_email_code(
                traveler,
                payout_code,
                purpose="payout",
                account_ref=str(account.public_reference),
            )
            is True
        )

    def test_used_expired_five_tries_and_one_minute_cooldown(self, traveler):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_PAGE
        )

        # Send + 1-minute cooldown keeps one active challenge.
        assert _post_json(browser, {"action": "send_code"}).status_code == 200
        assert _post_json(browser, {"action": "send_code"}).status_code == 200
        assert EmailChallenge.objects.filter(user=traveler, purpose="payout").count() == 1
        code = _latest_plaintext_code(traveler, purpose="payout")

        # 5 wrong attempts exhaust the code so the real code fails on try 6.
        for _ in range(5):
            bad = _post_json(browser, {"action": "confirm_code", "code": "000000"})
            assert bad.status_code == 400 and bad.json() == {"code": "code_invalid"}
        after_limit = _post_json(browser, {"action": "confirm_code", "code": code})
        assert after_limit.status_code == 400 and after_limit.json() == {"code": "code_invalid"}

        # Fresh challenge: expired code is refused.
        EmailChallenge.objects.filter(user=traveler, purpose="payout").update(
            sent_at=timezone.now() - timedelta(minutes=2)
        )
        assert _post_json(browser, {"action": "send_code"}).status_code == 200
        code2 = _latest_plaintext_code(traveler, purpose="payout")
        EmailChallenge.objects.filter(user=traveler, purpose="payout").update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        expired = _post_json(browser, {"action": "confirm_code", "code": code2})
        assert expired.status_code == 400 and expired.json() == {"code": "code_invalid"}

        # Fresh challenge: used code cannot be reused.
        EmailChallenge.objects.filter(user=traveler, purpose="payout").update(
            sent_at=timezone.now() - timedelta(minutes=2)
        )
        assert _post_json(browser, {"action": "send_code"}).status_code == 200
        code3 = _latest_plaintext_code(traveler, purpose="payout")
        assert _post_json(browser, {"action": "confirm_code", "code": code3}).status_code == 200
        reused = _post_json(browser, {"action": "confirm_code", "code": code3})
        assert reused.status_code == 400 and reused.json() == {"code": "code_invalid"}

    def test_session_epoch_bump_invalidates_confirmation_immediately(
        self, traveler, monkeypatch
    ):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        grant = sign_change_confirmation(user=traveler, account=account)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = sign_onboarding_state(
            user=traveler,
            method=method,
            account=account,
            purpose=STATE_PAGE,
            change_confirmation=grant,
        )
        _patch_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        assert _post_json(browser, {"action": "form_secret", "view": "manage"}).status_code == 200

        type(traveler).objects.filter(pk=traveler.pk).update(
            session_epoch=traveler.session_epoch + 1
        )
        refused = _post_json(browser, {"action": "form_secret", "view": "manage"})
        assert refused.status_code == 403 and refused.json() == {"code": "code_required"}

    @pytest.mark.parametrize("change", ["ban", "unverify", "epoch", "retire"])
    def test_can_deliver_challenge_blocks_payout_code_when_state_changes(
        self, traveler, change
    ):
        account = make_account(traveler)
        bind_version(traveler, account)
        confirm_email_code(
            traveler, "", purpose="payout", account_ref=str(account.public_reference)
        )
        row = EmailChallenge.objects.get(user=traveler, purpose="payout")
        assert can_deliver_challenge(row) is True
        msg = OutboundMessage.objects.get(key=f"account_challenge:{row.pk}")
        assert backlog.classify(msg)["category"] == "current"

        if change == "ban":
            type(traveler).objects.filter(pk=traveler.pk).update(is_banned=True)
        elif change == "unverify":
            type(traveler).objects.filter(pk=traveler.pk).update(is_email_verified=False)
        elif change == "epoch":
            type(traveler).objects.filter(pk=traveler.pk).update(
                session_epoch=traveler.session_epoch + 1
            )
        else:
            StripePayoutAccount.objects.filter(pk=account.pk).update(active=False)

        row.refresh_from_db()
        assert can_deliver_challenge(row) is False
        classified = backlog.classify(msg)
        assert classified["category"] == "expired"
        assert classified["reason"] == "consumed_or_expired"


# ---------------------------------------------------------------------------
# Section 4: Bank changed
# ---------------------------------------------------------------------------


class TestSection4BankChanged:
    def test_first_bank_silent_replacement_alerts_once_and_delete_then_add_alerts(
        self, traveler
    ):
        account = make_account(
            traveler,
            status="setup_required",
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
            readiness_checked_at=timezone.now() - timedelta(minutes=10),
        )
        bind_version(traveler, account)

        # First bank attached -> NOT a bank change.
        refresh_account(
            account,
            gateway=FakeGateway(retrieve=ready_snapshot(eur_bank_account_id="ba_1TESTfirst99")),
        )
        assert not AdminAuditLog.objects.filter(action="payout_account.bank_changed").exists()
        assert not Notification.objects.filter(
            recipient=traveler, payload__event="bank_changed"
        ).exists()
        assert not OutboundMessage.objects.filter(
            recipient_user_id=traveler.pk, kind=OutboundMessage.Kind.SECURITY_EVENT
        ).exists()

        # Bank replaced directly (ba_1TESTfirst99 -> ba_1TESTsecond88) -> alerts once.
        account.refresh_from_db()
        StripePayoutAccount.objects.filter(pk=account.pk).update(
            readiness_checked_at=timezone.now() - timedelta(minutes=5)
        )
        refresh_account(
            account,
            gateway=FakeGateway(retrieve=ready_snapshot(eur_bank_account_id="ba_1TESTsecond88")),
        )
        audits = list(AdminAuditLog.objects.filter(action="payout_account.bank_changed"))
        assert len(audits) == 1
        assert audits[0].before["bank_id"] != "ba_1TESTfirst99"
        assert audits[0].after["bank_id"] != "ba_1TESTsecond88"
        assert "ba_1TE" in audits[0].after["bank_id"]
        assert "ba_1TESTfirst99" not in json.dumps(audits[0].before)
        assert "ba_1TESTsecond88" not in json.dumps(audits[0].after)

        notifs = list(
            Notification.objects.filter(
                recipient=traveler, channel="payout.status_changed", payload__event="bank_changed"
            )
        )
        assert len(notifs) == 1
        assert "ba_" not in json.dumps(notifs[0].payload)

        msgs = list(
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk,
                kind=OutboundMessage.Kind.SECURITY_EVENT,
                context__event="payout_bank_changed",
            )
        )
        assert len(msgs) == 1
        _, body_en = outbox.render(msgs[0])
        assert (
            "The bank account for your payouts was changed. If it was not you, contact us now."
            in body_en
        )
        assert "ba_1TEST" not in body_en and "second88" not in body_en

        # Repeated read with same bank sends no duplicate.
        StripePayoutAccount.objects.filter(pk=account.pk).update(
            readiness_checked_at=timezone.now() - timedelta(minutes=2)
        )
        refresh_account(
            account,
            gateway=FakeGateway(retrieve=ready_snapshot(eur_bank_account_id="ba_1TESTsecond88")),
        )
        assert AdminAuditLog.objects.filter(action="payout_account.bank_changed").count() == 1
        assert OutboundMessage.objects.filter(context__event="payout_bank_changed").count() == 1

        # Delete then add a third bank -> still alerts because last_bank_account_id was kept.
        StripePayoutAccount.objects.filter(pk=account.pk).update(
            readiness_checked_at=timezone.now() - timedelta(minutes=2)
        )
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    eur_bank_present=False, eur_bank_account_id="", external_account_count=0
                )
            ),
        )
        assert AdminAuditLog.objects.filter(action="payout_account.bank_changed").count() == 1
        StripePayoutAccount.objects.filter(pk=account.pk).update(
            readiness_checked_at=timezone.now() - timedelta(minutes=1)
        )
        refresh_account(
            account,
            gateway=FakeGateway(retrieve=ready_snapshot(eur_bank_account_id="ba_1TESTthird77")),
        )
        assert AdminAuditLog.objects.filter(action="payout_account.bank_changed").count() == 2
        assert OutboundMessage.objects.filter(context__event="payout_bank_changed").count() == 2

    def test_existing_payout_destination_review_rejects_confirmation_when_bank_changes(
        self, db
    ):
        from django.core.exceptions import ValidationError

        with override_settings(**H3_SETTINGS):
            _seed_settings()
            _seed_admin_roles()
            scenario, payout, old_account, _ = build_stripe_payout(prefix="bankchgdest")
            # Retire old account and bind a new ready account to trigger destination review.
            retire_account(
                actor=scenario.admin,
                account_id=old_account.pk,
                reason="Switching to new account.",
            )
            replacement = make_account(
                scenario.traveler,
                provider_account_id="acct_1TESTreplacement",
                external_account_id="ba_1TESTnewA",
            )
            method = bind_version(scenario.traveler, replacement)
            method.status = "ready"
            method.save(update_fields=["status"])

            # Traveler confirms while bank is ba_1TESTnewA.
            confirmation = payout_destination.confirm_change(
                actor=scenario.traveler,
                payout=payout,
                new_version_id=method.current_version_id,
                expected_state_version=payout.state_version,
            )
            assert payout_destination.review_change(payout) is not None

            # Bank on the replacement account changes before staff approves.
            StripePayoutAccount.objects.filter(pk=replacement.pk).update(
                external_account_id="ba_1TESTnewB",
                last_bank_account_id="ba_1TESTnewB",
            )
            assert payout_destination.review_change(payout) is None
            with pytest.raises(ValidationError) as refused:
                payout_destination.approve_change(
                    actor=scenario.admin,
                    payout_id=payout.pk,
                    confirmation_reference=confirmation.public_reference,
                    reason="Approving destination switch.",
                )
            assert refused.value.code == "payout_destination_changed"


@unittest.skipUnless(connection.vendor == "postgresql", "Row locks are PostgreSQL's.")
@override_settings(**H2)
class ConcurrentBankChangeTests(TransactionTestCase):
    def setUp(self):
        enable_test_chargily()
        self.traveler = make_user("concurrent-bank@example.com", is_email_verified=True)
        set_preference(
            actor=self.traveler, currency="EUR", enabled=True, country="FR", expected_revision=0
        )
        self.account = make_account(
            self.traveler,
            external_account_id="ba_1TESTorig01",
            readiness_checked_at=timezone.now() - timedelta(minutes=5),
        )
        bind_version(self.traveler, self.account)

    def test_concurrent_refreshes_for_same_bank_change_notify_exactly_once(self):
        snap = ready_snapshot(eur_bank_account_id="ba_1TESTnew02")

        def run():
            refresh_account(self.account, gateway=FakeGateway(retrieve=snap))

        with ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(in_own_connection(run))
            f2 = pool.submit(in_own_connection(run))
            f1.result(30)
            f2.result(30)
        connections.close_all()

        assert AdminAuditLog.objects.filter(action="payout_account.bank_changed").count() == 1
        assert (
            Notification.objects.filter(
                recipient=self.traveler,
                channel="payout.status_changed",
                payload__event="bank_changed",
            ).count()
            == 1
        )
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=self.traveler.pk,
                context__event="payout_bank_changed",
            ).count()
            == 1
        )


# ---------------------------------------------------------------------------
# Section 5: Stripe needs something + persistent reminders + resolution
# ---------------------------------------------------------------------------


class TestSection5RequirementsAndReminders:
    def test_stores_requirement_errors_without_prose_and_future_requirements(self, traveler):
        account = make_account(
            traveler,
            readiness_checked_at=timezone.now() - timedelta(minutes=5),
        )
        bind_version(traveler, account)
        future_ts = int((timezone.now() + timedelta(days=30)).timestamp())
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=["individual.verification.document"],
                    requirement_errors=(
                        {
                            "requirement": "individual.verification.document",
                            "code": "verification_document_expired",
                        },
                    ),
                    future_requirement_codes=("individual.address.line1",),
                    future_current_deadline=future_ts,
                )
            ),
        )
        account.refresh_from_db()
        assert account.requirement_errors == [
            {
                "requirement": "individual.verification.document",
                "code": "verification_document_expired",
            }
        ]
        assert account.future_requirement_codes == ["individual.address.line1"]
        assert account.future_requirements_deadline == datetime.fromtimestamp(future_ts, tz=UTC)

    def test_initial_setup_does_not_emit_post_setup_requirement_notifications(self, traveler):
        account = make_account(
            traveler,
            status="setup_required",
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
            setup_completed_at=None,
            readiness_checked_at=timezone.now() - timedelta(minutes=5),
        )
        bind_version(traveler, account)
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=snapshot(
                    requirement_codes=["individual.verification.document"],
                    current_deadline=int((timezone.now() + timedelta(days=10)).timestamp()),
                )
            ),
        )
        assert not Notification.objects.filter(
            recipient=traveler, payload__event="requirements_needed"
        ).exists()
        assert not ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER
        ).exists()

    def test_post_setup_requirement_stages_dedup_reminders_paused_and_resolution(
        self, traveler, monkeypatch
    ):
        base_now = timezone.now()
        deadline = base_now + timedelta(days=20)
        deadline_ts = int(deadline.timestamp())

        account = make_account(
            traveler,
            setup_completed_at=base_now - timedelta(days=5),
            readiness_checked_at=base_now - timedelta(days=3),
        )
        bind_version(traveler, account)

        # Also create a bank_changed notification to verify it does NOT auto-resolve.
        Notification.objects.create(
            recipient=traveler,
            channel="payout.status_changed",
            event_id="bank-changed-stays-unread",
            payload={"event": "bank_changed", "message_key": "payout.bank_changed", "currency": "EUR"},
        )

        # Stage 1: new post-setup requirement with 20-day deadline.
        need_snap = ready_snapshot(
            requirement_codes=["individual.verification.document"],
            current_deadline=deadline_ts,
        )
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now)
        refresh_account(account, gateway=FakeGateway(retrieve=need_snap))

        assert (
            Notification.objects.filter(
                recipient=traveler, payload__event="requirements_needed"
            ).count()
            == 1
        )
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="requirements_needed"
            ).count()
            == 1
        )
        job = ScheduledJob.objects.get(kind=ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER)
        assert job.status == ScheduledJob.Status.PENDING
        assert abs((job.run_at - (deadline - timedelta(days=7))).total_seconds()) < 5

        # Repeated read does not duplicate the notice.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(minutes=5))
        refresh_account(account, gateway=FakeGateway(retrieve=need_snap))
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="requirements_needed"
            ).count()
            == 1
        )

        # Stage 2: 7 days before deadline -> persistent job re-reads Stripe, sends 7d, defers to 1d.
        at_7d = deadline - timedelta(days=7) + timedelta(minutes=1)
        monkeypatch.setattr(accounts.timezone, "now", lambda: at_7d)
        monkeypatch.setattr(finance_jobs.timezone, "now", lambda: at_7d)
        _patch_gateway(monkeypatch, FakeGateway(retrieve=need_snap))
        with pytest.raises(finance_jobs.JobDeferred) as deferred_7d:
            finance_jobs.handle_payout_requirements_reminder(job.payload)
        expected_delay = (deadline - timedelta(days=1)) - at_7d
        assert abs((deferred_7d.value.delay - expected_delay).total_seconds()) < 5
        assert (
            Notification.objects.filter(
                recipient=traveler, payload__event="requirements_deadline_7d"
            ).count()
            == 1
        )
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="requirements_deadline_7d"
            ).count()
            == 1
        )

        # Stage 3: 1 day before deadline -> sends 1d reminder once and defers past deadline.
        at_1d = deadline - timedelta(days=1) + timedelta(minutes=1)
        monkeypatch.setattr(accounts.timezone, "now", lambda: at_1d)
        monkeypatch.setattr(finance_jobs.timezone, "now", lambda: at_1d)
        with pytest.raises(finance_jobs.JobDeferred):
            finance_jobs.handle_payout_requirements_reminder(job.payload)
        assert (
            Notification.objects.filter(
                recipient=traveler, payload__event="requirements_deadline_1d"
            ).count()
            == 1
        )
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="requirements_deadline_1d"
            ).count()
            == 1
        )

        # Stage 4: payouts paused -> sends paused notice once and cancels pending job.
        paused_snap = ready_snapshot(
            payouts_enabled=False,
            disabled_reason="requirements.past_due",
            past_due_codes=["individual.verification.document"],
            requirement_codes=[],
            current_deadline=deadline_ts,
        )
        monkeypatch.setattr(accounts.timezone, "now", lambda: deadline + timedelta(hours=1))
        refresh_account(account, gateway=FakeGateway(retrieve=paused_snap))
        assert (
            Notification.objects.filter(
                recipient=traveler, payload__event="payouts_paused"
            ).count()
            == 1
        )
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="payouts_paused"
            ).count()
            == 1
        )
        job.refresh_from_db()
        assert job.status == ScheduledJob.Status.CANCELLED

        # Before solving, requirement notifications are unresolved.
        rows = {
            n.payload["event"]: n.resolved
            for n in resolution.resolved_notifications(traveler)
        }
        assert rows["requirements_needed"] is False
        assert rows["payouts_paused"] is False
        assert rows["bank_changed"] is False

        # Solved at Stripe -> requirement notifications resolve; bank_changed stays unresolved.
        monkeypatch.setattr(accounts.timezone, "now", lambda: deadline + timedelta(hours=2))
        refresh_account(account, gateway=FakeGateway(retrieve=ready_snapshot()))
        resolved_after = {
            n.payload["event"]: n.resolved
            for n in resolution.resolved_notifications(traveler)
        }
        assert resolved_after["requirements_needed"] is True
        assert resolved_after["requirements_deadline_7d"] is True
        assert resolved_after["requirements_deadline_1d"] is True
        assert resolved_after["payouts_paused"] is True
        assert resolved_after["bank_changed"] is False

    def test_reminder_job_rereads_stripe_and_stays_silent_if_solved(
        self, traveler, monkeypatch
    ):
        base_now = timezone.now()
        deadline = base_now + timedelta(days=10)
        account = make_account(
            traveler,
            setup_completed_at=base_now - timedelta(days=3),
            readiness_checked_at=base_now - timedelta(hours=1),
        )
        bind_version(traveler, account)
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now)
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=["individual.id_number"],
                    current_deadline=int(deadline.timestamp()),
                )
            ),
        )
        job = ScheduledJob.objects.get(kind=ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER)

        # At 7d before deadline, Stripe now reports the account solved.
        at_7d = deadline - timedelta(days=7) + timedelta(minutes=1)
        monkeypatch.setattr(accounts.timezone, "now", lambda: at_7d)
        monkeypatch.setattr(finance_jobs.timezone, "now", lambda: at_7d)
        _patch_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        result = finance_jobs.handle_payout_requirements_reminder(job.payload)
        assert result == "resolved"
        assert not Notification.objects.filter(
            recipient=traveler, payload__event="requirements_deadline_7d"
        ).exists()
        assert not OutboundMessage.objects.filter(
            recipient_user_id=traveler.pk, context__payout_event="requirements_deadline_7d"
        ).exists()

    def test_submitting_document_in_time_keeps_payouts_ready_and_resolves_notices(
        self, traveler, monkeypatch
    ):
        base_now = timezone.now()
        deadline = base_now + timedelta(days=10)
        account = make_account(
            traveler,
            setup_completed_at=base_now - timedelta(days=5),
            readiness_checked_at=base_now - timedelta(hours=2),
        )
        bind_version(traveler, account)
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now)
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=["individual.verification.document"],
                    current_deadline=int(deadline.timestamp()),
                )
            ),
        )
        assert ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER
        ).status == ScheduledJob.Status.PENDING

        # Traveler uploads the ID in time: Stripe moves it to pending_verification while
        # payouts remain enabled. Payouts stay ready and the reminder job cancels.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(hours=1))
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=[],
                    pending_verification_codes=["individual.verification.document"],
                    payouts_enabled=True,
                )
            ),
        )
        account.refresh_from_db()
        assert account.status == "ready"
        assert account.status_reason == ""
        assert evaluate_readiness(account).ready is True
        assert ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER
        ).status == ScheduledJob.Status.CANCELLED
        rows = {
            n.payload["event"]: n.resolved
            for n in resolution.resolved_notifications(traveler)
        }
        assert rows["requirements_needed"] is True

    def test_paused_twice_while_items_remain_announces_second_pause_once_with_new_key(
        self, traveler, monkeypatch
    ):
        base_now = timezone.now()
        deadline = base_now + timedelta(days=20)
        deadline_ts = int(deadline.timestamp())

        account = make_account(
            traveler,
            setup_completed_at=base_now - timedelta(days=5),
            readiness_checked_at=base_now - timedelta(days=3),
        )
        bind_version(traveler, account)

        unpaused_snap = ready_snapshot(
            payouts_enabled=True,
            requirement_codes=["individual.verification.document"],
            current_deadline=deadline_ts,
        )
        paused_snap = ready_snapshot(
            payouts_enabled=False,
            requirement_codes=["individual.verification.document"],
            current_deadline=deadline_ts,
        )

        # Initial request (not paused).
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now)
        refresh_account(account, gateway=FakeGateway(retrieve=unpaused_snap))
        assert (
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="payouts_paused"
            ).count()
            == 0
        )

        # First pause -> announced once.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(minutes=1))
        refresh_account(account, gateway=FakeGateway(retrieve=paused_snap))
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(minutes=2))
        refresh_account(account, gateway=FakeGateway(retrieve=paused_snap))
        first_msgs = list(
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="payouts_paused"
            )
        )
        assert len(first_msgs) == 1
        assert (
            Notification.objects.filter(
                recipient=traveler, payload__event="payouts_paused"
            ).count()
            == 1
        )
        account.refresh_from_db()
        assert "paused" in account.requirements_notice_state["stages"]

        # Payouts resume while the exact same item and deadline remain -> "paused" cleared.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(minutes=3))
        refresh_account(account, gateway=FakeGateway(retrieve=unpaused_snap))
        account.refresh_from_db()
        assert "paused" not in account.requirements_notice_state["stages"]

        # Second pause with the same item and deadline -> announced once more with a new key.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(minutes=4))
        refresh_account(account, gateway=FakeGateway(retrieve=paused_snap))
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(minutes=5))
        refresh_account(account, gateway=FakeGateway(retrieve=paused_snap))
        all_msgs = list(
            OutboundMessage.objects.filter(
                recipient_user_id=traveler.pk, context__payout_event="payouts_paused"
            ).order_by("pk")
        )
        assert len(all_msgs) == 2
        assert all_msgs[0].key != all_msgs[1].key
        all_notifs = list(
            Notification.objects.filter(
                recipient=traveler, payload__event="payouts_paused"
            ).order_by("pk")
        )
        assert len(all_notifs) == 2
        assert all_notifs[0].event_id != all_notifs[1].event_id

    def test_sync_while_reminder_job_is_running_does_not_lose_reschedule(
        self, traveler, monkeypatch
    ):
        base_now = timezone.now()
        old_deadline = base_now + timedelta(days=7)
        new_deadline = base_now + timedelta(days=20)
        expected_new_run = new_deadline - timedelta(days=7)

        account = make_account(
            traveler,
            setup_completed_at=base_now - timedelta(days=5),
            readiness_checked_at=base_now - timedelta(days=3),
        )
        bind_version(traveler, account)

        # Arm a reminder job that is due now.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now - timedelta(days=2))
        refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=["individual.id_number"],
                    current_deadline=int(old_deadline.timestamp()),
                )
            ),
        )
        job = ScheduledJob.objects.get(kind=ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER)
        ScheduledJob.objects.filter(pk=job.pk).update(run_at=base_now - timedelta(minutes=1))

        # Claim the due reminder job so its status is RUNNING.
        claimed_jobs = finance_jobs.claim_due_jobs(limit=20, at=base_now)
        claimed = next(item for item in claimed_jobs if item.pk == job.pk)
        assert claimed.status == ScheduledJob.Status.RUNNING

        # During the running job: the job reads a resolved account and returns "resolved",
        # then BEFORE `_complete_run` commits, a concurrent sync commits a new requirement.
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(seconds=1))
        monkeypatch.setattr(finance_jobs.timezone, "now", lambda: base_now + timedelta(seconds=1))
        _patch_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))

        real_handler = finance_jobs.handle_payout_requirements_reminder

        def racing_handler(payload):
            result = real_handler(payload)
            assert result == "resolved"
            # Concurrent webhook sync commits AFTER the job read the account, while job is RUNNING.
            monkeypatch.setattr(
                accounts.timezone, "now", lambda: base_now + timedelta(seconds=2)
            )
            refresh_account(
                account,
                gateway=FakeGateway(
                    retrieve=ready_snapshot(
                        requirement_codes=["individual.verification.document"],
                        current_deadline=int(new_deadline.timestamp()),
                    )
                ),
            )
            return result

        monkeypatch.setitem(
            finance_jobs.HANDLERS,
            ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER,
            racing_handler,
        )
        outcome = finance_jobs.run_job(claimed)
        assert outcome == "resolved"

        # Because the sync woke the RUNNING job, `_complete_run` keeps it PENDING at the new reminder.
        job.refresh_from_db()
        assert job.status == ScheduledJob.Status.PENDING
        assert job.completed_at is None
        assert job.locked_at is None
        assert abs((job.run_at - expected_new_run).total_seconds()) < 5

        # Second race: the job defers to a later date, while a concurrent sync commits an EARLIER deadline.
        shorter_deadline = base_now + timedelta(days=5)
        expected_earlier_run = shorter_deadline - timedelta(days=1)
        ScheduledJob.objects.filter(pk=job.pk).update(run_at=base_now + timedelta(seconds=5))
        claimed_jobs2 = finance_jobs.claim_due_jobs(limit=20, at=base_now + timedelta(seconds=10))
        claimed2 = next(item for item in claimed_jobs2 if item.pk == job.pk)
        monkeypatch.setattr(accounts.timezone, "now", lambda: base_now + timedelta(seconds=11))
        monkeypatch.setattr(
            finance_jobs.timezone, "now", lambda: base_now + timedelta(seconds=11)
        )
        _patch_gateway(
            monkeypatch,
            FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=["individual.verification.document"],
                    current_deadline=int(new_deadline.timestamp()),
                )
            ),
        )

        def racing_defer_handler(payload):
            try:
                return real_handler(payload)
            finally:
                monkeypatch.setattr(
                    accounts.timezone, "now", lambda: base_now + timedelta(seconds=12)
                )
                refresh_account(
                    account,
                    gateway=FakeGateway(
                        retrieve=ready_snapshot(
                            requirement_codes=["individual.verification.document"],
                            current_deadline=int(shorter_deadline.timestamp()),
                        )
                    ),
                )

        monkeypatch.setitem(
            finance_jobs.HANDLERS,
            ScheduledJob.Kind.PAYOUT_REQUIREMENTS_REMINDER,
            racing_defer_handler,
        )
        assert finance_jobs.run_job(claimed2) == "deferred"
        job.refresh_from_db()
        assert job.status == ScheduledJob.Status.PENDING
        assert abs((job.run_at - expected_earlier_run).total_seconds()) < 5


# ---------------------------------------------------------------------------
# Section 6: Plain-language guide, read model, privacy, staff console, EN/FR/AR
# ---------------------------------------------------------------------------


class TestSection6GuidePrivacyAndLanguages:
    @pytest.mark.parametrize(
        ("raw", "expected"),
        [
            ("individual.first_name", "name"),
            ("individual.dob.year", "birth_date"),
            ("individual.address.postal_code", "address"),
            ("individual.phone", "phone"),
            ("individual.email", "email"),
            ("individual.id_number", "id_number"),
            ("individual.ssn_last_4", "id_number"),
            ("individual.verification.document", "id_document"),
            ("individual.verification.additional_document", "address_document"),
            ("individual.verification.liveness", "selfie_check"),
            ("external_account", "bank_account"),
            ("tos_acceptance.date", "agreement"),
            ("business_profile.mcc", "business_details"),
            ("future_feature.unknown_check", "other"),
            ("", "other"),
            (None, "other"),
            (12345, "other"),
        ],
    )
    def test_requirement_item_mapping_covers_all_13_codes_and_unknowns(self, raw, expected):
        assert req_guide.requirement_item(raw) == expected
        assert expected in req_guide.ITEM_CODES

    @pytest.mark.parametrize(
        ("raw", "expected"),
        [
            ("verification_document_blurry", "unreadable"),
            ("verification_document_expired", "expired"),
            ("verification_document_name_mismatch", "does_not_match"),
            ("verification_document_missing_back", "missing"),
            ("verification_document_not_uploaded", "missing"),
            ("verification_document_type_not_supported", "not_accepted"),
            ("brand_new_stripe_error_code", "other"),
            ("", "other"),
            (None, "other"),
        ],
    )
    def test_error_problem_mapping_and_unknown_fallback(self, raw, expected):
        assert req_guide.error_problem(raw) == expected
        assert expected in req_guide.PROBLEM_CODES

    def test_mobile_read_model_allowlist_and_privacy(self, traveler):
        deadline = timezone.now() + timedelta(days=5)
        account = make_account(
            traveler,
            setup_completed_at=timezone.now() - timedelta(days=2),
            payouts_enabled=False,
            disabled_reason="requirements.past_due",
            past_due_codes=["individual.verification.document", "totally.unknown.field"],
            requirement_errors=[
                {
                    "requirement": "individual.verification.document",
                    "code": "verification_document_blurry",
                },
                {
                    "requirement": "totally.unknown.field",
                    "code": "mystery_error_code_xyz",
                },
            ],
            requirements_deadline=deadline,
        )
        bind_version(traveler, account)

        response = client_for(traveler).get("/api/payouts/methods")
        assert response.status_code == 200
        reqs = response.json()["eur"]["requirements"]
        assert set(reqs) == {"items", "deadline", "payouts_paused"}
        assert reqs["payouts_paused"] is True
        assert reqs["deadline"] is not None
        assert reqs["items"] == [
            {"code": "id_document", "problem": "unreadable"},
            {"code": "other", "problem": "other"},
        ]
        dumped = json.dumps(response.json())
        for raw in (
            "individual.verification.document",
            "totally.unknown.field",
            "verification_document_blurry",
            "mystery_error_code_xyz",
            "acct_",
            "ba_",
        ):
            assert raw not in dumped

    def test_eur_method_requirements_three_lifecycle_cases(self, configured):
        now = timezone.now()
        deadline = now + timedelta(days=5)

        # 1. Unfinished first setup: state is setup_required, items and deadline stay empty,
        #    payouts_paused is False.
        u1 = make_user("readmodel-unfinished@example.com", is_email_verified=True)
        set_preference(actor=u1, currency="EUR", enabled=True, country="FR", expected_revision=0)
        a1 = make_account(
            u1,
            provider_account_id="acct_1TESTrm1",
            status="setup_required",
            details_submitted=False,
            setup_completed_at=None,
            transfers_status="inactive",
            payouts_enabled=False,
            eur_bank_present=False,
            external_account_id="",
            requirement_codes=["individual.verification.document", "external_account"],
            requirements_deadline=deadline,
        )
        bind_version(u1, a1)
        eur1 = payout_summary(u1)["eur"]
        assert eur1["state"] == "setup_required"
        assert eur1["requirements"] == req_guide.account_requirements(a1) == {
            "items": [],
            "deadline": None,
            "payouts_paused": False,
        }

        # 2. Information asked right after the first submission (details_submitted=True,
        #    never completed setup yet): items and deadline are filled, payouts_paused is False.
        u2 = make_user("readmodel-firstsub@example.com", is_email_verified=True)
        set_preference(actor=u2, currency="EUR", enabled=True, country="FR", expected_revision=0)
        a2 = make_account(
            u2,
            provider_account_id="acct_1TESTrm2",
            status="setup_required",
            details_submitted=True,
            setup_completed_at=None,
            transfers_status="active",
            payouts_enabled=False,
            requirement_codes=["individual.verification.document"],
            requirements_deadline=deadline,
        )
        bind_version(u2, a2)
        eur2 = payout_summary(u2)["eur"]
        assert eur2["state"] == "setup_required"
        assert eur2["requirements"] == req_guide.account_requirements(a2)
        assert eur2["requirements"]["items"] == [{"code": "id_document", "problem": None}]
        assert eur2["requirements"]["deadline"] == deadline
        assert eur2["requirements"]["payouts_paused"] is False

        # 3. Paused after having worked (setup_completed_at set and rule 1 blocks payouts):
        #    state is setup_required, items and deadline filled, payouts_paused is True.
        u3 = make_user("readmodel-paused@example.com", is_email_verified=True)
        set_preference(actor=u3, currency="EUR", enabled=True, country="FR", expected_revision=0)
        passed_deadline = now - timedelta(hours=1)
        a3 = make_account(
            u3,
            provider_account_id="acct_1TESTrm3",
            status="setup_required",
            details_submitted=True,
            setup_completed_at=now - timedelta(days=10),
            transfers_status="active",
            payouts_enabled=True,
            requirement_codes=["individual.verification.document"],
            requirements_deadline=passed_deadline,
        )
        bind_version(u3, a3)
        eur3 = payout_summary(u3)["eur"]
        assert eur3["state"] == "setup_required"
        assert eur3["requirements"] == req_guide.account_requirements(a3)
        assert eur3["requirements"]["items"] == [{"code": "id_document", "problem": None}]
        assert eur3["requirements"]["deadline"] == passed_deadline
        assert eur3["requirements"]["payouts_paused"] is True

        # Ready while Stripe waits before deadline: state is ready, items filled, payouts_paused False.
        a3.requirements_deadline = deadline
        a3.save(update_fields=["requirements_deadline"])
        eur3_waiting = payout_summary(u3)["eur"]
        assert eur3_waiting["state"] == "ready"
        assert eur3_waiting["requirements"]["items"] == [{"code": "id_document", "problem": None}]
        assert eur3_waiting["requirements"]["deadline"] == deadline
        assert eur3_waiting["requirements"]["payouts_paused"] is False

    def test_staff_console_renders_plain_language_requirements(self, traveler, client):
        make_account(
            traveler,
            requirement_codes=["individual.verification.document"],
            requirement_errors=[
                {
                    "requirement": "individual.verification.document",
                    "code": "verification_document_blurry",
                }
            ],
        )
        staff = make_user("finance-guide@example.com", is_staff=True)
        assign_admin_roles(staff, ["finance"])
        staff_login(client, staff)
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
            }
        ):
            page = client.get("/admin/finance/payout-accounts/").content.decode()
        assert "Your ID document (not clear enough to read)" in page
        assert "individual.verification.document" not in page

    @pytest.mark.parametrize("lang", ["en", "fr", "ar"])
    def test_all_three_languages_for_guide_push_wording_and_emails(self, traveler, lang):
        traveler.preferred_language = lang
        traveler.save(update_fields=["preferred_language"])
        account = make_account(
            traveler,
            requirement_codes=["individual.verification.document", "external_account"],
            requirement_errors=[
                {
                    "requirement": "individual.verification.document",
                    "code": "verification_document_expired",
                }
            ],
        )

        # Plain-language guide lines.
        lines = req_guide.guide_lines(account, lang=lang)
        assert len(lines) == 2
        for line in lines:
            assert line["label"].strip()
            assert "individual." not in line["label"]
            assert "partner" not in line["label"].lower()

        # Push wording for every new payout event.
        for event in (
            "bank_changed",
            "requirements_needed",
            "requirements_deadline_7d",
            "requirements_deadline_1d",
            "payouts_paused",
        ):
            notice = wording.write(
                [
                    wording.Event(
                        reader_id=traveler.pk,
                        channel="payout.status_changed",
                        payload={"event": event, "currency": "EUR"},
                        language=lang,
                    )
                ],
                lock_screen=True,
            )[0]
            assert notice.title.strip() and notice.next_step.strip()
            assert "partner" not in (notice.title + notice.body).lower()

        # Emails: payout confirmation code, bank changed, and requirements stages.
        msg_bank = OutboundMessage(
            kind=OutboundMessage.Kind.SECURITY_EVENT,
            key=f"test-bank-{lang}",
            to_email=traveler.email,
            recipient_user_id=traveler.pk,
            language=lang,
            context={"event": "payout_bank_changed"},
        )
        subj, body = outbox.render(msg_bank)
        assert subj.strip() and body.strip()
        assert "partner" not in (subj + body).lower()

        for event in (
            "requirements_needed",
            "requirements_deadline_7d",
            "requirements_deadline_1d",
            "payouts_paused",
        ):
            msg_req = OutboundMessage(
                kind=OutboundMessage.Kind.PAYOUT_STATUS,
                key=f"test-{event}-{lang}",
                to_email=traveler.email,
                recipient_user_id=traveler.pk,
                language=lang,
                context={"payout_event": event, "currency": "EUR"},
            )
            r_subj, r_body = outbox.render(msg_req)
            assert r_subj.strip() and r_body.strip()
            assert "partner" not in (r_subj + r_body).lower()


# ---------------------------------------------------------------------------
# Section 7: Removal of Express dashboard and retirement of old-kind accounts
# ---------------------------------------------------------------------------


class TestSection7RemovalsAndOldAccounts:
    def test_express_dashboard_symbols_routes_and_sign_in_copy_are_removed(self, traveler):
        assert not hasattr(stripe_connect, "create_login_link")
        assert not hasattr(stripe_connect.StripeConnectGateway, "create_login_link")
        assert not hasattr(stripe_connect, "HostedLink")
        assert not hasattr(accounts, "open_dashboard")
        assert not hasattr(accounts, "setup_form_secret")
        assert not hasattr(accounts, "resolve_state_account")
        assert not hasattr(payout_account_api, "StripeDashboardView")
        with pytest.raises(NoReverseMatch):
            reverse("payout-stripe-dashboard")
        assert client_for(traveler).post("/api/payouts/methods/stripe/dashboard", {}, format="json").status_code == 404
        for lang, copy in SETUP_COPY.items():
            assert not [k for k in copy if "phone" in k], lang

    def test_old_express_stripe_account_reads_controller_unexpected_and_staff_retires_it(
        self, traveler
    ):
        old_account = make_account(
            traveler,
            provider_account_id="acct_1TESToldexpress",
            controller_summary={
                "stripe_dashboard.type": "express",
                "requirement_collection": "stripe",
                "fees.payer": "application",
                "losses.payments": "application",
                "is_controller": True,
            },
        )
        bind_version(traveler, old_account)
        verdict = evaluate_readiness(old_account)
        assert (verdict.status, verdict.reason) == ("needs_attention", "controller_unexpected")
        assert payout_summary(traveler)["eur"]["state"] == "needs_attention"

        staff = make_user("finance-retire-old@example.com", is_staff=True)
        assign_admin_roles(staff, ["finance"])
        retire_account(
            actor=staff,
            account_id=old_account.pk,
            reason="Retiring old-kind test account.",
        )
        old_account.refresh_from_db()
        assert old_account.active is False
        assert payout_summary(traveler)["eur"]["available_actions"] == ["configure_eur"]

        new_account = ensure_account(
            actor=traveler,
            account_token="ct_1TESTnewkind",
            gateway=FakeGateway(create=snapshot(account_id="acct_1TESTnewkind")),
        )
        assert new_account.provider_account_id == "acct_1TESTnewkind"
        assert new_account.controller_summary["stripe_dashboard.type"] == "none"
        assert new_account.controller_summary["requirement_collection"] == "application"
