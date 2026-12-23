"""What the Staff and access pages show: the list, one colleague, the invitation questions."""

from __future__ import annotations

from datetime import timedelta

from apps.accounts.models import User

from . import two_step
from .console_forms import RoleChangeForm, StaffAccessForm, TwoStepResetForm
from .models import AdminAuditLog, AdminInvitation, AdminTwoStep
from .people_links import display_name
from .permissions import (
    AdminRole,
    ROLE_GROUP_NAMES,
    ROLE_PERMISSIONS,
    has_admin_permission,
    user_admin_roles,
)
from .utils import admin_url

#: A replacement link lives as long as a first one does by default.
REPLACEMENT_LIFE = timedelta(hours=24)

ROLE_DESCRIPTIONS = {
    AdminRole.OPS: "Runs parcels, trips, deliveries, problems on the way, ratings and boosts.",
    AdminRole.SUPPORT: (
        "Answers Wassla Support and reads people, deliveries and disputes. Cannot open "
        "identity papers or change money settings."
    ),
    AdminRole.FINANCE: "Payments, refunds, payouts and accounting. Decides disputes.",
    AdminRole.TRUST: (
        "Reviews IDs, tickets and dispute evidence, with the person and delivery they "
        "belong to. Also answers Wassla Support."
    ),
    AdminRole.SUPER_ADMIN: "Everything, with staff roles and business settings.",
}


def roles() -> list[dict]:
    return [
        {
            "slug": slug,
            "name": name,
            "description": ROLE_DESCRIPTIONS[slug],
            "permissions": len(ROLE_PERMISSIONS[slug]),
        }
        for slug, name in ROLE_GROUP_NAMES.items()
    ]


def _access(member) -> dict:
    """Whether this person can sign in, as `has_admin_access` would decide it."""

    if member.is_banned:
        return {"words": "Banned", "tone": "bad", "icon": "off"}
    if member.is_active:
        return {"words": "Can sign in", "tone": "ok", "icon": "done"}
    return {"words": "Blocked", "tone": "bad", "icon": "off"}


def list_context(request, form) -> dict:
    staff_users = list(
        User.objects.filter(is_staff=True).prefetch_related("groups").order_by("email")
    )
    enrolled = set(
        AdminTwoStep.objects.filter(
            user__in=staff_users, confirmed_at__isnull=False
        ).values_list("user_id", flat=True)
    )
    for member in staff_users:
        member.shown_name = display_name(member)
        member.two_step_enrolled = member.pk in enrolled
        member.access = _access(member)
        member.role_name = (
            ROLE_GROUP_NAMES[AdminRole.SUPER_ADMIN]
            if member.is_superuser
            else ", ".join(group.name for group in member.groups.all()) or "No fixed role"
        )
    return {
        "title": "Staff and access",
        "form": form,
        "staff_users": staff_users,
        "invitations": AdminInvitation.objects.order_by("-created_at")[:100],
        "roles": roles(),
    }


def member_context(request, member) -> dict:
    held = (AdminRole.SUPER_ADMIN,) if member.is_superuser else user_admin_roles(member)
    role = held[0] if held else ""
    may_view_audit = has_admin_permission(request.user, "view_audit_log")
    blocked = None
    if not member.is_active and may_view_audit:
        last = (
            AdminAuditLog.objects.filter(
                target_type="accounts.user",
                target_id=str(member.pk),
                action__in=("admin.access_enabled", "admin.access_disabled"),
            )
            .select_related("actor")
            .order_by("-created_at", "-pk")
            .first()
        )
        if last is not None and last.action == "admin.access_disabled":
            blocked = last
    name = display_name(member)
    return {
        "title": name,
        "name": name,
        "member": member,
        "member_role": role,
        "role_name": ROLE_GROUP_NAMES.get(role, "No fixed role"),
        "access": _access(member),
        "two_step_enrolled": two_step.is_enrolled(member),
        "is_self": member.pk == request.user.pk,
        "may_change_role": has_admin_permission(request.user, "manage_permissions"),
        "blocked": blocked,
        "blocked_by": display_name(blocked.actor) if blocked else "",
        "roles": roles(),
        "staff_url": admin_url(request, "admin_console:staff"),
        # One prefix each: the three forms share the names "reason" and "confirm".
        "role_form": RoleChangeForm(auto_id="role-%s"),
        "access_form": StaffAccessForm(auto_id="access-%s"),
        "reset_form": TwoStepResetForm(auto_id="reset-%s"),
        # Spec 19.1: role changes and resets need a code from the last ten minutes.
        "fresh_until": two_step.fresh_until(request),
        "fresh_minutes": two_step.FRESH_MINUTES,
        "two_step_required": two_step.required(),
    }


def invitation_question(request, invitation, action: str, form) -> dict:
    """The `ask` over the list for cancelling or replacing one invitation."""

    revoke = action == "revoke"
    hours = REPLACEMENT_LIFE // timedelta(hours=1)
    return {
        "title": "Cancel this invitation?" if revoke else "Send a new link?",
        "text": f"The link sent to {invitation.email} stops working."
        if revoke
        else (
            f"A new email goes to {invitation.email}, with the same role. "
            f"It works for {hours} hours."
        ),
        "form": form,
        "submit": "Cancel the invitation" if revoke else "Send a new link",
        "danger": revoke,
        "cancel_url": admin_url(
            request, "admin_console:staff", fragment=f"invitation-{invitation.pk}"
        ),
        "cancel_label": "Go back",
    }
