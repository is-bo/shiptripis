"""UI tests for the pre-login staff password recovery pages (phase 2)."""

from __future__ import annotations

import re
from unittest.mock import patch

import pytest
from django.contrib.auth import get_user_model
from django.core.cache import cache
from django.test import Client, RequestFactory, override_settings
from django.urls import reverse

from apps.accounts.models import PasswordResetCode
from apps.notifications.models import OutboundMessage, OutboundSecret
from apps.notifications.secrets import unseal

from .. import staff_recovery_views as views
from ..permissions import AdminRole, assign_admin_roles
from .two_step_helpers import staff_login

User = get_user_model()
PASSWORD = "Strong-pass-123!"
NEW_PASSWORD = "Quartz-Lantern-58-Bridge"
REQUEST_URL = "/admin/password-recovery/"
SENT_URL = "/admin/password-recovery/sent/"
CONFIRM_URL = "/admin/password-recovery/confirm/"
SENT_TEXT = "If an active staff account has that email"


def make_staff(email: str = "ops-recovery@example.test"):
    user = User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name="Staff Member",
        is_staff=True,
    )
    assign_admin_roles(user, (AdminRole.SUPPORT,))
    return user


def issued_code(user) -> str:
    message = OutboundMessage.objects.get(
        kind=OutboundMessage.Kind.PASSWORD_RESET, recipient_user_id=user.pk
    )
    vault = OutboundSecret.objects.get(pk=message.secret_ref.split(":", 1)[1])
    return unseal(
        secret_id=vault.pk, purpose=vault.purpose, sealed_value=vault.sealed_value
    )


class _BrokenCache:
    def add(self, *args, **kwargs):
        raise ConnectionError("redis is down")

    def incr(self, *args, **kwargs):
        raise ConnectionError("redis is down")


@pytest.fixture(autouse=True)
def _clean_throttle_cache():
    cache.clear()
    yield
    cache.clear()


