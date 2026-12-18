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
    }


def _approval(request, delivery_request) -> dict | None:
    if (
        delivery_request.status != DeliveryRequest.Status.PENDING_APPROVAL
        or not delivery_request.requires_approval
        or delivery_request.sender_id == request.user.pk
        or not has_admin_permission(request.user, "manage_requests")
    ):
        return None
    products = []
    for item in delivery_request.products or []:
        if not isinstance(item, dict):
            continue
        labels = item.get("category_labels") or {}
        sub_labels = item.get("subcategory_labels") or {}
        products.append(
            {
                "category": labels.get("en") or item.get("category") or "—",
                "subcategory": (
                    (sub_labels.get("en") or item.get("subcategory"))
                    if item.get("subcategory")
                    else ""
                ),
                "quantity": item.get("quantity"),
                "total_weight_kg": item.get("total_weight_kg"),
                "total_value_eur_cents": item.get("total_value_eur_cents"),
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
        "action": reverse(
            "admin_console:request-approval", args=(delivery_request.pk,)
        ),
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
        },
    )


@require_POST
def request_approval(request, pk: int):
    """`manage_requests` only, POST only; `decide_approval` re-checks the rules."""

    from .console_views import _operation_error

    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    back = reverse("admin_console:request-detail", args=(delivery_request.pk,))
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


def request_visibility(request, pk: int, action: str):
    """`manage_requests` only; the guard is on the URL, the domain re-checks it."""

    from .console_views import _operation_error, _render

    if action not in ("hide", "show"):
        raise Http404
    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    hiding = action == "hide"
    form = RequestVisibilityForm(request.POST or None)
    back = reverse("admin_console:request-detail", args=(delivery_request.pk,))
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
