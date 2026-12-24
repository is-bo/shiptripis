"""What the page of one delivery shows: how far it is, what staff do next, its records."""

from __future__ import annotations

from django.http import HttpResponseRedirect
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_POST

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import parcel_icon, when
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.handover.differences import staff_photo_url
from apps.handover.models import PickupDifference
from apps.handover.services import HandoverError
from apps.problems.models import ShipmentProblem
from apps.problems.photos import STORAGE_ERRORS

from .console_presenters import build_table, journey_route_nodes, lead_cell, state_look, text_cell
from .console_records import item, next_step, person_item, record_item
from .people_links import display_name
from .permissions import has_admin_permission

_OVER = (
    Deal.Status.CANCELLED,
    Deal.Status.EXPIRED,
    Deal.Status.REFUNDED,
    Deal.Status.PARTIALLY_REFUNDED,
)


def progress(deal) -> list[dict]:
    """The five steps of a delivery. The first one not done is where it stands.

    The pickup time is always the effective one: accepted changes of the trip move it.
    """

    pickup, delivery = deal.effective_pickup_at, deal.funded_scheduled_arrival_floor_at
    pickup_line = when(pickup) if pickup else "No time agreed yet"
    late = bool(pickup and pickup < timezone.now())
    steps = [
        ("Payment", deal.funded_at, "Not paid yet", False),
        ("Traveler", deal.created_at, "", False),
        ("Pickup", deal.pickup_confirmed_at, f"Was due {pickup_line}" if late else pickup_line, late),
        ("Delivery", deal.delivery_confirmed_at,
         f"Planned after {when(delivery)}" if delivery else "After pickup", False),
        ("Payout", deal.completed_at,
         f"After {when(deal.protection_ends_at)}" if deal.protection_ends_at
         else "48 hours after delivery", False),
    ]
    rows, current = [], True
    for name, at, line, is_late in steps:
        if at:
            state, line = "done", when(at)
        elif not current:
            state = ""
        else:
            current = False
            state = "late" if is_late else "now"
            if deal.status in _OVER:
                state, line = "stuck", deal.get_status_display()
            elif name == "Payout" and deal.has_open_dispute:
                state, line = "stuck", "Frozen by the dispute"
        rows.append({"name": name, "state": state, "line": line})
    return rows


def next_action(request, deal, *, disputes, problems, no_show: bool) -> dict:
    """The one thing staff do now on this delivery, from what this role may do."""

    dispute = next((row for row in disputes if row.status in Dispute.ACTIVE_STATUSES), None)
    if dispute:
        return next_step(
            "scales", "Decide the dispute",
            f"{dispute.get_category_display()}. The payout stays frozen until staff decide.",
            ("Open the dispute", reverse("admin_console:dispute-detail", args=(dispute.pk,))),
        )
    if deal.has_open_dispute:
        return next_step("lock", "A dispute is open",
                         "The payout stays frozen until staff decide the dispute.", waiting=True)
    problem = next(
        (row for row in problems if row.status == ShipmentProblem.Status.ESCALATED), None
    )
    no_show_button = (
        ("Record a no-show", reverse("admin_console:deal-no-show", args=(deal.pk,)))
        if no_show else None
    )
    if problem:
        buttons = [("Open the problem", reverse("admin_console:problem-detail", args=(problem.pk,)))]
        if no_show_button and problem.kind in ShipmentProblem.NO_SHOW_KINDS:
            buttons.insert(0, no_show_button)
        elif no_show_button:
            buttons.append(no_show_button)
        return next_step(
            "warn", "Look at the problem",
            f"{problem.get_kind_display()}, reported by the "
            f"{problem.get_reporter_role_display().lower()} on {when(problem.created_at)}.",
            *buttons,
        )
    if no_show_button:
        return next_step(
            "person", "Did they meet?",
            f"Pickup was planned for {when(deal.effective_pickup_at)} and no code was entered. "
            "Ask both people first. If one did not come, record it.",
            no_show_button,
        )
    if deal.stage == "Closed":
        return next_step("done", "Nothing to do", f"This delivery is over: "
                         f"{deal.get_status_display().lower()}.", waiting=True)
    waiting_for = {
        "Issue": "The reported problem is with the two people, or already seen by staff.",
        "Awaiting confirmation": "The delivery is waiting for its payment to be confirmed.",
        "To collect": "The two people agree on the pickup and meet.",
        "With the traveler": "The traveler has the parcel.",
        "Delivered": "The parcel was delivered.",
    }
    return next_step("done", "Nothing to do now", waiting_for[deal.stage], waiting=True)


def pickup_differences(request, deal) -> dict:
    """The different parcels offered at pickup, for the delivery and dispute pages."""

    return {
        "pickup_differences": list(deal.pickup_differences.all()),
        "may_open_pickup_photo": request.user.pk not in (deal.sender_id, deal.traveler_id)
        and has_admin_permission(request.user, "view_evidence"),
    }