@pytest.fixture(autouse=True)
def _pages_without_static_manifest():
    with override_settings(
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        yield


def test_login_page_links_to_recovery_and_paths_are_exact(client):
    assert reverse("admin-password-recovery") == REQUEST_URL
    assert reverse("admin-password-recovery-sent") == SENT_URL
    assert reverse("admin-password-recovery-confirm") == CONFIRM_URL
    page = client.get(reverse("admin:login"))
    assert page.status_code == 200
    html = page.content.decode()
    assert 'id="login-form"' in html
    assert f'href="{REQUEST_URL}"' in html and "Forgot your password?" in html


def test_client_ip_trusts_the_first_forwarded_hop_only_behind_the_configured_proxy():
    factory = RequestFactory()
    assert views.client_ip(factory.get("/", REMOTE_ADDR="192.0.2.5")) == "192.0.2.5"
    spoofed = factory.get(
        "/", REMOTE_ADDR="192.0.2.5", HTTP_X_FORWARDED_FOR="203.0.113.9"
    )
    assert views.client_ip(spoofed) == "192.0.2.5"
    with override_settings(SECURE_PROXY_SSL_HEADER=("HTTP_X_FORWARDED_PROTO", "https")):
        proxied = factory.get(
            "/",
            REMOTE_ADDR="10.0.0.2",
            HTTP_X_FORWARDED_PROTO="https",
            HTTP_X_FORWARDED_FOR="2001:0db8::1, 10.0.0.1",
        )
        assert views.client_ip(proxied) == "2001:db8::1"
        invalid = factory.get(
            "/",
            REMOTE_ADDR="10.0.0.2",
            HTTP_X_FORWARDED_PROTO="https",
            HTTP_X_FORWARDED_FOR="not-an-ip",
        )
        assert views.client_ip(invalid) == "10.0.0.2"


def test_throttle_keys_do_not_carry_the_email_or_ip():
    digest = views._opaque("ops-recovery@example.test")
    assert re.fullmatch(r"[0-9a-f]{64}", digest)
    assert "ops-recovery" not in digest and "@" not in digest


@pytest.mark.django_db
def test_full_recovery_flow_returns_to_sign_in_with_two_step_still_required(client):
    staff = make_staff()
    member = User.objects.create_user(
        username="member-recovery@example.test",
        email="member-recovery@example.test",
        password=PASSWORD,
        full_name="Member",
    )
    page = client.get(REQUEST_URL)
    assert page.status_code == 200
    html = page.content.decode()
    assert 'for="id_email"' in html and 'name="email"' in html
    assert "csrfmiddlewaretoken" in html
    assert CONFIRM_URL in html and reverse("admin:login") in html
    assert "Sign out" not in html
    assert "no-store" in page["Cache-Control"]

    # Unknown and member addresses give the same neutral sent page, no email.
    for address in (member.email, "nobody@example.test"):
        answer = client.post(REQUEST_URL, {"email": address})
        assert answer.status_code == 302 and answer["Location"] == SENT_URL
    assert not OutboundMessage.objects.filter(
        kind=OutboundMessage.Kind.PASSWORD_RESET
    ).exists()

    # Staff address, mixed case and spaces: normalized, one code emailed.
    answer = client.post(REQUEST_URL, {"email": "  OPS-Recovery@Example.Test "})
    assert answer.status_code == 302 and answer["Location"] == SENT_URL
    assert "no-store" in answer["Cache-Control"]
    sent = client.get(SENT_URL)
    assert sent.status_code == 200
    sent_html = sent.content.decode()
    assert SENT_TEXT in sent_html and CONFIRM_URL in sent_html
    assert "no-store" in sent["Cache-Control"]
    code = issued_code(staff)
    assert re.fullmatch(r"[0-9]{8}", code)
    assert code not in sent_html and staff.email not in sent_html

    confirm = client.get(CONFIRM_URL)
    assert confirm.status_code == 200
    confirm_html = confirm.content.decode()
    for marker in (
        'for="id_email"',
        'for="id_code"',
        'for="id_password"',
        'for="id_password_confirm"',
        'name="password_confirm"',
        "csrfmiddlewaretoken",
    ):
        assert marker in confirm_html
    assert "no-store" in confirm["Cache-Control"]

    # Mismatched passwords and a wrong code are refused; secrets never echoed.
    mismatch = client.post(
        CONFIRM_URL,
        {
            "email": staff.email,
            "code": code,
            "password": NEW_PASSWORD,
            "password_confirm": NEW_PASSWORD + "x",
        },
    )
    assert mismatch.status_code == 400
    body = mismatch.content.decode()
    assert "do not match" in body
    assert 'aria-describedby="id_password_confirm_error"' in body
    assert code not in body and NEW_PASSWORD not in body

    wrong_code = f"{(int(code) + 1) % 100_000_000:08d}"
    refused = client.post(
        CONFIRM_URL,
        {
            "email": staff.email,
            "code": wrong_code,
            "password": NEW_PASSWORD,
            "password_confirm": NEW_PASSWORD,
        },
    )
    assert refused.status_code == 400
    body = refused.content.decode()
    assert views.REFUSED in body
    assert 'id="recovery-error"' in body and "Sign out" not in body
    assert wrong_code not in body and NEW_PASSWORD not in body
    staff.refresh_from_db()
    assert staff.check_password(PASSWORD)

    # Django's password validators answer, and the unused code still works.
    weak = client.post(
        CONFIRM_URL,
        {
            "email": staff.email,
            "code": code,
            "password": "short",
            "password_confirm": "short",
        },
    )
    assert weak.status_code == 400 and "too short" in weak.content.decode()
    assert code not in weak.content.decode()
    staff.refresh_from_db()
    assert staff.check_password(PASSWORD)

    done = client.post(
        CONFIRM_URL,
        {
            "email": staff.email.upper(),
            "code": code,
            "password": NEW_PASSWORD,
            "password_confirm": NEW_PASSWORD,
        },
    )
    assert done.status_code == 302 and done["Location"] == reverse("admin:login")
    assert "no-store" in done["Cache-Control"]
    assert staff.email not in done["Location"] and code not in done["Location"]
    assert "_auth_user_id" not in client.session
    staff.refresh_from_db()
    assert staff.check_password(NEW_PASSWORD) and not staff.check_password(PASSWORD)

    # Signing in with the new password still stops at two-step.
    fresh = Client()
    login = fresh.post(
        reverse("admin:login"),
        {"username": staff.email, "password": NEW_PASSWORD, "next": "/admin/"},
    )
    assert login.status_code == 302
    gate = fresh.get("/admin/")
    assert gate.status_code == 302
    assert gate["Location"].startswith(reverse("admin_console:two-step"))


@pytest.mark.django_db
def test_signed_in_staff_are_sent_away_and_unverified_sessions_keep_the_guard():
    staff = make_staff()
    unverified = Client()
    unverified.force_login(staff)
    blocked = unverified.get(REQUEST_URL)
    assert blocked.status_code == 302
    assert blocked["Location"].startswith(reverse("admin_console:two-step"))

    verified = Client()
    staff_login(verified, staff)
    for url in (REQUEST_URL, SENT_URL, CONFIRM_URL):
        answer = verified.get(url)
        assert answer.status_code == 302
        assert answer["Location"] == reverse("admin_console:overview")


@pytest.mark.django_db
def test_both_forms_require_csrf():
    staff = make_staff()
    strict = Client(enforce_csrf_checks=True)
    request_post = strict.post(REQUEST_URL, {"email": staff.email})
    confirm_post = strict.post(
        CONFIRM_URL,
        {
            "email": staff.email,
            "code": "12345678",
            "password": NEW_PASSWORD,
            "password_confirm": NEW_PASSWORD,
        },
    )
    assert request_post.status_code == 403
    assert confirm_post.status_code == 403
    assert not PasswordResetCode.objects.filter(user=staff).exists()


@pytest.mark.django_db
def test_request_throttles_email_and_ip_with_neutral_answers():
    staff = make_staff()
    limit = views.THROTTLE_LIMITS["request"]["email"]
    with patch.object(views, "request_code") as send:
        for hop in range(limit + 1):
            answer = Client().post(
                REQUEST_URL, {"email": staff.email}, REMOTE_ADDR=f"203.0.113.{hop}"
            )
            assert answer.status_code == 302 and answer["Location"] == SENT_URL
        assert send.call_count == limit
        Client().post(
            REQUEST_URL, {"email": staff.email.upper()}, REMOTE_ADDR="203.0.113.99"
        )
        assert send.call_count == limit

    ip_limit = views.THROTTLE_LIMITS["request"]["ip"]
    with patch.object(views, "request_code") as send:
        for index in range(ip_limit + 1):
            answer = Client().post(
                REQUEST_URL,
                {"email": f"staff-{index}@example.test"},
                REMOTE_ADDR="198.51.100.7",
            )
            assert answer.status_code == 302 and answer["Location"] == SENT_URL
        assert send.call_count == ip_limit


@pytest.mark.django_db
def test_confirm_throttles_by_email_and_by_ip():
    data = {
        "email": "throttle@example.test",
        "code": "12345678",
        "password": NEW_PASSWORD,
        "password_confirm": NEW_PASSWORD,
    }
    limit = views.THROTTLE_LIMITS["confirm"]["email"]
    with patch.object(views, "reset_password", return_value=False) as reset:
        for index in range(limit + 1):
            answer = Client().post(CONFIRM_URL, data, REMOTE_ADDR="198.51.100.20")
            assert answer.status_code == (429 if index == limit else 400)
        assert reset.call_count == limit
        assert views.THROTTLED in answer.content.decode()
        assert data["code"] not in answer.content.decode()

    cache.clear()
    with (
        patch.dict(views.THROTTLE_LIMITS, {"confirm": {"email": 50, "ip": 2}}),
        patch.object(views, "reset_password", return_value=False) as reset,
    ):
        for index in range(3):
            answer = Client().post(
                CONFIRM_URL,
                {**data, "email": f"ip-{index}@example.test"},
                REMOTE_ADDR="198.51.100.21",
            )
            assert answer.status_code == (429 if index == 2 else 400)
        assert reset.call_count == 2


@pytest.mark.django_db
def test_outages_and_service_errors_stay_neutral_and_fail_closed():
    staff = make_staff()
    with patch(
        "apps.admin_panel.staff_recovery.enqueue_secret_message",
        side_effect=RuntimeError("private outbox detail"),
    ):
        answer = Client().post(REQUEST_URL, {"email": staff.email})
    assert answer.status_code == 302 and answer["Location"] == SENT_URL
    assert not PasswordResetCode.objects.filter(user=staff).exists()
    assert not OutboundMessage.objects.filter(recipient_user_id=staff.pk).exists()
    sent = Client().get(SENT_URL)
    assert SENT_TEXT in sent.content.decode()
    assert "private outbox detail" not in sent.content.decode()

    with patch.object(views, "cache", _BrokenCache()):
        answer = Client().post(REQUEST_URL, {"email": staff.email})
        confirm = Client().post(
            CONFIRM_URL,
            {
                "email": staff.email,
                "code": "12345678",
                "password": NEW_PASSWORD,
                "password_confirm": NEW_PASSWORD,
            },
        )
    assert answer.status_code == 302 and answer["Location"] == SENT_URL
    assert confirm.status_code == 429
    assert views.THROTTLED in confirm.content.decode()
    assert "redis is down" not in confirm.content.decode()
    assert not PasswordResetCode.objects.filter(user=staff).exists()

    cache.clear()
    with patch.object(
        views, "reset_password", side_effect=RuntimeError("private service detail")
    ):
        failed = Client().post(
            CONFIRM_URL,
            {
                "email": staff.email,
                "code": "12345678",
                "password": NEW_PASSWORD,
                "password_confirm": NEW_PASSWORD,
            },
        )
    assert failed.status_code == 400
    body = failed.content.decode()
    assert views.REFUSED in body and "private service detail" not in body
