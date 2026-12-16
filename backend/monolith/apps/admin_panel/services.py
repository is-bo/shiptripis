"""Service boundaries for administrative identity and audit actions."""

from __future__ import annotations

from collections.abc import Iterator
from contextlib import contextmanager
from contextvars import ContextVar
from datetime import timedelta
from typing import Any

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.accounts.sessions import end_all_sessions, write_password

from .models import AdminAuditLog, AdminInvitation
from .permissions import (
    ROLE_PERMISSIONS,
    AdminRole,
    assign_admin_roles,
    has_admin_permission,
    normalize_role,
    refuse_own_subject,
    user_admin_roles,
)


_SECRET_KEY_PARTS = (
    "password",
    "token",
    "secret",
    "code",
    "credential",
    "private_key",
    "sealed",
)


def _safe_json(value: Any):
    """Defensively redact secret-shaped keys in audit metadata."""

    if isinstance(value, dict):
        clean = {}
        for key, item in value.items():
            key_text = str(key).casefold()
            if any(part in key_text for part in _SECRET_KEY_PARTS):
                clean[str(key)] = "[REDACTED]"
            else:
                clean[str(key)] = _safe_json(item)
        return clean
    if isinstance(value, (list, tuple)):
        return [_safe_json(item) for item in value]
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    return str(value)


def _target_parts(target=None, *, target_type: str = "", target_id: str = ""):
    if target is not None:
        meta = target._meta
        target_type = f"{meta.app_label}.{meta.model_name}"
        target_id = str(target.pk)
    return target_type[:128], str(target_id)[:128]


#: Metadata every audit row written inside `audit_via` carries. Set only by
#: the AI helper around an action it runs (plan L16), so the rows the
#: console's own action writes, however deep in a service, say "via AI
#: helper"; empty everywhere else.
_AUDIT_VIA: ContextVar[dict | None] = ContextVar("admin_audit_via", default=None)


@contextmanager
def audit_via(metadata: dict) -> Iterator[None]:
    """Mark every audit row written inside the block with ``metadata``.

    The mark is reset in a ``finally``, so nothing written after the block,
    by this thread or a later request it serves, carries it.
    """

    token = _AUDIT_VIA.set(dict(metadata))
    try:
        yield
    finally:
        _AUDIT_VIA.reset(token)


def record_admin_action(
    *,
    actor=None,
    action: str,
    target=None,
    target_type: str = "",
    target_id: str = "",
    before: dict | None = None,
    after: dict | None = None,
    reason: str = "",
    reference: str = "",
    metadata: dict | None = None,
) -> AdminAuditLog:
    """Persist one immutable, redacted administrative audit record."""

    target_type, target_id = _target_parts(
        target, target_type=target_type, target_id=target_id
    )
    via = _AUDIT_VIA.get()
    if via:
        metadata = {**(metadata or {}), **via}
    return AdminAuditLog.objects.create(
        actor=actor,
        action=action,
        target_type=target_type,
        target_id=target_id,
        reason=(reason or "")[:500],
        reference=(reference or "")[:200],
        before=_safe_json(before or {}),
        after=_safe_json(after or {}),
        metadata=_safe_json(metadata or {}),
    )


def record_deal_no_show(
    *,
    actor,
    deal_id: int,
    party: str,
    note: str,
    refund_sender: bool | None = None,
) -> dict:
    """The one staff path to a no-show decision (API, console and helper alike).

    Records it through the existing money rule
    (`apps.deals.cancellation.record_no_show`), writes the audit row, and closes
    the deal's open no-show reports with a reference to that row (spec 12,
    L9A), all in one transaction. A replay of an existing decision changes
    nothing and writes no second audit row. The note, the audit row's reason,
    is required.
    """

    from apps.deals.cancellation import CancellationError, record_no_show
    from apps.problems.services import close_no_show_reports

    note = (note or "").strip()
    if not 1 <= len(note) <= 255:
        raise CancellationError(
            "A no-show needs a note of 1 to 255 characters.",
            code="no_show_note_required",
        )
    with transaction.atomic():
        result = record_no_show(
            deal_id=deal_id,
            party=party,
            admin_actor_id=actor.pk,
            note=note,
            refund_sender=refund_sender,
        )
        if not result.get("changed"):
            return result
        audit = record_admin_action(
            actor=actor,
            action="deal.no_show_recorded",
            target_type="deals.deal",
            target_id=str(deal_id),
            after={
                "party": result["party"],
                "sender_refunded": result.get("sender_refunded", False),
            },
            reason=note,
        )
        result["closed_problem_ids"] = close_no_show_reports(
            deal_id=deal_id, actor=actor, audit=audit, party=result["party"]
        )
    return result


