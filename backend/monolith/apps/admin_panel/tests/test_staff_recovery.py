"""Staff self-service console password recovery (admin console phase 2)."""

from __future__ import annotations

import re
from datetime import timedelta
from unittest.mock import patch

import pytest

from django.conf import settings
from django.contrib.auth import get_user_model
from django.contrib.auth.hashers import check_password, make_password
from django.contrib.sessions.models import Session
from django.core.exceptions import ValidationError
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import PasswordResetCode
from apps.accounts.sessions import write_password
from apps.core.locale_format import format_utc_datetime
from apps.finance.models import ScheduledJob
from apps.notifications import outbox
from apps.notifications.backlog import secret_problem
from apps.notifications.models import OutboundMessage, OutboundSecret
from apps.notifications.secrets import unseal

from .. import staff_recovery
from ..models import AdminAuditLog, AdminRecoveryCode, AdminTwoStep
from ..permissions import AdminRole, assign_admin_roles
from ..services import change_admin_role
from ..staff_recovery import outbox_binding, request_code, reset_password
from .two_step_helpers import staff_login

User = get_user_model()

PASSWORD = "Strong-pass-123!"
NEW_PASSWORD = "Quartz-Lantern-58-Bridge"


def make_staff(
    email: str,
    role: str = AdminRole.SUPPORT,
    *,
    is_active: bool = True,
    is_banned: bool = False,
):
    user = User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name="Staff Member",
        is_staff=True,
        is_active=is_active,
        is_banned=is_banned,
    )
    if role is not None:
        assign_admin_roles(user, (role,), elevate_super_admin=role == AdminRole.SUPER_ADMIN)
    return user


def make_member(email: str):
    return User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name="Member",
    )


def latest_row(user):
    return (
        PasswordResetCode.objects.filter(user_id=user.pk)
        .order_by("-created_at", "-pk")
        .first()
    )


def latest_reset_message(user):
    return (
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.PASSWORD_RESET,
            recipient_user_id=user.pk,
        )
        .order_by("-pk")
        .first()
    )


def open_code(message) -> str:
    vault = OutboundSecret.objects.get(pk=message.secret_ref.split(":", 1)[1])
    return unseal(
        secret_id=vault.pk, purpose=vault.purpose, sealed_value=vault.sealed_value
    )


def issue(user):
    request_code(user.email)
    message = latest_reset_message(user)
    return latest_row(user), message, open_code(message)


@pytest.mark.django_db
def test_request_issues_bound_eight_digit_code_and_english_email_with_expiry():
    staff = make_staff("staff-issue@example.test")
    before = timezone.now()
    assert request_code(staff.email) is None
    after = timezone.now()

    row = latest_row(staff)
    assert row is not None
    assert before + timedelta(minutes=30) <= row.expires_at
    assert row.expires_at <= after + timedelta(minutes=30) + timedelta(seconds=1)
    assert row.attempts == 0 and row.used_at is None

    message = latest_reset_message(staff)
    message.refresh_from_db()
    vault = OutboundSecret.objects.get(pk=message.secret_ref.split(":", 1)[1])
    code = unseal(secret_id=vault.pk, purpose=vault.purpose, sealed_value=vault.sealed_value)
    assert re.fullmatch(r"[0-9]{8}", code)
    assert not check_password(code, row.code_hash)

    parts = message.key.split(":")
    assert parts[0] == "staff_password_reset" and parts[1] == str(row.pk)
    assert re.fullmatch(r"[0-9a-f]{64}", parts[2])
    assert parts[2] == outbox_binding(staff)
    assert message.language == "en"
    assert message.context == {}
    assert message.to_email == staff.email
    assert message.recipient_user_id == staff.pk
    assert vault.key == message.key and vault.purpose == "password_reset"
    assert vault.expires_at == row.expires_at
    assert ScheduledJob.objects.filter(
        key=f"outbound_message:{message.pk}",
        kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
    ).exists()

    subject, body = outbox.render(message)
    assert "console" in subject.lower()
    assert code in body
    assert "Expires at" in body
    assert format_utc_datetime(row.expires_at, "en") in body
    message.language = "fr"
    french_language_subject, french_language_body = outbox.render(message)
    assert french_language_subject == subject
    assert "Expires at" in french_language_body
    assert format_utc_datetime(row.expires_at, "en") in french_language_body


