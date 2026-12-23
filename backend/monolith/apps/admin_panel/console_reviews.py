"""Reported reviews in the console (spec 18, plan L13A).

One queue of the reviews members reported, the ones with open reports first,
each with the delivery it belongs to, how many reports it has and why. A
review's page shows it as written, every report with its reporter (staff only:
the author is never told who reported), and the four decisions, each with a
required reason that is audited and stays internal. The rules live in
`apps.ratings.moderation`; these views collect reasons and show outcomes.
"""

from __future__ import annotations

from collections import Counter, defaultdict

from django import forms
from django.contrib import messages
from django.core.exceptions import PermissionDenied
from django.db.models import Count, IntegerField, Max, OuterRef, Subquery, Value
from django.db.models.functions import Coalesce
from django.http import Http404
from django.shortcuts import get_object_or_404
from django.utils.html import format_html

from apps.core.templatetags.console import day_label, parcel_icon
from apps.parcels import tracking
from apps.ratings.models import Rating, RatingModeration, RatingReport
from apps.ratings.moderation import (
    ACTION_DISMISS,
    ACTION_HIDE_COMMENT,
    ACTION_LIFT,
    ACTION_REMOVE,
    ACTIONS,
    MODERATE_PERMISSION,
    ModerationError,
    decide,
)
from apps.ratings.services import is_revealed

from . import tracking_search
from .console_forms import ConsoleForm
from .console_presenters import age_label, lead_cell, status_cell, text_cell
from .console_records import audit_entries, person_item, queue_place, queue_sections, record_item
from .models import AdminAuditLog
from .people_links import display_name
from .permissions import has_admin_permission, refuse_own_subject
from .utils import admin_redirect, admin_url, bounded_query_text, positive_page

STATE_OPEN = "open"
STATE_DECIDED = "decided"
REVIEW_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset({STATE_OPEN, STATE_DECIDED}),
    "page": positive_page,
}

#: What each decision is called on its button and in the success message.
DECISIONS = {
    ACTION_DISMISS: (
        "Dismiss the reports",
        "The review stays as it is.",
        "The reports are dismissed. The review is unchanged.",
    ),
    ACTION_HIDE_COMMENT: (
        "Hide the comment",
        "The score and tags still count. The text is replaced by “Comment removed by Wassla”.",
        "The comment is hidden. The score still counts.",
    ),
    ACTION_REMOVE: (
        "Remove the rating",
        "It leaves every public average, count and list. The rated person still sees "
        "it, marked “Removed by Wassla, not counted”.",
        "The rating is removed from every public average, count and list.",
    ),
    ACTION_LIFT: (
        "Lift the decision",
        "The review is shown and counted as written again.",
        "The decision is lifted. The review is shown as written.",
    ),
}


class DecisionForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log and kept internal: members never see it.",
    )


def _open_reports():
    return RatingReport.objects.filter(
        rating_id=OuterRef("pk"), status=RatingReport.Status.OPEN
    )


def _queue(request):
    from .console_views import _search

    open_count = (
        _open_reports().order_by().values("rating_id").annotate(n=Count("pk")).values("n")
    )
    queryset = (
        Rating.objects.filter(reports__isnull=False)
        .select_related(
            "deal__delivery_request", "rater", "ratee", "moderation__decided_by"
        )
        .annotate(
            report_count=Count("reports", distinct=True),
            open_report_count=Coalesce(
                Subquery(open_count, output_field=IntegerField()), Value(0)
            ),
            last_reported_at=Max("reports__created_at"),
        )
        # Open reports first, the longest waiting at the top; then the rest.
        .order_by("-open_report_count", "last_reported_at", "pk")
    )
    status = request.GET.get("status", "")
    if status == STATE_OPEN:
        queryset = queryset.filter(open_report_count__gt=0)
    elif status == STATE_DECIDED:
        queryset = queryset.filter(open_report_count=0).order_by("-last_reported_at", "-pk")
    return _search(
        queryset,
        request,
        ("rater__email", "ratee__email", "comment"),
        tracking_paths=tuple(f"deal__{path}" for path in tracking_search.DEAL),
    )


# --- what the three report queues share ---------------------------------------


def grouped_reports(reports, key) -> dict:
    """Every report behind one page of a queue, by what it is about, in one query."""

    grouped = defaultdict(list)
    for report in reports.select_related("decided_by").order_by("created_at", "pk"):
        grouped[key(report)].append(report)
    return grouped


def reason_summary(reports) -> str:
    """The reasons given, most frequent first: "Offensive ×2, Untrue"."""

    labels = {report.reason: report.get_reason_display() for report in reports}
    counts = Counter(report.reason for report in reports)
    return ", ".join(
        f"{labels[reason]} ×{n}" if n > 1 else labels[reason]
        for reason, n in sorted(counts.items(), key=lambda item: (-item[1], item[0]))
    )


def counted(n: int, word: str) -> str:
    return f"{n} {word}{'' if n == 1 else 's'}"


def open_state(count: int, note: str = "") -> dict:
    cell = status_cell("", counted(count, "open report"), note)
    return {**cell, "tone": "needs", "icon": "report"}


