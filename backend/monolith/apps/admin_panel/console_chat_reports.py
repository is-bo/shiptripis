"""Reported chat messages in the console (App Store 1.2, plan STORE).

One queue of the messages members reported, the ones with open reports first.
A message's page shows it in its conversation (the messages just before and
after it), every report with its reporter (the sender is never told who
reported), and the decisions, each with a required reason that is audited and
stays internal. The rules live in `apps.chat.moderation`; these views collect
reasons and show outcomes. Suspending a member who keeps sending abuse is the
person page's own action.
"""

from __future__ import annotations

from django.contrib import messages
from django.core.exceptions import PermissionDenied
from django.db.models import Count, IntegerField, Max, OuterRef, Subquery, Value
from django.db.models.functions import Coalesce
from django.http import Http404, HttpResponse, HttpResponseRedirect
from django.shortcuts import get_object_or_404

from apps.chat.models import ChatMessage, ChatMessageReport
from apps.chat.moderation import (
    ACTION_DISMISS,
    ACTION_REMOVE,
    ACTION_RESTORE,
    ACTIONS,
    MODERATE_PERMISSION,
    ChatModerationError,
    available_decisions,
    decide,
)
from apps.core.stored_photos import PhotoStorageUnavailable, staff_url
from apps.parcels import tracking

from . import tracking_search
from .console_presenters import age_label, lead_cell, text_cell
from .console_records import audit_entries, person_item, queue_place, record_item
from .console_records import item as linked_row
from .console_reviews import (
    DecisionForm,
    counted,
    decided_state,
    grouped_reports,
    linked_words,
    open_state,
    reason_summary,
    report_queue_page,
)
from .models import AdminAuditLog
from .people_links import display_name, may_open_people, person_href
from .permissions import has_admin_permission, refuse_own_subject
from .services import record_admin_action
from .utils import admin_redirect, admin_url, bounded_query_text, positive_page

STATE_OPEN = "open"
STATE_DECIDED = "decided"
QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset({STATE_OPEN, STATE_DECIDED}),
    "page": positive_page,
}

#: How many messages before and after the reported one its page shows.
CONTEXT_MESSAGES = 5

#: What each decision is called on its button, its help and its success message.
DECISIONS = {
    ACTION_DISMISS: (
        "Dismiss the reports",
        "The message stays as it is.",
        "The reports are dismissed. The message is unchanged.",
    ),
    ACTION_REMOVE: (
        "Remove the message",
        "Both members see “Removed by Wassla” in its place. What it said stays here "
        "and in the audit log.",
        "The message is removed from the conversation.",
    ),
    ACTION_RESTORE: (
        "Restore the message",
        "Both members see the message as written again.",
        "The message is restored.",
    ),
}


def _open_reports():
    return ChatMessageReport.objects.filter(
        message_id=OuterRef("pk"), status=ChatMessageReport.Status.OPEN
    )