@pytest.mark.django_db
def test_unknown_member_inactive_banned_and_ambiguous_requests_only_hash():
    member = make_member("member-dummy@example.test")
    inactive = make_staff("inactive-dummy@example.test", is_active=False)
    banned = make_staff("banned-dummy@example.test", is_banned=True)
    make_staff("Ambiguous@example.test")
    make_staff("ambiguous@example.test")
    emails = (
        "nobody@example.test",
        member.email,
        inactive.email,
        banned.email,
        "ambiguous@example.test",
    )

    with patch.object(
        staff_recovery, "make_password", wraps=make_password
    ) as hasher:
        for index, email in enumerate(emails, start=1):
            assert request_code(email) is None
            assert hasher.call_count == index
            assert hasher.call_args.args[0].startswith(
                "staff-password-reset:unavailable:"
            )
        assert request_code("ambiguous@example.test") is None
        assert hasher.call_count == len(emails) + 1

    assert not PasswordResetCode.objects.exists()
    assert not OutboundMessage.objects.exists()
    assert reset_password("ambiguous@example.test", "12345678", NEW_PASSWORD) is False
    assert reset_password(member.email, "12345678", NEW_PASSWORD) is False
    assert reset_password("nobody@example.test", "12345678", NEW_PASSWORD) is False
    member.refresh_from_db()
    assert member.check_password(PASSWORD)


@pytest.mark.django_db
def test_reset_changes_password_once_and_writes_audit_and_english_notice():
    staff = make_staff("staff-reset@example.test")
    staff.is_email_verified = False
    staff.is_kyc_verified = True
    staff.save(update_fields=("is_email_verified", "is_kyc_verified"))
    row, message, code = issue(staff)

    assert reset_password(staff.email, code, NEW_PASSWORD) is True
    staff.refresh_from_db()
    row.refresh_from_db()
    assert staff.check_password(NEW_PASSWORD)
    assert not staff.check_password(PASSWORD)
    assert row.used_at is not None
    assert staff.is_email_verified is False
    assert staff.is_kyc_verified is True
    assert staff.is_staff and staff.is_active and not staff.is_banned

    assert reset_password(staff.email, code, "Another-Strong-Pass-99!") is False

    audit = AdminAuditLog.objects.get(action="admin.password_reset")
    assert audit.actor_id == staff.pk
    assert audit.target_type == "accounts.user" and audit.target_id == str(staff.pk)
    assert audit.before == {"reset": False} and audit.after == {"reset": True}
    assert audit.reason

    notice = OutboundMessage.objects.get(
        kind=OutboundMessage.Kind.SECURITY_EVENT,
        recipient_user_id=staff.pk,
    )
    assert notice.language == "en"
    assert notice.context == {"event": "staff_password_reset_completed"}
    assert notice.key == f"security_event:staff_password_reset:{row.pk}"
    assert notice.secret_ref == ""
    subject, body = outbox.render(notice)
    assert subject == "Your console password was changed"
    assert "Your console password was changed" in body
    notice.language = "fr"
    assert outbox.render(notice)[0] == "Your console password was changed"
    assert ScheduledJob.objects.filter(
        key=f"outbound_message:{notice.pk}",
        kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
    ).exists()

    for secret in (code, NEW_PASSWORD, PASSWORD):
        for blob in (
            str(audit.before),
            str(audit.after),
            str(audit.metadata),
            audit.reason,
            str(notice.context),
            notice.key,
            subject,
            body,
        ):
            assert secret not in blob


@pytest.mark.django_db
def test_invalid_password_raises_only_after_proof_and_leaves_code_usable():
    staff = make_staff("staff-validate@example.test")
    client = Client()
    staff_login(client, staff)
    session_key = client.session.session_key
    row, _message, code = issue(staff)

    with pytest.raises(ValidationError):
        reset_password(staff.email, code, "short")
    row.refresh_from_db()
    staff.refresh_from_db()
    assert row.used_at is None and row.attempts == 0
    assert staff.check_password(PASSWORD)
    assert Session.objects.filter(session_key=session_key).exists()
    assert not AdminAuditLog.objects.filter(action="admin.password_reset").exists()
    assert not OutboundMessage.objects.filter(
        kind=OutboundMessage.Kind.SECURITY_EVENT
    ).exists()

    wrong = "00000000" if code != "00000000" else "11111111"
    assert reset_password(staff.email, wrong, "short") is False

    assert reset_password(staff.email, code, NEW_PASSWORD) is True
    staff.refresh_from_db()
    assert staff.check_password(NEW_PASSWORD)


