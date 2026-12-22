"""S5: Django's technical admin belongs to the owner, and never writes what the
console decides.

Only the Super Admin may open a technical page; a capability cannot be granted
by a direct ``user_permissions`` row; the account identity links, password reset
codes and the operational match/offer/request records are read only.

The console keeps its own, capability-gated routes under ``/admin/`` (the
console URLconf is mounted first), so these are the technical model pages.
"""

from __future__ import annotations

from datetime import timedelta

import pytest

from django.contrib import admin
from django.contrib.auth.models import Group, Permission
from django.test import Client, TestCase, override_settings
from django.utils import timezone

from apps.accounts.models import OAuthIdentity, PasswordResetCode, User
from apps.finance.tests.factories import build_scenario
from apps.matching.models import Match, Offer

from ..permissions import (
    AdminRole,
    assign_admin_roles,
    has_admin_permission,
    users_with_admin_permission,
)
from .two_step_helpers import staff_login

pytestmark = pytest.mark.usefixtures("simulated_stripe")

UNHASHED_STATIC = override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {
            "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
        },
    }
)


def make_staff(email: str, role: str = AdminRole.OPS) -> User:
    user = User.objects.create_user(
        email=email,
        username=email,
        password="Strong-pass-123!",
        full_name=email.split("@")[0].title(),
        is_staff=True,
        is_superuser=role == AdminRole.SUPER_ADMIN,
    )
    assign_admin_roles(user, (role,), elevate_super_admin=role == AdminRole.SUPER_ADMIN)
    return user


def capability(codename: str) -> Permission:
    return Permission.objects.get(
        content_type__app_label="admin_panel", codename=codename
    )


def change_form(user: User, **changes) -> dict:
    """The account change form as an operator posts it."""

    joined = timezone.localtime(user.date_joined)
    data = {
        "username": user.username,
        "first_name": user.first_name,
        "last_name": user.last_name,
        "email": user.email,
        "full_name": user.full_name,
        "phone": user.phone,
        "wilaya": user.wilaya,
        "role": user.role,
        "date_joined_0": joined.strftime("%Y-%m-%d"),
        "date_joined_1": joined.strftime("%H:%M:%S"),
        "last_login_0": "",
        "last_login_1": "",
    }
    for flag in (
        "is_active",
        "is_staff",
        "is_superuser",
        "is_phone_verified",
        "is_email_verified",
        "is_kyc_verified",
    ):
        if getattr(user, flag):
            data[flag] = "on"
    data.update(changes)
    return data


@UNHASHED_STATIC
class TechnicalAdminOwnerOnlyTests(TestCase):
    def setUp(self):
        self.owner = make_staff("sec-owner@example.test", AdminRole.SUPER_ADMIN)
        self.staff = [
            make_staff("sec-support@example.test", AdminRole.SUPPORT),
            make_staff("sec-finance@example.test", AdminRole.FINANCE),
            make_staff("sec-trust@example.test", AdminRole.TRUST),
        ]

    def client_for(self, user: User) -> Client:
        client = Client()
        staff_login(client, user)
        return client

    def test_only_the_super_admin_opens_technical_pages(self):
        pages = ("/admin/disputes/dispute/", "/admin/accounts/user/")
        for customer in self.staff:
            for url in pages:
                response = self.client_for(customer).get(url)
                assert response.status_code != 200, (url, customer.email)
        owner = self.client_for(self.owner)
        for url in pages:
            assert owner.get(url).status_code == 200, url

    def test_every_active_staff_role_can_change_own_password(self):
        from django.urls import reverse

        staff = [
            *self.staff,
            make_staff("sec-ops@example.test", AdminRole.OPS),
        ]
        url = reverse("admin:password_change")
        done_url = reverse("admin:password_change_done")
        for member in staff:
            client = self.client_for(member)
            page = client.get(url)
            assert page.status_code == 200, member.email
            changed = client.post(
                url,
                {
                    "old_password": "Strong-pass-123!",
                    "new_password1": "New-Strong-pass-456!",
                    "new_password2": "New-Strong-pass-456!",
                },
            )
            assert changed.status_code == 302 and changed["Location"] == done_url
            assert client.get(done_url).status_code == 200
            member.refresh_from_db()
            assert member.check_password("New-Strong-pass-456!")
        assert Client().get(url).status_code == 302


