"""End-to-end tests for the payout setup page: safe opening, re-read, and form secret."""

from __future__ import annotations

import html as html_lib
import json
import re
import time
from datetime import timedelta
from unittest.mock import patch
from urllib.parse import parse_qs, urlparse

import pytest
from django.core.cache import cache
from django.core.signing import TimestampSigner
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.admin_panel.models import AdminAuditLog
from apps.finance import payout_accounts as accounts
from apps.finance import payout_setup_web as web
from apps.finance.models import (
    PayoutProviderOperation,
    StripePayoutAccount,
    TravelerPayoutMethod,
)
from apps.finance.payout_accounts import (
    STATE_OPEN,
    STATE_PAGE,
    read_onboarding_state,
    sign_onboarding_state,
    state_ttl,
)
from apps.finance.payout_profiles import set_preference
from apps.finance.payout_setup_web import (
    SETUP_COOKIE_NAME,
    SETUP_COPY,
    PayoutSetupPageThrottle,
    PayoutSetupSecretThrottle,
)
from apps.finance.providers.base import ProviderCheckoutRejected, ProviderUnavailable
from .factories import make_user
from .test_phase8fh2_accounts import (
    H2,
    FakeGateway,
    bind_version,
    h2,  # noqa: F401
    make_account,
    method_of,
    ready_snapshot,
    snapshot,
    traveler,  # noqa: F401
)

SETUP_URL = "/payouts/stripe/setup"


@pytest.fixture(autouse=True)
def _clean_cache():
    cache.clear()
    yield
    cache.clear()


def _assert_setup_headers(response):
    assert response["Cache-Control"] == "no-store, private"
    assert response["Referrer-Policy"] == "strict-origin"
    assert response.get("Cross-Origin-Opener-Policy") != "unsafe-none"
    assert response["X-Robots-Tag"] == "noindex"


def _assert_setup_csp(response) -> str:
    csp = response["Content-Security-Policy"]
    match = re.search(r"script-src 'nonce-([A-Za-z0-9_-]+)'", csp)
    assert match is not None, csp
    nonce = match.group(1)
    expected = (
        "default-src 'none'; "
        f"script-src 'nonce-{nonce}' https://connect-js.stripe.com https://js.stripe.com; "
        "frame-src https://connect-js.stripe.com https://js.stripe.com; "
        "connect-src 'self' https://api.stripe.com; "
        "img-src 'self' data: https://*.stripe.com; "
        "font-src 'self'; "
        "style-src 'self' 'unsafe-inline'; "
        "base-uri 'none'; "
        "form-action 'none'; "
        "frame-ancestors 'none'"
    )
    assert csp == expected
    html = response.content.decode()
    if html:
        assert '<meta name="referrer" content="strict-origin">' in html
    script_tags = re.findall(r"<script\b[^>]*>", html, re.IGNORECASE)
    for tag in script_tags:
        if 'type="application/json"' not in tag:
            assert f'nonce="{nonce}"' in tag, tag
    return nonce


def _extract_setup_data(html: str) -> dict:
    match = re.search(
        r'<script id="setup-data" type="application/json">(.*?)</script>',
        html,
        flags=re.S,
    )
    assert match is not None, "setup-data json_script missing"
    return json.loads(match.group(1))


def _unfinished_account(user, **overrides):
    defaults = dict(
        status="setup_required",
        transfers_status="pending",
        payouts_enabled=False,
        details_submitted=False,
        eur_bank_present=False,
        external_account_id="",
        readiness_checked_at=timezone.now() - timedelta(minutes=5),
    )
    defaults.update(overrides)
    account = make_account(user, **defaults)
    method = bind_version(user, account)
    return method, account


def _open_state(user, method, account):
    return sign_onboarding_state(
        user=user, method=method, account=account, purpose=STATE_OPEN
    )


def _page_state(user, method, account):
    return sign_onboarding_state(
        user=user, method=method, account=account, purpose=STATE_PAGE
    )


def _extract_csrf(response) -> str:
    match = re.search(
        r'name=["\']csrfmiddlewaretoken["\']\s+value=["\']([^"\']+)["\']',
        response.content.decode(),
    )
    assert match is not None, "Expected csrfmiddlewaretoken input on form page"
    return match.group(1)


def _set_gateway(monkeypatch, gateway):
    monkeypatch.setattr(accounts, "get_connect_gateway", lambda **kw: gateway)
    return gateway


# --------------------------------------------------------------------------
# Opening the page (GET ?state=...), redirect, cookie flags, and rendering
# --------------------------------------------------------------------------