@pytest.mark.django_db
def test_expired_and_exhausted_codes_refuse():
    staff = make_staff("staff-expiry@example.test")
    row, _message, code = issue(staff)
    PasswordResetCode.objects.filter(pk=row.pk).update(
        expires_at=timezone.now() - timedelta(seconds=1)
    )
    assert reset_password(staff.email, code, NEW_PASSWORD) is False
    row.refresh_from_db()
    assert row.used_at is None

    issue(staff)
    current = latest_row(staff)
    message = latest_reset_message(staff)
    fresh_code = open_code(message)
    wrong = "00000000" if fresh_code != "00000000" else "11111111"
    for attempt in range(settings.PASSWORD_RESET_MAX_ATTEMPTS):
        assert reset_password(staff.email, wrong, NEW_PASSWORD) is False
        current.refresh_from_db()
        assert current.attempts == attempt + 1
    assert reset_password(staff.email, fresh_code, NEW_PASSWORD) is False
    current.refresh_from_db()
    assert current.attempts == settings.PASSWORD_RESET_MAX_ATTEMPTS
    assert current.used_at is None
    staff.refresh_from_db()
    assert staff.check_password(PASSWORD)


@pytest.mark.django_db
def test_newer_request_supersedes_older_code_and_outbox():
    staff = make_staff("staff-latest@example.test")
    old_row, old_message, old_code = issue(staff)
    request_code(staff.email)
    new_row = latest_row(staff)
    new_code = open_code(latest_reset_message(staff))
    assert new_row.pk != old_row.pk
    assert secret_problem(old_message) == "superseded"
    with pytest.raises(outbox.SecretUnavailable):
        outbox.render_parts(old_message)

    assert reset_password(staff.email, old_code, NEW_PASSWORD) is False
    new_row.refresh_from_db()
    assert new_row.attempts == 1 and new_row.used_at is None
    assert reset_password(staff.email, new_code, NEW_PASSWORD) is True


@pytest.mark.django_db
def test_role_revocation_invalidates_issued_code_and_outbox():
    owner = make_staff("owner-role@example.test", AdminRole.SUPER_ADMIN)
    staff = make_staff("staff-role@example.test", AdminRole.SUPPORT)
    row, message, code = issue(staff)
    assert outbox_binding(staff) in message.key

    change_admin_role(
        actor=owner,
        user_id=staff.pk,
        role=AdminRole.OPS,
        reason="Staffing change",
    )
    staff.refresh_from_db()
    assert outbox_binding(staff) not in message.key
    assert secret_problem(message) == "staff_binding_changed"
    with patch(
        "apps.notifications.secrets.unseal",
        side_effect=AssertionError("must not open"),
    ):
        with pytest.raises(outbox.SecretUnavailable):
            outbox.render_parts(message)

    assert reset_password(staff.email, code, NEW_PASSWORD) is False
    row.refresh_from_db()
    assert row.used_at is None
    assert staff.check_password(PASSWORD)


@pytest.mark.django_db
def test_password_change_invalidates_issued_code_and_outbox():
    staff = make_staff("staff-passchange@example.test")
    row, message, code = issue(staff)

    write_password(staff, "Different-Strong-Pass-77!")
    assert secret_problem(message) == "staff_binding_changed"
    with pytest.raises(outbox.SecretUnavailable):
        outbox.render_parts(message)
    assert reset_password(staff.email, code, NEW_PASSWORD) is False
    row.refresh_from_db()
    assert row.used_at is None


@pytest.mark.django_db
@pytest.mark.parametrize("flag", ["is_active", "is_banned"])
def test_disabled_or_banned_staff_cannot_use_an_issued_code(flag):
    staff = make_staff(f"staff-{flag}@example.test")
    row, message, code = issue(staff)
    if flag == "is_active":
        User.objects.filter(pk=staff.pk).update(is_active=False)
    else:
        User.objects.filter(pk=staff.pk).update(is_banned=True)

    assert secret_problem(message) == "staff_access_changed"
    with pytest.raises(outbox.SecretUnavailable):
        outbox.render_parts(message)
    assert reset_password(staff.email, code, NEW_PASSWORD) is False
    row.refresh_from_db()
    assert row.used_at is None
    staff.refresh_from_db()
    assert staff.check_password(PASSWORD)