@require_POST
def pickup_photo(request, pk: int, difference_id: int):
    """`view_evidence` at the URL, POST only: the traveler's new photo, audited."""

    from .console_views import _operation_error

    get_object_or_404(PickupDifference, pk=difference_id, deal_id=pk)
    try:
        url = staff_photo_url(difference_id=difference_id, actor=request.user)
    except (HandoverError, *STORAGE_ERRORS) as exc:
        _operation_error(request, "Opening the pickup photo", exc)
        return redirect("admin_console:deal-detail", pk=pk)
    response = HttpResponseRedirect(url)
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response


def linked_records(request, deal, finance: dict) -> list[dict]:
    parcel, trip = deal.delivery_request, deal.journey
    nodes = journey_route_nodes(trip)
    rows = [
        person_item(request, deal.sender, "Sender", "deals"),
        person_item(request, deal.traveler, "Traveler", "deals"),
        record_item(
            request, "view_requests", parcel_icon(parcel), f"Parcel {parcel.pk}",
            parcel.title or parcel.get_category_display(), "request-detail", parcel.pk,
        ),
        record_item(
            request, "view_journeys", "trip", f"Trip {trip.pk}",
            f"{nodes[0]['name']} to {nodes[-1]['name']}", "journey-detail", trip.pk,
        ),
    ]
    paid = next((row for row in finance["orders"] if row["url"]), None)
    if paid:
        rows.append(item("card", "Payment", f"{paid['end']}, {paid['state'].lower()}", paid["url"]))
    if finance["payout"]:
        payout = finance["payout"]
        rows.append(
            item("wallet", "Payout", f"{payout['end']}, {payout['state'].lower()}", payout["url"])
        )
    return rows


def case_items(request, disputes, problems) -> list[dict]:
    """Disputes first, then problems; each opens for staff who may read cases."""

    return [
        *(
            record_item(
                request, "view_disputes", "scales", f"Dispute: {row.get_category_display().lower()}",
                f"Opened by the {row.get_opened_by_role_display().lower()}, {when(row.created_at)}",
                "dispute-detail", row.pk, small=str(row.public_reference),
                state=row.get_status_display(), **state_look(row.status),
            )
            for row in disputes
        ),
        *(
            record_item(
                request, "view_disputes", "warn", f"Problem: {row.get_kind_display().lower()}",
                f"Reported by the {row.get_reporter_role_display().lower()}, {when(row.created_at)}",
                "problem-detail", row.pk,
                state=row.get_status_display(), **state_look(row.status),
            )
            for row in problems
        ),
    ]


def times_table(deal, allocations) -> dict:
    """Planned, estimated, reported and confirmed: four facts that never stand for each other."""

    # `x`: a phone leaves out what is not there.
    def moment(value, secondary=""):
        return text_cell(when(value), secondary) if value else {**text_cell("None"), "css": "x"}

    def confirmed(value):
        if not value:
            return text_cell("Not yet")
        return {**text_cell(when(value)), "kind": "status", "tone": "ok", "icon": "done", "css": ""}

    rows = [{"cells": (
        lead_cell("Pickup", "The traveler enters the pickup code", href="", icon="box"),
        moment(deal.effective_pickup_at), moment(None), moment(None),
        confirmed(deal.pickup_confirmed_at),
    )}]
    icons = {"DRIVE": "car", "SEA": "ship"}
    for allocation in allocations:
        leg = allocation.journey_leg
        reports = {
            report.kind: report for report in leg.progress_reports.all() if not report.retracted_at
        }
        nodes = {"departed": leg.origin_place, "arrived": leg.destination_place}
        for kind, words, planned, expected in (
            ("at_port", "At the port", None, None),
            ("departed", "Leaves", leg.depart_at, leg.expected_depart_at),
            ("arrived", "Arrives", leg.arrive_at, leg.expected_arrive_at),
        ):
            report = reports.get(kind)
            if kind == "at_port" and not report:
                continue
            place = nodes.get(kind)
            rows.append({"cells": (
                lead_cell(
                    f"{words} {place.name}" if place else words,
                    f"Leg {leg.position + 1}, {leg.flight_number or leg.get_mode_display().lower()}",
                    href="", icon=icons.get(leg.mode, "plane"),
                ),
                moment(planned),
                moment(expected),
                moment(
                    report and report.reported_at,
                    "by staff" if report and report.source == report.Source.STAFF else "",
                ),
                {**text_cell("Not needed"), "css": "x"},
            )})
    rows.append({"cells": (
        lead_cell("Delivery", "The traveler enters the recipient’s code", href="", icon="done"),
        text_cell("After arrival"), moment(None), moment(None),
        confirmed(deal.delivery_confirmed_at),
    )})
    return build_table(
        ("Step", "Planned", "Latest estimate", "Traveler reported", "Confirmed by code"),
        rows, labelled=True,
    )


