"""Removing staff access revokes live authority and records who did it and why."""

from django.contrib.auth import get_user, get_user_model
from django.contrib.auth.models import Group, Permission
from django.contrib.sessions.models import Session
from django.core.exceptions import PermissionDenied, ValidationError
from django.test import Client, TestCase
from django.urls import reverse
from django.utils import timezone

from apps.admin_helper import keys
from apps.admin_helper.models import AdminHelperKey, PreparedAction
from apps.admin_helper.tests.world import _FreshRequest, make_staff

from ..models import AdminAuditLog, AdminInvitation
from ..permissions import AdminRole, user_admin_roles
from ..services import (
    accept_admin_invitation,
    change_admin_role,
    create_admin_invitation,
    revoke_admin_invitation,
    set_admin_access,
)
from .test_phase8d_console import UNHASHED_STATIC
from .two_step_helpers import staff_login


class StaffAccessTests(TestCase):
    def setUp(self):
        self.owner = make_staff("owner-r4@example.test", AdminRole.SUPER_ADMIN)
        self.staff = make_staff("support-r4@example.test", AdminRole.SUPPORT)
        staff_login(self.client, self.owner)

    def open_access(self):
        session = Client()
        staff_login(session, self.staff)
        self.session_key = session.session.session_key
        self.request = _FreshRequest(self.staff)
        self.plain = keys.issue_key(
            admin=self.staff, kind=AdminHelperKey.Kind.CHANGE, request=self.request
        ).plain
        self.key = keys.resolve_key(self.plain)
        self.pending = PreparedAction.objects.create(
            admin=self.staff, key=self.key, action="journey.pause", target_type="journey",
            target_id=17, helper_reason="Review", summary="Pause journey",
            created_at=self.key.created_at, expires_at=self.key.expires_at,
        )

    def assert_ended(self, action):
        assert not Session.objects.filter(session_key=self.session_key).exists()
        assert keys.resolve_key(self.plain) is None
        self.key.refresh_from_db()
        assert self.key.revoked_reason == AdminHelperKey.StopReason.ACCESS_REMOVED
        self.pending.refresh_from_db()
        assert self.pending.status == PreparedAction.Status.EXPIRED
        audit = AdminAuditLog.objects.get(actor=self.owner, action=action, target_id=str(self.staff.pk))
        assert audit.reason == "Staffing change"
        # The key helper signs into a second session to issue the key.
        assert audit.metadata == {"sessions_ended": 2, "helper_keys_stopped": 1}

    def test_disable_then_restore_never_restores_old_access(self):
        self.open_access()
        set_admin_access(actor=self.owner, user_id=self.staff.pk, enabled=False, reason=" Staffing change ")
        self.assert_ended("admin.access_disabled")
        with self.assertRaises(PermissionDenied):
            keys.issue_key(admin=self.staff, kind=AdminHelperKey.Kind.READ, request=self.request)
        set_admin_access(actor=self.owner, user_id=self.staff.pk, enabled=True, reason="Returned")
        self.assert_ended("admin.access_disabled")
        assert AdminAuditLog.objects.get(action="admin.access_enabled").reason == "Returned"

    def test_staff_login_saved_after_disable_cannot_revive_on_restore(self):
        from types import SimpleNamespace

        client = Client()
        staff_login(client, self.staff)
        late_session = client.session
        assert get_user(SimpleNamespace(session=late_session)) == self.staff
        set_admin_access(actor=self.owner, user_id=self.staff.pk, enabled=False, reason="Leave")
        late_session.create()  # An in-flight request writes its old credentials after the scan.
        set_admin_access(actor=self.owner, user_id=self.staff.pk, enabled=True, reason="Return")
        assert get_user(SimpleNamespace(session=late_session)).is_anonymous
        self.staff.refresh_from_db()
        staff_login(client, self.staff)
        assert get_user(SimpleNamespace(session=client.session)) == self.staff

    def test_losing_a_capability_ends_access_even_when_the_new_role_has_more(self):
        self.open_access()
        change_admin_role(actor=self.owner, user_id=self.staff.pk, role=AdminRole.FINANCE, reason="Staffing change")
        self.assert_ended("admin.role_changed")

    def test_demoting_another_super_admin_ends_access(self):
        self.staff = make_staff("second-owner@example.test", AdminRole.SUPER_ADMIN)
        self.open_access()
        change_admin_role(actor=self.owner, user_id=self.staff.pk, role=AdminRole.OPS, reason="Staffing change")
        self.staff.refresh_from_db()
        assert not self.staff.is_superuser
        self.assert_ended("admin.role_changed")

    def test_same_role_preserves_access(self):
        self.open_access()
        change_admin_role(actor=self.owner, user_id=self.staff.pk, role=AdminRole.SUPPORT, reason="Annual review")
        assert Session.objects.filter(session_key=self.session_key).exists()
        assert keys.resolve_key(self.plain) == self.key

    def test_an_old_invite_cannot_replace_a_role_or_restore_access(self):
        invite, token = AdminInvitation.issue(
            email=self.staff.email, role=AdminRole.SUPER_ADMIN, invited_by=self.owner
        )
        for enabled in (True, False):
            if not enabled:
                set_admin_access(actor=self.owner, user_id=self.staff.pk, enabled=False, reason="Leave")
            with self.assertRaises(PermissionDenied):
                accept_admin_invitation(plaintext_token=token, authenticated_user=self.staff)
            self.staff.refresh_from_db()
            assert self.staff.is_active is enabled
            assert user_admin_roles(self.staff) == (AdminRole.SUPPORT,)
            invite.refresh_from_db()
            assert invite.used_at is None

    def test_owner_cannot_remove_their_own_access(self):
        with self.assertRaises(ValidationError):
            set_admin_access(actor=self.owner, user_id=self.owner.pk, enabled=False, reason="Leave")
        with self.assertRaises(ValidationError):
            change_admin_role(actor=self.owner, user_id=self.owner.pk, role=AdminRole.OPS, reason="Transfer")

    def test_services_require_a_reason_before_writing(self):
        invite, _ = AdminInvitation.issue(email="new@example.test", role=AdminRole.OPS, invited_by=self.owner)
        for fn, data in (
            (set_admin_access, {"user_id": self.staff.pk, "enabled": False}),
            (change_admin_role, {"user_id": self.staff.pk, "role": AdminRole.OPS}),
            (create_admin_invitation, {"email": "other@example.test", "role": AdminRole.OPS}),
            (revoke_admin_invitation, {"invitation_id": invite.pk}),
        ):
            with self.subTest(service=fn.__name__), self.assertRaises(ValidationError) as error:
                fn(actor=self.owner, reason="   ", **data)
            assert error.exception.code == "reason_required"
        assert not AdminAuditLog.objects.filter(actor=self.owner).exists()

    @UNHASHED_STATIC
    def test_console_and_api_require_a_reason_even_with_confirmation(self):
        invite, _ = AdminInvitation.issue(email="new@example.test", role=AdminRole.OPS, invited_by=self.owner)
        data = {"email": "other@example.test", "role": AdminRole.OPS, "expires_in_hours": 24}
        for path, body in (
            ("/admin/staff/", data),
            (f"/admin/staff/{self.staff.pk}/role/", {"role": AdminRole.OPS}),
            (f"/admin/staff/{self.staff.pk}/access/", {"enabled": "False"}),
            (f"/admin/staff/invitations/{invite.pk}/revoke/", {}),
            (f"/admin/staff/invitations/{invite.pk}/replace/", {}),
        ):
            response = self.client.post(path, {**body, "confirm": "yes"})
            assert response.status_code in (200, 302)
        for url, body in (
            (reverse("admin-invitation-list-create"), data),
            (reverse("admin-invitation-revoke", args=[invite.pk]), {}),
            (reverse("admin-account-role", args=[self.staff.pk]), {"role": AdminRole.OPS}),
        ):
            response = self.client.post(url, body, content_type="application/json")
            assert response.status_code == 400 and "reason" in response.json()
        self.staff.refresh_from_db()
        invite.refresh_from_db()
        assert self.staff.is_active and user_admin_roles(self.staff) == (AdminRole.SUPPORT,)
        assert invite.is_active and AdminInvitation.objects.count() == 1

    @UNHASHED_STATIC
    def test_invitation_address_asks_first_and_refuses_in_the_question(self):
        invite, _ = AdminInvitation.issue(email="new@example.test", role=AdminRole.OPS, invited_by=self.owner)
        url = reverse("admin_console:staff-invitation-action", args=[invite.pk, "revoke"])
        page = self.client.get(url)
        assert page.status_code == 200 and "Cancel this invitation?" in page.content.decode()
        for data in ({"confirm": "yes"}, {"confirm": "no", "reason": "Link lost"}, {"reason": "Link lost"}):
            refused = self.client.post(url, data)
            assert refused.status_code == 200 and refused.context["ask"]["form"].errors
        invite.refresh_from_db()
        assert invite.is_active
        assert not AdminAuditLog.objects.filter(action="admin_invitation.revoked").exists()
        # An accepted link has nothing left to ask about.
        AdminInvitation.objects.filter(pk=invite.pk).update(used_at=timezone.now())
        for action in ("revoke", "replace"):
            address = reverse("admin_console:staff-invitation-action", args=[invite.pk, action])
            assert self.client.get(address).status_code == 302

    @UNHASHED_STATIC
    def test_a_colleagues_page_says_why_they_cannot_sign_in(self):
        set_admin_access(
            actor=self.owner, user_id=self.staff.pk, enabled=False, reason="Last day in the team"
        )
        url = f"{reverse('admin_console:staff')}?edit={self.staff.pk}"
        body = self.client.get(url).content.decode()
        assert "Why the sign-in is blocked" in body and "Last day in the team" in body
        assert "Let them sign in again" in body and "Block sign-in</h2>" not in body

        # Managing staff is not reading the audit log: the state shows, the reason does not.
        manager = get_user_model().objects.create_user(
            username="manager-r4@example.test", email="manager-r4@example.test",
            password="Strong-pass-123!", is_staff=True,
        )
        group = Group.objects.create(name="Staff managers without the audit log")
        group.permissions.add(
            Permission.objects.get(content_type__app_label="admin_panel", codename="manage_admins")
        )
        manager.groups.add(group)
        client = Client()
        staff_login(client, manager)
        body = client.get(url).content.decode()
        assert "Blocked</span>" in body and "Last day in the team" not in body
        assert "Change the role" not in body

        # A ban closes the console whatever the access switch says.
        get_user_model().objects.filter(pk=self.staff.pk).update(is_active=True, is_banned=True)
        for address in (url, reverse("admin_console:staff")):
            assert "Banned</span>" in self.client.get(address).content.decode()

    def test_replacement_uses_the_same_audited_reason_on_both_decisions(self):
        invite, _ = AdminInvitation.issue(email="new@example.test", role=AdminRole.OPS, invited_by=self.owner)
        response = self.client.post(
            f"/admin/staff/invitations/{invite.pk}/replace/", {"confirm": "yes", "reason": "Link lost"}
        )
        assert response.status_code == 302
        invite.refresh_from_db()
        assert not invite.is_active
        replacement = AdminInvitation.objects.exclude(pk=invite.pk).get()
        assert replacement.is_active
        audits = AdminAuditLog.objects.filter(reason="Link lost", actor=self.owner)
        assert audits.get(action="admin_invitation.revoked").target_id == str(invite.pk)
        assert audits.get(action="admin_invitation.created").target_id == str(replacement.pk)

    def test_accepting_an_invitation_ends_existing_member_sessions(self):
        from django.contrib.auth import get_user_model
        from apps.accounts.models import SignInSession

        member = get_user_model().objects.create_user(
            username="joiner-r4@example.test",
            email="joiner-r4@example.test",
            password="Strong-pass-123!",
        )
        signed = self.client.post(
            "/api/auth/sign-in",
            {"email": member.email, "password": "Strong-pass-123!"},
            content_type="application/json",
        )
        assert signed.status_code == 200
        refresh = signed.json()["refresh"]
        assert SignInSession.objects.filter(user=member, ended_at__isnull=True).count() == 1

        _invite, token = create_admin_invitation(
            actor=self.owner,
            email=member.email,
            role=AdminRole.FINANCE,
            reason="Joining finance",
        )
        accept_admin_invitation(plaintext_token=token, authenticated_user=member)

        assert SignInSession.objects.filter(user=member, ended_at__isnull=True).count() == 0
        refreshed = self.client.post(
            "/api/auth/refresh",
            {"refresh": refresh},
            content_type="application/json",
        )
        assert refreshed.status_code == 401
