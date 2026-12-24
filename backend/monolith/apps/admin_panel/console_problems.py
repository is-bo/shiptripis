"""Problem reports in the console (spec 12 and 13, plan L9A).

One queue of the problems parties reported on their deliveries, the serious
kinds first. Staff acknowledge a report or close it, each with a reason that
is audited and stays internal. A no-show report carries a "Record a no-show"
link to the deal's no-show page with the party pre-selected; recording it is
the existing money rule, and closes the report with a reference to the audit
row. On a refusal at pickup, staff who saw in the photo that the parcel was a
different one say so here, and the delivery ends. The rules live in `apps.problems.services` and
`apps.admin_panel.services.record_deal_no_show`; these views collect reasons.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.core.exceptions import PermissionDenied
from django.db.models import Case, Count, IntegerField, Prefetch, Value, When
from django.http import Http404, HttpResponseRedirect
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone

from apps.core.templatetags.console import parcel_icon
from apps.deals.cancellation import CancellationError, refusal_settlement
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.finance.models import Payout
from apps.parcels import tracking
from apps.parcels.projection import parcel_title
from apps.problems.models import ShipmentProblem
from apps.problems.services import (
    VIEW_PROBLEMS_PERMISSION,
    MANAGE_PROBLEMS_PERMISSION,
    ProblemError,
    acknowledge_problem,
    close_problem,
    no_show_window,
    photo_url,
    prove_refusal,
    record_no_show_link_party,
    refusal_undecidable,
)

from .console_account import preservation_panel
from . import tracking_search
from .console_forms import ConsoleForm
from .console_presenters import (
    age_label,
    build_table,
    day_in_a_sentence,
    lead_cell,
    request_route_nodes,
    status_cell,
    text_cell,
)
from .console_records import audit_entries, case_records, next_step, record_item
from .people_links import display_name
from .models import AdminAuditLog
from .permissions import has_admin_permission
from .services import record_deal_no_show
from .utils import admin_redirect, admin_url, bounded_query_text, positive_page

PROBLEM_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(ShipmentProblem.Status.values),
    "attention": frozenset({"1"}),
    "page": positive_page,
}

#: A report's state in the console's words and colour, in the order of the tabs.
STATES = {
    ShipmentProblem.Status.ESCALATED: ("Waiting for staff", "needs", ""),
    ShipmentProblem.Status.ACKNOWLEDGED: ("Seen by staff", "on", ""),
    ShipmentProblem.Status.OPEN: ("With the two people", "", ""),
    ShipmentProblem.Status.CLOSED: ("Closed", "", "off"),
}

#: Serious first, then the oldest: what a staff member should open next.
_URGENCY = Case(
    When(status=ShipmentProblem.Status.ESCALATED, then=Value(0)),
    When(status=ShipmentProblem.Status.OPEN, then=Value(1)),
    When(status=ShipmentProblem.Status.ACKNOWLEDGED, then=Value(2)),
    default=Value(3),
    output_field=IntegerField(),
)


def waiting():
    """Reports in front of staff that nobody has picked up yet (the work list)."""

    return ShipmentProblem.objects.filter(status=ShipmentProblem.Status.ESCALATED)


class ProblemReasonForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Your reason stays in the staff audit log. Neither party sees it.",
    )


class ClaimCloseForm(ProblemReasonForm):
    claim_outcome = forms.ChoiceField(
        label="Parcel value claim",
        choices=(
            ("", "Choose an outcome"),
            (ShipmentProblem.ClaimOutcome.RECORDED, "Record the claim"),
            (ShipmentProblem.ClaimOutcome.DECLINED, "Decline the claim"),
        ),
        help_text="Neither choice authorizes compensation or changes the delivery fee.",
    )


class ProveRefusalForm(ProblemReasonForm):
    confirm = forms.BooleanField(
        label="I compared the photos. The parcel was not the one posted."
    )


class NoShowForm(ConsoleForm):
    party = forms.ChoiceField(
        choices=Deal.NoShowParty.choices,
        label="Who did not come",
        widget=forms.RadioSelect,
    )
    note = forms.CharField(
        max_length=255,
        label="Note",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Required. Stored on the delivery's timeline and in the audit log.",
    )


class ConfirmNoShowForm(NoShowForm):
    confirm = forms.BooleanField(
        label="I understand this records a no-show and changes the delivery and its settlement."
    )


def acknowledgeable(problem: ShipmentProblem) -> bool:
    """The report waits for staff, so "Acknowledge" is offered."""

    return problem.status in (ShipmentProblem.Status.OPEN, ShipmentProblem.Status.ESCALATED)


def no_show_recordable(deal: Deal) -> bool:
    """The members' no-show window is open, so `record_no_show` would accept it."""

    return no_show_window(deal).allowed


