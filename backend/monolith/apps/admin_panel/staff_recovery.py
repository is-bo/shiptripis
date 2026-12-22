"""Staff self-service console password recovery (admin console phase 2).

Only an active staff account can request or use a code. The public member
reset routes ignore staff addresses; these services ignore every other
address. Codes are eight ASCII digits in the shared ``PasswordResetCode`` row,
but their hash is domain separated and bound to the account's id, email and
current session auth hash, so a public six-digit code cannot cross either way
and a password or role change revokes a queued code.
"""

from __future__ import annotations

import secrets
from datetime import timedelta

from django.contrib.auth import get_user_model
from django.contrib.auth.hashers import make_password
from django.contrib.auth.password_validation import validate_password
from django.db import transaction
from django.utils import timezone
from django.utils.crypto import constant_time_compare, salted_hmac

from apps.accounts.models import PasswordResetCode
from apps.accounts.sessions import write_password
from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import enqueue_message, enqueue_secret_message

from .models import AdminAuditLog
from .permissions import has_admin_access

__all__ = ["request_code", "reset_password"]

_RESET_CODE_TTL = timedelta(minutes=30)
_CODE_SALT = "admin_panel.staff_recovery.code"
_OUTBOX_SALT = "admin_panel.staff_recovery.outbox"
_CODE_DOMAIN = "staff-password-reset"


def _binding(salt: str, user) -> str:
    return salted_hmac(
        salt,
        f"{user.pk}:{user.email}:{user.get_session_auth_hash()}",
        algorithm="sha256",
    ).hexdigest()


def outbox_binding(user) -> str:
    """Opaque binding in the outbox key; no raw session data leaves this module."""

    return _binding(_OUTBOX_SALT, user)


def _code_input(user, code: str) -> str:
    """The domain-separated password hasher input for a staff reset code."""

    return f"{_CODE_DOMAIN}:{_binding(_CODE_SALT, user)}:{code}"


def _latest_code(user_id: int) -> PasswordResetCode | None:
    return (
        PasswordResetCode.objects.filter(user_id=user_id)
        .order_by("-created_at", "-pk")
        .first()
    )


def _locked_matches(email: str) -> list:
    """Lock and return at most two accounts matching ``email`` case-insensitively."""

    normalized = str(email or "").strip()
    if not normalized:
        return []
    return list(
        get_user_model()
        .objects.select_for_update(no_key=True)
        .filter(email__iexact=normalized)
        .order_by("pk")[:2]
    )


def _dummy_hash() -> None:
    """Spend one costly hash when the request cannot issue a code."""

    make_password(f"{_CODE_DOMAIN}:unavailable:{secrets.token_hex(16)}")


def request_code(email: str) -> None:
    """Email an eight-digit console reset code to one eligible staff account.

    Always returns ``None``. Unknown, ambiguous, member and inactive addresses
    still pay for one password hash and send nothing.
    """

    with transaction.atomic():
        matches = _locked_matches(email)
        if len(matches) != 1 or not has_admin_access(matches[0]):
            _dummy_hash()
            return
        user = matches[0]
        plaintext = f"{secrets.randbelow(100_000_000):08d}"
        expires_at = timezone.now() + _RESET_CODE_TTL
        row = PasswordResetCode.objects.create(
            user=user,
            code_hash=make_password(_code_input(user, plaintext)),
            expires_at=expires_at,
        )
        enqueue_secret_message(
            kind=OutboundMessage.Kind.PASSWORD_RESET,
            key=f"staff_password_reset:{row.pk}:{outbox_binding(user)}",
            to_email=user.email,
            recipient_user_id=user.pk,
            secret=plaintext,
            secret_expires_at=expires_at,
            language="en",
        )


def reset_password(email: str, code: str, new_password: str) -> bool:
    """Set one eligible staff account's console password from its latest code.

    Returns ``False`` for an unknown, ambiguous or ineligible address and for a
    missing, expired, superseded or spent code. Django's password
    ``ValidationError`` is raised only after the code proved valid, and leaves
    the code unconsumed. Success consumes the code, writes the password through
    ``write_password``, ends Django console sessions, records the audit row and
    queues the English security notice in one transaction.
    """

    from apps.admin_helper.keys import stop_all_keys
    from apps.admin_helper.models import AdminHelperKey

    from .two_step import end_sessions

    with transaction.atomic():
        matches = _locked_matches(email)
        if len(matches) != 1 or not has_admin_access(matches[0]):
            _dummy_hash()
            return False
        user = matches[0]
        active = _latest_code(user.pk)
        if active is None:
            _dummy_hash()
            return False
        if not active.verify(_code_input(user, str(code or "").strip()), consume=False):
            return False
        validate_password(new_password, user=user)
        active.used_at = timezone.now()
        active.save(update_fields=("used_at",))
        write_password(user, new_password)
        sessions_ended = end_sessions(user.pk)
        keys_stopped = stop_all_keys(
            user, reason=AdminHelperKey.StopReason.PASSWORD_RESET
        )
        AdminAuditLog.record(
            actor=user,
            action="admin.password_reset",
            target=user,
            before={"reset": False},
            after={"reset": True},
            reason="Console self-service password reset",
            metadata={
                "sessions_ended": sessions_ended,
                "helper_keys_stopped": keys_stopped,
            },
        )
        enqueue_message(
            kind=OutboundMessage.Kind.SECURITY_EVENT,
            key=f"security_event:staff_password_reset:{active.pk}",
            to_email=user.email,
            recipient_user_id=user.pk,
            language="en",
            context={"event": "staff_password_reset_completed"},
        )
    return True


def staff_reset_problem(message, reference: str) -> str:
    """Why a queued staff reset email is no longer current, or ``""``.

    Called by the outbox backlog before the secret is opened, on every send and
    retry.
    """

    from apps.notifications.backlog import valid_row_id

    if message.kind != OutboundMessage.Kind.PASSWORD_RESET:
        return "invalid_reference"
    row_id, separator, binding = (reference or "").partition(":")
    if (
        not separator
        or not valid_row_id(row_id)
        or len(binding) != 64
        or not binding.isascii()
    ):
        return "invalid_reference"
    row = (
        PasswordResetCode.objects.select_related("user")
        .filter(pk=int(row_id))
        .first()
    )
    if row is None:
        return "invalid_reference"
    user = row.user
    if (
        message.recipient_user_id != user.pk
        or user.email.casefold() != message.to_email.casefold()
    ):
        return "recipient_changed"
    if not has_admin_access(user):
        return "staff_access_changed"
    if not constant_time_compare(binding, outbox_binding(user)):
        return "staff_binding_changed"
    if not row.is_active():
        return "consumed_or_expired"
    latest = _latest_code(user.pk)
    if latest is None or latest.pk != row.pk:
        return "superseded"
    return ""