def event_log(deal) -> list[dict]:
    """What the people and the system did, newest first; a new state is named."""

    states = dict(Deal.Status.choices)
    return [
        {
            "at": event.created_at,
            "title": f"Now: {states[event.payload['status']].lower()}"
            if event.payload.get("status") in states and event.kind == event.Kind.STATUS_CHANGED
            else event.get_kind_display(),
            "text": display_name(event.actor),
        }
        for event in deal.events.select_related("actor").order_by("-created_at", "-pk")
    ]


def finance_records(request, deal) -> dict:
    """Each financial record of a delivery, only for the capability that reads it."""

    from apps.finance.models import PaymentOrder, PaymentRefund, Payout

    def may(*caps):
        return any(has_admin_permission(request.user, cap) for cap in caps)

    # A balance can credit earlier orders on this same parcel. Never follow
    # snapshot identifiers outside the sender and parcel boundary.
    def with_attempts(queryset):
        return queryset.prefetch_related("attempts") if may("view_payment_attempts") else queryset

    balances = (
        list(with_attempts(deal.payment_orders.all()))
        if may("view_payment_orders", "view_payment_attempts", "issue_refunds",
               "settle_manual_refunds")
        else []
    )
    source_ids = set()
    for balance in balances:
        if balance.credit_source_id:
            source_ids.add(balance.credit_source_id)
        source_ids.update(balance.terms_snapshot.get("boost_order_ids", ()))
    sources = list(
        with_attempts(PaymentOrder.objects.filter(
            pk__in=source_ids,
            delivery_request_id=deal.delivery_request_id,
            owner_id=deal.sender_id,
            purpose__in=(PaymentOrder.Purpose.POSTING_DEPOSIT, PaymentOrder.Purpose.BOOST),
        ))
    ) if source_ids else []
    all_orders = {order.pk: order for order in [*sources, *balances]}
    orders = []
    if may("view_payment_orders", "view_payment_attempts"):
        for order in all_orders.values():
            attempts = list(order.attempts.all()) if may("view_payment_attempts") else []
            orders.append(_order_row(order, only=attempts[0] if len(attempts) == 1 else None))
            if len(attempts) > 1:
                orders.extend(_attempt_row(attempt) for attempt in attempts)
    refunds = []
    if may("issue_refunds", "settle_manual_refunds"):
        refunds = [
            item(
                "refund", "Refund", when(refund.created_at),
                reverse("admin_console:refund-detail", args=(refund.pk,)),
                end=format_eur(refund.amount_eur_cents),
                state=refund.get_status_display(), **state_look(refund.status),
            )
            for refund in PaymentRefund.objects.filter(order_id__in=all_orders)
        ]
    payout = None
    if may("view_payouts"):
        record = Payout.objects.filter(deal=deal).first()
        if record:
            payout = item(
                "wallet", "Payout to the traveler", record.get_method_display(),
                reverse("admin_console:payout-detail", args=(record.pk,)),
                end=format_eur(record.amount_eur_cents),
                state=record.get_status_display(), **state_look(record.status),
            )
    return {
        "orders": orders,
        "order_references": [
            (_order_name(order), str(order.public_reference)) for order in all_orders.values()
        ] if orders else [],
        "payout": payout,
        "money_out": [payout, *refunds] if payout else refunds,
        "terms": getattr(deal, "terms", None) if may("view_finance_summary") else None,
    }


def _order_name(order) -> str:
    if order.purpose == order.Purpose.DEAL_BALANCE:
        return "Delivery balance"
    return order.get_purpose_display()


def _order_row(order, *, only=None) -> dict:
    """One order; its single payment, when it has just one, opens from the same row."""

    lines = []
    if only:
        lines.append(
            f"{only.get_provider_display()} payment of {format_eur(only.amount_eur_cents)}, "
            f"{only.get_status_display().lower()}."
        )
    if order.purpose == order.Purpose.DEAL_BALANCE and order.credited_eur_cents:
        lines.append(
            f"{format_eur(order.credited_eur_cents)} credited from earlier payments. "
            "This credit is not another charge."
        )
    if order.paid_eur_cents:
        lines.append(f"{format_eur(order.paid_eur_cents)} received.")
    return item(
        "card", _order_name(order), " ".join(lines),
        reverse("admin_console:payment-detail", args=(only.pk,)) if only else "",
        end=format_eur(order.amount_eur_cents),
        state=order.get_status_display(), **state_look(order.status),
    )


def _attempt_row(attempt) -> dict:
    return item(
        "history", f"{attempt.get_provider_display()} payment", when(attempt.created_at),
        reverse("admin_console:payment-detail", args=(attempt.pk,)),
        end=format_eur(attempt.amount_eur_cents),
        state=attempt.get_status_display(), **state_look(attempt.status),
    )