def _staff_reason(reason: str) -> str:
    reason = (reason or "").strip()
    if not reason:
        raise ValidationError("A reason is required.", code="reason_required")
    if len(reason) > 500:
        raise ValidationError("A reason must fit in 500 characters.")
    return reason


def _end_staff_access(user) -> dict:
    """The caller holds the same user lock as helper key creation and two-step reset."""

    from apps.admin_helper.keys import stop_all_keys
    from apps.admin_helper.models import AdminHelperKey
    from .two_step import end_sessions

    end_all_sessions(user)
    return {
        "sessions_ended": end_sessions(user.pk),
        "helper_keys_stopped": stop_all_keys(user, reason=AdminHelperKey.StopReason.ACCESS_REMOVED),
    }


def _require_admin_manager(actor, role: str | None = None):
    if not has_admin_permission(actor, "manage_admins"):
        raise PermissionDenied("Only an administrator with manage_admins may do this.")
    if role is not None and normalize_role(role) == AdminRole.SUPER_ADMIN:
        if not getattr(actor, "is_superuser", False):
            raise PermissionDenied("Only a Super Admin may invite a Super Admin.")


@transaction.atomic
def create_admin_invitation(
    *,
    actor,
    email: str,
    role: str,
    reason: str = "",
    ttl: timedelta = timedelta(hours=24),
    communication_language: str = "en",
) -> tuple[AdminInvitation, str]:
    """Create and audit a role-bound invitation.

    No caller can supply a permission list: the role is normalized against the
    fixed matrix before the row is written.
    """

    normalized_role = normalize_role(role)
    _require_admin_manager(actor, normalized_role)
    reason = _staff_reason(reason)
    invitation, plaintext = AdminInvitation.issue(
        email=email,
        role=normalized_role,
        invited_by=actor,
        ttl=ttl,
    )
    from django.conf import settings
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_secret_message

    enqueue_secret_message(
        kind=OutboundMessage.Kind.ADMIN_INVITATION,
        key=f"admin_invitation:{invitation.pk}",
        to_email=invitation.email,
        secret=plaintext,
        secret_expires_at=invitation.expires_at,
        language=communication_language,
        context={
            "role_label": invitation.get_role_display(),
            "role": invitation.role,
            "frontend_base_url": getattr(settings, "FRONTEND_BASE_URL", ""),
        },
    )
    record_admin_action(
        actor=actor,
        action="admin_invitation.created",
        reason=reason,
        target=invitation,
        after={"email": invitation.email, "role": invitation.role, "expires_at": invitation.expires_at.isoformat()},
        metadata={"invitation_id": str(invitation.pk)},
    )
    return invitation, plaintext


def revoke_admin_invitation(*, actor, invitation_id, reason: str = "") -> AdminInvitation:
    """Revoke an unused invitation and audit the decision."""

    _require_admin_manager(actor)
    reason = _staff_reason(reason)
    with transaction.atomic():
        invitation = AdminInvitation.objects.select_for_update().get(pk=invitation_id)
        was_active = invitation.is_active
        if was_active:
            invitation.revoke()
            record_admin_action(
                actor=actor,
                action="admin_invitation.revoked",
                reason=reason,
                target=invitation,
                before={"role": invitation.role, "email": invitation.email},
                after={"revoked_at": invitation.revoked_at.isoformat()},
                metadata={"invitation_id": str(invitation.pk)},
            )
        return invitation


