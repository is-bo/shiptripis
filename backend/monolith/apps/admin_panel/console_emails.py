"""The Email queue: every email Wassla must send, one email, and what staff decide.

The words inside an email are never shown. Whom it is for follows the rules of
the pages that already show that address; anyone else sees a masked one.
"""

from __future__ import annotations

from django.contrib import messages
from django.db.models import Count, Q
from django.shortcuts import get_object_or_404, redirect
from django.template.defaultfilters import pluralize
from django.urls import reverse

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import parcel_icon
from apps.finance.models import PaymentAttempt, PaymentRefund
from apps.notifications.backlog import finance_record, resend_refusal
from apps.notifications.delivery_policy import PROVIDER_PERMANENT, PROVIDER_TRANSIENT
from apps.notifications.models import OutboundMessage

from . import staff_actions
from .console_forms import EmailDecisionForm
from .console_presenters import datetime_cell, lead_cell, state_cell, text_cell
from .console_records import person_item, record_item
from .console_views import (
    _choice_tabs,
    _filter_choice,
    _page,
    _parcel_name,
    _payment_parcel,
    _render,
    _table,
    capability_required,
)
from .people_links import display_name, may_open_people
from .permissions import has_admin_permission
from .utils import parse_positive_id

Status = OutboundMessage.Status

#: A message state as staff say it: tabs and rows.
_STATES = {
    Status.PENDING: ("Waiting", "on"),
    Status.DISPATCHED: ("Sent", "ok"),
    Status.FAILED: ("Failed", "bad"),
    Status.CANCELLED: ("Cancelled", ""),
}

#: The stored, safe error in words: ``(short, what it means)``.
_WHY = {
    PROVIDER_PERMANENT: (
        "Refused",
        "The email service refused it. Most often the address does not exist or takes no "
        "mail, so trying again fails the same way.",
    ),
    PROVIDER_TRANSIENT: (
        "Service did not take it",
        "The email service did not take it at that moment. Trying again can work.",
    ),
    "email_transport_unavailable": (
        "Could not leave the server",
        "Our own sending queue did not answer. Trying again can work.",
    ),
    "Email delivery receipt was not confirmed.": (
        "No confirmation",
        "It was handed over, but nothing confirmed that it left. Trying again can work.",
    ),
    "email_context_or_capability_unavailable": (
        "No longer valid",
        "The code or the facts in it are no longer valid, so it cannot be written any more.",
    ),
    "email_notice_expired": ("Too late", "Its deadline passed before it could be sent."),
    staff_actions.EMAIL_CLOSED: ("Closed by staff", "Staff closed it. The audit log says why."),
}
_PAYMENTS = ("view_payment_attempts", "view_payment_orders")


def _why(message) -> tuple[str, str]:
    if message.last_error in _WHY:
        return _WHY[message.last_error]
    return ("", "No reason was recorded." if message.status == Status.FAILED else "")


def _masked(address: str) -> str:
    name, _, domain = address.partition("@")
    return f"{name[:1]}•••@{domain}" if domain else "Address removed"


def _address(message, user) -> str:
    """The whole address for staff whose other pages show it, else a masked one."""

    if message.recipient_user_id:
        allowed = may_open_people(user)
    else:
        # A guest payer is on the payment pages; a parcel's recipient is on none.
        allowed = message.kind in {
            OutboundMessage.Kind.GUEST_PAYMENT, OutboundMessage.Kind.REFUND_STATUS
        } and any(has_admin_permission(user, code) for code in _PAYMENTS)
    return message.to_email if allowed and message.to_email else _masked(message.to_email)


def _may_decide(user) -> bool:
    return any(has_admin_permission(user, code) for code in staff_actions.EMAIL_DECIDERS)


def _about(request, message) -> list[dict]:
    """The records it is about, only those this operator can open."""

    _label, records = finance_record(message)
    record = records.first() if records is not None else None
    deal, order, rows = message.deal, None, []
    if isinstance(record, PaymentRefund):
        rows.append(record_item(
            request, ("issue_refunds", "settle_manual_refunds"), "refund", "Refund",
            f"{format_eur(record.amount_eur_cents)}, {record.get_status_display().lower()}",
            "refund-detail", record.pk,
        ))
        record = record.attempt
    if isinstance(record, PaymentAttempt):
        order = record.order
        rows.append(record_item(
            request, _PAYMENTS, "card", "Payment",
            f"{format_eur(record.amount_eur_cents)}, {record.get_status_display().lower()}",
            "payment-detail", record.pk,
        ))
    elif record is not None:
        deal = deal or record.deal
        rows.append(record_item(
            request, "view_payouts", "payout", "Payout",
            record.get_status_display(), "payout-detail", record.pk,
        ))
    deal = deal or (order.deal if order else None)
    parcel = _payment_parcel(order) if order else (deal.delivery_request if deal else None)
    if parcel:
        rows.append(record_item(
            request, "view_requests", parcel_icon(parcel), _parcel_name(parcel) or "Parcel",
            f"Parcel {parcel.tracking_number}", "request-detail", parcel.pk,
        ))
    if deal:
        rows.append(record_item(
            request, "view_deals", "box", f"Delivery {deal.pk}",
            deal.get_status_display(), "deal-detail", deal.pk,
        ))
    return [row for row in rows if row["url"]]