class TestSafeOpening:
    def test_valid_open_redirects_to_clean_address_sets_cookie_and_renders(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        state = _open_state(traveler, method, account)
        gateway = _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))

        browser = Client()
        opened = browser.get(
            SETUP_URL,
            {"state": state, "lang": "fr", "extra": "ignored", "left": "1", "failed": "1"},
        )
        assert opened.status_code == 302
        assert opened["Location"] == f"{SETUP_URL}?lang=fr"
        _assert_setup_headers(opened)

        cookie = opened.cookies[SETUP_COOKIE_NAME]
        assert cookie["httponly"] is True
        assert cookie["samesite"] == "Lax"
        assert cookie["path"] == SETUP_URL
        assert cookie["max-age"] == state_ttl(STATE_PAGE)
        assert not cookie["secure"]

        payload = read_onboarding_state(cookie.value, purpose=STATE_PAGE)
        assert payload["u"] == traveler.pk
        assert payload["a"] == str(account.public_reference)
        assert cookie.value != state

        page = browser.get(opened["Location"])
        assert page.status_code == 200
        _assert_setup_headers(page)
        text = html_lib.unescape(page.content.decode())
        assert SETUP_COPY["fr"]["start_title"] in text
        assert '<div id="payout-form" class="stripe" dir="ltr"></div>' in page.content.decode()
        assert _extract_csrf(page)
        assert ("retrieve_account", account.provider_account_id) in gateway.calls

    def test_open_drops_invalid_or_absent_lang_and_respects_session_cookie_secure(
        self, traveler  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        with override_settings(
            **{**H2, "SESSION_COOKIE_SECURE": True, "STRIPE_CONNECT_STATE_TTL_SECONDS": 1800}
        ):
            for params in ({"state": _open_state(traveler, method, account)}, {"state": _open_state(traveler, method, account), "lang": "de"}):
                cache.clear()
                response = Client().get(SETUP_URL, params)
                assert response.status_code == 302
                assert response["Location"] == SETUP_URL
                cookie = response.cookies[SETUP_COOKIE_NAME]
                assert cookie["secure"] is True
                assert cookie["max-age"] == 1800
                assert cookie["path"] == SETUP_URL

    def test_a_head_request_does_not_spend_the_single_use(self, traveler):  # noqa: F811
        method, account = _unfinished_account(traveler)
        state = _open_state(traveler, method, account)
        assert Client().head(SETUP_URL, {"state": state}).status_code == 405
        assert Client().get(SETUP_URL, {"state": state}).status_code == 302

    def test_missing_state_renders_csrf_and_non_form_states_omit_it(
        self, traveler, monkeypatch  # noqa: F811
    ):
        account = make_account(traveler, requirement_codes=["individual.id_number"])
        method = bind_version(traveler, account)
        _set_gateway(
            monkeypatch,
            FakeGateway(
                retrieve=ready_snapshot(requirement_codes=["individual.id_number"])
            ),
        )
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        missing = browser.get(SETUP_URL)
        assert missing.status_code == 200
        assert SETUP_COPY["en"]["missing_title"] in html_lib.unescape(missing.content.decode())
        assert _extract_csrf(missing)

        cache.clear()
        _set_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        ready = browser.get(SETUP_URL)
        assert ready.status_code == 200
        assert "csrfmiddlewaretoken" not in ready.content.decode()
        assert 'id="payout-form"' not in ready.content.decode()

    def test_accept_language_is_used_when_lang_query_is_absent(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        response = browser.get(SETUP_URL, HTTP_ACCEPT_LANGUAGE="ar-DZ,fr;q=0.8")
        assert response.status_code == 200
        assert '<html lang="ar" dir="rtl">' in response.content.decode()


# --------------------------------------------------------------------------
# Invalid, expired, tampered, wrong-purpose, replay, cache down, replaced, env
# --------------------------------------------------------------------------


class TestStateValidationAndSingleUse:
    def test_expired_tampered_empty_unknown_and_wrong_purpose_in_address_render_same_expired_page(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        now = time.time()
        monkeypatch.setattr("django.core.signing.time.time", lambda: now)
        expired_open = _open_state(traveler, method, account)
        page_in_address = _page_state(traveler, method, account)

        monkeypatch.setattr(
            "django.core.signing.time.time", lambda: now + state_ttl(STATE_OPEN) + 5
        )
        tampered = _open_state(traveler, method, account)[:-4] + "XXXX"
        unknown_account_state = TimestampSigner(salt=STATE_OPEN).sign(
            json.dumps(
                {
                    "u": traveler.pk,
                    "m": str(method.public_reference),
                    "v": str(method.current_version.public_reference),
                    "a": "00000000-0000-0000-0000-000000000000",
                    "p": account.platform_id,
                    "d": account.provider_mode,
                    "n": "n",
                },
                sort_keys=True,
                separators=(",", ":"),
            )
        )

        bodies = []
        for label, bad_state in (
            ("expired", expired_open),
            ("tampered", tampered),
            ("empty", ""),
            ("nonsense", "not-a-state"),
            ("unknown", unknown_account_state),
            ("wrong_purpose", page_in_address),
        ):
            response = Client().get(SETUP_URL, {"state": bad_state})
            assert response.status_code == 400, label
            assert SETUP_COOKIE_NAME not in response.cookies, label
            _assert_setup_headers(response)
            body = response.content.decode()
            assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(body), label
            bodies.append(body)
        assert len(set(bodies)) == 1

    def test_expired_tampered_missing_and_wrong_purpose_cookie_refused_on_get_and_post(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        now = time.time()
        monkeypatch.setattr("django.core.signing.time.time", lambda: now)
        expired_cookie = _page_state(traveler, method, account)
        open_in_cookie = _open_state(traveler, method, account)
        tampered_cookie = _page_state(traveler, method, account)[:-4] + "XXXX"

        monkeypatch.setattr(
            "django.core.signing.time.time", lambda: now + state_ttl(STATE_PAGE) + 5
        )
        fresh_open = _open_state(traveler, method, account)
        cases = (
            ("missing", None),
            ("expired", expired_cookie),
            ("tampered", tampered_cookie),
            ("open_in_cookie", fresh_open),
            ("expired_open_in_cookie", open_in_cookie),
        )
        gateway = _set_gateway(monkeypatch, FakeGateway())
        for label, cookie_value in cases:
            browser = Client()
            if cookie_value is not None:
                browser.cookies[SETUP_COOKIE_NAME] = cookie_value
            got = browser.get(SETUP_URL)
            assert got.status_code == 400, label
            assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(got.content.decode())
            _assert_setup_headers(got)

            posted = browser.post(SETUP_URL)
            assert posted.status_code == 400, label
            assert posted.json() == {"code": "setup_link_expired"}, label
            _assert_setup_headers(posted)
        assert gateway.calls == []

    def test_single_use_replay_rules(self, traveler):  # noqa: F811
        method, account = _unfinished_account(traveler)
        state = _open_state(traveler, method, account)

        first_browser = Client()
        first = first_browser.get(SETUP_URL, {"state": state, "lang": "fr"})
        assert first.status_code == 302
        assert SETUP_COOKIE_NAME in first.cookies

        # Replay from another browser (no cookie) -> refused.
        other_browser = Client()
        replayed_other = other_browser.get(SETUP_URL, {"state": state})
        assert replayed_other.status_code == 400
        assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(
            replayed_other.content.decode()
        )
        assert SETUP_COOKIE_NAME not in replayed_other.cookies

        # Replay from the same browser whose page cookie names the same account -> accepted.
        replayed_same = first_browser.get(SETUP_URL, {"state": state, "lang": "ar"})
        assert replayed_same.status_code == 302
        assert replayed_same["Location"] == f"{SETUP_URL}?lang=ar"
        assert SETUP_COOKIE_NAME in replayed_same.cookies

        # Replay from a browser holding a valid page cookie for ANOTHER account -> refused.
        second_user = make_user("h2-second@example.com", is_email_verified=True)
        set_preference(
            actor=second_user, currency="EUR", enabled=True, country="FR", expected_revision=0
        )
        second_method, second_account = _unfinished_account(
            second_user, provider_account_id="acct_1TESTsecond"
        )
        second_browser = Client()
        second_browser.cookies[SETUP_COOKIE_NAME] = _page_state(
            second_user, second_method, second_account
        )
        cross = second_browser.get(SETUP_URL, {"state": state})
        assert cross.status_code == 400
        assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(cross.content.decode())
        assert SETUP_COOKIE_NAME not in cross.cookies

    def test_cache_down_refuses_to_open_with_503_error_screen(self, traveler):  # noqa: F811
        method, account = _unfinished_account(traveler)
        state = _open_state(traveler, method, account)

        with patch.object(web.cache, "add", side_effect=RuntimeError("redis down")):
            response = Client().get(SETUP_URL, {"state": state})
        assert response.status_code == 503
        assert SETUP_COOKIE_NAME not in response.cookies
        assert SETUP_COPY["en"]["error_title"] in html_lib.unescape(response.content.decode())
        # "Try again" keeps the unused link: the address of this very page.
        assert '<a class="button" href="">' in response.content.decode()
        _assert_setup_headers(response)

        # Full cache failure on throttle also fails closed with 503 on GET and POST.
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        with patch.object(
            PayoutSetupPageThrottle.cache, "get", side_effect=RuntimeError("redis down")
        ):
            get_503 = browser.get(SETUP_URL)
            post_503 = browser.post(SETUP_URL)
        assert get_503.status_code == 503
        assert SETUP_COPY["en"]["error_title"] in html_lib.unescape(get_503.content.decode())
        _assert_setup_headers(get_503)
        assert post_503.status_code == 503
        assert post_503.json() == {"code": "setup_unavailable"}
        _assert_setup_headers(post_503)

    def test_a_replaced_account_reads_as_an_expired_link(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        cookie = _page_state(traveler, method, account)
        StripePayoutAccount.objects.filter(pk=account.pk).update(active=False)
        newer = make_account(traveler, provider_account_id="acct_1TESTnewer")
        bind_version(traveler, newer)

        gateway = _set_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = cookie

        page = browser.get(SETUP_URL)
        assert page.status_code == 400
        text = html_lib.unescape(page.content.decode())
        assert SETUP_COPY["en"]["expired_title"] in text
        assert SETUP_COPY["en"]["ready_title"] not in text
        assert 'id="payout-form"' not in page.content.decode()
        assert "csrfmiddlewaretoken" not in page.content.decode()

        gateway.calls.clear()
        posted = browser.post(SETUP_URL)
        assert posted.status_code == 400
        assert posted.json() == {"code": "setup_link_expired"}
        assert gateway.calls == []

    @pytest.mark.parametrize(
        "override",
        [
            {"STRIPE_CONNECT_PLATFORM_ACCOUNT_ID": "acct_1TESTotherplatform"},
            {"STRIPE_CONNECT_EXPECTED_MODE": "live"},
        ],
        ids=["other_platform", "other_mode"],
    )
    def test_other_platform_or_mode_is_refused_everywhere(
        self, traveler, monkeypatch, override  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        open_state = _open_state(traveler, method, account)
        page_cookie = _page_state(traveler, method, account)
        gateway = _set_gateway(monkeypatch, FakeGateway())

        with override_settings(**{**H2, **override}):
            opened = Client().get(SETUP_URL, {"state": open_state})
            assert opened.status_code == 400
            assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(
                opened.content.decode()
            )
            assert SETUP_COOKIE_NAME not in opened.cookies

            browser = Client()
            browser.cookies[SETUP_COOKIE_NAME] = page_cookie
            page = browser.get(SETUP_URL)
            assert page.status_code == 400
            assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(
                page.content.decode()
            )
            posted = browser.post(SETUP_URL)
            assert posted.status_code == 400
            assert posted.json() == {"code": "setup_link_expired"}
        assert gateway.calls == []


# --------------------------------------------------------------------------
# Readiness re-read, cooldown, provider outage, left=1, failed=1
# --------------------------------------------------------------------------


class TestReadinessRereadAndFlags:
    def test_reread_cooldown_and_provider_outage_fallback(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)

        gateway = _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))
        first = browser.get(SETUP_URL)
        assert first.status_code == 200
        assert gateway.calls == [("retrieve_account", account.provider_account_id)]

        # Immediate second GET hits the 15 s per-account cooldown.
        second = browser.get(SETUP_URL)
        assert second.status_code == 200
        assert len(gateway.calls) == 1

        # Leaving the form is answered with a fresh read, inside that cooldown.
        for _ in range(2):
            assert browser.get(SETUP_URL, {"left": "1"}).status_code == 200
        assert len(gateway.calls) == 2

        # Once cooldown expires, Stripe is asked again; an outage falls back to last known state.
        cache.delete(f"payout_setup_refresh:{account.pk}:0")
        down = _set_gateway(
            monkeypatch, FakeGateway(retrieve=ProviderUnavailable("stripe down"))
        )
        fallback = browser.get(SETUP_URL)
        assert fallback.status_code == 200
        assert down.calls == [("retrieve_account", account.provider_account_id)]
        text = html_lib.unescape(fallback.content.decode())
        assert SETUP_COPY["en"]["start_title"] in text
        assert SETUP_COPY["en"]["error_title"] not in text
        assert SETUP_COPY["en"]["ready_title"] not in text

    def test_left_and_failed_never_show_ready_for_unready_account(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        gateway = _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))

        # failed=1 is display-only: shows error screen and does not call Stripe.
        failed = browser.get(SETUP_URL, {"failed": "1"})
        assert failed.status_code == 200
        failed_text = html_lib.unescape(failed.content.decode())
        assert SETUP_COPY["en"]["error_title"] in failed_text
        assert SETUP_COPY["en"]["ready_title"] not in failed_text
        assert gateway.calls == []

        # left=1 only picks unfinished wording, never marks anything ready.
        left = browser.get(SETUP_URL, {"left": "1"})
        assert left.status_code == 200
        left_text = html_lib.unescape(left.content.decode())
        assert SETUP_COPY["en"]["unfinished_title"] in left_text
        assert SETUP_COPY["en"]["ready_title"] not in left_text
        assert gateway.calls == [("retrieve_account", account.provider_account_id)]
        account.refresh_from_db()
        assert account.status != "ready"

    def test_account_made_ready_by_reread_shows_ready(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        _set_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))

        response = browser.get(SETUP_URL, {"left": "1"})
        assert response.status_code == 200
        text = html_lib.unescape(response.content.decode())
        assert SETUP_COPY["en"]["ready_title"] in text
        account.refresh_from_db()
        assert account.status == "ready"

    @pytest.mark.parametrize(
        ("country", "currency", "expected_snippet", "expect_iban"),
        [
            ("FR", "eur", "Receive your earnings in euros", True),
            ("GB", "gbp", "reach your bank in British pounds", False),
            ("US", "usd", "reach your bank in US dollars", False),
            ("CA", "cad", "reach your bank in Canadian dollars", False),
            ("CH", "chf", "reach your bank in Swiss francs", True),
        ],
    )
    def test_start_page_uses_account_bank_currency_without_leaking_country(
        self, traveler, monkeypatch, country, currency, expected_snippet, expect_iban  # noqa: F811
    ):
        with override_settings(
            **{**H2, "STRIPE_CONNECT_ALLOWED_COUNTRIES": [country]}
        ):
            set_preference(
                actor=traveler,
                currency="EUR",
                enabled=True,
                country=country,
                expected_revision=1,
            )
            method, account = _unfinished_account(
                traveler,
                declared_country=country,
                verified_country=country,
                default_currency=currency,
            )
            _set_gateway(
                monkeypatch,
                FakeGateway(
                    retrieve=snapshot(country=country, default_currency=currency)
                ),
            )
            browser = Client()
            browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
            page = browser.get(SETUP_URL, {"lang": "en"})
        assert page.status_code == 200
        text = html_lib.unescape(page.content.decode())
        assert expected_snippet in text
        assert ("IBAN" in text) is expect_iban


# --------------------------------------------------------------------------
# POST form secret: CSRF, authorization, switches, provider failures
# --------------------------------------------------------------------------


class TestPostFormSecret:
    def test_post_happy_path_and_csrf_enforcement(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        state = _open_state(traveler, method, account)
        gateway = _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))

        browser = Client(enforce_csrf_checks=True)
        opened = browser.get(SETUP_URL, {"state": state})
        assert opened.status_code == 302
        page = browser.get(opened["Location"])
        assert page.status_code == 200
        csrf_token = _extract_csrf(page)

        # POST without CSRF token is refused before reaching Stripe.
        gateway.calls.clear()
        no_csrf = browser.post(SETUP_URL)
        assert no_csrf.status_code == 403
        assert gateway.calls == []

        # POST with the page's CSRF token succeeds and returns client_secret + component.
        ok = browser.post(SETUP_URL, HTTP_X_CSRFTOKEN=csrf_token)
        assert ok.status_code == 200
        assert ok.json() == {
            "client_secret": "accs_secret_x",
            "component": "account-onboarding",
        }
        _assert_setup_headers(ok)
        assert gateway.calls == [
            (
                "create_setup_form_session",
                {
                    "account_id": account.provider_account_id,
                    "component": "account_onboarding",
                    "collect_external_account": True,
                },
            )
        ]
        assert AdminAuditLog.objects.filter(
            actor=traveler, action="payout_account.setup_form_opened"
        ).exists()

    def test_post_without_cookie_is_refused(self, traveler, monkeypatch):  # noqa: F811
        gateway = _set_gateway(monkeypatch, FakeGateway())
        response = Client().post(SETUP_URL)
        assert response.status_code == 400
        assert response.json() == {"code": "setup_link_expired"}
        _assert_setup_headers(response)
        assert gateway.calls == []

    @pytest.mark.parametrize(
        "change",
        [{"is_banned": True}, {"is_active": False}, {"is_email_verified": False}],
        ids=["banned", "inactive", "unverified_email"],
    )
    def test_post_refuses_ineligible_traveler_without_leaking_why(
        self, traveler, monkeypatch, change  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        type(traveler).objects.filter(pk=traveler.pk).update(**change)
        gateway = _set_gateway(monkeypatch, FakeGateway())

        response = browser.post(SETUP_URL)
        assert response.status_code == 400
        assert response.json() == {"code": "setup_link_expired"}
        _assert_setup_headers(response)
        assert not AdminAuditLog.objects.filter(
            actor=traveler, action="payout_account.setup_form_opened"
        ).exists()
        assert gateway.calls == []

    @pytest.mark.parametrize("change", ["disabled", "replaced"])
    def test_post_refuses_changed_account(self, traveler, monkeypatch, change):  # noqa: F811
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        if change == "disabled":
            TravelerPayoutMethod.objects.filter(pk=method.pk).update(enabled=False)
        else:
            StripePayoutAccount.objects.filter(pk=account.pk).update(active=False)
            newer = make_account(traveler, provider_account_id="acct_1TESTreplaced")
            bind_version(traveler, newer)
        gateway = _set_gateway(monkeypatch, FakeGateway())

        response = browser.post(SETUP_URL)
        assert response.status_code == 400
        assert response.json() == {"code": "setup_link_expired"}
        _assert_setup_headers(response)
        assert not AdminAuditLog.objects.filter(
            actor=traveler, action="payout_account.setup_form_opened"
        ).exists()
        assert gateway.calls == []
        # Reloading tells the same truth instead of offering the form again.
        assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(
            browser.get(SETUP_URL).content.decode()
        )

    @pytest.mark.parametrize(
        "flag", ["STRIPE_CONNECT_ENABLED", "PAYOUT_PROFILES_ENABLED"]
    )
    def test_post_returns_503_when_connect_is_switched_off(
        self, traveler, monkeypatch, flag  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        gateway = _set_gateway(monkeypatch, FakeGateway())

        with override_settings(**{**H2, flag: False}):
            response = browser.post(SETUP_URL)
        assert response.status_code == 503
        assert response.json() == {"code": "setup_unavailable"}
        _assert_setup_headers(response)
        assert gateway.calls == []

    @pytest.mark.parametrize(
        "error",
        [
            ProviderUnavailable("secret-upstream-detail"),
            ProviderCheckoutRejected("secret-rejection-detail", provider_code="invalid_request"),
        ],
    )
    def test_post_returns_502_on_provider_error_and_logs_only_stable_code(
        self, traveler, monkeypatch, caplog, error  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        cookie = _page_state(traveler, method, account)

        class Failing(FakeGateway):
            def create_setup_form_session(
                self, *, account_id, component="account_onboarding", collect_external_account=True
            ):
                raise error

        _set_gateway(monkeypatch, Failing())
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = cookie
        with caplog.at_level("WARNING"):
            response = browser.post(SETUP_URL)
        assert response.status_code == 502
        assert response.json() == {"code": "stripe_unavailable"}
        _assert_setup_headers(response)
        assert f"code={error.code}" in caplog.text
        for forbidden in (str(error), cookie, account.provider_account_id):
            assert forbidden not in caplog.text


# --------------------------------------------------------------------------
# Secrecy, headers across all answers, throttles, HTTP methods, and link API
# --------------------------------------------------------------------------


class TestSecrecyHeadersThrottleAndLinkApi:
    def test_secret_state_cookie_and_account_id_absent_from_logs_audit_and_page(
        self, traveler, monkeypatch, caplog  # noqa: F811
    ):
        gateway = _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))
        api = APIClient()
        api.force_authenticate(traveler)
        account_token = "ct_1TESTsecrettokenvalue"

        with caplog.at_level("DEBUG"):
            linked = api.post(reverse("payout-stripe-onboarding"), {}, format="json")
            assert linked.status_code == 201
            onboarding_url = linked.data["onboarding_url"]
            open_state = parse_qs(urlparse(onboarding_url).query)["state"][0]

            browser = Client()
            opened = browser.get(onboarding_url)
            assert opened.status_code == 302
            page_cookie = opened.cookies[SETUP_COOKIE_NAME].value

            page = browser.get(opened["Location"])
            assert page.status_code == 200
            created = browser.post(
                SETUP_URL,
                json.dumps({"action": "create_account", "account_token": account_token}),
                content_type="application/json",
            )
            assert created.status_code == 200
            client_secret = created.json()["client_secret"]
            advanced_cookie = created.cookies[SETUP_COOKIE_NAME].value

        account = StripePayoutAccount.objects.get(traveler=traveler)
        audit_dump = json.dumps(
            list(AdminAuditLog.objects.values("action", "before", "after", "reason")),
            default=str,
        )
        page_html = page.content.decode()
        for sensitive in (
            account_token,
            client_secret,
            open_state,
            page_cookie,
            advanced_cookie,
            account.provider_account_id,
            onboarding_url,
        ):
            assert sensitive not in caplog.text
            assert sensitive not in audit_dump
            assert sensitive not in page_html
        assert (
            "create_setup_form_session",
            {
                "account_id": account.provider_account_id,
                "component": "account_onboarding",
                "collect_external_account": True,
            },
        ) in gateway.calls

    def test_headers_present_on_every_answer_of_the_page_even_with_production_security_defaults(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        state = _open_state(traveler, method, account)
        _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))

        with override_settings(
            **{
                **H2,
                "SECURE_CROSS_ORIGIN_OPENER_POLICY": "same-origin",
                "SECURE_REFERRER_POLICY": "strict-origin-when-cross-origin",
            }
        ):
            browser = Client(enforce_csrf_checks=True)
            answers = {
                "open_302": browser.get(SETUP_URL, {"state": state}),
                "page_200": browser.get(SETUP_URL),
                "bad_state_400": Client().get(SETUP_URL, {"state": "bad"}),
                "no_cookie_get_400": Client().get(SETUP_URL),
                "no_cookie_post_400": Client().post(SETUP_URL),
            }
            csrf_token = _extract_csrf(answers["page_200"])
            answers["post_200"] = browser.post(SETUP_URL, HTTP_X_CSRFTOKEN=csrf_token)

            with patch.object(web.cache, "add", side_effect=RuntimeError("down")):
                answers["cache_503"] = Client().get(
                    SETUP_URL, {"state": _open_state(traveler, method, account)}
                )
            with override_settings(**{**H2, "STRIPE_CONNECT_ENABLED": False}):
                answers["connect_off_503"] = browser.post(
                    SETUP_URL, HTTP_X_CSRFTOKEN=csrf_token
                )

            class Down(FakeGateway):
                def create_setup_form_session(
                    self,
                    *,
                    account_id,
                    component="account_onboarding",
                    collect_external_account=True,
                ):
                    raise ProviderUnavailable("down")

            _set_gateway(monkeypatch, Down())
            answers["provider_502"] = browser.post(
                SETUP_URL, HTTP_X_CSRFTOKEN=csrf_token
            )

            with patch.object(
                PayoutSetupPageThrottle, "allow_request", return_value=False
            ):
                answers["get_429"] = browser.get(SETUP_URL)
            with patch.object(
                PayoutSetupSecretThrottle, "allow_request", return_value=False
            ):
                answers["post_429"] = browser.post(
                    SETUP_URL, HTTP_X_CSRFTOKEN=csrf_token
                )

        expected_statuses = {
            "open_302": 302,
            "page_200": 200,
            "bad_state_400": 400,
            "no_cookie_get_400": 400,
            "no_cookie_post_400": 400,
            "post_200": 200,
            "cache_503": 503,
            "connect_off_503": 503,
            "provider_502": 502,
            "get_429": 429,
            "post_429": 429,
        }
        assert {k: r.status_code for k, r in answers.items()} == expected_statuses
        nonces = []
        for name, response in answers.items():
            _assert_setup_headers(response)
            assert response["Cross-Origin-Opener-Policy"] == "same-origin", name
            if response["Content-Type"].startswith("text/html") and response.content:
                nonces.append(_assert_setup_csp(response))
        assert len(nonces) == 5
        assert len(set(nonces)) == len(nonces)

    def test_put_and_delete_are_refused(self, traveler):  # noqa: F811
        browser = Client()
        for method_name in ("put", "delete", "patch"):
            response = getattr(browser, method_name)(SETUP_URL)
            assert response.status_code == 405
            assert response["Allow"] == "GET, POST"

    def test_separate_per_address_throttles_for_page_and_post_and_proxy_ip(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        cookie = _page_state(traveler, method, account)
        _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))

        rates = {"payout_setup_page": "2/min", "payout_setup_secret": "2/min"}
        with patch.dict(PayoutSetupPageThrottle.THROTTLE_RATES, rates):
            # Behind the proxy, REMOTE_ADDR is the gateway and X-Forwarded-For is the caller.
            ip_a = {"REMOTE_ADDR": "127.0.0.1", "HTTP_X_FORWARDED_FOR": "198.51.100.10"}
            ip_b = {"REMOTE_ADDR": "127.0.0.1", "HTTP_X_FORWARDED_FOR": "198.51.100.11"}

            browser_a = Client()
            browser_a.cookies[SETUP_COOKIE_NAME] = cookie
            for _ in range(2):
                assert browser_a.get(SETUP_URL, **ip_a).status_code == 200
            throttled_get = browser_a.get(SETUP_URL, **ip_a)
            assert throttled_get.status_code == 429
            assert SETUP_COPY["en"]["error_title"] in html_lib.unescape(
                throttled_get.content.decode()
            )
            _assert_setup_headers(throttled_get)

            # A Django session cookie on the same address does not lift the bound.
            signed_in = Client()
            signed_in.force_login(traveler)
            signed_in.cookies[SETUP_COOKIE_NAME] = cookie
            assert signed_in.get(SETUP_URL, **ip_a).status_code == 429

            # Another caller behind the same proxy still has its own budget.
            browser_b = Client()
            browser_b.cookies[SETUP_COOKIE_NAME] = cookie
            assert browser_b.get(SETUP_URL, **ip_b).status_code == 200

            # POST has its own separate budget from GET on the same address.
            for _ in range(2):
                assert browser_a.post(SETUP_URL, **ip_a).status_code == 200
            throttled_post = browser_a.post(SETUP_URL, **ip_a)
            assert throttled_post.status_code == 429
            assert throttled_post.json() == {"code": "throttled"}
            _assert_setup_headers(throttled_post)
            assert browser_b.post(SETUP_URL, **ip_b).status_code == 200

    @pytest.mark.parametrize(
        "preferred,expected_lang",
        [("en", "en"), ("fr", "fr"), ("ar", "ar"), ("", None)],
    )
    def test_link_api_returns_our_address_audits_without_url_and_never_asks_stripe_for_link(
        self, traveler, monkeypatch, preferred, expected_lang  # noqa: F811
    ):
        traveler.preferred_language = preferred
        traveler.save(update_fields=["preferred_language"])
        gateway = _set_gateway(monkeypatch, FakeGateway(create=snapshot()))
        api = APIClient()
        api.force_authenticate(traveler)

        before = int(time.time())
        response = api.post(reverse("payout-stripe-onboarding"), {}, format="json")
        after = int(time.time())
        assert response.status_code == 201, response.data

        url = response.data["onboarding_url"]
        parsed = urlparse(url)
        assert f"{parsed.scheme}://{parsed.netloc}{parsed.path}" == (
            "https://api.shiptrip.test" + reverse("payout-stripe-setup")
        )
        qs = parse_qs(parsed.query)
        assert list(qs) == (["state", "lang"] if expected_lang else ["state"])
        if expected_lang:
            assert qs["lang"] == [expected_lang]
        state = qs["state"][0]
        payload = read_onboarding_state(state, purpose=STATE_OPEN)
        assert payload["u"] == traveler.pk

        expires_at = response.data["expires_at"]
        assert type(expires_at) is int
        assert before + state_ttl(STATE_OPEN) <= expires_at <= after + state_ttl(STATE_OPEN)
        assert response.data["method"]["reference"] == str(method_of(traveler).public_reference)

        # Issuing the setup link makes no Stripe calls before the traveler accepts the agreement.
        assert gateway.calls == []
        assert payload["a"] == ""
        assert payload["v"] == str(method_of(traveler).current_version.public_reference)

        row = AdminAuditLog.objects.get(
            actor=traveler, action="payout_account.onboarding_link_issued"
        )
        assert row.after == {"expires_at": expires_at, "mode": "test"}
        audit_text = json.dumps(row.after, default=str)
        assert url not in audit_text
        assert state not in audit_text

    def test_link_api_without_public_base_url_refuses_before_calling_stripe(
        self, traveler, monkeypatch  # noqa: F811
    ):
        gateway = _set_gateway(monkeypatch, FakeGateway())
        api = APIClient()
        api.force_authenticate(traveler)

        with override_settings(**{**H2, "PAYMENTS_PUBLIC_BASE_URL": ""}):
            response = api.post(reverse("payout-stripe-onboarding"), {}, format="json")
        assert response.status_code == 409
        assert response.data["code"] == "stripe_connect_unavailable"
        assert gateway.calls == []
        assert not StripePayoutAccount.objects.exists()
        assert not PayoutProviderOperation.objects.exists()

    @pytest.mark.parametrize("empty_key", ["", "   "])
    def test_missing_publishable_key_refuses_link_before_stripe_and_returns_503_on_form_screens(
        self, traveler, monkeypatch, empty_key  # noqa: F811
    ):
        gateway = _set_gateway(monkeypatch, FakeGateway())
        api = APIClient()
        api.force_authenticate(traveler)

        with override_settings(**{**H2, "STRIPE_PUBLISHABLE_KEY": empty_key}):
            response = api.post(reverse("payout-stripe-onboarding"), {}, format="json")
        assert response.status_code == 409
        assert response.data["code"] == "stripe_connect_unavailable"
        assert gateway.calls == []
        assert not StripePayoutAccount.objects.exists()
        assert not PayoutProviderOperation.objects.exists()

        # Both `start` and `missing` turn into 503 error screens with no script or page_data.
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        _set_gateway(monkeypatch, FakeGateway(retrieve=snapshot()))

        with override_settings(**{**H2, "STRIPE_PUBLISHABLE_KEY": empty_key}):
            start_503 = browser.get(SETUP_URL)
        assert start_503.status_code == 503
        _assert_setup_headers(start_503)
        _assert_setup_csp(start_503)
        start_html = start_503.content.decode()
        assert SETUP_COPY["en"]["error_title"] in html_lib.unescape(start_html)
        assert "<script" not in start_html.lower()
        assert 'id="payout-form"' not in start_html

        cache.clear()
        _set_gateway(
            monkeypatch,
            FakeGateway(
                retrieve=ready_snapshot(requirement_codes=["individual.id_number"])
            ),
        )
        with override_settings(**{**H2, "STRIPE_PUBLISHABLE_KEY": empty_key}):
            missing_503 = browser.get(SETUP_URL)
        assert missing_503.status_code == 503
        _assert_setup_headers(missing_503)
        _assert_setup_csp(missing_503)
        missing_html = missing_503.content.decode()
        assert SETUP_COPY["en"]["error_title"] in html_lib.unescape(missing_html)
        assert "<script" not in missing_html.lower()
        assert 'id="payout-form"' not in missing_html

        # Non-form screens still render normally when the publishable key is missing.
        cache.clear()
        _set_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        with override_settings(**{**H2, "STRIPE_PUBLISHABLE_KEY": empty_key}):
            ready_200 = browser.get(SETUP_URL)
        assert ready_200.status_code == 200
        _assert_setup_headers(ready_200)
        _assert_setup_csp(ready_200)
        assert SETUP_COPY["en"]["ready_title"] in html_lib.unescape(
            ready_200.content.decode()
        )