def accept_admin_invitation(
    *,
    plaintext_token: str,
    password: str = "",
    full_name: str = "",
    authenticated_user=None,
):
    """Consume an invitation atomically and provision the bound account."""

    if not plaintext_token:
        raise ValidationError("Invitation token is required.")
    User = get_user_model()
    with transaction.atomic():
        invitation = AdminInvitation.resolve(plaintext_token, for_update=True)
        if invitation is None:
            raise ValidationError("Invitation is invalid, expired, used, or revoked.")

        existing = User.objects.select_for_update(no_key=True).filter(email__iexact=invitation.email).first()
        if existing is None:
            if not password:
                raise ValidationError("Password is required for a new administrator account.")
            username = invitation.email
            # User.username is unique in the legacy schema.  Email is unique as
            # well, so using the normalized email keeps the account deterministic.
            user = User(
                username=username,
                email=invitation.email,
                full_name=(full_name or invitation.email.split("@", 1)[0])[:120],
            )
        else:
            if (
                authenticated_user is None
                or not getattr(authenticated_user, "is_authenticated", False)
                or authenticated_user.pk != existing.pk
            ):
                raise PermissionDenied(
                    "An existing account must sign in before accepting this invitation."
                )
            # A pending invitation cannot bypass the role and access controls.
            if existing.is_staff or not existing.is_active or existing.is_banned:
                raise PermissionDenied("Only an active member can join staff by invitation.")
            user = existing
            if full_name:
                user.full_name = full_name[:120]

        if existing is None:
            validate_password(password, user=user)
            write_password(user, password)
        user.email = invitation.email
        user.is_active = True
        user.is_staff = True
        user.is_email_verified = True
        user.role = "admin"
        user.save(
            update_fields=None
            if existing is None
            else ("full_name", "email", "is_active", "is_staff", "is_email_verified", "role")
        )
        assign_admin_roles(
            user,
            (invitation.role,),
            elevate_super_admin=invitation.role == AdminRole.SUPER_ADMIN,
        )

        invitation.used_at = timezone.now()
        invitation.accepted_by = user
        invitation.save(update_fields=("used_at", "accepted_by"))
        record_admin_action(
            actor=user,
            action="admin_invitation.accepted",
            target=user,
            after={"email": user.email, "role": invitation.role, "is_staff": user.is_staff},
            metadata={"invitation_id": str(invitation.pk), "invited_by_id": invitation.invited_by_id},
        )
        return user


@transaction.atomic
def change_admin_role(*, actor, user_id: int, role: str, reason: str = ""):
    """Assign one fixed role; callers can never submit arbitrary permissions."""

    if not has_admin_permission(actor, "manage_permissions"):
        raise PermissionDenied("Only an administrator with manage_permissions may do this.")
    reason = _staff_reason(reason)
    normalized_role = normalize_role(role)
    if normalized_role == AdminRole.SUPER_ADMIN and not actor.is_superuser:
        raise PermissionDenied("Only a Super Admin may assign the Super Admin role.")

    User = get_user_model()
    user = User.objects.select_for_update(no_key=True).get(pk=user_id)
    if user.is_superuser and not actor.is_superuser:
        raise PermissionDenied("Only a Super Admin may change a Super Admin account.")
    if user.pk == actor.pk and normalized_role != AdminRole.SUPER_ADMIN:
        raise ValidationError("A Super Admin cannot demote their own active account.")
    before = {
        "roles": user_admin_roles(user),
        "is_staff": user.is_staff,
        "is_superuser": user.is_superuser,
    }
    assign_admin_roles(user, (normalized_role,), elevate_super_admin=True)
    old_roles = (AdminRole.SUPER_ADMIN,) if before["is_superuser"] else before["roles"]
    lost_access = any(ROLE_PERMISSIONS[old] - ROLE_PERMISSIONS[normalized_role] for old in old_roles)
    record_admin_action(
        actor=actor,
        action="admin.role_changed",
        reason=reason,
        metadata=_end_staff_access(user) if lost_access else {},
        target=user,
        before=before,
        after={
            "roles": user_admin_roles(user),
            "is_staff": user.is_staff,
            "is_superuser": user.is_superuser,
        },
    )
    return user


@transaction.atomic
def set_admin_access(*, actor, user_id: int, enabled: bool, reason: str = ""):
    """Enable or disable an existing staff account without changing its role.

    Access state and role are deliberately separate: an owner may need to stop
    a staff member signing in immediately while retaining the role assignment
    as audit context. Re-enabling restores the same fixed role; no permission
    list is accepted here.
    """

    if not has_admin_permission(actor, "manage_admins"):
        raise PermissionDenied("Administrative staff management permission is required.")
    reason = _staff_reason(reason)
    User = get_user_model()
    user = User.objects.select_for_update(no_key=True).get(pk=user_id)
    if not user.is_staff:
        raise ValidationError("Only an existing staff account can be changed here.")
    if user.pk == actor.pk and not enabled:
        raise ValidationError("You cannot disable your own active administrator account.")
    if user.is_superuser and not actor.is_superuser:
        raise PermissionDenied("Only a Super Admin may change a Super Admin account.")
    before = {"is_active": user.is_active, "roles": user_admin_roles(user)}
    if user.is_active != bool(enabled):
        user.is_active = bool(enabled)
        user.save(update_fields=("is_active",))
        record_admin_action(
            actor=actor,
            action="admin.access_enabled" if enabled else "admin.access_disabled",
            reason=reason,
            metadata={} if enabled else _end_staff_access(user),
            target=user,
            before=before,
            after={"is_active": user.is_active, "roles": user_admin_roles(user)},
        )
    return user


