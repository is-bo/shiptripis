"""The console's sign-in, passwords, staff access and records (2026-12-23).

The technical account page changes nothing the console decides, giving staff
access asks for a fresh code, a password change ends what the old one opened,
and the log, the dispute API and the exports show a reader only what is theirs.
"""

from __future__ import annotations

from datetime import timedelta

import pytest
from django.contrib import admin
from django.contrib.auth.hashers import make_password
from django.core.cache import cache
from django.db.models import ProtectedError
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import PasswordResetCode, User
from apps.admin_helper.tests.world import bearer, new_key
from apps.admin_panel import exports, staff_recovery, two_step
from apps.admin_panel.models import AdminAuditLog, AdminInvitation, AdminTwoStep
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.staff_actions import change_preservation_order
from apps.deals.tests.phase4_factories import fund_scenario
from apps.disputes.models import Dispute, DisputeEvidence

from .test_l14_two_step import PAGES
from .test_sec_technical_admin import change_form, make_staff
from .two_step_helpers import staff_login, verify_session

PASSWORD = "Strong-pass-123!"
NEW = "New-Strong-pass-456!"


def client_for(user) -> Client:
    client = Client()
    staff_login(client, user)
    return client


def old_code_client(user) -> Client:
    """A console session whose code was entered two days ago."""

    client = Client()
    client.force_login(user)
    verify_session(client, user, at=timezone.now() - timedelta(days=2))
    return client


def make_member(email: str, **fields) -> User:
    return User.objects.create_user(
        username=email, email=email, password=PASSWORD, full_name="A Member", **fields
    )


@override_settings(**PAGES)
class TechnicalAccountPageTests(TestCase):
    def setUp(self):
        self.boss = make_staff("safety-boss@example.test", AdminRole.SUPER_ADMIN)
        self.member = make_member("safety-member@example.test")
        self.client = client_for(self.boss)

    def test_it_never_adds_or_deletes_an_account(self):
        assert self.client.get("/admin/accounts/user/add/").status_code == 403
        url = f"/admin/accounts/user/{self.member.pk}/delete/"
        assert self.client.post(url, {"post": "yes"}).status_code == 403
        self.client.post(
            "/admin/accounts/user/",
            {"action": "delete_selected", "_selected_action": [self.member.pk], "post": "yes"},
        )
        assert User.objects.filter(pk=self.member.pk).exists()

    def test_the_email_and_the_verified_flags_are_read_only(self):
        response = self.client.post(
            f"/admin/accounts/user/{self.member.pk}/change/",
            change_form(
                self.member,
                email="moved@example.test",
                username="moved@example.test",
                full_name="Renamed",
                is_kyc_verified="on",
                is_email_verified="on",
                is_phone_verified="on",
            ),
        )
        assert response.status_code == 302, response.content[:2000]
        after = User.objects.get(pk=self.member.pk)
        assert after.full_name == "Renamed"
        assert after.email == after.username == "safety-member@example.test"
        assert not (after.is_kyc_verified or after.is_email_verified or after.is_phone_verified)

    def test_the_page_shows_no_password_hash(self):
        page = self.client.get(f"/admin/accounts/user/{self.member.pk}/change/").content.decode()
        assert self.member.password not in page
        assert admin.site._registry[User].has_add_permission(None) is False

    def test_an_account_named_in_the_audit_log_cannot_be_deleted(self):
        AdminAuditLog.record(actor=self.boss, action="account.banned", target=self.member, reason="x")
        with self.assertRaises(ProtectedError):
            self.boss.delete()


@override_settings(**PAGES)
class FreshCodeForStaffAccessTests(TestCase):
    INVITE = {
        "email": "colleague@example.test",
        "role": AdminRole.SUPER_ADMIN,
        "expires_in_hours": 24,
        "communication_language": "fr",
        "reason": "New colleague",
    }

    def setUp(self):
        self.boss = make_staff("fresh-boss@example.test", AdminRole.SUPER_ADMIN)
        self.client = old_code_client(self.boss)
        self.staff_url = reverse("admin_console:staff")

    def assert_asks_for_a_code(self, response):
        assert response.status_code == 302, response.content[:500]
        assert response["Location"].startswith("/admin/two-step/verify/")

    def test_an_invitation_asks_and_keeps_what_was_typed(self):
        self.assert_asks_for_a_code(self.client.post(self.staff_url, self.INVITE))
        assert not AdminInvitation.objects.exists()

        verify_session(self.client, self.boss)
        page = self.client.get(self.staff_url).content.decode()
        assert "colleague@example.test" in page and "New colleague" in page
        assert self.client.post(self.staff_url, self.INVITE).status_code == 302
        assert AdminInvitation.objects.get().email == "colleague@example.test"

    def test_the_invitation_api_asks(self):
        response = self.client.post(
            "/api/admin/invitations", self.INVITE, content_type="application/json"
        )
        assert response.status_code == 403
        assert response.json()["code"] == two_step.FRESH_TWO_STEP_REQUIRED_CODE
        assert not AdminInvitation.objects.exists()

    def test_a_new_link_for_an_invitation_asks(self):
        client_for(self.boss).post(self.staff_url, self.INVITE)
        invitation = AdminInvitation.objects.get()
        url = reverse("admin_console:staff-invitation-action", args=(invitation.pk, "replace"))
        self.assert_asks_for_a_code(self.client.get(url))
        self.assert_asks_for_a_code(self.client.post(url, {"reason": "Lost", "confirm": "yes"}))
        assert AdminInvitation.objects.count() == 1

    def test_opening_a_closed_staff_account_asks(self):
        colleague = make_staff("fresh-off@example.test", AdminRole.OPS)
        User.objects.filter(pk=colleague.pk).update(is_active=False)
        self.assert_asks_for_a_code(self.client.post(
            reverse("admin_console:staff-access", args=(colleague.pk,)),
            {"enabled": "True", "reason": "Back", "confirm": "on"},
        ))
        assert User.objects.get(pk=colleague.pk).is_active is False