def _queryset(request):
    """Every report of the search, most urgent first; the tab narrows it."""

    from .console_views import _search

    queryset = ShipmentProblem.objects.select_related(
        "deal__delivery_request", "deal__sender", "deal__traveler", "reported_by",
        "acknowledged_by", "closed_by",
    ).order_by(_URGENCY, "created_at", "pk")
    from apps.trips.schedule_changes import applied_consents
    queryset = queryset.prefetch_related(Prefetch(
        "deal__schedule_change_consents", queryset=applied_consents(), to_attr="applied_consents"
    ))
    return _search(
        queryset,
        request,
        ("deal__sender__email", "deal__traveler__email"),
        tracking_paths=tuple(f"deal__{path}" for path in tracking_search.DEAL),
    )


def _next_step(request, problem) -> str:
    """What happens next with one report, as this role sees it."""

    deal = problem.deal
    if problem.status == ShipmentProblem.Status.CLOSED:
        return f"{display_name(problem.closed_by)}, {day_in_a_sentence(problem.closed_at)}"
    own_case = request.user.pk in (deal.sender_id, deal.traveler_id)
    if not own_case and _no_show_link(problem, user=request.user):
        return "Decide the no-show"
    if problem.status == ShipmentProblem.Status.ESCALATED:
        may_manage = not own_case and has_admin_permission(request.user, MANAGE_PROBLEMS_PERMISSION)
        return "Look at it" if may_manage else "Staff review"
    if problem.status == ShipmentProblem.Status.ACKNOWLEDGED:
        return f"{display_name(problem.acknowledged_by)}, {day_in_a_sentence(problem.acknowledged_at)}"
    return "Not sent to staff"


def _row(request, problem) -> dict:
    from .console_views import _person_link

    deal = problem.deal
    parcel = deal.delivery_request
    reporter, other = (
        (deal.sender, deal.traveler)
        if problem.reporter_role == ShipmentProblem.Role.SENDER
        else (deal.traveler, deal.sender)
    )
    words, tone, drawing = STATES[problem.status]
    return {
        "cells": (
            lead_cell(
                problem.get_kind_display(),
                f"{parcel_title(parcel)}, {tracking.for_deal(deal)}",
                href=admin_url(
                    request,
                    "admin_console:problem-detail",
                    route_kwargs={"pk": problem.pk},
                    preserve_query=PROBLEM_QUEUE_QUERY,
                ),
                icon=parcel_icon(parcel),
            ),
            text_cell(
                display_name(reporter),
                display_name(other),
                href=_person_link(request, reporter, "problems"),
                secondary_before=f"{problem.get_reporter_role_display()}, about ",
                secondary_href=_person_link(request, other, "problems"),
            ),
            {
                **text_cell(
                    problem.get_stage_display(), f"Delivery: {deal.get_status_display().lower()}"
                ),
                "css": "x",
            },
            {
                **status_cell(problem.status, words, _next_step(request, problem)),
                "tone": tone,
                "icon": drawing,
            },
            {**text_cell(f"{age_label(problem.created_at)} ago"), "css": "k"},
        )
    }