class AdminReviewError(RuntimeError):
    code = "admin_review_not_permitted"


class TicketLegChanged(AdminReviewError):
    code = "leg_changed_since_opened"


def _review_decision(decision: str, reason: str) -> tuple[str, str]:
    """Check one verification decision; return the status it stores and the reason.

    Spec 13: approve, ask for more, reject. The last two need a reason, which
    the person reads. See `apps.admin_panel.verification_inbox`.
    """

    from .verification_inbox import DECISION_STATUS, REASON_REQUIRED

    if decision not in DECISION_STATUS:
        raise AdminReviewError(
            "A decision must be approve, ask for a new upload, or reject."
        )
    clean_reason = (reason or "").strip()
    if decision in REASON_REQUIRED and not clean_reason:
        raise AdminReviewError("A reason is required.")
    return DECISION_STATUS[decision], clean_reason


def _is_replay(record, decision: str) -> bool:
    """A decided row asked again for the same decision: a double-submitted form.

    Answered as success without writing anything. A *different* decision on a
    decided row, even one that stores the same status ("ask for more" against
    "reject"), is refused, so a second reviewer never believes their choice was
    saved when the first one's stands.
    """

    from .verification_inbox import recorded_decision

    return recorded_decision(record) == decision


def _notified_status(status: str) -> str:
    return "approved" if status == "approved" else "action_required"


@transaction.atomic
def review_kyc_submission(*, actor, submission_id: int, decision: str, reason: str = ""):
    """Decide one pending KYC submission through an auditable locked flow."""

    from apps.accounts.models import User
    from apps.kyc.models import KycSubmission

    if not has_admin_permission(actor, "review_kyc"):
        raise PermissionDenied("KYC review permission is required.")
    status, clean_reason = _review_decision(decision, reason)

    submission = KycSubmission.objects.select_for_update(no_key=True).get(pk=submission_id)
    refuse_own_subject(actor.pk, submission.user_id)
    if submission.status != KycSubmission.Status.PENDING:
        if _is_replay(submission, decision):
            return submission
        raise AdminReviewError("Only a pending KYC submission may be reviewed.")
    before = {"status": submission.status, "rejection_reason": submission.rejection_reason}
    submission.status = status
    submission.rejection_reason = clean_reason if status == KycSubmission.Status.REJECTED else ""
    submission.reviewed_by_id = actor.pk
    submission.reviewed_at = timezone.now()
    submission.save(
        update_fields=(
            "status",
            "rejection_reason",
            "reviewed_by_id",
            "reviewed_at",
            "updated_at",
        )
    )
    verified = KycSubmission.objects.filter(
        user_id=submission.user_id,
        status=KycSubmission.Status.APPROVED,
    ).filter(
        Q(expires_at__isnull=True) | Q(expires_at__gt=timezone.now())
    ).exists()
    User.objects.filter(pk=submission.user_id).update(is_kyc_verified=verified)
    record_admin_action(
        actor=actor,
        action=f"kyc.{status}",
        target=submission,
        before=before,
        after={"status": submission.status, "rejection_reason": submission.rejection_reason},
        reason=clean_reason,
        metadata={"outcome": decision},
    )
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    enqueue_message(
        kind=OutboundMessage.Kind.KYC_STATUS,
        key=f"kyc_status:{submission.pk}:{status}",
        to_email=submission.user.email,
        recipient_user_id=submission.user_id,
        context={
            "status": _notified_status(status),
            "outcome": decision,
            "reason": submission.rejection_reason,
        },
    )
    from apps.core.channels import KYC_STATUS_CHANGED
    from apps.core.redis_bus import publish_after_commit

    publish_after_commit(
        KYC_STATUS_CHANGED,
        {"submission_id": submission.pk, "status": submission.status, "outcome": decision},
        targets=[submission.user_id],
    )
    return submission