def _queue(request):
    from .console_views import _search

    open_count = (
        _open_reports().order_by().values("message_id").annotate(n=Count("pk")).values("n")
    )
    queryset = (
        ChatMessage.objects.filter(reports__isnull=False)
        .select_related(
            "sender", "removed_by", "match__parcel", "match__sender", "match__traveler"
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
        ("sender__email", "match__sender__email", "match__traveler__email", "body"),
        tracking_paths=tuple(f"match__{path}" for path in tracking_search.MATCH),
    )


def _state_cell(message, reports) -> dict:
    if message.open_report_count:
        return open_state(
            message.open_report_count, "Removed" if message.removed_at else "Act within a day"
        )
    if message.removed_at:
        return decided_state(
            "Message removed", "bad", reports, at=message.removed_at, by=message.removed_by
        )
    return decided_state("Reports dismissed", "", reports)


def _excerpt(message: ChatMessage, limit: int = 90) -> str:
    text = " ".join((message.body or "").split())
    if not text:
        if message.photo_key:
            return "Photo"
        return "Photo (expired)" if message.photo_width is not None else ""
    suffix = " (photo)" if message.photo_key else ""
    max_text = limit - len(suffix)
    short = text if len(text) <= max_text else text[: max_text - 1].rstrip() + "…"
    return short + suffix


def _context_messages(message: ChatMessage) -> list[ChatMessage]:
    thread = ChatMessage.objects.filter(match_id=message.match_id).select_related("sender")
    before = list(thread.filter(pk__lt=message.pk).order_by("-pk")[:CONTEXT_MESSAGES])
    after = list(thread.filter(pk__gt=message.pk).order_by("pk")[:CONTEXT_MESSAGES])
    return [*reversed(before), message, *after]


def chat_reports(request):
    from .console_views import _page, _person_link

    page_obj = _page(request, _queue(request))
    reported = list(page_obj.object_list)
    reports = grouped_reports(
        ChatMessageReport.objects.filter(message_id__in=[message.pk for message in reported]),
        lambda report: report.message_id,
    )

    def row(message):
        match = message.match
        recipient = match.traveler if message.sender_id == match.sender_id else match.sender
        about = reports[message.pk]
        excerpt = _excerpt(message)
        return {"cells": (
            lead_cell(
                f"“{excerpt}”" if (message.body or "").strip() else excerpt,
                tracking.for_request(match.parcel),
                href=admin_url(
                    request, "admin_console:chat-report-detail",
                    route_kwargs={"pk": message.pk}, preserve_query=QUEUE_QUERY,
                ),
                icon="chat",
                aria_label=f"Open the reported message {message.pk}",
            ),
            text_cell(
                display_name(message.sender),
                linked_words(
                    "to ",
                    display_name(recipient),
                    _person_link(request, recipient, "chat-reports"),
                ),
                href=_person_link(request, message.sender, "chat-reports"),
            ),
            text_cell(reason_summary(about), counted(message.report_count, "report")),
            _state_cell(message, about),
            text_cell(f"{age_label(message.last_reported_at)} ago"),
        )}

    return report_queue_page(
        request,
        title="Member reports",
        description=(
            "Act on each report within a day. The sender of a message is never told "
            "who reported it."
        ),
        columns=("Message", "Sent by", "Why it was reported", "State", "Last report"),
        page_obj=page_obj,
        records=reported,
        row_for=row,
        is_waiting=lambda message: message.open_report_count > 0,
        waiting_empty=(
            "No message is waiting", "When a member reports a chat message, it appears here."
        ),
        empty=(
            "No reported messages found",
            "When a member reports a chat message, it appears here.",
        ),
        search_placeholder="Tracking number, person or words",
    )


def chat_report_detail(request, pk: int):
    from .console_views import _operation_error, _render

    message = get_object_or_404(
        ChatMessage.objects.select_related(
            "sender", "removed_by", "match__parcel", "match__sender", "match__traveler"
        ).filter(reports__isnull=False).distinct(),
        pk=pk,
    )
    match = message.match
    reports = list(
        ChatMessageReport.objects.filter(message=message)
        .select_related("reporter", "decided_by")
        .order_by("-created_at", "-pk")
    )
    open_reports = sum(1 for r in reports if r.status == ChatMessageReport.Status.OPEN)
    may_moderate = has_admin_permission(request.user, MODERATE_PERMISSION)
    subjects = (
        message.sender_id, match.sender_id, match.traveler_id, *(r.reporter_id for r in reports)
    )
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
                    message_id=message.pk,
                    actor=request.user,
                    action=action,
                    reason=form.cleaned_data["reason"],
                )
            except ChatModerationError as exc:
                _operation_error(request, "Deciding on the message", exc)
            else:
                request.session["chat_report_completed"] = message.pk
                messages.success(request, DECISIONS[action][2])
                return admin_redirect(
                    request, "admin_console:chat-report-detail",
                    route_kwargs={"pk": message.pk}, preserve_query=QUEUE_QUERY,
                )

    conversation = _context_messages(message)

    available = available_decisions(message, open_reports)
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
            .exclude(match__sender=request.user)
            .exclude(match__traveler=request.user)
            .exclude(reports__reporter=request.user)
            .values_list("pk", flat=True),
            message.pk,
        )
    next_url = None
    if (
        may_moderate and not own_case
        and request.session.get("chat_report_completed") == message.pk
        and request.GET.get("status", "") in ("", STATE_OPEN)
    ):
        next_id = (
            _queue(request).filter(open_report_count__gt=0)
            .exclude(pk=message.pk)
            .exclude(match__sender=request.user)
            .exclude(match__traveler=request.user)
            .exclude(reports__reporter=request.user)
            .values_list("pk", flat=True).first()
        )
        if next_id:
            next_url = admin_url(
                request, "admin_console:chat-report-detail",
                route_kwargs={"pk": next_id}, preserve_query=QUEUE_QUERY,
            )
    audits = None
    if has_admin_permission(request.user, "view_audit_log"):
        audits = audit_entries(AdminAuditLog.objects.filter(
            target_type="chat.chatmessage", target_id=str(message.pk)
        ).select_related("actor")[:20])
    if message.removed_at:
        state = {"label": "Removed", "tone": "bad", "icon": ""}
    elif open_reports:
        state = {"label": counted(open_reports, "open report"), "tone": "needs", "icon": "report"}
    else:
        state = {"label": "Shown as written", "tone": "", "icon": "done"}
    wrote_as = "sender" if message.sender_id == match.sender_id else "traveler"
    recipient = match.traveler if wrote_as == "sender" else match.sender
    linked = [
        person_item(request, message.sender, f"Wrote it, {wrote_as}", "chat-reports"),
        person_item(
            request,
            recipient,
            f"Received it, {'traveler' if wrote_as == 'sender' else 'sender'}",
            "chat-reports",
        ),
    ]
    deal = getattr(match, "deal", None)
    if deal is not None:
        linked.append(record_item(
            request, "view_deals", "box", "Delivery", deal.delivery_request.title or "",
            "deal-detail", deal.pk,
        ))
        linked += [
            record_item(
                request, "view_disputes", "scales", "Dispute", dispute.get_category_display(),
                "dispute-detail", dispute.pk,
            )
            for dispute in deal.disputes.order_by("pk")
        ]
    sender_url = (
        person_href(message.sender_id, source="chat-reports")
        if may_open_people(request.user) else ""
    )
    return _render(
        request,
        "admin/console/chat_report_detail.html",
        {
            "title": f"Message from {display_name(message.sender)}",
            "message": message,
            "conversation": conversation,
            "reports": reports,
            "open_reports": open_reports,
            "recipient_name": display_name(recipient),
            "sender_name": display_name(match.sender),
            "traveler_name": display_name(match.traveler),
            "state": state,
            "tracking_number": tracking.for_request(match.parcel),
            "may_moderate": may_moderate,
            "decisions": decisions,
            "own_case": own_case,
            "place": place,
            "next_url": next_url,
            "audits": audits,
            "linked": linked,
            "stop": [linked_row(
                "off", "Ban the account",
                "From the person’s page. Removing a message does not stop new ones.",
                sender_url,
            )],
            "queue_url": admin_url(
                request, "admin_console:chat-reports", preserve_query=QUEUE_QUERY
            ),
        },
    )


def chat_report_photo(request, pk: int, message_id: int):
    """Redirect to a short-lived signed URL for a photo on a chat report page."""

    reported = get_object_or_404(
        ChatMessage.objects.select_related("match__parcel")
        .filter(reports__isnull=False)
        .distinct(),
        pk=pk,
    )
    reporter_ids = ChatMessageReport.objects.filter(message=reported).values_list(
        "reporter_id", flat=True
    )
    refuse_own_subject(
        request.user.pk,
        reported.sender_id,
        reported.match.sender_id,
        reported.match.traveler_id,
        *reporter_ids,
    )
    target = next(
        (row for row in _context_messages(reported) if row.pk == message_id), None
    )
    if target is None or not target.photo_key:
        raise Http404
    try:
        url = staff_url(target)
    except PhotoStorageUnavailable as exc:
        return HttpResponse(str(exc), status=503)
    record_admin_action(
        actor=request.user,
        action="chat.photo_viewed",
        target=target,
        reason="Review reported chat message",
        reference=tracking.for_request(reported.match.parcel),
        metadata={"reported_message_id": reported.pk, "match_id": reported.match_id},
    )
    response = HttpResponseRedirect(url)
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response