def problems(request):
    from .console_views import _choice_tabs, _filter_choice, _page, _table

    matching = _queryset(request)
    by_state = dict(
        matching.order_by().values_list("status").annotate(total=Count("pk"))
    )
    # One rule for a tab's number and for its list: the state. The work list's
    # ``attention`` is the first tab under another address.
    attention = request.GET.get("attention") == "1"
    queryset = (
        matching.filter(status=ShipmentProblem.Status.ESCALATED)
        if attention
        else _filter_choice(matching, request)
    )
    page_obj = _page(request, queryset)
    tabs = _choice_tabs(request, "status", [
        ("", "All", sum(by_state.values())),
        *((state.value, words, by_state.get(state, 0)) for state, (words, *_) in STATES.items()),
    ])
    if attention:
        tabs[0]["current"], tabs[1]["current"] = False, True
    rows, urgent, rest = [], [], []
    for problem in page_obj.object_list:
        row = _row(request, problem)
        rows.append(row)
        (urgent if problem.status == ShipmentProblem.Status.ESCALATED else rest).append(row)
    columns = ("Problem", "Reported by", "Happened", "State", "Reported")
    chosen = next((tab["label"] for tab in tabs[1:] if tab["current"]), "")
    sections = [
        {"title": title, "note": note, "table": build_table(columns, found)}
        for title, note, found in (
            ("Waiting for staff", "A parcel may be moving right now", urgent),
            (chosen or ("Everything else" if urgent else "Reports"), "", rest),
        )
        if found
    ]
    return _table(
        request,
        title="Problems",
        description="A report never changes a delivery, its codes or its money by itself.",
        columns=columns,
        rows=rows,
        page_obj=page_obj,
        empty_title="No escalated problems" if attention else "No problems found",
        empty_text="Nothing reported is waiting on staff.",
        search_placeholder="Tracking number or email",
        tabs=tabs,
        kept=("status", "attention"),
        template="admin/console/case_list.html",
        context={"sections": sections, "list_css": "five"},
    )


def _no_show_link(problem: ShipmentProblem, *, user, request=None) -> dict | None:
    """The "Record a no-show" link of a live no-show report: deal and party, nothing else."""

    party = record_no_show_link_party(problem)
    if (
        not party
        or problem.status == ShipmentProblem.Status.CLOSED
        or not has_admin_permission(user, "record_no_show")
        or not no_show_recordable(problem.deal)
    ):
        return None
    base = reverse("admin_console:deal-no-show", args=(problem.deal_id,))
    if request:
        base = admin_url(request, "admin_console:deal-no-show",
                         route_kwargs={"pk": problem.deal_id}, preserve_query=PROBLEM_QUEUE_QUERY)
    url = f"{base}{'&' if '?' in base else '?'}party={party}"
    if "?" in base:
        url += f"&problem_id={problem.pk}"
    return {
        "url": url,
        "label": "Record a no-show",
        "party": party,
    }


