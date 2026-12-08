"""Staff hiding a parcel request from discovery (A2).

Hiding takes the request out of the listings and out of matching
(`request_not_hidden` in `apps.matching.compatibility`) until staff show it
again. It never changes the request's status, its deposit or any payment, and
a funded deal is not affected. The reason is internal: it is recorded here and
in the audit log and never reaches the sender.
"""

from __future__ import annotations

from django.core.exceptions import PermissionDenied
from django.db import transaction
from django.utils import timezone

from .models import DeliveryRequest

#: Ops manage requests, as they pause journeys.
PERMISSION = "manage_requests"


class RequestModerationError(RuntimeError):
    """A client-safe refusal with a stable machine code."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code


def set_request_hidden(
    *, actor, request_id: int, hidden: bool, reason: str
) -> DeliveryRequest:
    """Hide or show one request, audited, under a row lock. A no-op writes nothing."""

    from apps.admin_panel.permissions import has_admin_permission, refuse_own_subject
    from apps.admin_panel.services import record_admin_action

    if not has_admin_permission(actor, PERMISSION):
        raise PermissionDenied("Hiding a request requires manage_requests.")
    reason = (reason or "").strip()
    if not reason:
        raise RequestModerationError("reason_required", "A reason is required.")
    with transaction.atomic():
        request = DeliveryRequest.objects.select_for_update(
            no_key=True, of=("self",)
        ).get(pk=request_id)
        refuse_own_subject(actor.pk, request.sender_id)
        before = {"hidden": request.hidden_at is not None}
        if hidden and request.hidden_at is None:
            request.hidden_at = timezone.now()
            request.hidden_by = actor
            request.hidden_reason = reason[:500]
        elif not hidden and request.hidden_at is not None:
            request.hidden_at = None
            request.hidden_by = None
            request.hidden_reason = ""
        else:
            return request
        request.save(
            update_fields=["hidden_at", "hidden_by", "hidden_reason", "updated_at"]
        )
        record_admin_action(
            actor=actor,
            action="request.hidden" if hidden else "request.shown",
            target=request,
            before=before,
            after={"hidden": hidden},
            reason=reason,
            reference=request.tracking_number,
        )
    return request