@pytest.mark.django_db
def test_reset_keeps_mfa_and_flags_and_ends_console_sessions():
    staff = make_staff("staff-session@example.test", AdminRole.SUPER_ADMIN)
    staff.is_email_verified = True
    staff.is_kyc_verified = True
    staff.is_phone_verified = True
    staff.save(
        update_fields=("is_email_verified", "is_kyc_verified", "is_phone_verified")
    )
    now = timezone.now()
    mfa = AdminTwoStep.objects.create(
        user=staff,
        secret="sealed-placeholder",
        confirmed_at=now,
        last_accepted_step=7,
    )
    recovery = AdminRecoveryCode.objects.create(user=staff, code_hash="b" * 64)
    first, second = Client(), Client()
    staff_login(first, staff)
    staff_login(second, staff)
    keys = [first.session.session_key, second.session.session_key]
    assert Session.objects.filter(session_key__in=keys).count() == 2
    epoch = staff.session_epoch

    _row, _message, code = issue(staff)
    assert reset_password(staff.email, code, NEW_PASSWORD) is True
    staff.refresh_from_db()
    assert staff.session_epoch == epoch + 1
    assert staff.is_email_verified and staff.is_kyc_verified and staff.is_phone_verified
    assert staff.is_active and staff.is_staff and staff.is_superuser
    assert not staff.is_banned
    mfa.refresh_from_db()
    assert mfa.confirmed_at == now
    assert mfa.secret == "sealed-placeholder" and mfa.last_accepted_step == 7
    recovery.refresh_from_db()
    assert recovery.used_at is None
    assert not Session.objects.filter(session_key__in=keys).exists()

    old = first.get(reverse("admin_console:overview"))
    assert old.status_code == 302
    fresh = Client()
    fresh.force_login(staff)
    response = fresh.get(reverse("admin_console:overview"))
    assert response.status_code == 302
    assert reverse("admin_console:two-step") in response["Location"]


@pytest.mark.django_db
def test_audit_failure_rolls_back_password_code_and_sessions():
    from apps.admin_helper import keys
    from apps.admin_helper.models import AdminHelperKey
    from apps.admin_helper.tests.world import bearer, new_key

    staff = make_staff("staff-audit@example.test")
    plain = new_key(staff)
    client = Client()
    staff_login(client, staff)
    session_key = client.session.session_key
    row, _message, code = issue(staff)

    with patch.object(
        AdminAuditLog, "record", side_effect=RuntimeError("audit down")
    ):
        with pytest.raises(RuntimeError):
            reset_password(staff.email, code, NEW_PASSWORD)

    staff.refresh_from_db()
    row.refresh_from_db()
    assert staff.check_password(PASSWORD) and not staff.check_password(NEW_PASSWORD)
    assert row.used_at is None and row.attempts == 0
    assert Session.objects.filter(session_key=session_key).exists()
    assert keys.resolve_key(plain) is not None
    assert AdminHelperKey.objects.filter(admin=staff, revoked_at__isnull=True).count() == 1
    assert client.get("/api/admin/helper/v1/guide", **bearer(plain)).status_code == 200
    assert not AdminAuditLog.objects.filter(action="admin.password_reset").exists()
    assert not OutboundMessage.objects.filter(
        kind=OutboundMessage.Kind.SECURITY_EVENT
    ).exists()