def problem_detail(request, pk: int):
    from .console_views import _operation_error, _render

    problem = get_object_or_404(
        ShipmentProblem.objects.select_related(
            "deal__delivery_request__pickup_place__country",
            "deal__delivery_request__delivery_place__country",
            "deal__payout",
            "deal__sender",
            "deal__traveler",
            "reported_by",
            "acknowledged_by",
            "closed_by",
        ),
        pk=pk,
    )
    own_case = request.user.pk in (problem.deal.sender_id, problem.deal.traveler_id)
    may_manage = not own_case and has_admin_permission(request.user, MANAGE_PROBLEMS_PERMISSION)
    may_view_photo = may_manage and has_admin_permission(request.user, "view_evidence")
    action = request.POST.get("action", "") if request.method == "POST" else ""
    acknowledge_form = ProblemReasonForm(
        request.POST if action == "acknowledge" else None, prefix="acknowledge"
    )
    close_form_class = (
        ClaimCloseForm if problem.claim_outcome == ShipmentProblem.ClaimOutcome.PENDING
        else ProblemReasonForm
    )
    close_form = close_form_class(
        request.POST if action == "close" else None, prefix="close"
    )
    may_prove = may_view_photo and has_admin_permission(request.user, "record_no_show")
    prove_form = ProveRefusalForm(
        request.POST if action == "prove_refusal" else None, prefix="prove"
    )
    if action:
        if action not in ("acknowledge", "close", "view_photo", "prove_refusal"):
            raise Http404
        if not may_manage or (action == "prove_refusal" and not may_prove):
            raise PermissionDenied
        if action == "view_photo":
            if not may_view_photo:
                raise PermissionDenied
            try:
                url = photo_url(problem_id=problem.pk, actor=request.user)
            except ProblemError as exc:
                _operation_error(request, "Opening the report photo", exc)
                return admin_redirect(request, "admin_console:problem-detail",
                                      route_kwargs={"pk": problem.pk}, preserve_query=PROBLEM_QUEUE_QUERY)
            response = HttpResponseRedirect(url)
            response["Cache-Control"] = "no-store"
            response["Referrer-Policy"] = "no-referrer"
            return response
        form, change, done = {
            "acknowledge": (acknowledge_form, acknowledge_problem, "The problem is acknowledged."),
            "close": (close_form, close_problem, "The problem is closed. The delivery is unchanged."),
            "prove_refusal": (
                prove_form, prove_refusal,
                "The refusal is accepted: the delivery is over and the report is closed. "
                "Check the refund and the payout.",
            ),
        }[action]
        if form.is_valid():
            values = {name: value for name, value in form.cleaned_data.items() if name != "confirm"}
            try:
                change(problem_id=problem.pk, actor=request.user, **values)
            except (ProblemError, CancellationError) as exc:
                _operation_error(request, "Updating the problem", exc)
            else:
                messages.success(request, done)
                return admin_redirect(request, "admin_console:problem-detail",
                                      route_kwargs={"pk": problem.pk}, preserve_query=PROBLEM_QUEUE_QUERY)
    audits = []
    if has_admin_permission(request.user, "view_audit_log"):
        audits = AdminAuditLog.objects.filter(
            target_type="problems.shipmentproblem", target_id=str(problem.pk)
        ).select_related("actor")[:20]
    live = problem.status != ShipmentProblem.Status.CLOSED
    deal = problem.deal
    sender, traveler = display_name(deal.sender), display_name(deal.traveler)
    disputes = list(Dispute.objects.filter(deal=deal).select_related("opened_by"))
    payout = getattr(deal, "payout", None)
    words, tone, drawing = STATES[problem.status]
    link = None if own_case else _no_show_link(problem, user=request.user, request=request)
    is_refusal = live and may_prove and problem.kind == ShipmentProblem.Kind.PICKUP_REFUSED
    blocked = refusal_undecidable(problem) if is_refusal else None
    return _render(
        request,
        "admin/console/problem_detail.html",
        {
            "title": f"{problem.get_kind_display()} · {tracking.for_deal(deal)}",
            "problem": problem,
            "head": {"words": words, "tone": tone, "icon": drawing},
            "preservation": preservation_panel(request.user, deal=deal),
            "reported_ago": age_label(problem.created_at),
            "deal": deal,
            "tracking_number": tracking.for_deal(deal),
            "route_nodes": request_route_nodes(deal.delivery_request),
            "sender_name": sender,
            "traveler_name": traveler,
            "reporter_name": display_name(problem.reported_by),
            "dispute": next((row for row in disputes if row.is_active), None),
            "payout_frozen": bool(payout and payout.status == Payout.Status.FROZEN),
            "can_view_photo": may_view_photo and problem.has_photo,
            "can_acknowledge": may_manage and acknowledgeable(problem),
            "can_close": may_manage and live,
            "refusal_blocked": blocked[1] if blocked else "",
            "refusal_split": refusal_settlement(deal) if is_refusal and not blocked else None,
            "prove_form": prove_form,
            "parcel_url": reverse("admin_console:request-detail", args=(deal.delivery_request_id,))
            if has_admin_permission(request.user, "view_requests") else "",
            "acknowledge_form": acknowledge_form,
            "close_form": close_form,
            "no_show_link": link,
            "next": _no_show_step(link, sender if link["party"] == "sender" else traveler)
            if link else None,
            "happened": _happened(problem, disputes),
            "handling": _handling(problem, audits),
            "linked": [
                *case_records(request, deal, "problems"),
                *(
                    record_item(
                        request, "view_disputes", "scales", "Dispute",
                        f"{row.get_category_display()}, {row.get_status_display().lower()}",
                        "dispute-detail", row.pk,
                    )
                    for row in disputes
                ),
            ],
            "queue_url": admin_url(
                request, "admin_console:problems", preserve_query=PROBLEM_QUEUE_QUERY
            ),
        },
    )


