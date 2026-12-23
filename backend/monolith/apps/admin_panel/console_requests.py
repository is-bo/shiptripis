"""A parcel request's console page, and staff hiding it (A2).

Hiding takes a request out of discovery and out of matching until staff show
it again (spec 5.7's rule for journeys, applied to the request side). The
reason is internal: it is recorded here and in the audit log and never reaches
the sender. The rule itself lives in `apps.parcels.moderation`; this page only
collects the reason.
"""

from __future__ import annotations

import logging
from functools import partial

from django import forms
from django.contrib import messages
from django.core.exceptions import PermissionDenied
from django.db.models import Count, Prefetch
from django.http import Http404
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.debug import sensitive_variables
from django.views.decorators.http import require_POST

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import parcel_icon
from apps.disputes.models import Dispute
from apps.parcels import tracking
from apps.parcels.approval import decide_approval
from apps.parcels.models import DeliveryRequest, ParcelMedia
from apps.parcels.moderation import PERMISSION as REQUEST_HIDE_PERMISSION
from apps.parcels.moderation import RequestModerationError, set_request_hidden

from . import tracking_search
from .console_forms import ConsoleForm
from .console_presenters import (
    datetime_cell,
    lead_cell,
    money_cell,
    request_route_nodes,
    route_cell,
    state_look,
    status_cell,
    text_cell,
)
from .console_records import item as list_row, next_step, person_item, record_item
from .console_trips import first_name, said
from .console_views import (
    REQUEST_QUEUE_QUERY,
    _choice_tabs,
    _filter_choice,
    _page,
    _person_link,
    _search,
    _table,
    capability_required,
)
from .people_links import display_name
from .permissions import has_admin_permission
from .utils import admin_url

logger = logging.getLogger(__name__)

_S = DeliveryRequest.Status
#: The tabs of the parcel list: every status stands under exactly one.
PARCEL_STAGES = {
    "unpaid": ("Not paid yet", (_S.AWAITING_DEPOSIT,), "", "clock"),
    "approval": ("Waiting for approval", (_S.PENDING_APPROVAL,), "needs", "alert"),
    "looking": ("Looking for a traveler", (_S.OPEN,), "on", "search"),
    "matched": ("Has a traveler", (_S.MATCHED,), "on", "person"),
    "on_the_way": ("On the way", (_S.IN_TRANSIT,), "on", "plane"),
    "delivered": ("Delivered", (_S.DELIVERED, _S.COMPLETED), "ok", "done"),
    "closed": ("Closed", (_S.CANCELLED, _S.EXPIRED, _S.REJECTED), "", "off"),
}


def parcel_stage(parcel) -> tuple[str, str, str]:
    """The words and look of where a parcel stands."""

    for label, statuses, tone, name in PARCEL_STAGES.values():
        if parcel.status in statuses:
            return label, tone, name
    raise ValueError(parcel.status)