# --------------------------------------------------------------------------
# Embedded Stripe Connect form wiring: CSP, nonce, page_data, script presence
# --------------------------------------------------------------------------


class TestEmbeddedFormWiring:
    @pytest.mark.parametrize("lang,expected_locale", [("en", "en"), ("fr", "fr"), ("ar", "fr")])
    @pytest.mark.parametrize("screen", ["start", "missing"])
    def test_page_data_locale_fonts_nonce_and_privacy_on_form_screens(
        self, traveler, monkeypatch, screen, lang, expected_locale  # noqa: F811
    ):
        if screen == "start":
            method, account = _unfinished_account(traveler)
            snap = snapshot()
        else:
            account = make_account(traveler, requirement_codes=["individual.id_number"])
            method = bind_version(traveler, account)
            snap = ready_snapshot(requirement_codes=["individual.id_number"])

        _set_gateway(monkeypatch, FakeGateway(retrieve=snap))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)

        first = browser.get(SETUP_URL, {"lang": lang})
        second = browser.get(SETUP_URL, {"lang": lang})
        assert first.status_code == 200
        assert second.status_code == 200
        _assert_setup_headers(first)
        _assert_setup_headers(second)
        nonce_1 = _assert_setup_csp(first)
        nonce_2 = _assert_setup_csp(second)
        assert nonce_1 != nonce_2

        html = first.content.decode()
        script_tags = re.findall(r"<script\b[^>]*>", html, re.IGNORECASE)
        executable = [t for t in script_tags if 'type="application/json"' not in t]
        assert len(executable) == 2
        assert all(f'nonce="{nonce_1}"' in tag for tag in executable)
        assert (
            f'<script id="stripe-connect-js" nonce="{nonce_1}" '
            'src="https://connect-js.stripe.com/v1.0/connect.js" async></script>'
            in html
        )

        data = _extract_setup_data(html)
        assert set(data) == {
            "key",
            "locale",
            "url",
            "lang",
            "fonts",
            "needs_account",
            "view",
            "component",
            "include_future_requirements",
        }
        assert data["key"] == H2["STRIPE_PUBLISHABLE_KEY"]
        assert data["locale"] == expected_locale
        assert data["url"] == SETUP_URL
        assert data["lang"] == lang
        assert data["needs_account"] is False
        assert data["view"] == ""
        assert data["component"] == "account-onboarding"
        assert data["include_future_requirements"] is False
        assert data["fonts"] == [
            {
                "family": "DM Sans",
                "src": "url(https://api.shiptrip.test/assets/fonts/dmsans.woff2)",
                "weight": "400",
                "display": "swap",
            },
            {
                "family": "DM Sans",
                "src": "url(https://api.shiptrip.test/assets/fonts/dmsans.woff2)",
                "weight": "600",
                "display": "swap",
            },
        ]
        dumped = json.dumps(data)
        for forbidden in (
            traveler.email,
            account.provider_account_id,
            str(account.public_reference),
            str(method.public_reference),
            "Noto Sans Arabic",
            "notosansarabic",
            "France",
        ):
            assert forbidden not in dumped

    def test_csp_exact_and_no_script_on_every_non_form_screen(
        self, traveler, monkeypatch  # noqa: F811
    ):
        method, account = _unfinished_account(traveler)
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        nonces = []

        # unfinished (?left=1), error (?failed=1), checking, ready, problem, expired
        cases = [
            ("unfinished", snapshot(), {"left": "1"}, 200),
            ("error", snapshot(), {"failed": "1"}, 200),
            ("checking", ready_snapshot(payouts_enabled=False), {}, 200),
            ("ready", ready_snapshot(), {}, 200),
            ("problem", ready_snapshot(disabled_reason="rejected.fraud"), {}, 200),
        ]
        for label, snap, params, expected_status in cases:
            cache.clear()
            _set_gateway(monkeypatch, FakeGateway(retrieve=snap))
            resp = browser.get(SETUP_URL, params)
            assert resp.status_code == expected_status, label
            _assert_setup_headers(resp)
            nonces.append(_assert_setup_csp(resp))
            html = resp.content.decode()
            assert SETUP_COPY["en"][f"{label}_title"] in html_lib.unescape(html), label
            assert "<script" not in html.lower(), label
            assert "setup-data" not in html, label

        expired = Client().get(SETUP_URL)
        assert expired.status_code == 400
        _assert_setup_headers(expired)
        nonces.append(_assert_setup_csp(expired))
        expired_html = expired.content.decode()
        assert SETUP_COPY["en"]["expired_title"] in html_lib.unescape(expired_html)
        assert "<script" not in expired_html.lower()
        assert len(set(nonces)) == len(nonces)

    def test_confirm_code_get_shows_masked_email_only_and_expired_reason(
        self, traveler, monkeypatch  # noqa: F811
    ):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        _set_gateway(monkeypatch, FakeGateway(retrieve=ready_snapshot()))
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)

        response = browser.get(SETUP_URL, {"view": "manage", "reason": "expired", "lang": "en"})
        assert response.status_code == 200
        _assert_setup_headers(response)
        _assert_setup_csp(response)
        html = response.content.decode()
        text = html_lib.unescape(html)
        expected_masked = f"{traveler.email[:1]}•••@{traveler.email.partition('@')[2]}"
        assert expected_masked in text
        assert traveler.email not in html
        assert SETUP_COPY["en"]["code_session_expired"] in text
        assert "view=manage&amp;reason=expired" in html

        data = _extract_setup_data(html)
        assert data["next_url"] == "?lang=en&view=manage"
        assert "reason=" not in data["next_url"]
        assert expected_masked not in json.dumps(data)
        assert traveler.email not in json.dumps(data)
        assert data["resend_seconds"] == 60

    @pytest.mark.parametrize("lang", ["en", "fr", "ar"])
    def test_missing_get_passes_deadline_and_paused_status(
        self, traveler, monkeypatch, lang  # noqa: F811
    ):
        deadline = timezone.now() - timedelta(days=1)
        account = make_account(
            traveler,
            setup_completed_at=timezone.now() - timedelta(days=10),
            payouts_enabled=True,
            requirement_codes=["individual.verification.document"],
            requirements_deadline=deadline,
        )
        method = bind_version(traveler, account)
        _set_gateway(
            monkeypatch,
            FakeGateway(
                retrieve=ready_snapshot(
                    requirement_codes=["individual.verification.document"],
                    current_deadline=int(deadline.timestamp()),
                )
            ),
        )
        browser = Client()
        browser.cookies[SETUP_COOKIE_NAME] = _page_state(traveler, method, account)
        response = browser.get(SETUP_URL, {"lang": lang})
        assert response.status_code == 200
        html = response.content.decode()
        text = html_lib.unescape(html)
        assert SETUP_COPY[lang]["missing_payouts_paused"] in text
        assert 'class="note paused"' in html
        assert 'class="quiet-link"' in html
        assert SETUP_COPY[lang]["change_details"] in text
