"""The payout page for every payout that is not sent by hand from a frozen instruction.

That is the Stripe rail, and the old record made before accounts and rates were fixed
at payment. The manual page is `console_manual_payout.py`. Everything here is
presentation: who may act is decided by the view, and again by each command.
"""

from __future__ import annotations

from django.urls import reverse

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import day_label, parcel_icon, when
from apps.disputes.models import Dispute
from apps.finance.models import StripeDisbursement
from apps.parcels import tracking
from apps.parcels.projection import parcel_title

from .console_manual_presenter import (
    EVENT_LABELS,
    HOLD_REASONS,
    SETTLEMENT_BASES,
    TAG_LOOKS,
    _humanize,
    _person,
    state_of,
)
from .console_presenters import request_route_nodes
from .console_records import next_step, person_item, record_item
from .permissions import has_admin_permission

HOLD_KINDS = {
    "dispute": "A dispute",
    "provider_dispute": "A card dispute at the payment provider",
    "fraud": "The traveler's account is banned",
    "refund": "A refund",
    "compliance": "A Finance review",
    "treasury": "A treasury hold",
    "manual": "A Finance hold",
}

OPERATIONS = {
    "account_create": "Stripe account opened",
    "transfer_create": "Move to the Stripe account",
    "bank_payout_create": "Bank transfer",
    "transfer_reverse": "Move taken back",
    "bank_payout_cancel": "Bank transfer cancelled",
}


def _words(panel: dict) -> dict:
    """The Stripe panel with its codes said in words; the codes stay under Technical details."""

    status = _humanize(panel["account_status"] or "unknown")
    if panel["account_status_reason"]:
        status = f"{status} · {_humanize(panel['account_status_reason'])}"
    schedule = panel["account_schedule"] or "unknown"
    failure = lambda row: _humanize(row["failure_code"]) if row["failure_code"] else ""  # noqa: E731
    return {
        **panel,
        "state_words": status,
        "schedule_words": "When Wassla asks" if schedule == "manual" else _humanize(schedule),
        "allocations": [
            {**row, "source": f"{_humanize(row['source_order'])} payment"}
            for row in panel["allocations"]
        ],
        "operations": [
            {**row, "title": OPERATIONS.get(row["kind"], _humanize(row["kind"])), "failure": failure(row)}
            for row in panel["operations"]
        ],
        "disbursements": [{**row, "failure": failure(row)} for row in panel["disbursements"]],
    }


def _progress(payout, panel, state) -> list[dict]:
    """The Stripe payout's five moments, each read from what the server recorded."""

    deal = payout.deal
    paid = payout.status == "paid"
    confirmed = deal.delivery_confirmed_at
    released = payout.eligible_at if payout.status not in ("not_eligible", "frozen") else None
    moved = [
        row for row in panel["operations"]
        if row["kind"] == "transfer_create" and row["status"] in ("accepted", "reconciled")
    ]
    # A bank transfer that came back is not sent: its money is at the connected account again.
    sent = [
        row for row in panel["disbursements"]
        if row["submitted_at"] and row["status"] not in StripeDisbursement.RECOVERED_STATUSES
    ]
    due = f"Due {when(deal.protection_ends_at)}" if deal.protection_ends_at else ""
    steps = [
        ("Delivery", bool(confirmed) or payout.eligibility_basis in SETTLEMENT_BASES,
         when(confirmed) if confirmed else ""),
        ("Release", bool(released), when(released) if released else due),
        ("Stripe account", bool(moved), ""),
        ("Bank", bool(sent), when(sent[-1]["submitted_at"]) if sent else ""),
        ("Paid", paid, when(payout.paid_at) if payout.paid_at else ""),
    ]
    stopped = state["label"] == "On hold" or payout.status in (
        "blocked", "frozen", "failed", "cancelled"
    )
    rows, current = [], not paid
    for name, done, line in steps:
        if done or paid:
            rows.append({"name": name, "state": "done", "line": line})
        elif current:
            current = False
            rows.append({
                "name": name,
                "state": "stuck" if stopped else "now",
                "line": state["label"] if stopped else line,
            })
        else:
            rows.append({"name": name, "state": "", "line": line})
    return rows


def payout_page(request, payout, panel, releasable) -> dict:
    """What `console/payout_detail.html` shows around the view's own forms."""

    deal = payout.deal
    parcel = deal.delivery_request
    name = _person(payout.traveler)
    holds = [
        {
            **hold,
            "title": HOLD_KINDS.get(hold["kind"], _humanize(hold["kind"])),
            "why": HOLD_REASONS.get(hold["reason"], _humanize(hold["reason"])),
            "releasable": hold["id"] in (releasable or ()),
        }
        for hold in (panel["holds"] if panel else ())
    ]
    state = state_of(payout, holds=holds)
    tone, icon = TAG_LOOKS.get(payout.status, ("", "clock"))
    if state["label"] == "On hold":
        tone, icon = "needs", "pause"
    elif panel and payout.status == "eligible":
        # Stripe sends it by itself: nobody here has to act.
        tone, icon = "on", "clock"

    events = (
        panel["events"]
        if panel
        else [
            {
                "sequence": event.sequence,
                "previous_state": event.previous_state,
                "new_state": event.new_state,
                "reason": event.reason_code,
                "occurred_at": event.occurred_at,
            }
            for event in payout.events.order_by("-sequence")[:30]
        ]
    )
    log = []
    for event in events:
        title, text = EVENT_LABELS.get(event["reason"], (_humanize(event["reason"]), ""))
        log.append({"at": event["occurred_at"], "title": title, "text": text})

    dispute = (
        deal.disputes.filter(status__in=Dispute.ACTIVE_STATUSES).order_by("-pk").first()
        if payout.status == "frozen"
        else None
    )
    confirmed = deal.delivery_confirmed_at
    title = parcel_title(parcel)
    linked = [
        person_item(request, payout.traveler, "Traveler", "payouts"),
        record_item(
            request, "view_deals", parcel_icon(parcel), "Delivery",
            f"{title}, received {day_label(confirmed)}" if confirmed else title,
            "deal-detail", deal.pk,
        ),
        record_item(request, "view_requests", "box", "Parcel", title, "request-detail", parcel.pk),
    ]
    step = None
    if dispute:
        linked.append(record_item(
            request, "view_disputes", "scales", "Dispute", dispute.get_status_display(),
            "dispute-detail", dispute.pk,
        ))
        buttons = (
            (("Open the dispute", reverse("admin_console:dispute-detail", args=(dispute.pk,))),)
            if has_admin_permission(request.user, "view_disputes")
            else ()
        )
        step = next_step(
            "scales", "Decide the dispute first", "Until then nothing can be sent.",
            *buttons, waiting=not buttons,
        )

    amount = format_eur(payout.amount_eur_cents)
    return {
        "title": f"{amount} to {name}",
        "amount": amount,
        "name": name,
        "first": name.split()[0] if name else "",
        "tracking_number": tracking.for_deal(deal),
        "parcel_title": title,
        "route_nodes": request_route_nodes(parcel),
        "tag": {"label": state["label"], "tone": tone, "icon": icon},
        "progress": _progress(payout, panel, state) if panel else None,
        "holds": holds,
        "log": log,
        "events": events,
        "stripe": _words(panel) if panel else None,
        "linked": linked,
        "next": step,
    }