def parcel_list(request):
    """Every parcel, by stage. The approval queue is its own page on the same address."""

    from apps.finance.models import PaymentOrder
    from apps.parcels.pricing_api import _deadline_passed

    may_approve = has_admin_permission(request.user, "manage_requests")
    stage = request.GET.get("stage", "")
    if stage == "approval" and not may_approve:
        raise PermissionDenied("Paid parcels awaiting approval require manage_requests.")
    queryset = _search(
        _request_queryset().order_by("-created_at"),
        request,
        ("title", "sender__email", "sender__full_name"),
        tracking_paths=tracking_search.REQUEST,
    )
    counts = dict(queryset.order_by().values_list("status").annotate(n=Count("pk")))
    tabs = [("", "All", sum(counts.values()))] + [
        (key, label, sum(counts.get(status, 0) for status in statuses))
        for key, (label, statuses, *_) in PARCEL_STAGES.items()
        if key != "approval" or may_approve
    ]
    if stage:
        queryset = queryset.filter(status__in=PARCEL_STAGES.get(stage, ("", ()))[1])
    queryset = _filter_choice(queryset, request)
    if REQUEST_QUEUE_QUERY["user_id"](request.GET.get("user_id", "")):
        queryset = queryset.filter(sender_id=request.GET["user_id"])
    may_order = has_admin_permission(request.user, "view_payment_orders")
    if may_order:
        queryset = queryset.prefetch_related(Prefetch(
            "payment_orders",
            queryset=PaymentOrder.objects.filter(purpose=PaymentOrder.Purpose.POSTING_DEPOSIT)
            .exclude(status=PaymentOrder.Status.CANCELLED).order_by("pk"),
            to_attr="console_posting",
        ))
    page_obj = _page(request, queryset)
    rows = []
    for parcel in page_obj.object_list:
        label, tone, name = parcel_stage(parcel)
        notes = [
            parcel.get_status_display() if parcel.get_status_display() != label
            and parcel.status in (_S.COMPLETED, _S.CANCELLED, _S.EXPIRED, _S.REJECTED) else "",
            "Hidden by staff" if parcel.hidden_at else "",
            "Deadline passed" if _deadline_passed(parcel) else "",
        ]
        number = tracking.for_request(parcel)
        weight = parcel.actual_weight_kg
        cells = [
            lead_cell(
                parcel.title or parcel.get_category_display(),
                number if weight is None else f"{number}, {weight.normalize():f} kg",
                href=_request_url(request, "admin_console:request-detail", parcel.pk),
                icon=parcel_icon(parcel),
            ),
            text_cell(
                parcel.sender.full_name or parcel.sender.email,
                parcel.sender.email,
                href=_person_link(request, parcel.sender),
            ),
            route_cell(request_route_nodes(parcel)),
            {**status_cell(parcel.status, label, ", ".join(filter(None, notes))),
             "tone": tone, "icon": name},
        ]
        if may_order:
            order = parcel.console_posting[-1] if parcel.console_posting else None
            cells.append(
                money_cell(order.amount_eur_cents, order.get_status_display())
                if order else money_cell(None)
            )
        rows.append({"cells": (*cells, datetime_cell(parcel.created_at))})
    return _table(
        request,
        title="Parcels",
        description="Everything senders posted, with or without a traveler.",
        columns=(
            "Parcel", "Sender", "Route", "State",
            *(("Posting payment",) if may_order else ()), "Posted",
        ),
        rows=rows,
        page_obj=page_obj,
        tabs=_choice_tabs(request, "stage", tabs),
        kept=("stage", "user_id"),
        empty_title="No parcel here",
        empty_text="There are no parcels in this state or search.",
        filter_choices=tuple(
            choice for choice in DeliveryRequest.Status.choices
            if choice[0] != _S.PENDING_APPROVAL or may_approve
        ),
        search_placeholder="Tracking number, parcel or sender",
        context={"list_css": "ops-list ops-when"},
    )


def _products(parcel):
    """Line totals and labels are the values saved at posting."""
    products = []
    for index, item in enumerate(parcel.products or []):
        if not isinstance(item, dict):
            continue
        labels = item.get("category_labels")
        sub_labels = item.get("subcategory_labels")
        description = item.get("description")
        products.append({
            "index": index,
            "category": (labels.get("en") if isinstance(labels, dict) else None)
            or item.get("category") or "—",
            "subcategory": (sub_labels.get("en") if isinstance(sub_labels, dict) else None)
            or item.get("subcategory") or "",
            "description": (
                description
                if isinstance(description, str) and description.strip()
                else ""
            ),
            "quantity": item.get("quantity") or 1,
            "weight": item.get("total_weight_kg"),
            "value": item.get("total_value_eur_cents"),
        })
    return products


def _relationships(request, parcel):
    user = request.user
    may_match = has_admin_permission(user, "view_matches")
    may_trip = has_admin_permission(user, "view_journeys")
    may_deal = has_admin_permission(user, "view_deals")
    from apps.deals.models import Deal
    from apps.matching.models import Match

    def row(record, deal=None):
        trip_url = (reverse("admin_console:journey-detail", args=(record.journey_id,))
                    if may_trip else None)
        deal_url = (reverse("admin_console:deal-detail", args=(deal.pk,))
                    if may_deal and deal else None)
        waiting = not deal and record.status == Match.Status.PENDING
        return {
            "person": record.traveler,
            "verified": record.traveler.is_kyc_verified,
            "label": display_name(record.traveler),
            "text": f"Trip {record.journey_id}. Asked {said(record.created_at)}",
            "url": deal_url or trip_url,
            # The sender proposes first, so a pending request waits for the traveler.
            "state": "Waiting for the traveler" if waiting else record.get_status_display(),
            **({"tone": "on", "icon": "clock"} if waiting else state_look(record.status)),
            "traveler": record.traveler,
            "trip_url": trip_url,
            "trip_id": record.journey_id,
            "deal_url": deal_url,
            "deal_id": deal.pk if may_deal and deal else None,
        }

    deliveries = []
    if may_deal:
        deliveries = [
            row(deal, deal) for deal in Deal.objects.filter(delivery_request=parcel)
            .select_related("traveler").order_by("-created_at")
        ]
    requests = []
    if may_match:
        matches = Match.objects.filter(parcel_id=parcel.pk, deal__isnull=True).select_related("traveler")
        requests = [row(match) for match in matches.order_by("-created_at")]
    return {"deliveries": deliveries, "requests": requests}