@override_settings(**PAGES)
class SignInAndPasswordTests(TestCase):
    def setUp(self):
        cache.clear()
        self.addCleanup(cache.clear)
        self.boss = make_staff("pass-boss@example.test", AdminRole.SUPER_ADMIN)

    def sign_in(self, password, client=None):
        return (client or Client()).post(
            "/admin/login/", {"username": self.boss.email, "password": password}
        )

    def test_the_console_sign_in_has_an_attempt_limit_and_logs_refusals(self):
        assert self.sign_in(PASSWORD).status_code == 302
        with self.assertLogs("apps.admin_panel.admin_site", "WARNING") as logged:
            for _ in range(9):
                assert self.sign_in("wrong").status_code == 200
            stopped = self.sign_in(PASSWORD)
        assert stopped.status_code == 200
        assert "Too many attempts" in stopped.content.decode()
        assert len(logged.records) == 10
        assert self.boss.email not in "".join(logged.output)

    def test_a_password_change_stops_helper_keys(self):
        key = new_key(self.boss)
        helper = "/api/admin/helper/v1/briefing"
        assert Client().get(helper, **bearer(key)).status_code == 200

        changed = client_for(self.boss).post(
            "/admin/password_change/",
            {"old_password": PASSWORD, "new_password1": NEW, "new_password2": NEW},
        )
        assert changed.status_code == 302
        assert Client().get(helper, **bearer(key)).status_code == 401
        row = AdminAuditLog.objects.get(action="admin.password_changed")
        assert row.actor_id == self.boss.pk and row.metadata["helper_keys_stopped"] == 1

    def test_a_reset_gives_a_new_setup_key_unless_the_second_step_is_confirmed(self):
        def reset():
            user = User.objects.get(pk=self.boss.pk)
            PasswordResetCode.objects.create(
                user=user,
                code_hash=make_password(staff_recovery._code_input(user, "12345678")),
                expires_at=timezone.now() + timedelta(minutes=5),
            )
            assert staff_recovery.reset_password(user.email, "12345678", NEW)

        shown = two_step.secret_text(two_step.pending_enrolment(self.boss))
        reset()
        assert two_step.secret_text(two_step.pending_enrolment(self.boss)) != shown

        AdminTwoStep.objects.filter(user=self.boss).update(confirmed_at=timezone.now())
        reset()
        assert two_step.is_enrolled(self.boss)


@override_settings(**PAGES)
@pytest.mark.usefixtures("simulated_stripe")
class WhatAReaderSeesTests(TestCase):
    def test_only_who_may_place_a_preservation_order_reads_it_in_the_log(self):
        boss = make_staff("log-boss@example.test", AdminRole.SUPER_ADMIN)
        person = make_member("log-person@example.test")
        change_preservation_order(
            actor=boss, user_id=person.pk, reason="Outside request", reference="PV-2026-77"
        )
        audit_tab = reverse("admin_console:user-detail", args=(person.pk,)) + "?tab=audit"
        pages = (reverse("admin_console:audit"), "/api/admin/audit-log", audit_tab)
        for role in (AdminRole.OPS, AdminRole.SUPPORT, AdminRole.FINANCE, AdminRole.TRUST):
            client = client_for(make_staff(f"log-{role}@example.test", role))
            for url in pages:
                response = client.get(url)
                assert response.status_code == 200, (role, url)
                assert "Outside request" not in response.content.decode(), (role, url)
        for url in pages:
            assert "Outside request" in client_for(boss).get(url).content.decode(), url

    def test_staff_never_read_the_other_sides_evidence_in_their_own_case(self):
        scenario = fund_scenario(self.client, prefix="own-case")
        dispute = Dispute.objects.create(
            deal=scenario.deal,
            opened_by=scenario.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            status=Dispute.Status.OPEN,
            category=Dispute.Category.OTHER,
            reason_text="Written reason",
        )
        DisputeEvidence.objects.create(
            dispute=dispute,
            submitted_by=scenario.sender,
            kind=DisputeEvidence.Kind.TEXT,
            text="Written evidence",
        )
        trust = make_staff("own-trust@example.test", AdminRole.TRUST)

        row = client_for(trust).get("/api/admin/disputes").json()["results"][0]
        assert row["evidence"][0]["text"] == "Written evidence"
        assert row["reason_text"] == "Written reason"

        type(scenario.deal).objects.filter(pk=scenario.deal.pk).update(traveler=trust)
        row = client_for(trust).get("/api/admin/disputes").json()["results"][0]
        assert row["id"] == dispute.pk
        assert not {"evidence", "evidence_bundle", "reason_text"} & set(row)


@pytest.mark.parametrize(
    ("value", "cell"),
    (
        ("Ali Ben", "Ali Ben"),
        ("=1+41", "'=1+41"),
        ("Ali;=1+41;", "Ali;'=1+41;"),
        ('Ali;"=1+41"', "Ali;\"'=1+41\""),
        ("Ali; \t@x", "Ali; \t'@x"),
        ("Ali\r\n-2+3", "Ali\r\n'-2+3"),
        ("Jean-Luc; 12", "Jean-Luc; 12"),
        ("-12.34", "-12.34"),
    ),
)
def test_no_part_of_an_export_cell_is_a_formula(value, cell):
    assert exports.guard_cell(value) == cell