@UNHASHED_STATIC
class DirectPermissionGrantsNothingTests(TestCase):
    def setUp(self):
        self.owner = make_staff("sec-owner2@example.test", AdminRole.SUPER_ADMIN)

    def test_a_direct_user_permission_grants_no_capability(self):
        support = make_staff("sec-direct@example.test", AdminRole.SUPPORT)
        assert not has_admin_permission(support, "settle_payouts")
        support.user_permissions.add(capability("settle_payouts"))
        fresh = User.objects.get(pk=support.pk)
        assert not has_admin_permission(fresh, "settle_payouts")
        assert support.pk not in set(
            users_with_admin_permission("settle_payouts").values_list("pk", flat=True)
        )

    def test_the_change_form_cannot_write_user_permissions(self):
        member = User.objects.create_user(
            username="sec-member@example.test",
            email="sec-member@example.test",
            password="Strong-pass-123!",
            full_name="A Member",
        )
        kept = capability("view_dashboard")
        member.user_permissions.add(kept)
        attempted = capability("settle_payouts")

        client = Client()
        staff_login(client, self.owner)
        response = client.post(
            f"/admin/accounts/user/{member.pk}/change/",
            change_form(member, user_permissions=[str(attempted.pk)]),
        )
        assert response.status_code == 302, response.content[:2000]
        assert set(
            User.objects.get(pk=member.pk).user_permissions.values_list("pk", flat=True)
        ) == {kept.pk}


@UNHASHED_STATIC
class ReadOnlyTechnicalRecordsTests(TestCase):
    def setUp(self):
        self.owner = make_staff("sec-owner3@example.test", AdminRole.SUPER_ADMIN)
        self.client_ = Client()
        staff_login(self.client_, self.owner)
        self.member = User.objects.create_user(
            username="sec-subject@example.test",
            email="sec-subject@example.test",
            password="Strong-pass-123!",
            full_name="A Subject",
        )

    def test_group_admin_is_not_registered(self):
        assert not admin.site.is_registered(Group)

    def test_identity_link_and_reset_code_admins_are_read_only(self):
        identity = OAuthIdentity.objects.create(
            user=self.member, provider="google", subject="sec-subject-1"
        )
        code = PasswordResetCode.objects.create(
            user=self.member,
            code_hash="argon2$whatever",
            expires_at=timezone.now() + timedelta(minutes=10),
        )
        for url in (
            "/admin/accounts/oauthidentity/add/",
            "/admin/accounts/passwordresetcode/add/",
        ):
            assert self.client_.get(url).status_code == 403, url

        response = self.client_.post(
            f"/admin/accounts/oauthidentity/{identity.pk}/change/",
            {"user": self.member.pk, "provider": "apple", "subject": "changed"},
        )
        assert response.status_code == 403
        identity.refresh_from_db()
        assert identity.provider == "google" and identity.subject == "sec-subject-1"

        response = self.client_.post(
            f"/admin/accounts/passwordresetcode/{code.pk}/change/",
            {"user": self.member.pk, "code_hash": "changed", "attempts": 99},
        )
        assert response.status_code == 403
        code.refresh_from_db()
        assert code.code_hash == "argon2$whatever" and code.attempts == 0

    def test_requests_matches_and_offers_are_read_only(self):
        scenario = build_scenario(prefix="sec-admin")
        scenario.propose()
        parcel = scenario.delivery_request
        match = scenario.offer.match
        offer = scenario.offer
        tracking_number = parcel.tracking_number

        for url, data in (
            (
                f"/admin/parcels/parcelrequest/{parcel.pk}/change/",
                {"tracking_number": "SEC-HACK"},
            ),
            (
                f"/admin/matching/match/{match.pk}/change/",
                {"status": Match.Status.ACCEPTED},
            ),
            (
                f"/admin/matching/offer/{offer.pk}/change/",
                {"status": Offer.Status.ACCEPTED},
            ),
        ):
            response = self.client_.post(url, data)
            assert response.status_code == 403, (url, response.status_code)

        parcel.refresh_from_db()
        match.refresh_from_db()
        offer.refresh_from_db()
        assert parcel.tracking_number == tracking_number
        assert match.status == Match.Status.PENDING
        assert offer.status == Offer.Status.PENDING