def _parcel_finance(request, parcel):
    may_order = has_admin_permission(request.user, "view_payment_orders")
    if not may_order and not has_admin_permission(request.user, "view_boosts"):
        return None
    from apps.boosts.services import boost_increase, pending_boost
    from apps.finance.models import PaymentOrder

    orders = list(PaymentOrder.objects.filter(
        delivery_request=parcel,
        purpose__in=(PaymentOrder.Purpose.POSTING_DEPOSIT, PaymentOrder.Purpose.BOOST),
    ).prefetch_related(
        "refunds", "attempts"
    ).order_by("created_at", "pk")) if may_order else []
    pending = pending_boost(parcel) if may_order and parcel.status == "open" else None
    boost = {
        "active": parcel.is_ranking_boost_active(),
        "amount": parcel.boost_eur_cents if parcel.is_ranking_boost_active() else None,
        "pending": {
            "increment": boost_increase(pending.terms_snapshot),
            "fee": pending.terms_snapshot.get("platform_fee_eur_cents"),
            "amount": pending.amount_eur_cents,
        } if pending else None,
    }
    may_attempt = has_admin_permission(request.user, "view_payment_attempts")
    may_refund = any(has_admin_permission(request.user, code) for code in (
        "issue_refunds", "settle_manual_refunds",
    ))
    rows = []
    for order in orders:
        terms = order.terms_snapshot if isinstance(order.terms_snapshot, dict) else {}
        is_boost = order.purpose == PaymentOrder.Purpose.BOOST
        rows.append({
            "purpose": order.get_purpose_display(),
            "status": order.status,
            "state": order.get_status_display(),
            "amount": order.amount_eur_cents,
            "increment": boost_increase(terms) if is_boost else None,
            "fee": terms.get("platform_fee_eur_cents") if is_boost else None,
            "attempts": [{
                "status": attempt.status,
                "state": attempt.get_status_display(),
                "url": reverse("admin_console:payment-detail", args=(attempt.pk,)),
            } for attempt in order.attempts.all()]
            if may_attempt else [],
            "refunds": [{
                "amount": refund.amount_eur_cents, "state": refund.get_status_display(),
                "status": refund.status,
                "url": reverse("admin_console:refund-detail", args=(refund.pk,)),
            }
                        for refund in order.refunds.all()] if may_refund else [],
        })
    settlement = None
    if may_order and has_admin_permission(request.user, "view_deals"):
        from apps.deals.models import Deal

        deal = Deal.objects.filter(delivery_request=parcel, funded_at__isnull=False).first()
        if deal and hasattr(deal, "terms"):
            terms = deal.terms
            settlement = {
                "reward": terms.traveler_total_minor,
                "fee": terms.platform_total_minor,
                "total": terms.sender_total_with_boost_minor,
                "boost": terms.boost_amount_minor,
                "boost_fee": terms.boost_platform_fee_minor,
            }
    return {"boost": boost, "orders": rows, "settlement": settlement, "may_order": may_order}


def _money_rows(finance) -> list[dict]:
    """`_parcel_finance` as rows: the Boost as it stands, then each order."""

    if not finance:
        return []
    rows = []
    boost = finance["boost"]
    if boost["active"]:
        rows.append(list_row("star", "Active Boost", "Added to the reward now",
                         end=format_eur(boost["amount"])))
    if boost["pending"]:
        pending = boost["pending"]
        rows.append(list_row(
            "star", "Pending increase",
            f"{format_eur(pending['increment'])} to the reward, "
            f"{format_eur(pending['fee'])} fee",
            end=format_eur(pending["amount"]), state="Not paid yet", tone="needs", icon="clock",
        ))

    def attempt_row(attempt):
        return list_row("card", "Payment attempt", url=attempt["url"], state=attempt["state"],
                    **state_look(attempt["status"]))

    for order in finance["orders"]:
        parts = []
        if order["increment"] is not None:
            parts.append(f"{format_eur(order['increment'])} to the reward")
        if order["fee"] is not None:
            parts.append(f"{format_eur(order['fee'])} fee")
        only = order["attempts"][0] if len(order["attempts"]) == 1 else None
        if only:
            parts.append(f"Payment attempt: {only['state'].lower()}")
        rows.append(list_row(
            "card", order["purpose"], ", ".join(parts), only["url"] if only else "",
            end=format_eur(order["amount"]), state=order["state"], **state_look(order["status"]),
        ))
        if not only:
            rows.extend(attempt_row(attempt) for attempt in order["attempts"])
        rows.extend(
            list_row("refund", "Refund", url=refund["url"], end=format_eur(refund["amount"]),
                 state=refund["state"], **state_look(refund["status"]))
            for refund in order["refunds"]
        )
    return rows


