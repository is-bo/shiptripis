"""Email confirmation always requires a code. Credential limits follow the account."""

import json
from datetime import timedelta
from hashlib import sha256
from types import SimpleNamespace
from unittest.mock import patch

from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APITestCase
from rest_framework.throttling import SimpleRateThrottle

from apps.accounts.models import (
    EmailChallenge,
    EmailVerificationCode,
    PasswordResetCode,
    SignInSession,
    User,
)
from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import SecretUnavailable, resolve_secret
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

    def test_invalid_database_characters_never_reach_the_account_lock(self):
        for endpoint in ("sign-in", "password-reset-request", "password-reset-confirm"):
            for char in ("\x00", "\ud800"):
                response = self.client.post(
                    reverse("auth-" + endpoint),
                    json.dumps({"email": f"bad{char}@example.test", "password": "incorrect"}),
                    content_type="application/json",
                )
                assert response.status_code == 400

    def mailbox_code(self, purpose):
        mail = OutboundMessage.objects.get(context__challenge=purpose)
        code = resolve_secret(mail)
        assert code and len(code) == 6 and code not in str(mail.context)
        assert EmailChallenge.objects.get(purpose=purpose).code_hash != code
        return code

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, login_account="2/hour")
    def test_correct_password_survives_distributed_failures_and_never_spends_the_limit(self):
        email = "owner-login@example.test"
        password = "Sign-in-test!973"
        User.objects.create_user(username=email, email=email, password=password)

        def login(value, address, **extra):
            return self.client.post(
                reverse("auth-sign-in"), {"email": email, "password": value, **extra},
                format="json", REMOTE_ADDR=f"192.0.2.{address}",
            ).status_code

        for address in range(1, 4):
            assert login(password, address) == 200
        assert login("bad", 4) == 400
        assert login("bad", 5) == 400
        assert login("bad", 6) == 429
        assert login(password, 7) == 429
        assert login(password, 9, email_code=self.mailbox_code("login")) == 200
        assert login("bad", 8) == 429

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, login_account="20/hour")
    def test_twenty_failures_require_one_fresh_email_code_before_session_issue(self):
        email = "twenty@example.test"
        password = "Correct-Password-123!"
        user = User.objects.create_user(username=email, email=email, password=password)

        def login(address, value=password, **extra):
            return self.client.post(
                reverse("auth-sign-in"),
                {"email": email.upper(), "password": value, **extra},
                format="json", REMOTE_ADDR=f"198.51.100.{address}",
            )

        sessions = SignInSession.objects.filter(user=user)
        assert login(1).status_code == 200
        assert sessions.count() == 1
        for address in range(2, 22):
            assert login(address, "incorrect").status_code == 400
        assert not EmailChallenge.objects.exists()
        first = login(22)
        assert first.status_code == 429
        assert first.data["code"] == "email_challenge_required"
        assert login(23, "incorrect").data == first.data
        assert login(24).data == first.data
        code = self.mailbox_code("login")
        bad = "000000" if code != "000000" else "111111"
        invalid = login(25, email_code=bad)
        assert invalid.status_code == 429
        assert invalid.data["code"] == "email_challenge_invalid"
        assert login(26, "incorrect", email_code=code).data == invalid.data
        assert sessions.count() == 1
        assert login(27, email_code=code).status_code == 200
        assert login(28, email_code=code).status_code == 429
        assert sessions.count() == 2
        with self.assertRaises(SecretUnavailable):
            resolve_secret(OutboundMessage.objects.get(context__challenge="login"))

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, login_account="1/hour")
    def test_only_current_challenge_can_leave_the_mail_queue(self):
        email = "rotate@example.test"
        password = "Rotate-Password-123!"
        user = User.objects.create_user(username=email, email=email, password=password)

        def login(value):
            return self.client.post(
                reverse("auth-sign-in"), {"email": email, "password": value}, format="json"
            ).status_code

        assert login("incorrect") == 400
        assert login(password) == 429
        old = OutboundMessage.objects.get()
        assert resolve_secret(old)
        EmailChallenge.objects.update(sent_at=timezone.now() - timedelta(minutes=2))
        assert login(password) == 429
        current = OutboundMessage.objects.exclude(pk=old.pk).get()
        with self.assertRaises(SecretUnavailable):
            resolve_secret(old)
        assert resolve_secret(current)
        current.to_email = "changed@example.test"
        with self.assertRaises(SecretUnavailable):
            resolve_secret(current)
        current.to_email = email
        User.objects.filter(pk=user.pk).update(session_epoch=user.session_epoch + 1)
        with self.assertRaises(SecretUnavailable):
            resolve_secret(current)

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, login_account="1/hour")
    def test_challenge_has_a_guess_budget_expiry_and_credential_binding(self):
        email = "budget@example.test"
        password = "Budget-Password-123!"
        user = User.objects.create_user(username=email, email=email, password=password)

        def login(address, **extra):
            return self.client.post(
                reverse("auth-sign-in"), {"email": email, "password": password, **extra},
                format="json", REMOTE_ADDR=f"192.0.2.{address}",
            ).status_code

        assert login(1, password="bad") == 400
        assert login(2) == 429
        code = self.mailbox_code("login")
        wrong = "000000" if code != "000000" else "111111"
        for address in range(3, 8):
            assert login(address, email_code=wrong) == 429
        assert login(8, email_code=code) == 429
        row = EmailChallenge.objects.get()
        assert row.attempts == 5
        row.attempts = 0
        row.expires_at = timezone.now() - timedelta(seconds=1)
        row.save()
        assert login(9, email_code=code) == 429
        row.expires_at = timezone.now() + timedelta(minutes=1)
        row.save()
        from apps.accounts.sessions import end_all_sessions

        end_all_sessions(user)
        assert login(10, email_code=code) == 429
        assert not SignInSession.objects.filter(user=user).exists()

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, password_reset_account="1/hour")
    def test_staff_reset_at_the_limit_neither_issues_nor_consumes_an_email_challenge(self):
        email, unknown = "new-staff@example.test", "missing-staff@example.test"
        user = User.objects.create_user(username=email, email=email, password="Original-Password-123!")

        def confirm(address, code, **extra):
            return self.client.post(
                reverse("auth-password-reset-confirm"),
                {"email": address, "new_password": "Reset-test!973", "code": code, **extra},
                format="json",
            )

        for address in (email, unknown):
            assert confirm(address, "000000").status_code == 400
        row, primary = PasswordResetCode.issue(user)
        assert confirm(email, primary).data["code"] == "email_challenge_required"
        proof = self.mailbox_code("reset")
        # Let the resend cooldown lapse so it cannot mask a second email.
        EmailChallenge.objects.update(sent_at=timezone.now() - timedelta(minutes=2))
        # Promotion must invalidate both proofs even if the session epoch has not moved.
        User.objects.filter(pk=user.pk).update(is_staff=True)
        with self.assertRaises(SecretUnavailable):
            resolve_secret(OutboundMessage.objects.get(context__challenge="reset"))
        for extra in ({"email_code": proof}, {}):
            response = confirm(email, primary, **extra)
            absent = confirm(unknown, primary, **extra)
            assert response.status_code == absent.status_code == 429
            assert response.content == absent.content
        row.refresh_from_db()
        user.refresh_from_db()
        assert row.used_at is None and row.attempts == 0
        assert user.check_password("Original-Password-123!")
        assert EmailChallenge.objects.get(user=user).attempts == 0
        assert OutboundMessage.objects.count() == 1

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, password_reset_account="1/hour")
    def test_extra_reset_code_cannot_replace_the_primary_or_follow_a_new_reset(self):
        email = "primary@example.test"
        user = User.objects.create_user(username=email, email=email, password="Original-Password-123!")
        new = "New-Password-123!"

        def confirm(address, code, **extra):
            return self.client.post(
                reverse("auth-password-reset-confirm"),
                {"email": email, "new_password": new, "code": code, **extra},
                format="json", REMOTE_ADDR=f"192.0.2.{address}",
            )

        assert confirm(1, "000000").status_code == 400
        row, primary = PasswordResetCode.issue(user)
        assert confirm(2, primary).data["code"] == "email_challenge_required"
        second = self.mailbox_code("reset")
        wrong = "000000" if primary != "000000" else "111111"
        assert confirm(3, wrong, email_code=second).status_code == 429
        row.refresh_from_db()
        assert row.used_at is None and row.attempts == 1
        latest, fresh = PasswordResetCode.issue(user)
        with self.assertRaises(SecretUnavailable):
            resolve_secret(OutboundMessage.objects.get(context__challenge="reset"))
        assert confirm(4, fresh, email_code=second).status_code == 429
        latest.refresh_from_db()
        user.refresh_from_db()
        assert latest.used_at is None
        assert user.check_password("Original-Password-123!")

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, password_reset_account="1/hour")
    def test_reset_mail_quota_keeps_its_configured_period_independent_of_code_expiry(self):
        email = "mail-budget@example.test"

        def send(address):
            return self.client.post(
                reverse("auth-password-reset-request"), {"email": email},
                format="json", REMOTE_ADDR=f"198.51.100.{address}",
            ).status_code

        with patch.object(SimpleRateThrottle, "timer") as clock:
            clock.return_value = 1000
            assert send(21) == 202
            clock.return_value += 20 * 60
            assert send(22) == 429
            clock.return_value += 40 * 60
            assert send(23) == 202

    @patch.dict(SimpleRateThrottle.THROTTLE_RATES, password_reset_account="2/hour")
    def test_reset_failures_cannot_block_a_new_code_or_valid_confirmation(self):
        email = "owner-reset@example.test"
        user = User.objects.create_user(username=email, email=email)
        url = reverse("auth-password-reset-confirm")
        data = {"email": email, "new_password": "Reset-test!973", "code": "001234"}

        def confirm(address):
            return self.client.post(
                url, data, format="json", REMOTE_ADDR=f"198.51.100.{address}"
            ).status_code

        assert confirm(1) == 400
        assert confirm(2) == 400
        assert confirm(3) == 429
        for address in (4, 5):
            response = self.client.post(
                reverse("auth-password-reset-request"), {"email": email}, format="json",
                REMOTE_ADDR=f"198.51.100.{address}",
            )
            assert response.status_code == 202
        row, code = PasswordResetCode.issue(user)
        data["code"] = "000000" if code != "000000" else "111111"
        assert confirm(6) == 429
        row.refresh_from_db()
        assert row.attempts == 1
        data["code"] = code
        assert confirm(7) == 429
        row.refresh_from_db()
        assert row.used_at is None and row.attempts == 1
        data["email_code"] = self.mailbox_code("reset")
        assert confirm(7) == 204
        assert confirm(8) == 429
        user.refresh_from_db()
        assert user.check_password(data["new_password"])
