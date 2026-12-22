"""Staff approval for paid parcel requests whose declared categories need it."""

from __future__ import annotations

from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied
from django.db import transaction
from django.utils import timezone

from .catalogue import effective_approval, effective_prompt
from .moderation import PERMISSION, RequestModerationError
from .models import ParcelCategory, ParcelProof, ParcelRequest


def live_requirements(request, *, lock: bool = False) -> tuple[set[int], bool]:
    """One bulk catalogue read: proof-required line indexes and approval need.

    The stored flag is honoured; a selected key missing from the catalogue
    still fails safe to approval. Empty product fixtures keep the stored flag.
    """

    required: set[int] = set()
    needs_approval = bool(request.requires_approval)
    products = getattr(request, "products", None) or ()
    if not products:
        return required, needs_approval
    selected: list[tuple[int, str, str | None]] = []
    keys: set[str] = set()
    for index, item in enumerate(products):
        if not isinstance(item, dict) or not item.get("category"):
            needs_approval = True
            continue
        category = str(item["category"])
        subcategory = item.get("subcategory")
        subcategory = str(subcategory) if subcategory else None
        selected.append((index, category, subcategory))
        keys.add(category)
        if subcategory is not None:
            keys.add(subcategory)
    query = ParcelCategory.objects.filter(key__in=sorted(keys)).order_by(
        "sort_order", "key"
    )
    if lock:
        query = query.select_for_update()
    rows = {row.key: row for row in query}
    for index, category, subcategory in selected:
        root = rows.get(category)
        if root is None:
            needs_approval = True
            continue
        child = None
        if subcategory is not None:
            child = rows.get(subcategory)
            if child is None or child.parent_id != root.pk:
                needs_approval = True
                continue
        if effective_prompt(root, child) is not None:
            required.add(index)
        if effective_approval(root, child):
            needs_approval = True
    return required, needs_approval


def selected_flag(request, *, lock: bool = False) -> bool:
    """Whether the request needs approval now: stored flag or selected categories."""

    return live_requirements(request, lock=lock)[1]


def _attached_proofs(request) -> dict[int, ParcelProof]:
    return {
        proof.line_index: proof
        for proof in ParcelProof.objects.filter(
            parcel_id=request.pk,
            owner_id=request.sender_id,
            line_index__isnull=False,
        ).order_by("pk")
    }


def pin_approval(request, *, checkout: bool = False) -> bool:
    """Upgrade the stored flag to True under the aggregate lock; never downgrade.

    At checkout a line whose live category now requires a proof must already
    have one attached: a missing proof is refused before payment with a
    cancel-and-repost message, since a proof can only be attached when posting.
    """

    if request.requires_approval and not checkout:
        return False
    required, live_requires_approval = live_requirements(request, lock=True)
    if checkout and required:
        from apps.finance.services import OrderNotCollectable

        if required - set(_attached_proofs(request)):
            raise OrderNotCollectable(
                "This parcel now needs a product proof. Cancel this request and "
                "post it again with the proof.",
                reason="proof_required",
            )
    if request.requires_approval or not live_requires_approval:
        return False
    base = getattr(request, "parcelrequest_ptr", request)
    request.requires_approval = True
    base.requires_approval = True
    base.save(update_fields=["requires_approval", "updated_at"])
    request._stored_requires_approval = True
    base._stored_requires_approval = True
    return True


@transaction.atomic
def decide_approval(
    *, actor, request_id: int, approve: bool, reason: str
) -> ParcelRequest:
    """Approve or reject one paid request awaiting approval, audited."""

    from apps.admin_panel.permissions import has_admin_permission, refuse_own_subject
    from apps.admin_panel.services import record_admin_action
    from apps.core import channels, redis_bus
    from apps.core.financial_locks import lock_request_graph
    from apps.finance.models import PaymentOrder, PaymentRefund
    from apps.finance.services import publish_paid_request, refund_order_in_full

    request = lock_request_graph(request_id, include_negotiation=False).request
    actor = get_user_model().objects.select_for_update(no_key=True).get(pk=actor.pk)
    if not has_admin_permission(actor, PERMISSION):
        raise PermissionDenied("Approving a request requires manage_requests.")
    refuse_own_subject(actor.pk, request.sender_id, request.target_traveler_id)
    reason = (reason or "").strip()
    if not reason:
        raise RequestModerationError("reason_required", "A reason is required.")
    if len(reason) > 500:
        raise RequestModerationError(
            "reason_too_long", "The reason must be 500 characters or fewer."
        )
    if (
        request.status != ParcelRequest.Status.PENDING_APPROVAL
        or not request.requires_approval
    ):
        raise RequestModerationError(
            "approval_not_pending", "This request is not awaiting approval."
        )
    order = (
        PaymentOrder.objects.select_for_update(no_key=True)
        .filter(
            delivery_request_id=request.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .order_by("-pk")
        .first()
    )
    if (
        order is None
        or order.owner_id != request.sender_id
        or order.status != PaymentOrder.Status.PAID
        or order.outstanding_eur_cents != 0
    ):
        raise RequestModerationError(
            "approval_payment_invalid",
            "The posting payment is not fully paid.",
        )
    if (
        approve
        and request.deadline_at is not None
        and request.deadline_at <= timezone.now()
    ):
        raise RequestModerationError(
            "approval_deadline_passed", "The request's deadline has passed."
        )
    before = {"status": request.status}
    if approve:
        from apps.admin_panel.models import AdminAuditLog

        required, _live_requires_approval = live_requirements(request, lock=True)
        attached = _attached_proofs(request)
        if required - set(attached):
            raise RequestModerationError(
                "approval_proof_missing",
                "A required product proof is missing. Reject the request to "
                "start a full refund.",
            )
        if attached:
            viewed = set(
                AdminAuditLog.objects.filter(
                    actor=actor,
                    action="request.proof_viewed",
                    target_type="parcels.parcelproof",
                    target_id__in=[str(proof.pk) for proof in attached.values()],
                ).values_list("target_id", flat=True)
            )
            if any(str(proof.pk) not in viewed for proof in attached.values()):
                raise RequestModerationError(
                    "approval_proof_not_reviewed",
                    "Open every product proof before approving this request.",
                )
        if not publish_paid_request(request, order):
            raise RequestModerationError(
                "approval_not_pending", "This request is not awaiting approval."
            )
    else:
        base = request.parcelrequest_ptr
        base.status = ParcelRequest.Status.REJECTED
        base.save(update_fields=["status", "updated_at"])
        request.status = ParcelRequest.Status.REJECTED
        refund_order_in_full(
            order_id=order.pk,
            reason=PaymentRefund.Reason.APPROVAL_REJECTED,
            requested_by_id=actor.pk,
        )
        redis_bus.publish_after_commit(
            channels.PARCEL_CANCELLED,
            {
                "parcel_id": request.pk,
                "sender_id": request.sender_id,
                "reason": "approval_rejected",
                "status": "rejected",
            },
            targets=[request.sender_id],
        )
    record_admin_action(
        actor=actor,
        action="request.approval_approved" if approve else "request.approval_rejected",
        target=request,
        before=before,
        after={"status": request.status},
        reason=reason,
        reference=request.tracking_number,
    )
    return request