def decided_state(label: str, tone: str, reports, *, at=None, by=None) -> dict:
    """A closed case: the outcome, then when and who (by default, the last decision)."""

    last = max(
        (report for report in reports if report.decided_at),
        key=lambda report: report.decided_at,
        default=None,
    )
    if at is None and last is not None:
        at, by = last.decided_at, last.decided_by
    said = f"{day_label(at)}, {display_name(by)}" if at else ""
    return {**status_cell("", label, said), "tone": tone, "icon": "" if tone else "done"}


def linked_words(before: str, name: str, href: str, after: str = ""):
    """"by Julien Moreau, sender", with the name as a link when there is one."""

    if href:
        return format_html('{}<a class="t-link" href="{}">{}</a>{}', before, href, name, after)
    return format_html("{}{}{}", before, name, after)


def report_queue_page(
    request, *, title, description, columns, page_obj, records, row_for, is_waiting,
    waiting_empty, empty, search_placeholder,
):
    """One of the three "Member reports" queues."""

    from .console_views import _table

    status = request.GET.get("status", "")
    sections = queue_sections(
        columns,
        records,
        row_for,
        is_waiting=is_waiting,
        show_waiting=status == STATE_OPEN
        or (not status and bool(records) and page_obj.number == 1),
        note="Most reported first",
        waiting_empty=waiting_empty,
        empty=empty,
    )
    return _table(
        request,
        title=title,
        description=description,
        columns=columns,
        rows=[],
        page_obj=page_obj,
        empty_title="",
        empty_text="",
        extra_filters=({
            "name": "status",
            "label": "State",
            "all_label": "All reports",
            "choices": ((STATE_OPEN, "Open reports"), (STATE_DECIDED, "Decided")),
            "current": status,
        },),
        search_placeholder=search_placeholder,
        template="admin/console/queue.html",
        context={"list_css": "care-list five reports", "sections": sections},
    )


# --- reviews -------------------------------------------------------------------


_MODERATION_CHIPS = {
    RatingModeration.State.COMMENT_HIDDEN: ("Comment hidden", "ok"),
    RatingModeration.State.REMOVED: ("Rating removed", "bad"),
}


def _moderation_of(rating) -> RatingModeration | None:
    """The standing decision, read from `select_related` without a query."""

    try:
        return rating.moderation
    except RatingModeration.DoesNotExist:
        return None


def _state_cell(rating, reports) -> dict:
    moderation = _moderation_of(rating)
    decided = _MODERATION_CHIPS[moderation.state] if moderation else None
    if rating.open_report_count:
        return open_state(
            rating.open_report_count, decided[0] if decided else "Shown as written"
        )
    label, tone = decided or ("Reports dismissed", "")
    return decided_state(
        label, tone, reports,
        at=moderation.decided_at if moderation else None,
        by=moderation.decided_by if moderation else None,
    )


def _excerpt(text: str, limit: int = 90) -> str:
    text = " ".join((text or "").split())
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def reviews(request):
    from .console_views import _page, _person_link

    page_obj = _page(request, _queue(request))
    ratings = list(page_obj.object_list)
    reports = grouped_reports(
        RatingReport.objects.filter(rating_id__in=[rating.pk for rating in ratings]),
        lambda report: report.rating_id,
    )

    def row(rating):
        about = reports[rating.pk]
        comment = _excerpt(rating.comment)
        return {"cells": (
            lead_cell(
                f"{rating.score} of 5",
                f"“{comment}”" if comment else "No comment",
                href=admin_url(
                    request, "admin_console:review-detail",
                    route_kwargs={"pk": rating.pk}, preserve_query=REVIEW_QUEUE_QUERY,
                ),
                icon="star",
                aria_label=f"Open the review {rating.pk}",
            ),
            text_cell(
                display_name(rating.ratee),
                linked_words(
                    "by ",
                    display_name(rating.rater),
                    _person_link(request, rating.rater, "reviews"),
                    f", {rating.get_rater_role_display().split()[0].lower()}",
                ),
                href=_person_link(request, rating.ratee, "reviews"),
            ),
            text_cell(
                reason_summary(about),
                f"{tracking.for_deal(rating.deal)}, {counted(rating.report_count, 'report')}",
            ),
            _state_cell(rating, about),
            text_cell(f"{age_label(rating.last_reported_at)} ago"),
        )}

    return report_queue_page(
        request,
        title="Member reports",
        description="The author of a review is never told who reported it.",
        columns=("Review", "About", "Why it was reported", "State", "Last report"),
        page_obj=page_obj,
        records=ratings,
        row_for=row,
        is_waiting=lambda rating: rating.open_report_count > 0,
        waiting_empty=("No review is waiting", "When a member reports a review, it appears here."),
        empty=("No reported reviews found", "When a member reports a review, it appears here."),
        search_placeholder="Tracking number, person or words",
    )


def available_decisions(rating, moderation, open_reports: int) -> dict[str, bool]:
    """Which of the four decisions the review page offers now (and the AI
    helper may prepare): the same answer for both."""

    state = moderation.state if moderation else None
    return {
        ACTION_DISMISS: bool(open_reports),
        ACTION_HIDE_COMMENT: state != RatingModeration.State.COMMENT_HIDDEN
        and bool((rating.comment or "").strip()),
        ACTION_REMOVE: state != RatingModeration.State.REMOVED,
        ACTION_LIFT: moderation is not None,
    }


