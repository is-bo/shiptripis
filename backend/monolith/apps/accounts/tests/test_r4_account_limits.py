"""Email confirmation always requires a code. Credential limits follow the account."""

from hashlib import sha256
from types import SimpleNamespace
from unittest.mock import patch

from django.urls import reverse
from rest_framework.test import APITestCase
from rest_framework.throttling import SimpleRateThrottle

from apps.accounts.models import EmailVerificationCode, User
from apps.core.throttles import LoginAccountThrottle, ResetAccountThrottle


class AccountLimitsTests(APITestCase):
    email = "limits@example.test"

    def test_verified_account_requires_the_latest_code_once(self):
        user = User.objects.create_user(
            username=self.email, email=self.email, is_email_verified=True
        )

        def confirm(code):
            return self.client.post(
                reverse("auth-verify-email"), {"email": self.email, "code": code}, format="json"
            )

        absent = confirm("123456")
        assert absent.status_code == 400
        assert absent.data == {"detail": "Invalid code."}
        row, code = EmailVerificationCode.issue(user)
        wrong = confirm("000000" if code != "000000" else "111111")
        assert wrong.status_code == 400 and wrong.data == absent.data
        row.refresh_from_db()
        assert row.attempts == 1 and row.used_at is None
        assert confirm(code).status_code == 204
        replay = confirm(code)
        assert replay.status_code == 400 and replay.data == absent.data

    def test_only_the_digest_of_the_normalized_email_enters_the_key(self):
        request = SimpleNamespace(data={"email": f" {self.email.upper()} "})
        digest = sha256(self.email.encode()).hexdigest()
        for throttle in (LoginAccountThrottle(), ResetAccountThrottle()):
            assert throttle.get_cache_key(request, None) == f"throttle_{throttle.scope}_{digest}"
            for data in ([], {}, {"email": " "}, {"email": ["malformed"]}):
                assert throttle.get_cache_key(SimpleNamespace(data=data), None) is None

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, login_account="20/hour")
    def test_login_limit_follows_an_account_across_addresses(self):
        def sign_in(email, address):
            return self.client.post(
                reverse("auth-sign-in"),
                {"email": email, "password": "incorrect"},
                format="json", REMOTE_ADDR=f"192.0.2.{address}",
            ).status_code

        for address in range(1, 21):
            assert sign_in(self.email, address) == 400
        assert sign_in(f" {self.email.upper()} ", 21) == 429
        assert sign_in("another@example.test", 21) == 400

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, password_reset_account="5/hour")
    def test_unknown_email_uses_one_limit_for_reset_and_confirmation(self):
        for address in range(1, 6):
            response = self.client.post(
                reverse("auth-password-reset-request"), {"email": self.email},
                format="json", REMOTE_ADDR=f"198.51.100.{address}",
            )
            assert response.status_code == 202
        for action in ("request", "confirm"):
            response = self.client.post(
                reverse(f"auth-password-reset-{action}"), {"email": self.email.upper()},
                format="json", REMOTE_ADDR="198.51.100.6",
            )
            assert response.status_code == 429
