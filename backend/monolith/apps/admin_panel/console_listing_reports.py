"""Reported public listings in the console (A2).

One queue of the public profiles, trips and parcel requests members reported,
the targets with open reports first. A target's page shows every report about
it with its reporter (the person reported is never told who reported), and the
two decisions, each with a required reason that is audited and stays internal.
The rules live in `apps.discovery.reports`; these views collect reasons and
show outcomes. Hiding a listing is the listing's own console action.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied
from django.db.models import Count, Exists, Max, Min, OuterRef, Q
from django.http import Http404
from django.urls import reverse

from apps.accounts.models import ProfilePhoto
from apps.discovery.errors import DiscoveryError
from apps.discovery.models import ListingReport, PublicProfile
from apps.discovery.reports import (
    ACTION_ACTIONED,
    ACTION_DISMISS,
    ACTIONS,
    MODERATE_PERMISSION,
    decide,
)
from apps.parcels import tracking
from apps.parcels.models import DeliveryRequest
from apps.trips.models import Journey

from .console_account import header_action
from .console_forms import ConsoleForm
from .console_presenters import age_label, lead_cell, text_cell
from .console_records import audit_entries, person_item, queue_place
from .console_records import item as linked_row
from .console_reviews import (
    counted,
    decided_state,
    grouped_reports,
    open_state,
    reason_summary,
    report_queue_page,
)
from .models import AdminAuditLog
from .people_links import display_name
from .permissions import has_admin_permission
from .utils import admin_redirect, admin_url, bounded_query_text, positive_page

User = get_user_model()

STATE_OPEN = "open"
STATE_DECIDED = "decided"
QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset({STATE_OPEN, STATE_DECIDED}),
    "page": positive_page,
}
KIND_LABELS = {
    ListingReport.Kind.PROFILE: "Public profile",
    ListingReport.Kind.TRIP: "Trip",
    ListingReport.Kind.REQUEST: "Parcel",
}
KIND_ICONS = {
    ListingReport.Kind.PROFILE: "person",
    ListingReport.Kind.TRIP: "trip",
    ListingReport.Kind.REQUEST: "box",
}

DECISIONS = {
    ACTION_DISMISS: (
        "Dismiss the reports",
        "The listing stays as it is.",
        "The reports are dismissed. The listing is unchanged.",
    ),
    ACTION_ACTIONED: (
        "Mark actioned",
        "The open reports close as actioned. Hide the listing or suspend the member "
        "separately if that is what the report needs.",
        "The reports are marked actioned.",
    ),
}


class DecisionForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log and kept internal: members never see it.",
    )


def _queue(request):
    from .console_views import _search

    queryset = ListingReport.objects.all()
    status = request.GET.get("status", "")
    if status == STATE_OPEN:
        queryset = queryset.filter(status=ListingReport.Status.OPEN)
    elif status == STATE_DECIDED:
        queryset = queryset.exclude(status=ListingReport.Status.OPEN)
    queryset = _search(
        queryset,
        request,
        ("subject__email", "subject__full_name", "reporter__email"),
    )
    groups = queryset.values("kind", "target_id").annotate(
        report_count=Count("pk"),
        open_report_count=Count("pk", filter=Q(status=ListingReport.Status.OPEN)),
        last_reported_at=Max("created_at"),
        subject_id=Min("subject_id"),
    )
    if status == STATE_DECIDED:
        return groups.order_by("-last_reported_at", "-kind", "-target_id")
    # Open reports first, the longest waiting at the top; then the rest.
    return groups.order_by("-open_report_count", "last_reported_at", "kind", "target_id")


def _target_labels(keys) -> dict[tuple[str, int], tuple[str, bool]]:
    """Each target's name and whether it still exists, read in bulk for one page."""

    ids = {kind: set() for kind in ListingReport.Kind.values}
    for kind, target_id in keys:
        ids[kind].add(target_id)
    profiles = set(
        PublicProfile.objects.filter(pk__in=ids[ListingReport.Kind.PROFILE]).values_list(
            "pk", flat=True
        )
    )
    journeys = set(
        Journey.objects.filter(pk__in=ids[ListingReport.Kind.TRIP]).values_list(
            "pk", flat=True
        )
    )
    requests = dict(
        DeliveryRequest.objects.filter(pk__in=ids[ListingReport.Kind.REQUEST]).values_list(
            "pk", "tracking_number"
        )
    )
    labels = {}
    for kind, target_id in keys:
        if kind == ListingReport.Kind.PROFILE:
            labels[(kind, target_id)] = ("Public profile", target_id in profiles)
        elif kind == ListingReport.Kind.TRIP:
            labels[(kind, target_id)] = (f"Trip {target_id}", target_id in journeys)
        else:
            number = requests.get(target_id)
            labels[(kind, target_id)] = (
                f"Parcel {number or target_id}", target_id in requests
            )
    return labels


