"""A parcel request's console page, and staff hiding it (A2).

Hiding takes a request out of discovery and out of matching until staff show
it again (spec 5.7's rule for journeys, applied to the request side). The
reason is internal: it is recorded here and in the audit log and never reaches
the sender. The rule itself lives in `apps.parcels.moderation`; this page only
collects the reason.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.http import Http404
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.debug import sensitive_variables
from django.views.decorators.http import require_POST

from apps.parcels import tracking
from apps.parcels.approval import decide_approval
from apps.parcels.models import DeliveryRequest
from apps.parcels.moderation import PERMISSION as REQUEST_HIDE_PERMISSION
from apps.parcels.moderation import RequestModerationError, set_request_hidden

from .console_forms import ConsoleForm
from .console_presenters import parcel_summary, request_route, request_route_nodes
from .console_views import capability_required
from .permissions import has_admin_permission
from .utils import admin_url


def _request_url(request, route, pk=None, **kwargs):
    from .console_views import REQUEST_QUEUE_QUERY

    return admin_url(
        request, route, route_kwargs={"pk": pk, **kwargs} if pk is not None else None,
        preserve_query=REQUEST_QUEUE_QUERY,
    )


class RequestVisibilityForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text=(
            "Recorded in the audit log and kept internal: the sender is told "
            "only to contact support."
        ),
    )


class RequestApprovalForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text=(
            "Required. Recorded in the audit log and kept internal: the sender "
            "sees only that the request was approved or rejected."
        ),
    )


def _request_queryset():
    return DeliveryRequest.objects.select_related(
        "sender",
        "hidden_by",
        "pickup_place__parent",
        "pickup_place__country",
        "delivery_place__parent",
        "delivery_place__country",
        "pickup_location",
        "delivery_location",
    )


def _visibility(request, delivery_request) -> dict:
    hidden = delivery_request.hidden_at is not None
    action = None
    # Staff never act on their own request; the service refuses it too. Pending
    # and rejected requests are not listed for travelers, so hide/show is not
    # offered on them either.
    if (
        delivery_request.status
        not in (
            DeliveryRequest.Status.PENDING_APPROVAL,
            DeliveryRequest.Status.REJECTED,
        )
        and has_admin_permission(request.user, REQUEST_HIDE_PERMISSION)
        and delivery_request.sender_id != request.user.pk
    ):
        action = {
            "name": "show" if hidden else "hide",
            "label": "Show request again" if hidden else "Hide request",
        }
    return {
        "hidden": hidden,
        "at": delivery_request.hidden_at,
        "by": delivery_request.hidden_by.email if delivery_request.hidden_by else "—",
        "reason": delivery_request.hidden_reason,
        "action": action,
        "action_url": _request_url(
            request, "admin_console:request-visibility", delivery_request.pk, action=action["name"]
        ) if action else None,
    }


def _approval(request, delivery_request) -> dict | None:
    from apps.parcels.models import ParcelProof

    if (
        delivery_request.status != DeliveryRequest.Status.PENDING_APPROVAL
        or not delivery_request.requires_approval
        or delivery_request.sender_id == request.user.pk
        or not has_admin_permission(request.user, "manage_requests")
    ):
        return None
    proofs = {
        proof.line_index: proof
        for proof in ParcelProof.objects.filter(
            parcel_id=delivery_request.pk,
            owner_id=delivery_request.sender_id,
            line_index__isnull=False,
        )
    }
    products = []
    for index, item in enumerate(delivery_request.products or []):
        if not isinstance(item, dict):
            continue
        labels = item.get("category_labels") or {}
        sub_labels = item.get("subcategory_labels") or {}
        proof = proofs.get(index)
        prompt = (
            proof.prompt if proof is not None and isinstance(proof.prompt, dict) else {}
        )
        description = item.get("description")
        products.append(
            {
                "category": labels.get("en") or item.get("category") or "—",
                "description": (
                    description
                    if isinstance(description, str) and description.strip()
                    else ""
                ),
                "subcategory": (
                    (sub_labels.get("en") or item.get("subcategory"))
                    if item.get("subcategory")
                    else ""
                ),
                "quantity": item.get("quantity"),
                "total_weight_kg": item.get("total_weight_kg"),
                "total_value_eur_cents": item.get("total_value_eur_cents"),
                "proof": (
                    {
                        "action": reverse(
                            "admin_console:request-proof",
                            args=(delivery_request.pk, index),
                        ),
                        "prompt": str(prompt.get("en") or ""),
                    }
                    if proof is not None
                    else None
                ),
            }
        )
    expired = (
        delivery_request.deadline_at is not None
        and delivery_request.deadline_at <= timezone.now()
    )
    return {
        "products": products,
        "expired": expired,
        "deadline_at": delivery_request.deadline_at,
        "form": RequestApprovalForm(),
        "action": _request_url(request, "admin_console:request-approval", delivery_request.pk),
    }


@capability_required("view_requests")
def request_detail(request, pk: int):
    from .console_views import _render

    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    return _render(
        request,
        "admin/console/request_detail.html",
        {
            "title": f"Request {tracking.for_request(delivery_request)}",
            "delivery_request": delivery_request,
            "tracking_number": tracking.for_request(delivery_request),
            "summary": parcel_summary(delivery_request),
            "route": request_route(delivery_request),
            "route_nodes": request_route_nodes(delivery_request),
            "visibility": _visibility(request, delivery_request),
            "approval": _approval(request, delivery_request),
            "queue_url": _request_url(request, "admin_console:requests"),
        },
    )


@require_POST
def request_approval(request, pk: int):
    """`manage_requests` only, POST only; `decide_approval` re-checks the rules."""

    from .console_views import _operation_error

    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    back = _request_url(request, "admin_console:request-detail", delivery_request.pk)
    decision = request.POST.get("decision", "")
    form = RequestApprovalForm(request.POST)
    if decision not in ("approve", "reject"):
        messages.error(request, "Choose approve or reject.")
        return redirect(back)
    if not form.is_valid():
        messages.error(
            request,
            " ".join(
                str(error) for errors in form.errors.values() for error in errors
            ),
        )
        return redirect(back)
    approving = decision == "approve"
    try:
        decide_approval(
            actor=request.user,
            request_id=delivery_request.pk,
            approve=approving,
            reason=form.cleaned_data["reason"],
        )
    except RequestModerationError as exc:
        _operation_error(request, "Deciding the parcel approval", exc)
    else:
        messages.success(
            request,
            "The request is approved and published to matching."
            if approving
            else "The request is rejected and a full refund of the posting payment "
            "to the original payment source has started.",
        )
    return redirect(back)


_PROOF_MIME_TYPES = ("image/jpeg", "image/png", "application/pdf")


def _proof_review_allowed(actor, delivery_request, proof, *, lock: bool = False) -> bool:
    """The fresh rule for showing one product proof on a paid request."""

    from apps.finance.models import PaymentOrder

    if (
        not actor.is_active
        or not has_admin_permission(actor, "manage_requests")
        or actor.pk == delivery_request.sender_id
        or delivery_request.status != DeliveryRequest.Status.PENDING_APPROVAL
        or not delivery_request.requires_approval
        or proof.parcel_id != delivery_request.pk
        or proof.line_index is None
        or proof.owner_id != delivery_request.sender_id
        or proof.mime_type not in _PROOF_MIME_TYPES
    ):
        return False
    orders = (
        PaymentOrder.objects.filter(
            delivery_request_id=delivery_request.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .order_by("-pk")
    )
    if lock:
        orders = orders.select_for_update(no_key=True)
    order = orders.first()
    return (
        order is not None
        and order.owner_id == delivery_request.sender_id
        and order.status == PaymentOrder.Status.PAID
        and order.outstanding_eur_cents == 0
    )


@require_POST
@sensitive_variables()
def request_proof(request, pk: int, line_index: int):
    """`manage_requests` only, POST only: one private proof of a paid request.

    The bytes are read with no row lock held, then the reviewer, the request's
    paid pending state and the proof are checked again under the request and
    reviewer locks before anything is returned.
    """

    from django.contrib.auth import get_user_model
    from django.db import transaction
    from django.http import HttpResponse

    from apps.admin_panel.services import record_admin_action
    from apps.core.financial_locks import lock_request_graph
    from apps.core.storage import store_for_bucket
    from apps.parcels.models import ParcelProof
    from apps.parcels.products import MAX_PRODUCTS
    from apps.parcels.proofs import MAX_UPLOAD_BYTES

    if line_index >= MAX_PRODUCTS:
        raise Http404
    User = get_user_model()
    actor = User.objects.filter(pk=request.user.pk).first()
    delivery_request = DeliveryRequest.objects.filter(pk=pk).first()
    proof = (
        ParcelProof.objects.filter(
            parcel_id=delivery_request.pk, line_index=line_index
        ).first()
        if delivery_request is not None
        else None
    )
    if (
        actor is None
        or delivery_request is None
        or proof is None
        or not _proof_review_allowed(actor, delivery_request, proof)
    ):
        raise Http404
    try:
        body = store_for_bucket(proof.bucket, default="proof").get(proof.object_key)
    except Exception:
        raise Http404 from None
    if not body or len(body) > MAX_UPLOAD_BYTES:
        raise Http404
    with transaction.atomic():
        locked_request = lock_request_graph(
            delivery_request.pk, include_negotiation=False
        ).request
        actor = (
            User.objects.select_for_update(no_key=True)
            .filter(pk=request.user.pk)
            .first()
        )
        locked_proof = (
            ParcelProof.objects.select_for_update(no_key=True)
            .filter(pk=proof.pk, parcel_id=locked_request.pk, line_index=line_index)
            .first()
        )
        if (
            actor is None
            or locked_proof is None
            or locked_proof.owner_id != locked_request.sender_id
            or locked_proof.bucket != proof.bucket
            or locked_proof.object_key != proof.object_key
            or locked_proof.mime_type != proof.mime_type
            or not _proof_review_allowed(actor, locked_request, locked_proof, lock=True)
        ):
            raise Http404
        record_admin_action(
            actor=actor, action="request.proof_viewed", target=locked_proof
        )
        mime = locked_proof.mime_type
    if mime == "application/pdf":
        disposition = 'attachment; filename="proof.pdf"'
    elif mime == "image/jpeg":
        disposition = 'inline; filename="proof.jpg"'
    else:
        disposition = 'inline; filename="proof.png"'
    response = HttpResponse(body, content_type=mime)
    response["Cache-Control"] = "private, no-store"
    response["Content-Security-Policy"] = "sandbox"
    response["X-Content-Type-Options"] = "nosniff"
    response["Content-Disposition"] = disposition
    response["Referrer-Policy"] = "no-referrer"
    return response


def request_visibility(request, pk: int, action: str):
    """`manage_requests` only; the guard is on the URL, the domain re-checks it."""

    from .console_views import _operation_error, _render

    if action not in ("hide", "show"):
        raise Http404
    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    hiding = action == "hide"
    form = RequestVisibilityForm(request.POST or None)
    back = _request_url(request, "admin_console:request-detail", delivery_request.pk)
    if request.method == "POST" and form.is_valid():
        try:
            set_request_hidden(
                actor=request.user,
                request_id=delivery_request.pk,
                hidden=hiding,
                reason=form.cleaned_data["reason"],
            )
        except RequestModerationError as exc:
            _operation_error(request, "Changing the request visibility", exc)
        else:
            messages.success(
                request,
                "The request is hidden. It is out of discovery and takes no new offers."
                if hiding
                else "The request can be found and offered on again.",
            )
            return redirect(back)
    return _render(
        request,
        "admin/console/action_form.html",
        {
            "title": f"{'Hide' if hiding else 'Show'} request {tracking.for_request(delivery_request)}",
            "description": (
                "The request disappears from discovery at once and no new offer, "
                "interest or match uses it. Its status, deposit and payments are not "
                "changed. Funded deals are not affected."
                if hiding
                else "The request can be found and offered on again from the next request."
            ),
            "form": form,
            "submit_label": "Hide request" if hiding else "Show request again",
            "danger": hiding,
            "back_url": back,
        },
    )