def _no_show_record(request, deal, form, source) -> dict:
    """What the no-show page shows beside the question, each only to who may read it."""

    from .console_delivery import event_log
    from .console_presenters import request_route_nodes
    from .console_records import person_item, record_item
    from .console_trips import first_name

    sender = first_name(deal.sender, "the sender")
    traveler = first_name(deal.traveler, "the traveler")
    parcel = deal.delivery_request.title or deal.delivery_request.get_category_display()
    effects = {
        Deal.NoShowParty.TRAVELER: (
            f"{traveler}, the traveler",
            f"{sender} gets everything back, the fee included. {traveler} is not paid.",
        ),
        Deal.NoShowParty.SENDER: (
            f"{sender}, the sender",
            f"Settles like a late cancellation: {traveler} is compensated for the lost "
            f"trip, Wassla keeps its fee and the rest goes back to {sender}.",
        ),
    }
    may_view_deals = has_admin_permission(request.user, "view_deals")
    events = event_log(deal) if may_view_deals else []
    if has_admin_permission(request.user, VIEW_PROBLEMS_PERMISSION):
        events += [
            {
                "at": problem.created_at,
                "title": f"Problem reported: {problem.get_kind_display()}",
                "text": f"{problem.get_reporter_role_display()}, "
                        f"{problem.get_status_display().lower()}",
                "note": problem.note,
            }
            for problem in deal.problems.all()
        ]
    linked = [
        person_item(request, deal.sender, "Sender", "deals"),
        person_item(request, deal.traveler, "Traveler", "deals"),
        record_item(request, "view_deals", "box", "Delivery", parcel, "deal-detail", deal.pk),
        record_item(request, "view_journeys", "plane", f"Trip {deal.journey_id}",
                    f"With {traveler}", "journey-detail", deal.journey_id),
    ]
    if source:
        linked.append(record_item(
            request, VIEW_PROBLEMS_PERMISSION, "warn", "Problem",
            source.get_kind_display(), "problem-detail", source.pk,
        ))
    return {
        "parcel": parcel,
        "deal": deal,
        "tracking_number": tracking.for_deal(deal),
        "route_nodes": request_route_nodes(deal.delivery_request),
        "events": sorted(events, key=lambda entry: entry["at"], reverse=True),
        "may_view_log": may_view_deals,
        "parties": [(radio, *effects[radio.data["value"]]) for radio in form["party"]],
        "linked": linked,
        "checked_at": timezone.now(),
        "pickup_at": deal.effective_pickup_at,
        "sender_name": sender,
        "terms": getattr(deal, "terms", None)
        if has_admin_permission(request.user, "view_finance_summary") else None,
    }


def _no_show_step(link: dict, name: str) -> dict:
    return next_step(
        "person", f"Decide whether {name} failed to come",
        "Check what a no-show changes before you confirm it. Recording it closes this report.",
        (link["label"], link["url"]),
    )


def _happened(problem, disputes) -> list[dict]:
    """The delivery's moments around this report, newest first."""

    deal = problem.deal
    moments = [
        (deal.pickup_confirmed_at, "Pickup confirmed"),
        (deal.delivery_confirmed_at, "Delivery confirmed"),
        (
            problem.created_at,
            f"{display_name(problem.reported_by)} reported: {problem.get_kind_display()}",
        ),
        (problem.escalated_at, "Report sent to staff"),
        *(
            (row.opened_at, f"{display_name(row.opened_by)} opened a dispute")
            for row in disputes
        ),
    ]
    return [
        {"at": at, "title": title}
        for at, title in sorted(
            (moment for moment in moments if moment[0]), key=lambda moment: moment[0], reverse=True
        )
    ]