@capability_required("view_provider_health")
def email_queue(request):
    queryset = _filter_choice(
        OutboundMessage.objects.select_related("recipient_user").order_by("-created_at"), request
    )
    query = request.GET.get("q", "").strip()[:200]
    if query:
        condition = Q(key__icontains=query) | Q(kind__icontains=query)
        if (message_id := parse_positive_id(query)) is not None:
            condition |= Q(pk=message_id)
        queryset = queryset.filter(condition)
    page_obj = _page(request, queryset)
    counts = dict(OutboundMessage.objects.values_list("status").annotate(total=Count("pk")))
    may_decide = request.GET.get("status") == Status.FAILED and _may_decide(request.user)
    rows = []
    for message in page_obj.object_list:
        kind = message.get_kind_display()
        lead = lead_cell(
            kind,
            f"Message {message.pk}",
            href=reverse("admin_console:email-detail", args=(message.pk,)),
            icon="mail",
            aria_label=f"{kind}, message {message.pk}",
        )
        if may_decide:
            lead |= {
                "select": message.pk,
                "select_name": "message_ids",
                "select_label": "message",
                "select_form": "decide-emails",
            }
        rows.append({
            "cells": (
                lead,
                text_cell(_address(message, request.user)),
                state_cell(*_STATES[message.status], _why(message)[0]),
                {**text_cell(f"{message.attempts} of {message.max_attempts}"), "css": "k"},
                {
                    **datetime_cell(message.next_attempt_at),
                    "css": "k" if message.next_attempt_at else "x",
                },
                {**datetime_cell(message.created_at), "css": "k"},
            )
        })
    return _table(
        request,
        template="admin/console/email_queue.html",
        context={"form": EmailDecisionForm() if may_decide else None},
        title="Email queue",
        description="Every email Wassla must send. The words inside are never shown.",
        columns=("Email", "For", "State", "Tries", "Next try", "Asked for"),
        rows=rows,
        page_obj=page_obj,
        tabs=_choice_tabs(request, "status", [
            ("", "All", sum(counts.values())),
            *(
                (state, label, counts.get(state, 0))
                for state, (label, _tone) in _STATES.items()
            ),
        ]),
        kept=("status",),
        empty_title="No email in this state",
        empty_text="No email obligations match this tab or search.",
        search_placeholder="Message number or kind of email",
    )


@capability_required("view_provider_health")
def email_detail(request, pk: int):
    message = get_object_or_404(
        OutboundMessage.objects.select_related("recipient_user", "deal__delivery_request"), pk=pk
    )
    state, tone = _STATES[message.status]
    person = message.recipient_user
    failed = message.status == Status.FAILED
    return _render(
        request,
        "admin/console/email_detail.html",
        {
            "title": message.get_kind_display(),
            "message": message,
            "state": state,
            "state_tone": tone,
            "why": _why(message)[1],
            "address": _address(message, request.user),
            "account": display_name(person) if person and may_open_people(request.user) else "",
            "linked": [
                *([person_item(request, person, "Account")]
                  if person and may_open_people(request.user) else []),
                *_about(request, message),
            ],
            "resend_refusal": resend_refusal(message) if failed else "",
            "form": EmailDecisionForm() if failed and _may_decide(request.user) else None,
        },
    )


@capability_required("view_provider_health")
def email_decide(request):
    """Try again or close: the ticked emails, a whole page of them, or the one shown."""

    if request.method != "POST":
        return redirect("admin_console:email")
    form = EmailDecisionForm(request.POST)
    name = "page_ids" if request.POST.get("which") == "page" else "message_ids"
    ids = [parse_positive_id(value) for value in request.POST.getlist(name)]
    if not form.is_valid() or not ids or None in ids:
        messages.error(request, "Choose the emails, give a reason and tick the box to confirm.")
    else:
        retry = form.cleaned_data["action"] == "retry"
        try:
            count = staff_actions.decide_failed_emails(
                actor=request.user, message_ids=ids, retry=retry,
                reason=form.cleaned_data["reason"],
            )
            noun = f"{count} email{pluralize(count)}"
            messages.success(
                request,
                f"{noun} will be sent again in a few minutes." if retry else f"Closed {noun}.",
            )
        except staff_actions.StaffActionError as exc:
            messages.error(request, str(exc))
    if request.POST.get("which") == "one" and None not in ids and len(ids) == 1:
        return redirect("admin_console:email-detail", pk=ids[0])
    return redirect(f'{reverse("admin_console:email")}?status=failed')