def _state_cell(row, reports) -> dict:
    if row["open_report_count"]:
        return open_state(row["open_report_count"])
    last = max(
        (report for report in reports if report.decided_at),
        key=lambda report: report.decided_at,
        default=None,
    )
    if last and last.status == ListingReport.Status.ACTIONED:
        return decided_state("Marked as actioned", "ok", reports)
    return decided_state("Reports dismissed", "", reports)


def listing_reports(request):
    from .console_views import _page, _person_link

    page_obj = _page(request, _queue(request))
    groups = list(page_obj.object_list)
    keys = [(row["kind"], row["target_id"]) for row in groups]
    condition = Q()
    for kind, target_id in keys:
        condition |= Q(kind=kind, target_id=target_id)
    reports = grouped_reports(
        ListingReport.objects.filter(condition) if keys else ListingReport.objects.none(),
        lambda report: (report.kind, report.target_id),
    )
    labels = _target_labels(keys)
    users = User.objects.in_bulk({row["subject_id"] for row in groups})

    def row(group):
        key = (group["kind"], group["target_id"])
        subject = users[group["subject_id"]]
        label, exists = labels[key]
        about = reports[key]
        return {"cells": (
            lead_cell(
                label,
                "Still there" if exists else "No longer available",
                href=admin_url(
                    request, "admin_console:listing-report-detail",
                    route_kwargs={"kind": group["kind"], "target_id": group["target_id"]},
                    preserve_query=QUEUE_QUERY,
                ),
                icon=KIND_ICONS[group["kind"]],
                aria_label=f"Open the reports about {label}",
            ),
            text_cell(
                display_name(subject),
                subject.email,
                href=_person_link(request, subject, "listing-reports"),
            ),
            text_cell(reason_summary(about), counted(group["report_count"], "report")),
            _state_cell(group, about),
            text_cell(f"{age_label(group['last_reported_at'])} ago"),
        )}

    return report_queue_page(
        request,
        title="Member reports",
        description=(
            "Public profiles, trips and parcels reported by members. Act on each within "
            "a day. The person is never told who reported."
        ),
        columns=("Listing", "Member", "Why it was reported", "State", "Last report"),
        page_obj=page_obj,
        records=groups,
        row_for=row,
        is_waiting=lambda group: group["open_report_count"] > 0,
        waiting_empty=(
            "No listing is waiting", "When a member reports a public listing, it appears here."
        ),
        empty=(
            "No reported listings found",
            "When a member reports a public listing, it appears here.",
        ),
        search_placeholder="Member or reporter",
    )


def _target_detail(request, kind: str, target_id: int, subject, *, own_case: bool) -> dict:
    """The target's own console page, if it still exists."""

    if kind == ListingReport.Kind.PROFILE:
        profile = PublicProfile.objects.filter(pk=target_id).first()
        return {
            "label": "Public profile",
            "hidden": profile is not None and profile.hidden_at is not None,
            "url": (
                reverse("admin_console:user-detail", args=(subject.pk,)) + "?tab=discovery"
                if profile and has_admin_permission(request.user, "view_users") else ""
            ),
            "exists": profile is not None,
            "photo_url": (
                reverse("admin_console:user-photo-remove", args=(subject.pk,))
                if profile and not own_case and subject.pk != request.user.pk
                and has_admin_permission(request.user, "moderate_profile_photos")
                and ProfilePhoto.objects.filter(user=subject, state=ProfilePhoto.State.ACTIVE).exists()
                else ""
            ),
        }
    if kind == ListingReport.Kind.TRIP:
        exists = Journey.objects.filter(pk=target_id).exists()
        return {
            "label": f"Trip {target_id}",
            "hidden": False,
            "url": reverse("admin_console:journey-detail", args=(target_id,))
            if exists and has_admin_permission(request.user, "view_journeys") else "",
            "exists": exists,
        }
    delivery_request = DeliveryRequest.objects.filter(pk=target_id).first()
    return {
        "label": (
            f"Parcel {tracking.for_request(delivery_request)}"
            if delivery_request
            else f"Parcel {target_id}"
        ),
        "hidden": delivery_request is not None and delivery_request.hidden_at is not None,
        "url": (
            reverse("admin_console:request-detail", args=(target_id,))
            if delivery_request and has_admin_permission(request.user, "view_requests")
            else ""
        ),
        "exists": delivery_request is not None,
    }


def _listing_actions(request, kind, target, subject, deletion_url, own_case) -> list[dict]:
    """Where to act on what was reported; only rows this role may open."""

    rows = []
    if target["url"]:
        label, text = {
            ListingReport.Kind.PROFILE: ("Open the profile on their page", "Hide it there"),
            ListingReport.Kind.TRIP: ("Open the trip", ""),
            ListingReport.Kind.REQUEST: ("Open the parcel", "Hide it there"),
        }[kind]
        rows.append(linked_row(KIND_ICONS[kind], label, text, target["url"]))
    if target.get("photo_url"):
        rows.append(linked_row(
            "photo", "Remove the photo", "They read your reason", target["photo_url"]
        ))
    ban = None if own_case else header_action(request, subject)
    if ban and not subject.is_banned:
        rows.append(linked_row("off", "Ban the account", "Signed out at once", ban["url"]))
    if deletion_url:
        rows.append(linked_row("person", "Account deletion requests", "", deletion_url))
    return rows


