"""Problem reports in the console (spec 12 and 13, plan L9A).

One queue of the problems parties reported on their deliveries, the serious
kinds first. Staff acknowledge a report or close it, each with a reason that
is audited and stays internal. A no-show report carries a "Record a no-show"
link to the deal's no-show page with the party pre-selected; recording it is
the existing money rule, and closes the report with a reference to the audit
row. The rules live in `apps.problems.services` and
`apps.admin_panel.services.record_deal_no_show`; these views collect reasons.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.core.exceptions import PermissionDenied
from django.db.models import Case, IntegerField, Prefetch, Value, When
from django.http import Http404, HttpResponseRedirect
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone

from apps.deals.cancellation import CancellationError
from apps.deals.models import Deal
from apps.parcels import tracking
from apps.problems.models import ShipmentProblem
from apps.problems.services import (
    VIEW_PROBLEMS_PERMISSION,
    MANAGE_PROBLEMS_PERMISSION,
    ProblemError,
    acknowledge_problem,
    close_problem,
    no_show_window,
    photo_url,
    record_no_show_link_party,
)

from .console_account import preservation_panel
from . import tracking_search
from .console_forms import ConsoleForm
from .console_presenters import age_label, ref_cell, status_cell, text_cell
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
    from .console_views import _filter_choice, _search

    queryset = ShipmentProblem.objects.select_related(
        "deal__delivery_request", "deal__sender", "deal__traveler", "reported_by"
    ).order_by(_URGENCY, "created_at", "pk")
    from apps.trips.schedule_changes import applied_consents
    queryset = queryset.prefetch_related(Prefetch(
        "deal__schedule_change_consents", queryset=applied_consents(), to_attr="applied_consents"
    ))
    if request.GET.get("attention") == "1":
        queryset = queryset.filter(status=ShipmentProblem.Status.ESCALATED)
    else:
        queryset = _filter_choice(queryset, request)
    return _search(
        queryset,
        request,
        ("deal__sender__email", "deal__traveler__email"),
        tracking_paths=tuple(f"deal__{path}" for path in tracking_search.DEAL),
    )


def problems(request):
    from .console_views import _page, _person_link, _table

    page_obj = _page(request, _queryset(request))
    rows = []
    for problem in page_obj.object_list:
        deal = problem.deal
        reporter, other = (
            (deal.sender, deal.traveler)
            if problem.reporter_role == ShipmentProblem.Role.SENDER
            else (deal.traveler, deal.sender)
        )
        may_manage = has_admin_permission(request.user, MANAGE_PROBLEMS_PERMISSION) and (
            request.user.pk not in (deal.sender_id, deal.traveler_id)
        )
        next_step = "Report closed"
        if problem.status != ShipmentProblem.Status.CLOSED:
            next_step = (
                "Acknowledge or close" if acknowledgeable(problem) else "Review or close"
            ) if may_manage else "Staff review"
            if _no_show_link(problem, user=request.user) and request.user.pk not in (
                deal.sender_id, deal.traveler_id
            ):
                next_step = "Review no-show decision"
        state = status_cell(problem.status, problem.get_status_display())
        state["secondary"] = next_step
        rows.append(
            {
                "cells": (
                    ref_cell(
                        tracking.for_deal(deal),
                        f"Problem {problem.pk}",
                        href=admin_url(
                            request,
                            "admin_console:problem-detail",
                            route_kwargs={"pk": problem.pk},
                            preserve_query=PROBLEM_QUEUE_QUERY,
                        ),
                        opens_row=True,
                    ),
                    text_cell(problem.get_kind_display(),
                              f"{problem.get_stage_display()} · Delivery {deal.get_status_display()}"),
                    text_cell(
                        reporter.full_name or reporter.email,
                        f"the {problem.get_reporter_role_display().lower()}, about "
                        f"{other.full_name or other.email}",
                        href=_person_link(request, reporter, "problems"),
                        secondary_href=_person_link(request, other, "problems"),
                    ),
                    text_cell(f"{age_label(problem.created_at)} ago"),
                    state,
                )
            }
        )
    return _table(
        request,
        title="Problems",
        description=(
            "What senders and travelers reported on their deliveries. Escalated "
            "reports are first; a report never changes a delivery or its money."
        ),
        columns=("Tracking number", "Problem", "Reported by", "Age", "State"),
        rows=rows,
        page_obj=page_obj,
        empty_title="No escalated problems"
        if request.GET.get("attention") == "1"
        else "No problems found",
        empty_text="Nothing reported is waiting on staff.",
        filter_choices=tuple(ShipmentProblem.Status.choices),
        search_placeholder="Search tracking number or participant",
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
            "deal__delivery_request",
            "deal__sender",
            "deal__traveler",
            "reported_by",
            "acknowledged_by",
            "closed_by",
            "closed_by_audit",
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
    if action:
        if action not in ("acknowledge", "close", "view_photo"):
            raise Http404
        if not may_manage:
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
        form = acknowledge_form if action == "acknowledge" else close_form
        if form.is_valid():
            change = acknowledge_problem if action == "acknowledge" else close_problem
            try:
                change(problem_id=problem.pk, actor=request.user, **form.cleaned_data)
            except ProblemError as exc:
                _operation_error(request, "Updating the problem", exc)
            else:
                messages.success(
                    request,
                    "The problem is acknowledged."
                    if action == "acknowledge"
                    else "The problem is closed. The delivery is unchanged.",
                )
                return admin_redirect(request, "admin_console:problem-detail",
                                      route_kwargs={"pk": problem.pk}, preserve_query=PROBLEM_QUEUE_QUERY)
    audits = []
    if has_admin_permission(request.user, "view_audit_log"):
        audits = AdminAuditLog.objects.filter(
            target_type="problems.shipmentproblem", target_id=str(problem.pk)
        ).select_related("actor")[:20]
    live = problem.status != ShipmentProblem.Status.CLOSED
    return _render(
        request,
        "admin/console/problem_detail.html",
        {
            "title": f"{problem.get_kind_display()} · {tracking.for_deal(problem.deal)}",
            "problem": problem,
            "preservation": preservation_panel(request.user, deal=problem.deal),
            "reported_ago": age_label(problem.created_at),
            "deal": problem.deal,
            "tracking_number": tracking.for_deal(problem.deal),
            "can_view_photo": may_view_photo and problem.has_photo,
            "may_link_deal": has_admin_permission(request.user, "view_deals"),
            "may_link_trip": has_admin_permission(request.user, "view_journeys"),
            "may_link_parcel": has_admin_permission(request.user, "view_requests"),
            "can_acknowledge": may_manage and acknowledgeable(problem),
            "can_close": may_manage and live,
            "acknowledge_form": acknowledge_form,
            "close_form": close_form,
            "no_show_link": None if own_case else _no_show_link(problem, user=request.user, request=request),
            "audits": audits,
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