def _linked(request, parcel, deliveries) -> list[dict]:
    rows = [person_item(request, parcel.sender, "Sender", "deals")]
    for row in deliveries:
        if row["deal_id"]:
            rows.append(record_item(request, "view_deals", "box", "Delivery", row["state"],
                                    "deal-detail", row["deal_id"]))
        rows.append(record_item(
            request, "view_journeys", "plane", f"Trip {row['trip_id']}",
            f"With {row['label']}", "journey-detail", row["trip_id"],
        ))
    return rows


def _next_block(parcel, deliveries, deadline_passed, auto_refund_at) -> dict | None:
    if deadline_passed:
        return next_step(
            "clock", "Deadline passed",
            "The sender can extend free of charge. After seven days, an unmatched parcel "
            f"receives an automatic full refund on {said(auto_refund_at)}.",
            waiting=True,
        )
    if deliveries and parcel.status in (_S.MATCHED, _S.IN_TRANSIT, _S.DELIVERED, _S.COMPLETED):
        latest = deliveries[0]
        return next_step(
            "box", "This parcel is a delivery now",
            f"{latest['label']} carries it. The delivery reads: {latest['state'].lower()}.",
            *((("Open the delivery", latest["deal_url"]),) if latest["deal_url"] else ()),
            waiting=True,
        )
    return None


def _in_search(parcel) -> str:
    """Whether travelers can find it now, by the rule the public list uses."""

    from apps.discovery.listings import listable_requests

    found = listable_requests(
        at=timezone.now(), viewer_id=parcel.target_traveler_id
    ).filter(pk=parcel.pk).exists()
    if not found:
        return "No"
    return "Only for the traveler it was sent to" if parcel.target_traveler_id else "Yes"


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
            "label": "Show it again" if hidden else "Hide this parcel",
        }
    return {
        # A button beside the title while hiding or showing matters now; else a fold below.
        "button": bool(action) and (
            hidden or delivery_request.status == DeliveryRequest.Status.OPEN
        ),
        "hidden": hidden,
        "at": delivery_request.hidden_at,
        "since": said(delivery_request.hidden_at) if hidden else "",
        "by": delivery_request.hidden_by.email if delivery_request.hidden_by else "—",
        "reason": delivery_request.hidden_reason,
        "action": action,
        "action_url": _request_url(
            request, "admin_console:request-visibility", delivery_request.pk, action=action["name"]
        ) if action else None,
    }


def _is_own_approval_party(actor_id, parcel) -> bool:
    return actor_id in (parcel.sender_id, parcel.target_traveler_id)


def _approval(request, delivery_request, payment, *, form=None) -> dict | None:
    from apps.admin_panel.models import AdminAuditLog
    from apps.parcels.approval import live_requirements
    from apps.parcels.catalogue import effective_approval
    from apps.parcels.models import ParcelCategory, ParcelProof

    if (
        delivery_request.status != DeliveryRequest.Status.PENDING_APPROVAL
        or not delivery_request.requires_approval
        or _is_own_approval_party(request.user.pk, delivery_request)
        or not has_admin_permission(request.user, "manage_requests")
        or not payment
        or not payment["paid"]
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
    required, _ = live_requirements(delivery_request)
    keys = {
        key
        for item in delivery_request.products or []
        if isinstance(item, dict)
        for key in (item.get("category"), item.get("subcategory"))
        if isinstance(key, str)
    }
    categories = {row.key: row for row in ParcelCategory.objects.filter(key__in=keys)}
    viewed = set(
        AdminAuditLog.objects.filter(
            actor=request.user,
            action="request.proof_viewed",
            target_type="parcels.parcelproof",
            target_id__in=[str(p.pk) for p in proofs.values()],
        ).values_list("target_id", flat=True)
    )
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
        root_key, child_key = item.get("category"), item.get("subcategory")
        root = categories.get(root_key) if isinstance(root_key, str) else None
        child = categories.get(child_key) if isinstance(child_key, str) else None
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
                "quantity": item.get("quantity") or 1,
                "proof_required": index in required,
                "approval_required": bool(
                    root
                    and (child is None or child.parent_id == root.pk)
                    and effective_approval(root, child)
                ),
                "proof_viewed": proof is not None and str(proof.pk) in viewed,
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
        "missing_proof": bool(required - set(proofs)),
        "form": form if form is not None else RequestApprovalForm(),
        "action": _request_url(
            request, "admin_console:request-approval", delivery_request.pk
        ),
    }