def review_detail(request, pk: int):
    from .console_views import _operation_error, _render

    rating = get_object_or_404(
        Rating.objects.select_related(
            "deal__delivery_request", "deal__sender", "deal__traveler", "rater", "ratee"
        ).prefetch_related("deal__ratings"),
        pk=pk,
    )
    moderation = (
        RatingModeration.objects.select_related("decided_by").filter(rating=rating).first()
    )
    reports = list(
        RatingReport.objects.filter(rating=rating)
        .select_related("reporter", "decided_by")
        .order_by("-created_at", "-pk")
    )
    open_reports = sum(1 for report in reports if report.status == RatingReport.Status.OPEN)
    may_moderate = has_admin_permission(request.user, MODERATE_PERMISSION)
    subjects = (rating.rater_id, rating.ratee_id, *(r.reporter_id for r in reports))
    own_case = request.user.pk in subjects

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
        refuse_own_subject(request.user.pk, *subjects)
        form = forms_by_action[action]
        if form.is_valid():
            try:
                decide(
                    rating_id=rating.pk,
                    actor=request.user,
                    action=action,
                    reason=form.cleaned_data["reason"],
                )
            except ModerationError as exc:
                _operation_error(request, "Deciding on the review", exc)
            else:
                request.session["review_completed"] = rating.pk
                messages.success(request, DECISIONS[action][2])
                return admin_redirect(
                    request, "admin_console:review-detail",
                    route_kwargs={"pk": rating.pk}, preserve_query=REVIEW_QUEUE_QUERY,
                )

    available = available_decisions(rating, moderation, open_reports)
    decisions = [
        {
            "action": key,
            "title": DECISIONS[key][0],
            "help": DECISIONS[key][1],
            "form": forms_by_action[key],
            "danger": key == ACTION_REMOVE,
        }
        for key in ACTIONS
        if may_moderate and not own_case and available[key]
    ]
    place = None
    if may_moderate and not own_case:
        place, _ = queue_place(
            _queue(request).filter(open_report_count__gt=0)
            .exclude(rater=request.user)
            .exclude(ratee=request.user)
            .exclude(reports__reporter=request.user)
            .values_list("pk", flat=True),
            rating.pk,
        )
    next_url = None
    if (
        may_moderate and not own_case
        and request.session.get("review_completed") == rating.pk
        and request.GET.get("status", "") in ("", STATE_OPEN)
    ):
        next_id = (
            _queue(request).filter(open_report_count__gt=0)
            .exclude(pk=rating.pk)
            .exclude(rater=request.user)
            .exclude(ratee=request.user)
            .exclude(reports__reporter=request.user)
            .values_list("pk", flat=True).first()
        )
        if next_id:
            next_url = admin_url(
                request, "admin_console:review-detail",
                route_kwargs={"pk": next_id}, preserve_query=REVIEW_QUEUE_QUERY,
            )
    audits = None
    if has_admin_permission(request.user, "view_audit_log"):
        audits = audit_entries(AdminAuditLog.objects.filter(
            target_type="ratings.rating", target_id=str(rating.pk)
        ).select_related("actor")[:20])
    deal = rating.deal
    written_by = "sender" if rating.rater_role == Rating.RaterRole.SENDER else "traveler"
    rated_as = "traveler" if written_by == "sender" else "sender"
    if moderation:
        label, tone = _MODERATION_CHIPS[moderation.state]
        state = {"label": label, "tone": tone, "icon": ""}
    elif open_reports:
        state = {"label": counted(open_reports, "open report"), "tone": "needs", "icon": "report"}
    else:
        state = {"label": "Shown as written", "tone": "", "icon": "done"}
    ratee_name = display_name(rating.ratee)
    return _render(
        request,
        "admin/console/review_detail.html",
        {
            "title": f"{rating.score} of 5, about {ratee_name}",
            "rating": rating,
            "rater_name": display_name(rating.rater),
            "ratee_name": ratee_name,
            "stars": range(5),
            "written_by": written_by,
            "revealed": is_revealed(rating, deal=deal),
            "moderation": moderation,
            "state": state,
            "reports": reports,
            "open_reports": open_reports,
            "tracking_number": tracking.for_deal(deal),
            "may_moderate": may_moderate,
            "decisions": decisions,
            "own_case": own_case,
            "place": place,
            "next_url": next_url,
            "audits": audits,
            "linked": [
                person_item(request, rating.rater, f"Wrote it, {written_by}", "reviews"),
                person_item(request, rating.ratee, f"Rated, {rated_as}", "reviews"),
                record_item(
                    request, "view_deals", parcel_icon(deal.delivery_request), "Delivery",
                    deal.delivery_request.title or "", "deal-detail", deal.pk,
                ),
            ],
            "queue_url": admin_url(
                request, "admin_console:reviews", preserve_query=REVIEW_QUEUE_QUERY
            ),
        },
    )
