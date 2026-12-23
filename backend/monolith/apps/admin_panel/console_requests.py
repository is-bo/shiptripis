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
from types import SimpleNamespace

from django import forms
from django.contrib import messages
from django.db.models import Case, CharField, F, OuterRef, Q, Subquery, Value, When
from django.db.models.functions import Cast
from django.http import Http404
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.debug import sensitive_variables
from django.views.decorators.http import require_POST

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import CATEGORY_ICONS, day_label, parcel_icon, route, st
from apps.disputes.models import Dispute
from apps.parcels import tracking
from apps.parcels.approval import decide_approval
from apps.parcels.models import DeliveryRequest, ParcelMedia
from apps.parcels.moderation import PERMISSION as REQUEST_HIDE_PERMISSION
from apps.parcels.moderation import RequestModerationError, set_request_hidden

from .console_forms import ConsoleForm
from .console_presenters import (
    age_label,
    build_table,
    lead_cell,
    parcel_summary,
    request_route,
    request_route_nodes,
    status_cell,
    text_cell,
)
from .console_records import item as linked_row
from .console_records import person_item
from .console_views import capability_required
from .people_links import display_name
from .permissions import has_admin_permission
from .utils import admin_url

logger = logging.getLogger(__name__)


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
        return {
            "state": record.get_status_display(),
            "traveler": record.traveler,
            "trip_url": reverse("admin_console:journey-detail", args=(record.journey_id,))
            if may_trip else None,
            "trip_id": record.journey_id,
            "deal_url": reverse("admin_console:deal-detail", args=(deal.pk,))
            if may_deal and deal else None,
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
            "state": order.get_status_display(),
            "amount": order.amount_eur_cents,
            "increment": boost_increase(terms) if is_boost else None,
            "fee": terms.get("platform_fee_eur_cents") if is_boost else None,
            "attempts": [{
                "state": attempt.get_status_display(),
                "url": reverse("admin_console:payment-detail", args=(attempt.pk,)),
            } for attempt in order.attempts.all()]
            if may_attempt else [],
            "refunds": [{
                "amount": refund.amount_eur_cents, "state": refund.get_status_display(),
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


def _is_own_approval_party(actor_id, parcel) -> bool:
    return actor_id in (parcel.sender_id, parcel.target_traveler_id)


def _categories(parcels) -> dict:
    """The catalogue rows the declared products of these parcels name."""
    from apps.parcels.models import ParcelCategory

    keys = {
        key
        for parcel in parcels
        for product in parcel.products or []
        if isinstance(product, dict)
        for key in (product.get("category"), product.get("subcategory"))
        if isinstance(key, str)
    }
    return {row.key: row for row in ParcelCategory.objects.filter(key__in=keys)}


def _needs_approval(product: dict, categories: dict) -> bool:
    from apps.parcels.catalogue import effective_approval

    root_key, child_key = product.get("category"), product.get("subcategory")
    root = categories.get(root_key) if isinstance(root_key, str) else None
    child = categories.get(child_key) if isinstance(child_key, str) else None
    return bool(
        root
        and (child is None or child.parent_id == root.pk)
        and effective_approval(root, child)
    )


def _said_when(value) -> str:
    """"today at 04:10" or "18 Dec at 09:30", for the middle of a sentence."""
    day = day_label(value)
    if day in ("Today", "Yesterday"):
        day = day.lower()
    return f"{day} at {timezone.localtime(value):%H:%M}"


def _approval(request, delivery_request, payment, *, form=None) -> dict | None:
    from apps.admin_panel.models import AdminAuditLog
    from apps.parcels.approval import live_requirements
    from apps.parcels.models import ParcelProof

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
    categories = _categories([delivery_request])
    viewed = dict(
        AdminAuditLog.objects.filter(
            actor=request.user,
            action="request.proof_viewed",
            target_type="parcels.parcelproof",
            target_id__in=[str(p.pk) for p in proofs.values()],
        ).order_by("created_at").values_list("target_id", "created_at")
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
        opened_at = viewed.get(str(proof.pk)) if proof is not None else None
        products.append(
            {
                "category": labels.get("en") or item.get("category") or "—",
                "other_names": [
                    (code, labels[code]) for code in ("fr", "ar") if labels.get(code)
                ],
                "icon": CATEGORY_ICONS.get(str(item.get("subcategory")))
                or CATEGORY_ICONS.get(str(item.get("category")), "box"),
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
                "approval_required": _needs_approval(item, categories),
                "proof_viewed": opened_at is not None,
                "opened_said": f"Opened by you {_said_when(opened_at)}" if opened_at else "",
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


def _approval_search(request, rows):
    """The search and sender of the approval list's address, applied to ``rows``."""
    from . import tracking_search
    from .console_views import REQUEST_QUEUE_QUERY, _search

    rows = _search(
        rows,
        request,
        ("title", "sender__email", "sender__full_name"),
        tracking_paths=tracking_search.REQUEST,
    )
    user_id = request.GET.get("user_id", "")
    if REQUEST_QUEUE_QUERY["user_id"](user_id):
        rows = rows.filter(sender_id=user_id)
    return rows


def _next_review(request, parcel):
    """Find another eligible item in the same filtered approval queue after a decision."""
    from . import worklist

    if (
        request.session.get("parcel_review_completed") != parcel.pk
        or not has_admin_permission(request.user, "manage_requests")
        or _is_own_approval_party(request.user.pk, parcel)
        or request.GET.get("status", "")
        not in ("", DeliveryRequest.Status.PENDING_APPROVAL)
    ):
        return None
    rows = worklist.rows("parcel_approvals", request.user).exclude(pk=parcel.pk)
    next_id = _approval_search(request, rows).values_list("pk", flat=True).first()
    return (
        _request_url(request, "admin_console:request-detail", next_id)
        if next_id
        else None
    )


_APPROVAL_ACTIONS = ("request.approval_approved", "request.approval_rejected")


def _posting_orders(parcel_ids) -> dict:
    """The posting payment of each parcel, the one `_review_payment` reads."""
    from apps.finance.models import PaymentOrder

    orders = (
        PaymentOrder.objects.filter(
            delivery_request_id__in=parcel_ids,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .prefetch_related("refunds")
        .order_by("pk")
    )
    return {order.delivery_request_id: order for order in orders}


def _payment_words(order, waiting: bool) -> str:
    """Where the sender's money is, in words."""
    from apps.finance.models import PaymentOrder, PaymentRefund

    if order is None:
        return ""
    if any(refund.status == PaymentRefund.Status.FAILED for refund in order.refunds.all()):
        return "Refund failed"
    if order.status == PaymentOrder.Status.PAID:
        return "Held by Wassla" if waiting else "Paid"
    if order.status == PaymentOrder.Status.REFUNDED:
        return "Given back in full"
    return order.get_status_display()


def parcel_approvals(request):
    """``requests?status=pending_approval``: paid parcels that wait, then the decisions.

    `delivery_requests` has already required `manage_requests`. Own parcels are
    left out, as in the work list.
    """
    from apps.admin_panel.models import AdminAuditLog
    from apps.finance.models import PaymentOrder
    from apps.parcels.approval import live_requirements
    from apps.parcels.models import ParcelProof

    from .console_views import REQUEST_QUEUE_QUERY, _page, _person_link, _table

    pending = DeliveryRequest.Status.PENDING_APPROVAL
    paid = PaymentOrder.objects.filter(
        delivery_request=OuterRef("pk"),
        purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        status=PaymentOrder.Status.PAID,
        paid_at__isnull=False,
    )
    decisions = AdminAuditLog.objects.filter(
        action__in=_APPROVAL_ACTIONS,
        target_id=Cast(OuterRef("pk"), output_field=CharField()),
    ).order_by("-created_at")
    queryset = (
        _request_queryset()
        .exclude(sender=request.user)
        .exclude(target_traveler=request.user)
        .annotate(
            paid_at=Subquery(paid.values("paid_at")[:1]),
            decided_at=Subquery(decisions.values("created_at")[:1]),
        )
        .filter(
            Q(status=pending, requires_approval=True, paid_at__isnull=False)
            | Q(decided_at__isnull=False)
        )
        # What waits comes first, oldest payment first; then the latest decisions.
        .order_by(
            Case(When(status=pending, then=Value(0)), default=Value(1)),
            Case(When(status=pending, then=F("paid_at"))),
            F("decided_at").desc(nulls_last=True),
            "pk",
        )
    )
    page_obj = _page(request, _approval_search(request, queryset))
    parcels = list(page_obj.object_list)
    ids = [parcel.pk for parcel in parcels]

    # One read each for the whole page: never one per row.
    categories = _categories(parcels)
    lines = [
        (parcel.pk, index, product)
        for parcel in parcels
        for index, product in enumerate(parcel.products or [])
    ]
    required_lines, _ = live_requirements(
        SimpleNamespace(requires_approval=False, products=[line[2] for line in lines])
    )
    required = {lines[position][:2] for position in required_lines}
    owners = {parcel.pk: parcel.sender_id for parcel in parcels}
    attached = {
        (parcel_id, index)
        for parcel_id, index, owner_id in ParcelProof.objects.filter(
            parcel_id__in=ids, line_index__isnull=False
        ).values_list("parcel_id", "line_index", "owner_id")
        if owner_id == owners[parcel_id]
    }
    orders = _posting_orders(ids)
    decided = {
        entry.target_id: entry
        for entry in AdminAuditLog.objects.filter(
            action__in=_APPROVAL_ACTIONS, target_id__in=[str(pk) for pk in ids]
        ).select_related("actor").order_by("created_at")
    }
    may_amounts = has_admin_permission(request.user, "view_payment_orders")
    may_names = has_admin_permission(request.user, "view_audit_log")
    columns = (
        "Parcel",
        "Sender and route",
        "Needs approval",
        "Sender paid" if may_amounts else "Payment",
        "State",
    )

    def needs_cell(parcel, waiting):
        products = [(i, p) for i, p in enumerate(parcel.products or []) if isinstance(p, dict)]
        # The stored flag can outlive the catalogue: then name everything declared.
        flagged = [p for _, p in products if _needs_approval(p, categories)]
        names = []
        for product in flagged or [p for _, p in products]:
            name = (product.get("category_labels") or {}).get("en") or product.get("category")
            child = (product.get("subcategory_labels") or {}).get("en") or product.get(
                "subcategory"
            )
            if name and child:
                name = f"{name}, {child[:1].lower()}{child[1:]}"
            if name and name not in names:
                names.append(name)
        sent = any((parcel.pk, i) in attached for i, _ in products)
        missing = any(
            (parcel.pk, i) in required and (parcel.pk, i) not in attached for i, _ in products
        )
        if waiting:
            words = st("Proof missing", "needs") if missing else (
                st("Proof sent", "ok") if sent else ""
            )
        else:
            # Retention deletes old proofs, so their absence says nothing here.
            approved = decided[str(parcel.pk)].action == "request.approval_approved"
            words = ("Proof seen" if approved else "Proof sent") if sent else ""
        return text_cell("; ".join(names), words)

    def state_cell(parcel, waiting):
        if waiting:
            cell = status_cell(
                "", f"Waiting {age_label(parcel.paid_at)}", f"Paid {_said_when(parcel.paid_at)}"
            )
            return {**cell, "tone": "", "icon": "clock"}
        entry = decided[str(parcel.pk)]
        approved = entry.action == "request.approval_approved"
        said = day_label(entry.created_at)
        if may_names:
            said = f"{said}, {display_name(entry.actor)}"
        return status_cell(
            "approved" if approved else "rejected", "Approved" if approved else "Rejected", said
        )

    def row(parcel):
        waiting = parcel.status == pending
        order = orders.get(parcel.pk)
        words = _payment_words(order, waiting)
        return {"cells": (
            lead_cell(
                parcel.title or "Delivery request",
                tracking.for_request(parcel),
                href=admin_url(
                    request, "admin_console:request-detail",
                    route_kwargs={"pk": parcel.pk}, preserve_query=REQUEST_QUEUE_QUERY,
                ),
                icon=parcel_icon(parcel),
            ),
            text_cell(
                display_name(parcel.sender),
                route(request_route_nodes(parcel)),
                href=_person_link(request, parcel.sender),
            ),
            needs_cell(parcel, waiting),
            text_cell(format_eur(order.amount_eur_cents), words, kind="money")
            if may_amounts and order else text_cell(words),
            state_cell(parcel, waiting),
        )}

    waiting = [row(parcel) for parcel in parcels if parcel.status == pending]
    done = [row(parcel) for parcel in parcels if parcel.status != pending]
    sections = []
    if waiting or page_obj.number == 1:
        sections.append({
            "heading": "Waiting",
            "note": "A rejected parcel is refunded in full" if waiting else "",
            "table": build_table(columns, waiting),
            "empty_title": "No paid parcels awaiting approval",
            "empty_text": "No paid request you may decide is waiting for approval.",
        })
    if done:
        sections.append({"heading": "Decided", "table": build_table(columns, done)})
    sections[-1]["pager"] = True
    return _table(
        request,
        title="Parcel approvals",
        description=(
            "Paid parcels stay hidden from travelers until you approve them. "
            "Your own parcels go to a colleague."
        ),
        columns=columns,
        rows=[],
        page_obj=page_obj,
        empty_title="",
        empty_text="",
        search_placeholder="Tracking number, parcel or sender",
        kept=("status", "user_id"),
        template="admin/console/queue.html",
        context={"list_css": "care-list five even", "sections": sections},
    )


def _approval_place(request, parcel):
    """Where this parcel stands in what the reviewer may decide, and the next one."""
    from . import worklist

    rows = _approval_search(request, worklist.rows("parcel_approvals", request.user))
    ids = list(dict.fromkeys(rows.values_list("pk", flat=True)))
    place = None
    next_id = ids[0] if ids else None
    if parcel.pk in ids:
        index = ids.index(parcel.pk)
        place = {"position": index + 1, "total": len(ids)}
        next_id = ids[(index + 1) % len(ids)] if len(ids) > 1 else None
    url = _request_url(request, "admin_console:request-detail", next_id) if next_id else ""
    return place, url


def _posting_price(request, parcel) -> dict | None:
    """What the sender paid to post, for staff who may read payment amounts."""
    if not has_admin_permission(request.user, "view_payment_orders"):
        return None
    order = _posting_orders([parcel.pk]).get(parcel.pk)
    if order is None:
        return None
    frozen = (order.terms_snapshot or {}).get("posting_price") or {}
    economics = frozen.get("economics") or {}
    reward = economics.get("traveler_reward_minor")
    fee = economics.get("platform_fee_minor")
    adds_up = (
        isinstance(reward, int) and isinstance(fee, int)
        and reward + fee == order.amount_eur_cents
    )
    return {
        "amount": order.amount_eur_cents,
        "split": f"{format_eur(reward)} reward, {format_eur(fee)} fee" if adds_up else "",
    }


def _payment_links(finance) -> list[dict]:
    """The attempts and refunds `_parcel_finance` lists for this role, as linked rows."""
    rows = []
    for order in (finance or {}).get("orders", ()):
        amount = format_eur(order["amount"])
        for attempt in order["attempts"]:
            rows.append(linked_row(
                "card", "Payment", f"{order['purpose']}: {amount}, {attempt['state']}",
                attempt["url"],
            ))
        if not order["attempts"]:
            rows.append(linked_row(
                "card", "Payment", f"{order['purpose']}: {amount}, {order['state']}"
            ))
        for refund in order["refunds"]:
            rows.append(linked_row(
                "refund", "Refund", f"{format_eur(refund['amount'])}, {refund['state']}",
                refund["url"],
            ))
    return rows


def _render_approval(request, parcel, approval, review_payment):
    """The parcel page while this reviewer can decide it."""
    from apps.parcels.pricing_api import _auto_refund_at

    from .console_views import _render

    place, next_url = _approval_place(request, parcel)
    finance = _parcel_finance(request, parcel)
    from_list = request.GET.get("status") == DeliveryRequest.Status.PENDING_APPROVAL
    return _render(
        request,
        "admin/console/approval.html",
        {
            "title": parcel.title or "Delivery request",
            "delivery_request": parcel,
            "tracking_number": tracking.for_request(parcel),
            "route_nodes": request_route_nodes(parcel),
            "waiting_said": f"Waiting {age_label(review_payment['paid_at'])}",
            "paid_said": _said_when(review_payment["paid_at"]),
            "approval": approval,
            "review_payment": review_payment,
            "price": _posting_price(request, parcel),
            "finance": finance,
            "visibility": _visibility(request, parcel),
            "handling_notes": (parcel.handling_notes or "").strip(),
            "photos": _parcel_photos(request, parcel),
            "linked": [person_item(request, parcel.sender, "Sender"), *_payment_links(finance)],
            "auto_refund_at": _auto_refund_at(parcel) if parcel.deadline_at else None,
            "place": place,
            "next_url": next_url,
            "next_review_url": _next_review(request, parcel),
            "queue_url": _request_url(request, "admin_console:requests"),
            "back_label": "Parcel approvals" if from_list else "Parcels",
        },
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


def _render_request_detail(request, delivery_request, *, approval_form=None):
    from .console_views import _render
    from apps.parcels.pricing_api import _auto_refund_at, _deadline_passed

    deadline_passed = _deadline_passed(delivery_request)
    review_payment = _review_payment(request, delivery_request)
    approval = _approval(request, delivery_request, review_payment, form=approval_form)
    if approval:
        return _render_approval(request, delivery_request, approval, review_payment)
    is_own_review_target = (
        delivery_request.status == DeliveryRequest.Status.PENDING_APPROVAL
        and has_admin_permission(request.user, "manage_requests")
        and _is_own_approval_party(request.user.pk, delivery_request)
    )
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
            "handling_notes": (delivery_request.handling_notes or "").strip(),
            "photos": _parcel_photos(request, delivery_request),
            "visibility": _visibility(request, delivery_request),
            "approval": approval,
            "is_own_review_target": is_own_review_target,
            "review_payment": review_payment,
            "next_review_url": _next_review(request, delivery_request),
            "products": _products(delivery_request),
            "relationships": _relationships(request, delivery_request),
            "finance": _parcel_finance(request, delivery_request),
            "deadline_passed": deadline_passed,
            "auto_refund_at": _auto_refund_at(delivery_request)
            if deadline_passed
            else None,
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
                "The parcel request is hidden and out of discovery."
                if hiding
                else "The parcel request can be found in discovery again.",
            )
            return redirect(back)
    return _render(
        request,
        "admin/console/action_form.html",
        {
            "title": f"{'Hide' if hiding else 'Show'} request {tracking.for_request(delivery_request)}",
            "description": (
                "The parcel request disappears from discovery at once and cannot receive new "
                "requests to carry, interest or matches. Its status and payments are unchanged. Funded deliveries are unaffected."
                if hiding
                else "The parcel request can be found in discovery again from the next search."
            ),
            "form": form,
            "submit_label": "Hide request" if hiding else "Show request again",
            "danger": hiding,
            "back_url": back,
        },
    )