@pytest.mark.django_db
def test_reset_stops_helper_keys_and_expires_waiting_changes():
    from apps.admin_helper import keys
    from apps.admin_helper.models import AdminHelperKey, PreparedAction
    from apps.admin_helper.tests.world import bearer, new_key

    staff = make_staff("staff-helper-keys@example.test", AdminRole.SUPER_ADMIN)
    read_plain = new_key(staff, kind=AdminHelperKey.Kind.READ)
    change_plain = new_key(staff, kind=AdminHelperKey.Kind.CHANGE)
    change_key = keys.resolve_key(change_plain)
    pending = PreparedAction.objects.create(
        admin=staff,
        key=change_key,
        action="journey.pause",
        target_type="journey",
        target_id=17,
        helper_reason="Review",
        summary="Pause journey",
        created_at=change_key.created_at,
        expires_at=change_key.expires_at,
    )
    api = Client()
    assert api.get("/api/admin/helper/v1/guide", **bearer(read_plain)).status_code == 200

    _row, _message, code = issue(staff)
    assert reset_password(staff.email, code, NEW_PASSWORD) is True

    assert api.get("/api/admin/helper/v1/guide", **bearer(read_plain)).status_code == 401
    assert api.get("/api/admin/helper/v1/guide", **bearer(change_plain)).status_code == 401
    reasons = set(AdminHelperKey.objects.filter(admin=staff).values_list("revoked_reason", flat=True))
    assert reasons == {AdminHelperKey.StopReason.PASSWORD_RESET}
    pending.refresh_from_db()
    assert pending.status == PreparedAction.Status.EXPIRED
    audit = AdminAuditLog.objects.get(action="admin.password_reset", actor=staff)
    assert audit.metadata["helper_keys_stopped"] == 2


@pytest.mark.django_db
def test_reset_password_does_one_hash_for_every_address_and_code_state():
    import threading
    from django.contrib.auth import hashers

    staff = make_staff("staff-timing@example.test")
    member = make_member("member-timing@example.test")
    hasher = type(hashers.get_hasher())
    costs = {}

    def cost(label, email):
        count = 0
        depth = threading.local()

        def wrap(original):
            def inner(this, *args, **kwargs):
                nonlocal count
                nested = getattr(depth, "on", False)
                if not nested:
                    count += 1
                depth.on = True
                try:
                    return original(this, *args, **kwargs)
                finally:
                    depth.on = nested

            return inner

        with (
            patch.object(hasher, "encode", wrap(hasher.encode)),
            patch.object(hasher, "verify", wrap(hasher.verify)),
        ):
            assert reset_password(email, "12345678", NEW_PASSWORD) is False
        costs[label] = count

    cost("unknown", "nobody@example.test")
    cost("member", member.email)
    cost("staff_no_code", staff.email)
    request_code(staff.email)
    cost("staff_live_code", staff.email)
    PasswordResetCode.objects.filter(user=staff).update(
        attempts=settings.PASSWORD_RESET_MAX_ATTEMPTS
    )
    cost("staff_burnt_code", staff.email)
    PasswordResetCode.objects.filter(user=staff).update(
        attempts=0, expires_at=timezone.now() - timedelta(seconds=1)
    )
    cost("staff_expired_code", staff.email)
    PasswordResetCode.objects.filter(user=staff).update(
        expires_at=timezone.now() + timedelta(minutes=30), used_at=timezone.now()
    )
    cost("staff_used_code", staff.email)
    assert set(costs.values()) == {1}, costs


@pytest.mark.django_db
def test_code_and_password_never_rest_in_outbox_or_audit():
    staff = make_staff("staff-secret@example.test")
    row, message, code = issue(staff)
    vault = OutboundSecret.objects.get(pk=message.secret_ref.split(":", 1)[1])
    assert code not in message.context
    assert code not in message.secret_ref
    assert code not in message.key
    assert code not in vault.sealed_value
    assert not check_password(code, row.code_hash)

    assert reset_password(staff.email, code, NEW_PASSWORD) is True
    audit = AdminAuditLog.objects.get(action="admin.password_reset")
    notice = OutboundMessage.objects.get(
        kind=OutboundMessage.Kind.SECURITY_EVENT,
        recipient_user_id=staff.pk,
    )
    for secret in (code, NEW_PASSWORD, PASSWORD):
        for blob in (
            str(message.context),
            message.key,
            message.secret_ref,
            str(notice.context),
            notice.key,
            notice.secret_ref,
            str(audit.before),
            str(audit.after),
            str(audit.metadata),
            audit.reason,
        ):
            assert secret not in blob