def _review_payment(request, parcel):
    """Expose review status only to staff responsible for parcel decisions."""
    if (
        not parcel.requires_approval
        or not has_admin_permission(request.user, "manage_requests")
        or _is_own_approval_party(request.user.pk, parcel)
    ):
        return None
    from apps.finance.models import PaymentOrder

    order = (
        PaymentOrder.objects.filter(
            delivery_request=parcel,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .prefetch_related("refunds")
        .order_by("-pk")
        .first()
    )
    if order is None:
        return None
    return {
        "state": order.get_status_display(),
        "paid": (
            order.status == PaymentOrder.Status.PAID
            and order.owner_id == parcel.sender_id
            and order.outstanding_eur_cents == 0
            and order.paid_at is not None
        ),
        "paid_at": order.paid_at,
        "refunds": [refund.get_status_display() for refund in order.refunds.all()],
    }


def _next_review(request, parcel):
    """Find another eligible item in the same filtered approval queue after a decision."""
    from . import tracking_search, worklist
    from .console_views import REQUEST_QUEUE_QUERY, _search

    if (
        request.session.get("parcel_review_completed") != parcel.pk
        or not has_admin_permission(request.user, "manage_requests")
        or _is_own_approval_party(request.user.pk, parcel)
        or request.GET.get("status", "")
        not in ("", DeliveryRequest.Status.PENDING_APPROVAL)
    ):
        return None
    rows = worklist.rows("parcel_approvals", request.user).exclude(pk=parcel.pk)
    rows = _search(
        rows,
        request,
        ("title", "sender__email", "sender__full_name"),
        tracking_paths=tracking_search.REQUEST,
    )
    user_id = request.GET.get("user_id", "")
    if REQUEST_QUEUE_QUERY["user_id"](user_id):
        rows = rows.filter(sender_id=user_id)
    next_id = rows.values_list("pk", flat=True).first()
    return (
        _request_url(request, "admin_console:request-detail", next_id)
        if next_id
        else None
    )


def _parcel_photos(request, delivery_request) -> list[dict]:
    if delivery_request.status == DeliveryRequest.Status.PENDING_APPROVAL:
        if (
            not has_admin_permission(request.user, "manage_requests")
            or _is_own_approval_party(request.user.pk, delivery_request)
        ):
            return []
    elif not has_admin_permission(request.user, "view_requests"):
        return []
    rows = ParcelMedia.objects.filter(
        parcel_id=delivery_request.pk,
        purpose=ParcelMedia.Purpose.ITEM_PHOTO,
        content_type__in=_PHOTO_MIME_TYPES,
    ).order_by("created_at", "pk")
    return [
        {
            "action": reverse(
                "admin_console:request-photo",
                args=(delivery_request.pk, media.pk),
            )
        }
        for media in rows
    ]


def _render_request_detail(request, delivery_request, *, approval_form=None, ask=None):
    """The page of one parcel. ``ask`` puts a question over it (hiding and showing)."""

    from .console_views import _render
    from apps.parcels.pricing_api import _auto_refund_at, _deadline_passed

    deadline_passed = _deadline_passed(delivery_request)
    review_payment = _review_payment(request, delivery_request)
    is_own_review_target = (
        delivery_request.status == DeliveryRequest.Status.PENDING_APPROVAL
        and has_admin_permission(request.user, "manage_requests")
        and _is_own_approval_party(request.user.pk, delivery_request)
    )
    relationships = _relationships(request, delivery_request)
    finance = _parcel_finance(request, delivery_request)
    auto_refund_at = _auto_refund_at(delivery_request) if deadline_passed else None
    visibility = _visibility(request, delivery_request)
    return _render(
        request,
        "admin/console/request_detail.html",
        {
            "title": f"Parcel {tracking.for_request(delivery_request)}",
            "delivery_request": delivery_request,
            "tracking_number": tracking.for_request(delivery_request),
            "stage": parcel_stage(delivery_request),
            "posted": said(delivery_request.created_at),
            "sender_name": first_name(delivery_request.sender, "the sender"),
            "route_nodes": request_route_nodes(delivery_request),
            "handling_notes": (delivery_request.handling_notes or "").strip(),
            "photos": _parcel_photos(request, delivery_request),
            "visibility": visibility,
            "in_search": _in_search(delivery_request)
            if visibility["hidden"] or delivery_request.status == _S.OPEN else "",
            "ask": ask,
            "approval": _approval(
                request, delivery_request, review_payment, form=approval_form
            ),
            "is_own_review_target": is_own_review_target,
            "review_payment": review_payment,
            "next_review_url": _next_review(request, delivery_request),
            "products": _products(delivery_request),
            "relationships": relationships,
            "carriers": relationships["deliveries"] + relationships["requests"],
            "finance": finance,
            "money_rows": _money_rows(finance),
            "linked": _linked(request, delivery_request, relationships["deliveries"]),
            "next": _next_block(
                delivery_request, relationships["deliveries"], deadline_passed, auto_refund_at
            ),
            "queue_url": _request_url(request, "admin_console:requests"),
        },
    )


@capability_required("view_requests")
def request_detail(request, pk: int):
    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    return _render_request_detail(request, delivery_request)


@require_POST
def request_approval(request, pk: int):
    """`manage_requests` only, POST only; `decide_approval` re-checks the rules."""

    delivery_request = get_object_or_404(_request_queryset(), pk=pk)
    back = _request_url(request, "admin_console:request-detail", delivery_request.pk)
    decision = request.POST.get("decision", "")
    form = RequestApprovalForm(request.POST)
    if decision not in ("approve", "reject"):
        messages.error(request, "Choose approve or reject.")
        return _render_request_detail(request, delivery_request, approval_form=form)
    if not form.is_valid():
        return _render_request_detail(request, delivery_request, approval_form=form)
    approving = decision == "approve"
    try:
        decide_approval(
            actor=request.user,
            request_id=delivery_request.pk,
            approve=approving,
            reason=form.cleaned_data["reason"],
        )
    except RequestModerationError as exc:
        logger.warning("admin_console.parcel_approval_refused code=%s", exc.code)
        messages.error(request, str(exc))
        delivery_request = get_object_or_404(_request_queryset(), pk=pk)
        return _render_request_detail(request, delivery_request, approval_form=form)
    request.session["parcel_review_completed"] = delivery_request.pk
    messages.success(
        request,
        "The request is approved and published to matching."
        if approving
        else "The request is rejected and a full refund of the posting payment "
        "to the original payment source has started.",
    )
    return redirect(back)


_PROOF_MIME_TYPES = ("image/jpeg", "image/png", "application/pdf")
_PHOTO_MIME_TYPES = ("image/jpeg", "image/png", "image/webp")
_MISSING_OBJECT_CODES = frozenset({"NoSuchKey", "404", "NotFound"})
_MEDIA_FILENAMES = {
    "application/pdf": ("attachment", "pdf"),
    "image/jpeg": ("inline", "jpg"),
    "image/png": ("inline", "png"),
    "image/webp": ("inline", "webp"),
}


def _proof_review_allowed(actor, delivery_request, proof, *, lock: bool = False) -> bool:
    """The fresh rule for showing one product proof on a paid request."""

    from apps.finance.models import PaymentOrder

    if (
        not actor.is_active
        or not has_admin_permission(actor, "manage_requests")
        or _is_own_approval_party(actor.pk, delivery_request)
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


def _photo_review_allowed(actor, delivery_request, media, *, lock: bool = False) -> bool:
    """Staff viewing one item photo; pending parcels stay restricted to reviewers."""

    del lock
    if (
        not actor.is_active
        or media.parcel_id != delivery_request.pk
        or media.purpose != ParcelMedia.Purpose.ITEM_PHOTO
        or media.content_type not in _PHOTO_MIME_TYPES
    ):
        return False
    if delivery_request.status == DeliveryRequest.Status.PENDING_APPROVAL:
        return has_admin_permission(
            actor, "manage_requests"
        ) and not _is_own_approval_party(actor.pk, delivery_request)
    return has_admin_permission(actor, "view_requests")


def _serve_stored_media(
    request,
    request_id,
    *,
    fetch_record,
    fetch_locked,
    allowed,
    audit: dict,
    default_store: str,
    mime_attr: str,
    filename_stem: str,
    same_owner: bool = False,
):
    """Serve one private proof or parcel photo with lock-free read and fresh audit."""

    from django.contrib.auth import get_user_model
    from django.db import transaction
    from django.http import HttpResponse

    from apps.admin_panel.services import record_admin_action
    from apps.core.financial_locks import lock_request_graph
    from apps.core.storage import store_for_bucket
    from apps.parcels.proofs import MAX_UPLOAD_BYTES

    User = get_user_model()
    actor = User.objects.filter(pk=request.user.pk).first()
    delivery_request = DeliveryRequest.objects.filter(pk=request_id).first()
    record = (
        fetch_record(delivery_request)
        if delivery_request is not None
        else None
    )
    if (
        actor is None
        or delivery_request is None
        or record is None
        or not allowed(actor, delivery_request, record)
    ):
        raise Http404
    try:
        body = store_for_bucket(record.bucket, default=default_store).get(
            record.object_key
        )
    except Exception as exc:
        details = getattr(exc, "response", None) or {}
        error_code = str(details.get("Error", {}).get("Code") or "")
        if isinstance(exc, FileNotFoundError) or error_code in _MISSING_OBJECT_CODES:
            raise Http404 from None
        logger.error(
            "admin_console.media_storage_unavailable kind=%s error_type=%s code=%s",
            filename_stem,
            type(exc).__name__,
            error_code,
        )
        return HttpResponse(
            "This file is temporarily unavailable. Try again in a moment.",
            content_type="text/plain; charset=utf-8",
            status=503,
            headers={"Cache-Control": "private, no-store"},
        )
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
        locked_record = fetch_locked(locked_request, record)
        if (
            actor is None
            or locked_record is None
            or (same_owner and locked_record.owner_id != locked_request.sender_id)
            or locked_record.bucket != record.bucket
            or locked_record.object_key != record.object_key
            or getattr(locked_record, mime_attr) != getattr(record, mime_attr)
            or not allowed(actor, locked_request, locked_record, lock=True)
        ):
            raise Http404
        record_admin_action(actor=actor, target=locked_record, **audit)
        mime = getattr(locked_record, mime_attr)
    disposition_kind, ext = _MEDIA_FILENAMES[mime]
    response = HttpResponse(body, content_type=mime)
    response["Cache-Control"] = "private, no-store"
    response["Content-Security-Policy"] = "sandbox"
    response["X-Content-Type-Options"] = "nosniff"
    response["Content-Disposition"] = (
        f'{disposition_kind}; filename="{filename_stem}.{ext}"'
    )
    response["Referrer-Policy"] = "no-referrer"
    return response


def _serve_proof(request, request_id, line_index: int, *, allowed, audit: dict):
    """One private product proof, under the calling view's rule and audit details."""

    from apps.parcels.models import ParcelProof
    from apps.parcels.products import MAX_PRODUCTS

    if line_index >= MAX_PRODUCTS:
        raise Http404
    return _serve_stored_media(
        request,
        request_id,
        fetch_record=lambda req: ParcelProof.objects.filter(
            parcel_id=req.pk, line_index=line_index
        ).first(),
        fetch_locked=lambda locked_req, proof: ParcelProof.objects.select_for_update(
            no_key=True
        )
        .filter(pk=proof.pk, parcel_id=locked_req.pk, line_index=line_index)
        .first(),
        allowed=allowed,
        audit=audit,
        default_store="proof",
        mime_attr="mime_type",
        filename_stem="proof",
        same_owner=True,
    )


@require_POST
@sensitive_variables()
def request_proof(request, pk: int, line_index: int):
    """`manage_requests` only, POST only: one private proof of a paid request."""

    return _serve_proof(
        request,
        pk,
        line_index,
        allowed=_proof_review_allowed,
        audit={"action": "request.proof_viewed"},
    )


@require_POST
@sensitive_variables()
def request_photo(request, pk: int, media_id: int):
    """`view_requests` at URL, POST only; pending parcels also check `manage_requests`."""

    return _serve_stored_media(
        request,
        pk,
        fetch_record=lambda req: ParcelMedia.objects.filter(
            pk=media_id, parcel_id=req.pk, purpose=ParcelMedia.Purpose.ITEM_PHOTO
        ).first(),
        fetch_locked=lambda locked_req, media: ParcelMedia.objects.select_for_update(
            no_key=True
        )
        .filter(
            pk=media.pk,
            parcel_id=locked_req.pk,
            purpose=ParcelMedia.Purpose.ITEM_PHOTO,
        )
        .first(),
        allowed=_photo_review_allowed,
        audit={"action": "request.photo_viewed"},
        default_store="parcel",
        mime_attr="content_type",
        filename_stem="photo",
    )


def _may_open_dispute_proofs(actor, dispute, parcel) -> bool:
    """Staff who can handle a dispute, never their own case, only while it is open."""

    deal = dispute.deal
    return (
        deal.delivery_request_id == parcel.pk
        and has_admin_permission(actor, "view_disputes")
        and (
            has_admin_permission(actor, "manage_disputes")
            or has_admin_permission(actor, "resolve_disputes")
        )
        and actor.pk not in (deal.sender_id, deal.traveler_id, parcel.sender_id)
        and dispute.status in Dispute.ACTIVE_STATUSES
    )


def _dispute_proof_allowed(
    actor, delivery_request, proof, *, dispute_id: int, lock: bool = False
) -> bool:
    """The fresh rule for showing one product proof of a disputed parcel."""

    disputes = Dispute.objects.filter(pk=dispute_id)
    if lock:
        # Taken after the request row, as `lock_deal_lifecycle` does, so no deadlock.
        disputes = disputes.select_for_update(no_key=True)
    dispute = disputes.first()
    return (
        dispute is not None
        and _may_open_dispute_proofs(actor, dispute, delivery_request)
        and proof.parcel_id == delivery_request.pk
        and proof.line_index is not None
        and proof.owner_id == delivery_request.sender_id
        and proof.mime_type in _PROOF_MIME_TYPES
    )


def dispute_proof_lines(actor, dispute) -> list[dict]:
    """The disputed parcel's product lines whose proof this viewer may open."""

    from apps.parcels.models import ParcelProof

    parcel = dispute.deal.delivery_request
    if not _may_open_dispute_proofs(actor, dispute, parcel):
        return []
    indexes = set(
        ParcelProof.objects.filter(
            parcel_id=parcel.pk,
            owner_id=parcel.sender_id,
            line_index__isnull=False,
            mime_type__in=_PROOF_MIME_TYPES,
        ).values_list("line_index", flat=True)
    )
    return [line for line in _products(parcel) if line["index"] in indexes]


@require_POST
@sensitive_variables()
def dispute_proof(request, pk: int, line_index: int):
    """`view_disputes` at the URL, POST only: one private proof in an open dispute."""

    request_id = (
        Dispute.objects.filter(pk=pk)
        .values_list("deal__delivery_request_id", flat=True)
        .first()
    )
    return _serve_proof(
        request,
        request_id,
        line_index,
        allowed=partial(_dispute_proof_allowed, dispute_id=pk),
        audit={
            "action": "dispute.proof_viewed",
            "reason": "Review dispute evidence",
            "metadata": {"dispute_id": pk, "line_index": line_index},
        },
    )


def request_visibility(request, pk: int, action: str):
    """`manage_requests` only; the guard is on the URL, the domain re-checks it."""

    from .console_views import _operation_error

    if action not in ("hide", "show"):
        raise Http404
    # The question is asked over the parcel's page, which is `view_requests` to read.
    if not has_admin_permission(request.user, "view_requests"):
        raise PermissionDenied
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
                "The parcel request is hidden and out of discovery."
                if hiding
                else "The parcel request can be found in discovery again.",
            )
            return redirect(back)
    ask = {
        "title": f"{'Hide' if hiding else 'Show'} this parcel?",
        "text": (
            "It disappears from search at once and cannot receive new requests to carry, "
            "interest or matches. Its state and payments stay the same. Paid deliveries "
            "are not affected."
            if hiding
            else "It can be found in search again from the next search."
        ),
        "form": form,
        "submit": "Hide the parcel" if hiding else "Show it again",
        "danger": hiding,
        "cancel_url": back,
    }
    return _render_request_detail(
        request, get_object_or_404(_request_queryset(), pk=pk), ask=ask
    )