def listing_report_detail(request, kind: str, target_id: int):
    from .console_views import _operation_error, _render

    if kind not in ListingReport.Kind.values:
        raise Http404
    reports = list(
        ListingReport.objects.filter(kind=kind, target_id=target_id)
        .select_related("subject", "reporter", "decided_by")
        .order_by("-created_at", "-pk")
    )
    if not reports:
        raise Http404
    subject = reports[0].subject
    open_reports = sum(
        1 for report in reports if report.status == ListingReport.Status.OPEN
    )
    may_moderate = has_admin_permission(request.user, MODERATE_PERMISSION)
    own_case = any(
        request.user.pk in (report.subject_id, report.reporter_id) for report in reports
    )

    action = request.POST.get("action", "") if request.method == "POST" else ""
    forms_by_action = {
        key: DecisionForm(request.POST if action == key else None, prefix=key)
        for key in ACTIONS
    }
    if action:
        if action not in ACTIONS:
            raise Http404
        if not may_moderate:
            raise PermissionDenied
        if own_case:
            raise PermissionDenied
        form = forms_by_action[action]
        if form.is_valid():
            try:
                decide(
                    kind=kind,
                    target_id=target_id,
                    actor=request.user,
                    action=action,
                    reason=form.cleaned_data["reason"],
                )
            except DiscoveryError as exc:
                _operation_error(request, "Deciding on the reported listing", exc)
            else:
                request.session["listing_report_completed"] = [kind, target_id]
                messages.success(request, DECISIONS[action][2])
                return admin_redirect(
                    request, "admin_console:listing-report-detail",
                    route_kwargs={"kind": kind, "target_id": target_id}, preserve_query=QUEUE_QUERY,
                )

    decisions = [
        {
            "action": key,
            "title": DECISIONS[key][0],
            "help": DECISIONS[key][1],
            "form": forms_by_action[key],
            "danger": key == ACTION_ACTIONED,
        }
        for key in ACTIONS
        if may_moderate and not own_case and open_reports
    ]
    own_reports = ListingReport.objects.filter(
        kind=OuterRef("kind"), target_id=OuterRef("target_id")
    ).filter(Q(subject=request.user) | Q(reporter=request.user))
    decidable = _queue(request).filter(open_report_count__gt=0).filter(~Exists(own_reports))
    place = None
    if may_moderate and not own_case:
        place, _ = queue_place(
            [(group["kind"], group["target_id"]) for group in decidable], (kind, target_id)
        )
    next_url = None
    if (
        may_moderate and not own_case
        and request.session.get("listing_report_completed") == [kind, target_id]
        and request.GET.get("status", "") in ("", STATE_OPEN)
    ):
        row = decidable.exclude(kind=kind, target_id=target_id).first()
        if row:
            next_url = admin_url(
                request, "admin_console:listing-report-detail",
                route_kwargs={"kind": row["kind"], "target_id": row["target_id"]},
                preserve_query=QUEUE_QUERY,
            )
    from . import worklist

    deletion_url = (
        worklist.queue_definition("deletion_requests").url
        if has_admin_permission(request.user, "view_users") else None
    )
    audits = None
    if has_admin_permission(request.user, "view_audit_log"):
        audits = audit_entries(AdminAuditLog.objects.filter(
            target_type="discovery.listingreport", target_id=f"{kind}:{target_id}"
        ).select_related("actor")[:20])
    target = _target_detail(request, kind, target_id, subject, own_case=own_case)
    title = (
        f"{display_name(subject)}’s public profile"
        if kind == ListingReport.Kind.PROFILE
        else target["label"]
    )
    if open_reports:
        state = {"label": counted(open_reports, "open report"), "tone": "needs", "icon": "report"}
    else:
        state = {"label": "Reports decided", "tone": "", "icon": "done"}
    return _render(
        request,
        "admin/console/listing_report_detail.html",
        {
            "title": title,
            "state": state,
            "kind": kind,
            "kind_label": KIND_LABELS[kind],
            "target": target,
            "subject": subject,
            "reports": reports,
            "open_reports": open_reports,
            "may_moderate": may_moderate,
            "decisions": decisions,
            "own_case": own_case,
            "place": place,
            "next_url": next_url,
            "deletion_url": deletion_url,
            "audits": audits,
            "actions": _listing_actions(request, kind, target, subject, deletion_url, own_case),
            "linked": [person_item(request, subject, "Listed by", "listing-reports")],
            "queue_url": admin_url(
                request, "admin_console:listing-reports", preserve_query=QUEUE_QUERY
            ),
        },
    )