@transaction.atomic
def review_flight_proof(*, actor, proof_id: int, expected_leg_revision, decision: str, reason: str = ""):
    """Decide one pending ticket proof (flight or sea) without a generic status edit.

    The name and the `review_flight_proofs` permission predate sea legs and
    are kept: the permission code is stored in role rows (plan 2.9).
    """

    from apps.trips.models import JourneyLeg, JourneyLegProof

    if not has_admin_permission(actor, "review_flight_proofs"):
        raise PermissionDenied("Ticket review permission is required.")
    status, clean_reason = _review_decision(decision, reason)

    # Route edits also lock the leg before invalidating its ticket proofs.
    leg_id = JourneyLegProof.objects.values_list("leg_id", flat=True).get(pk=proof_id)
    leg = JourneyLeg.objects.select_for_update(no_key=True).filter(pk=leg_id).first()
    if leg is None or leg.updated_at != expected_leg_revision:
        raise TicketLegChanged("The trip changed. Reload the ticket and check the new details.")
    proof = JourneyLegProof.objects.select_for_update(no_key=True).get(pk=proof_id, leg=leg)
    proof.leg = leg
    refuse_own_subject(actor.pk, leg.journey.traveler_id)
    if proof.status != JourneyLegProof.Status.PENDING:
        if _is_replay(proof, decision):
            return proof
        raise AdminReviewError("Only a pending ticket proof may be reviewed.")
    before = {"status": proof.status, "rejection_reason": proof.rejection_reason}
    proof.status = status
    proof.rejection_reason = clean_reason if status == JourneyLegProof.Status.REJECTED else ""
    proof.reviewer = actor
    proof.reviewed_at = timezone.now()
    proof.save(
        update_fields=(
            "status",
            "rejection_reason",
            "reviewer",
            "reviewed_at",
            "updated_at",
        )
    )
    record_admin_action(
        actor=actor,
        action=f"flight_proof.{status}",
        target=proof,
        before=before,
        after={"status": proof.status, "rejection_reason": proof.rejection_reason},
        reason=clean_reason,
        metadata={"outcome": decision},
    )
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    traveler = proof.leg.journey.traveler
    enqueue_message(
        kind=OutboundMessage.Kind.LEG_PROOF_STATUS,
        key=f"leg_proof_status:{proof.pk}:{status}",
        to_email=traveler.email,
        recipient_user_id=traveler.pk,
        context={
            "status": _notified_status(status),
            "outcome": decision,
            "reason": proof.rejection_reason,
            "journey_reference": f"J-{proof.leg.journey_id}",
            "mode": proof.leg.mode,
        },
    )
    from apps.core.channels import LEG_PROOF_STATUS_CHANGED
    from apps.core.redis_bus import publish_after_commit

    publish_after_commit(
        LEG_PROOF_STATUS_CHANGED,
        {
            "proof_id": proof.pk,
            "journey_id": proof.leg.journey_id,
            "mode": proof.leg.mode,
            "status": proof.status,
            "outcome": decision,
        },
        targets=[traveler.pk],
    )
    return proof
    if proof.status != JourneyLegProof.Status.PENDING:
        raise AdminReviewError("Only a pending flight proof may be reviewed.")
    before = {"status": proof.status, "rejection_reason": proof.rejection_reason}
    proof.status = decision
    proof.rejection_reason = clean_reason if decision == JourneyLegProof.Status.REJECTED else ""
    proof.reviewer = actor
    proof.reviewed_at = timezone.now()
    proof.save(
        update_fields=(
            "status",
            "rejection_reason",
            "reviewer",
            "reviewed_at",
            "updated_at",
        )
    )
    record_admin_action(
        actor=actor,
        action=f"flight_proof.{decision}",
        target=proof,
        before=before,
        after={"status": proof.status, "rejection_reason": proof.rejection_reason},
        reason=clean_reason,
    )
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    traveler = proof.leg.journey.traveler
    enqueue_message(
        kind=OutboundMessage.Kind.LEG_PROOF_STATUS,
        key=f"leg_proof_status:{proof.pk}:{decision}",
        to_email=traveler.email,
        recipient_user_id=traveler.pk,
        context={
            "status": (
                "approved"
                if decision == JourneyLegProof.Status.APPROVED
                else "action_required"
            ),
            "reason": proof.rejection_reason,
            "journey_reference": f"J-{proof.leg.journey_id}",
            "mode": proof.leg.mode,
        },
    )
    from apps.core.channels import LEG_PROOF_STATUS_CHANGED
    from apps.core.redis_bus import publish_after_commit

    publish_after_commit(
        LEG_PROOF_STATUS_CHANGED,
        {
            "proof_id": proof.pk,
            "journey_id": proof.leg.journey_id,
            "mode": proof.leg.mode,
            "status": proof.status,
        },
        targets=[traveler.pk],
    )
    return proof