@pytest.mark.django_db
def test_staff_and_member_resets_do_not_cross_either_way():
    staff = make_staff("staff-cross@example.test")
    member = make_member("member-cross@example.test")
    api = APIClient()

    response = api.post(
        reverse("auth-password-reset-request"),
        {"email": staff.email},
        format="json",
    )
    assert response.status_code == 202
    assert not PasswordResetCode.objects.filter(user=staff).exists()
    assert not OutboundMessage.objects.filter(recipient_user_id=staff.pk).exists()

    request_code(member.email)
    assert not PasswordResetCode.objects.filter(user=member).exists()
    assert not OutboundMessage.objects.filter(recipient_user_id=member.pk).exists()

    public_row, public_code = PasswordResetCode.issue(staff)
    assert reset_password(staff.email, public_code, NEW_PASSWORD) is False
    staff.refresh_from_db()
    assert staff.check_password(PASSWORD)

    row, message, staff_code = issue(staff)
    assert row.pk != public_row.pk
    assert public_row.verify(staff_code) is False
    denied = api.post(
        reverse("auth-password-reset-confirm"),
        {"email": staff.email, "code": staff_code, "new_password": NEW_PASSWORD},
        format="json",
    )
    assert denied.status_code == 400

    member_row, member_code = PasswordResetCode.issue(member)
    assert reset_password(member.email, member_code, NEW_PASSWORD) is False
    member.refresh_from_db()
    staff.refresh_from_db()
    assert member.check_password(PASSWORD) and staff.check_password(PASSWORD)

    public_message = outbox.enqueue_secret_message(
        kind=OutboundMessage.Kind.PASSWORD_RESET,
        key=f"password_reset:{row.pk}",
        to_email=staff.email,
        recipient_user_id=staff.pk,
        secret=staff_code,
        secret_expires_at=row.expires_at,
    )
    with pytest.raises(outbox.SecretUnavailable):
        outbox.render_parts(public_message)

    staff_key_for_member = outbox.enqueue_secret_message(
        kind=OutboundMessage.Kind.PASSWORD_RESET,
        key=f"staff_password_reset:{member_row.pk}:{outbox_binding(member)}",
        to_email=member.email,
        recipient_user_id=member.pk,
        secret=member_code,
        secret_expires_at=member_row.expires_at,
    )
    assert secret_problem(staff_key_for_member) == "staff_access_changed"
    with pytest.raises(outbox.SecretUnavailable):
        outbox.render_parts(staff_key_for_member)


@pytest.mark.django_db
@override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
def test_valid_staff_email_dispatches_through_trusted_boundary():
    staff = make_staff("staff-dispatch@example.test")
    _row, message, code = issue(staff)
    with patch.object(outbox, "_send_email_via_provider") as send:
        assert outbox.dispatch_message(message_id=message.pk) == "dispatched"
    send.assert_called_once()
    assert send.call_args.kwargs["to"] == staff.email
    assert "console" in send.call_args.kwargs["subject"].lower()
    assert code in send.call_args.kwargs["body"]
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.DISPATCHED
    vault = OutboundSecret.objects.get(key=message.key)
    assert vault.sealed_value == "" and vault.consumed_at is not None


@pytest.mark.django_db
@override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
def test_stale_outbox_is_refused_before_opening_secret_on_send():
    staff = make_staff("staff-stale@example.test")
    _row, message, code = issue(staff)
    write_password(staff, "Different-Strong-Pass-77!")
    assert secret_problem(message) == "staff_binding_changed"
    with (
        patch(
            "apps.notifications.secrets.unseal",
            side_effect=AssertionError("must not open"),
        ),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "unrenderable"
        send.assert_not_called()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.FAILED
    assert code not in message.last_error


@pytest.mark.django_db
@override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
def test_stale_outbox_is_refused_before_opening_secret_on_retry():
    staff = make_staff("staff-retry@example.test")
    _row, message, _code = issue(staff)
    with patch.object(
        outbox, "_send_email_via_provider", side_effect=OSError("provider down")
    ):
        with pytest.raises(outbox.EmailDeliveryError):
            outbox.dispatch_message(message_id=message.pk)
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.PENDING
    assert message.attempts == 1
    OutboundMessage.objects.filter(pk=message.pk).update(
        next_attempt_at=timezone.now()
    )

    request_code(staff.email)
    assert secret_problem(message) == "superseded"
    with (
        patch(
            "apps.notifications.secrets.unseal",
            side_effect=AssertionError("must not open"),
        ),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "unrenderable"
        send.assert_not_called()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.FAILED