def _handling(problem, audits) -> list[dict]:
    """What staff did: the report's own record, plus the other audited actions on it."""

    rows = []
    if problem.acknowledged_at:
        rows.append({
            "at": problem.acknowledged_at,
            "title": f"Seen by {display_name(problem.acknowledged_by)}",
            "note": problem.acknowledged_reason,
        })
    if problem.closed_at:
        rows.append({
            "at": problem.closed_at,
            "title": f"Closed by {display_name(problem.closed_by)}",
            "text": f"{'Refusal accepted' if problem.kind == ShipmentProblem.Kind.PICKUP_REFUSED else 'No-show recorded'}, audit {problem.closed_by_audit_id}"
            if problem.closed_by_audit_id else "",
            "note": problem.closed_reason,
        })
    # The two decisions above are on the report itself, for every reader.
    rows.extend(audit_entries(
        entry for entry in audits
        if entry.action not in ("problem.acknowledged", "problem.closed")
    ))
    return sorted(rows, key=lambda row: row["at"], reverse=True)


def deal_no_show(request, pk: int):
    """Record an admin-reviewed no-show on a funded delivery before pickup.

    The console face of the existing action (`POST /api/admin/deals/<id>/no-show`):
    same capability, same service, same audit row. A no-show report links here
    with the party pre-selected.
    """

    from .console_views import _operation_error, _render

    deal = get_object_or_404(Deal.objects.select_related(
        "sender", "traveler", "terms",
        "delivery_request__pickup_place__parent", "delivery_request__pickup_place__country",
        "delivery_request__delivery_place__parent", "delivery_request__delivery_place__country",
        "delivery_request__pickup_location", "delivery_request__delivery_location",
    ), pk=pk)
    own_case = request.user.pk in (deal.sender_id, deal.traveler_id)
    if own_case and request.method == "POST":
        raise PermissionDenied("You cannot decide a case about your own account.")
    source_id = request.GET.get("problem_id", "")
    source = None
    if (source_id.isascii() and source_id.isdigit() and len(source_id) <= 19
            and has_admin_permission(request.user, VIEW_PROBLEMS_PERMISSION)):
        source = ShipmentProblem.objects.filter(pk=source_id, deal=deal).first()
    party = request.GET.get("party", "")
    initial = {"party": party} if party in Deal.NoShowParty.values else {}
    form = ConfirmNoShowForm(request.POST if request.method == "POST" else None, initial=initial)
    back = (admin_url(request, "admin_console:problem-detail", route_kwargs={"pk": source.pk},
                      preserve_query=PROBLEM_QUEUE_QUERY) if source else
            reverse("admin_console:deal-detail", args=(deal.pk,)))
    recordable = not own_case and no_show_recordable(deal)
    if request.method == "POST" and recordable and form.is_valid():
        try:
            result = record_deal_no_show(
                actor=request.user,
                deal_id=deal.pk,
                party=form.cleaned_data["party"],
                note=form.cleaned_data["note"],
            )
        except (CancellationError, PermissionDenied) as exc:
            _operation_error(request, "Recording the no-show", exc)
        else:
            if result.get("sender_refunded"):
                messages.success(
                    request, "The no-show is recorded. Check payment and payout status for settlement progress."
                )
            else:
                messages.success(request, "The no-show is recorded.")
            return redirect(back)
    return _render(
        request,
        "admin/console/no_show.html",
        {
            "title": f"Record a no-show · {tracking.for_deal(deal)}",
            "description": (
                "Only for a funded delivery whose pickup time has passed and whose "
                "pickup was never confirmed. A "
                "traveler no-show refunds the sender in full and cancels the "
                "delivery; a sender no-show settles like a late cancellation "
                "(the traveler is compensated, Wassla keeps its fee, the rest "
                "goes back) and also cancels it. Open no-show reports on this "
                "delivery are closed with this decision."
                if recordable
                else "You cannot decide a case about your own account." if own_case else
                "This delivery cannot take a no-show decision: its pickup time "
                "has not passed or is unknown, it is not a funded delivery waiting "
                "for pickup, or a no-show is already recorded."
            ),
            "form": form,
            "recordable": recordable,
            "back_url": back,
            "back_label": "The problem" if source else "The delivery",
            **_no_show_record(request, deal, form, source),
        },
    )
