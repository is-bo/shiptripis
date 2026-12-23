"""Wassla Support conversations in the operations console.

Every write goes through `apps.support.services` (reply, take, solve); this
module only validates form/query input, orders the inbox in SQL, formats the
contract context, and delegates photo storage to `apps.core.stored_photos`.
"""

from __future__ import annotations

import re
from urllib.parse import urlencode
from uuid import UUID, uuid4

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.core.paginator import Paginator
from django.db.models import (
    Case,
    Count,
    Exists,
    IntegerField,
    OuterRef,
    Q,
    Subquery,
    Value,
    When,
)
from django.http import Http404, HttpResponse, HttpResponseRedirect, JsonResponse
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.csrf import csrf_exempt, csrf_protect
from django.views.decorators.http import require_GET

from apps.core import stored_photos
from apps.core.languages import CommunicationLanguage, normalize_communication_language
from apps.core.stored_photos import (
    PhotoInvalid,
    PhotoRefused,
    PhotoStorageUnavailable,
    PhotoUploadHandler,
)
from apps.deals import lifecycle
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.disputes.services import can_open_dispute
from apps.parcels import tracking
from apps.support import hours, services, topics
from apps.support.models import SupportMessage, SupportThread

from . import console_records, tracking_search
from .console_forms import ConsoleForm
from .console_notes import notes_panel
from .console_presenters import age_label
from .console_support_page import (
    at_words,
    bands,
    inbox_line,
    short_name,
    solver_words,
    state_tag,
    talk,
)
from .console_views import _query_without_page, _render, capability_required
from .models import AdminNote
from .people_links import display_name, may_open_people, person_href
from .permissions import has_admin_permission, refuse_own_subject
from .utils import parse_positive_id

User = get_user_model()

INBOX_PAGE_SIZE = 25
CHAT_PAGE_SIZE = 50
POLL_LIMIT = 100
PREVIEW_LIMIT = 120
_MAX_BIGINT = (1 << 63) - 1

TAB_LABELS = (
    (SupportThread.State.WAITING_US.value, "Waiting for us"),
    (SupportThread.State.WAITING_MEMBER.value, "Waiting for them"),
    (SupportThread.State.SOLVED.value, "Solved"),
)
VALID_STATES = frozenset(state for state, _label in TAB_LABELS)

BUTTON_COPY = {
    SupportMessage.Button.OPEN_DISPUTE.value: (
        "Open a dispute",
        "Shows the member a button to open a dispute on this delivery.",
    ),
    SupportMessage.Button.ADD_EVIDENCE.value: (
        "Add a photo to the evidence",
        "Lets the member attach a photo from this chat to the open dispute.",
    ),
    SupportMessage.Button.OPEN_DELIVERY.value: (
        "Open the delivery",
        "Opens this delivery in the app.",
    ),
}


class SupportReplyForm(ConsoleForm):
    body = forms.CharField(
        required=False,
        label="Answer",
        widget=forms.Textarea(
            attrs={
                "class": "in",
                "rows": 2,
                "dir": "auto",
                "maxlength": services.MAX_BODY,
            }
        ),
    )
    photo = forms.FileField(
        required=False,
        label="Photo (optional)",
        widget=forms.FileInput(attrs={"accept": "image/*"}),
    )
    deal = forms.CharField(required=False, widget=forms.HiddenInput)
    seen = forms.IntegerField(required=False, widget=forms.HiddenInput)
    client_message_id = forms.UUIDField(widget=forms.HiddenInput)


def _language(user) -> tuple[str, str]:
    code = normalize_communication_language(getattr(user, "preferred_language", ""))
    return code, CommunicationLanguage(code).label


def _topic_deal_subquery():
    return Subquery(
        SupportMessage.objects.filter(
            thread_id=OuterRef(OuterRef("pk")), deal_id__isnull=False
        )
        .order_by("-id")
        .values("deal_id")[:1]
    )


def _inbox_queryset(request, *, state: str, query: str, now):
    queryset = (
        SupportThread.objects.filter(state=state)
        .exclude(member=request.user)
        .select_related("member", "assignee")
        .annotate(
            last_msg_id=Subquery(
                SupportMessage.objects.filter(thread_id=OuterRef("pk"))
                .order_by("-id")
                .values("pk")[:1]
            ),
            topic_deal_id=Subquery(
                SupportMessage.objects.filter(
                    thread_id=OuterRef("pk"), deal_id__isnull=False
                )
                .order_by("-id")
                .values("deal_id")[:1]
            ),
        )
    )
    if query:
        condition = Q(member__full_name__icontains=query) | Q(member__email__icontains=query)
        by_number = tracking_search.tracking_number_condition(
            query, ("deal__delivery_request__tracking_number",)
        )
        if by_number is not None:
            condition |= Exists(
                SupportMessage.objects.filter(by_number, thread_id=OuterRef("pk"))
            )
        queryset = queryset.filter(condition)
    if state == SupportThread.State.WAITING_US:
        topic_deal = _topic_deal_subquery()
        active_dispute = Exists(
            Dispute.objects.filter(
                deal_id=topic_deal, status__in=Dispute.ACTIVE_STATUSES
            )
        )
        in_carriage = Exists(
            Deal.objects.filter(pk=topic_deal, status__in=lifecycle.IN_CARRIAGE_STATUSES)
        )
        dispute_possible = Exists(
            Deal.objects.filter(pk=topic_deal, delivery_confirmed_at__isnull=False)
            .filter(Q(protection_ends_at__isnull=True) | Q(protection_ends_at__gt=now))
            .exclude(
                disputes__status__in=(*Dispute.ACTIVE_STATUSES, Dispute.Status.RESOLVED)
            )
        )
        queryset = queryset.annotate(
            priority=Case(
                When(active_dispute | in_carriage | dispute_possible, then=Value(0)),
                default=Value(1),
                output_field=IntegerField(),
            )
        ).order_by("priority", "waiting_since", "pk")
    else:
        queryset = queryset.order_by("-last_message_at", "-pk")
    if state == SupportThread.State.SOLVED:
        # The last words said, before the "Solved" line.
        queryset = queryset.annotate(
            last_said_id=Subquery(
                SupportMessage.objects.filter(thread_id=OuterRef("pk"))
                .exclude(kind=SupportMessage.Kind.SOLVED)
                .order_by("-id")
                .values("pk")[:1]
            )
        )
    return queryset


def _preview(message: SupportMessage | None) -> str:
    if message is None:
        return ""
    if message.kind == SupportMessage.Kind.SOLVED:
        return "Solved"
    text = " ".join((message.body or "").split())
    if text:
        return text if len(text) <= PREVIEW_LIMIT else text[: PREVIEW_LIMIT - 1].rstrip() + "…"
    if message.kind == SupportMessage.Kind.BUTTON and message.button:
        return message.get_button_display()
    return ""


def _topic_for_deal(deal: Deal | None, disputes: list[Dispute], member_id: int, now) -> dict | None:
    if deal is None:
        return None
    number = tracking.for_deal(deal)
    active = next(
        (dispute for dispute in disputes if dispute.status in Dispute.ACTIVE_STATUSES),
        None,
    )
    if active is not None:
        return {
            "label": f"Open dispute · {number}",
            "kind": "dispute_open",
            "tracking_number": number,
            "deadline": None,
        }
    if deal.status in lifecycle.IN_CARRIAGE_STATUSES:
        return {
            "label": f"On the way · {number}",
            "kind": "on_the_way",
            "tracking_number": number,
            "deadline": None,
        }
    if can_open_dispute(deal=deal, viewer_id=member_id, at=now, disputes=disputes):
        return {
            "label": f"Dispute window open · {number}",
            "kind": "dispute_possible",
            "tracking_number": number,
            "deadline": deal.protection_ends_at,
        }
    return {
        "label": f"{deal.get_status_display()} · {number}",
        "kind": "other",
        "tracking_number": number,
        "deadline": None,
    }


def _build_rows(request, threads: list[SupportThread], now) -> tuple[list[dict], list[dict]]:
    """The contract's rows, and what the list shows beside each one."""

    msg_ids = [thread.last_msg_id for thread in threads if thread.last_msg_id]
    msg_ids += [said for thread in threads if (said := getattr(thread, "last_said_id", None))]
    last_messages = (
        {
            msg.pk: msg
            for msg in SupportMessage.objects.filter(pk__in=msg_ids).select_related("author")
        }
        if msg_ids
        else {}
    )
    deal_ids = {thread.topic_deal_id for thread in threads if thread.topic_deal_id}
    deals = (
        {
            deal.pk: deal
            for deal in Deal.objects.filter(pk__in=deal_ids).select_related(
                "delivery_request"
            )
        }
        if deal_ids
        else {}
    )
    disputes_by_deal: dict[int, list[Dispute]] = {}
    if deal_ids:
        for dispute in Dispute.objects.filter(deal_id__in=deal_ids).order_by("pk"):
            disputes_by_deal.setdefault(dispute.deal_id, []).append(dispute)

    rows, lines = [], []
    for thread in threads:
        last_msg = last_messages.get(thread.last_msg_id)
        lang_code, lang_label = _language(thread.member)
        waiting = (
            thread.waiting_since
            if thread.state == SupportThread.State.WAITING_US
            else None
        )
        deal = deals.get(thread.topic_deal_id)
        rows.append(
            {
                "url": reverse("admin_console:support-chat", args=(thread.member_id,)),
                "name": display_name(thread.member),
                "language": lang_code,
                "language_label": lang_label,
                "preview": _preview(last_msg),
                "has_photo": bool(last_msg and last_msg.photo_key),
                "from_staff": bool(last_msg and last_msg.from_staff),
                "last_message_at": thread.last_message_at,
                "waiting_since": waiting,
                "waiting_label": age_label(waiting) if waiting is not None else "",
                "late": bool(waiting is not None and now >= hours.answer_due(waiting)),
                "assignee": display_name(thread.assignee) if thread.assignee_id else "",
                "mine": thread.assignee_id == request.user.pk,
                "topic": _topic_for_deal(
                    deal, disputes_by_deal.get(thread.topic_deal_id, []), thread.member_id, now
                ),
            }
        )
        said = last_messages.get(getattr(thread, "last_said_id", None)) or last_msg
        lines.append(
            inbox_line(
                thread,
                rows[-1],
                last=last_msg,
                said=said,
                deal=deal,
                viewer_id=request.user.pk,
                preview=_preview(said),
            )
        )
    return rows, lines


def _inbox_tabs_and_counts(request, *, state: str, query: str) -> tuple[list[dict], dict]:
    counts = (
        SupportThread.objects.exclude(member=request.user)
        .aggregate(
            waiting_us=Count("pk", filter=Q(state=SupportThread.State.WAITING_US)),
            waiting_member=Count(
                "pk", filter=Q(state=SupportThread.State.WAITING_MEMBER)
            ),
        )
    )
    base = reverse("admin_console:support")
    tabs = []
    for tab_state, label in TAB_LABELS:
        params = {"state": tab_state}
        if query:
            params["q"] = query
        tabs.append(
            {
                "state": tab_state,
                "label": label,
                "count": None if tab_state == SupportThread.State.SOLVED else counts[tab_state],
                "url": f"{base}?{urlencode(params)}",
                "current": tab_state == state,
            }
        )
    return tabs, counts


def _inbox_data(request, *, state: str, query: str, page_number, now):
    tabs, _counts = _inbox_tabs_and_counts(request, state=state, query=query)
    page_obj = Paginator(
        _inbox_queryset(request, state=state, query=query, now=now), INBOX_PAGE_SIZE
    ).get_page(page_number)
    rows, lines = _build_rows(request, list(page_obj.object_list), now)
    return tabs, rows, lines, page_obj


def _promises(request, now) -> tuple[dict | None, int]:
    """Who is late, and how many answers are still due today."""

    waiting = list(
        SupportThread.objects.filter(state=SupportThread.State.WAITING_US)
        .exclude(member=request.user)
        .select_related("member")
        .order_by("waiting_since")
    )
    late = [thread for thread in waiting if now >= hours.answer_due(thread.waiting_since)]
    today = now.astimezone(hours.ZONE).date()
    due_today = sum(
        1
        for thread in waiting[len(late):]
        if hours.answer_due(thread.waiting_since).astimezone(hours.ZONE).date() == today
    )
    if not late:
        return None, due_today
    return {
        "count": len(late),
        "name": display_name(late[0].member),
        "url": reverse("admin_console:support-chat", args=(late[0].member_id,)),
    }, due_today


def _sections(lines: list[dict], waiting_tab: bool) -> list[dict]:
    """The waiting list is split where the order changes: urgent, then everyone else."""

    if not waiting_tab:
        return [{"title": "", "note": "", "lines": lines}] if lines else []
    split = (
        ("Parcel moving or deadline running", "", [line for line in lines if line["urgent"]]),
        ("Everyone else", "Longest wait first", [line for line in lines if not line["urgent"]]),
    )
    return [{"title": title, "note": note, "lines": part} for title, note, part in split if part]


@require_GET
@capability_required(services.ANSWER_PERMISSION)
def support_inbox(request):
    raw_state = request.GET.get("state", SupportThread.State.WAITING_US.value)
    state = raw_state if raw_state in VALID_STATES else SupportThread.State.WAITING_US.value
    query = request.GET.get("q", "").strip()[:200]
    now = timezone.now()
    tabs, rows, lines, page_obj = _inbox_data(
        request,
        state=state,
        query=query,
        page_number=request.GET.get("page"),
        now=now,
    )
    waiting_tab = state == SupportThread.State.WAITING_US.value
    late, due_today = _promises(request, now) if waiting_tab else (None, 0)
    return _render(
        request,
        "admin/console/support_inbox.html",
        {
            "title": "Messages",
            "tabs": tabs,
            "rows": rows,
            "sections": _sections(lines, waiting_tab),
            "promise_hours": f"{hours.OPENS.hour}:00 to {hours.CLOSES.hour}:00",
            "late": late,
            "due_today": due_today,
            "page_obj": page_obj,
            "page_query": _query_without_page(request),
            "q": query,
            "state": state,
        },
    )


def _deals_with_disputes(messages_list: list[SupportMessage]) -> set[int]:
    deal_ids = {
        msg.deal_id
        for msg in messages_list
        if msg.kind == SupportMessage.Kind.BUTTON
        and msg.button == SupportMessage.Button.OPEN_DISPUTE
        and msg.deal_id is not None
    }
    if not deal_ids:
        return set()
    return set(
        Dispute.objects.filter(deal_id__in=deal_ids)
        .values_list("deal_id", flat=True)
        .distinct()
    )


def _serialize_message(
    msg: SupportMessage,
    *,
    member_id: int,
    deals_with_dispute: set[int],
    iso_dates: bool = False,
) -> dict:
    button = None
    if msg.kind == SupportMessage.Kind.BUTTON:
        button = {
            "action": msg.button,
            "label": msg.get_button_display(),
            "done": (
                msg.button == SupportMessage.Button.OPEN_DISPUTE
                and msg.deal_id in deals_with_dispute
            ),
        }
    return {
        "id": msg.pk,
        "at": msg.created_at.isoformat() if iso_dates else msg.created_at,
        "kind": msg.kind,
        "from_staff": msg.from_staff,
        "author": display_name(msg.author),
        "body": msg.body,
        "photo_url": (
            reverse("admin_console:support-photo", args=(member_id, msg.pk))
            if msg.photo_key
            else ""
        ),
        "photo_expired": stored_photos.is_expired(msg),
        "tracking_number": tracking.for_deal(msg.deal) if msg.deal_id else "",
        "button": button,
        "read": msg.read_at is not None,
    }


def _route_label(card: dict) -> str:
    return " → ".join(part for part in (card["pickup_city"], card["delivery_city"]) if part)


def _deal_context(request, deal: Deal | None, member_id: int, now) -> tuple[dict | None, list[dict]]:
    if deal is None:
        return None, []
    card = topics.cards([deal], member_id, now=now)[deal.pk]
    dispute = None
    if card["dispute"] is not None:
        dispute_id = card["dispute"]["id"]
        dispute = {
            "id": dispute_id,
            "status_label": Dispute.Status(card["dispute"]["status"]).label,
            "active": card["dispute"]["active"],
            "url": (
                reverse("admin_console:dispute-detail", args=(dispute_id,))
                if has_admin_permission(request.user, "view_disputes")
                else ""
            ),
        }
    other = deal.traveler if deal.sender_id == member_id else deal.sender
    deal_info = {
        "id": deal.pk,
        "tracking_number": card["tracking_number"],
        "title": card["title"],
        "route": _route_label(card),
        "status": deal.status,
        "status_label": deal.get_status_display(),
        "role": card["role"],
        "other_name": display_name(other),
        "delivered_at": card["delivered_at"],
        "dispute_deadline": card["dispute_deadline"],
        "can_open_dispute": card["can_open_dispute"],
        "dispute": dispute,
        "url": (
            reverse("admin_console:deal-detail", args=(deal.pk,))
            if has_admin_permission(request.user, "view_deals")
            else ""
        ),
    }
    buttons = [
        {"action": code, "label": BUTTON_COPY[code][0], "help": BUTTON_COPY[code][1]}
        for code in topics.available_buttons(card)
    ]
    return deal_info, buttons


def _refusal_for(code: str, *, member, thread: SupportThread | None) -> dict:
    member_name = display_name(member)
    assignee = (
        display_name(thread.assignee)
        if thread is not None and thread.assignee_id
        else "A colleague"
    )
    text = {
        "support_newer_message": f"Not sent yet: {member_name} just wrote. Your text is kept.",
        "support_taken": f"{assignee} is answering. Take over to reply.",
        "support_button_unavailable": "This button no longer applies.",
        "support_message_empty": "Write something or add a photo.",
        "support_photo_invalid": (
            "Not sent: this photo cannot be used. Your words are kept. "
            "Choose an image under 10 MB."
        ),
        "support_member_unavailable": "This account was deleted.",
        "support_message_too_long": f"Keep the message under {services.MAX_BODY} characters.",
        "support_delivery_unknown": "This delivery isn't theirs.",
        "support_idempotency_conflict": "This message was already sent with different content.",
        "support_nothing_open": "Nothing is waiting here.",
        "support_storage_unavailable": "Photo storage is temporarily unavailable. Try again in a moment.",
    }.get(code, "This request could not be completed. Try again.")
    return {"code": code, "message": text}


def _parse_nonnegative_int(value: str | None) -> int | None:
    if value is None:
        return None
    if not re.fullmatch(r"[0-9]{1,19}", value):
        return None
    parsed = int(value)
    return parsed if parsed <= _MAX_BIGINT else None


def _parse_uuid(value: str | None) -> UUID | None:
    try:
        return UUID(value or "")
    except ValueError:
        return None


def _render_chat(
    request,
    member,
    *,
    form: SupportReplyForm | None = None,
    refusal: dict | None = None,
    selected_deal_id: int | None = None,
    status: int = 200,
    photo_chosen: bool = False,
):
    now = timezone.now()
    thread = (
        SupportThread.objects.select_related("assignee")
        .filter(member_id=member.pk)
        .first()
    )
    before_id = parse_positive_id(request.GET.get("before", ""))
    raw_messages: list[SupportMessage] = []
    has_older = False
    last_message_id = 0
    if thread is not None:
        qs = thread.messages.select_related("author", "deal__delivery_request")
        if before_id is not None:
            qs = qs.filter(pk__lt=before_id)
        fetched = list(qs.order_by("-pk")[: CHAT_PAGE_SIZE + 1])
        has_older = len(fetched) > CHAT_PAGE_SIZE
        raw_messages = list(reversed(fetched[:CHAT_PAGE_SIZE]))
        if before_id is not None:
            last_message_id = (
                thread.messages.order_by("-pk").values_list("pk", flat=True).first() or 0
            )
        else:
            last_message_id = raw_messages[-1].pk if raw_messages else 0

    deals_with_dispute = _deals_with_disputes(raw_messages)
    messages_list = [
        _serialize_message(
            msg, member_id=member.pk, deals_with_dispute=deals_with_dispute
        )
        for msg in raw_messages
    ]

    recent = topics.recent_deals(member.pk)
    deal_param = selected_deal_id
    if deal_param is None:
        deal_param = parse_positive_id(request.GET.get("deal", ""))
    if deal_param is None and thread is not None:
        deal_param = (
            thread.messages.filter(deal_id__isnull=False)
            .order_by("-pk")
            .values_list("deal_id", flat=True)
            .first()
        )
    deal = None
    if deal_param is not None:
        deal = next((item for item in recent if item.pk == deal_param), None)
        if deal is None:
            deal = topics.deals_of(member.pk).filter(pk=deal_param).first()

    deal_info, buttons = _deal_context(request, deal, member.pk, now)
    recent_cards = topics.cards(recent, member.pk, now=now) if recent else {}
    chat_url = reverse("admin_console:support-chat", args=(member.pk,))
    other_deals = [
        {
            "id": item.pk,
            "tracking_number": recent_cards[item.pk]["tracking_number"],
            "title": recent_cards[item.pk]["title"],
            "route": _route_label(recent_cards[item.pk]),
            "status_label": item.get_status_display(),
            "choose_url": f"{chat_url}?{urlencode({'deal': item.pk})}",
        }
        for item in recent
        if deal is None or item.pk != deal.pk
    ]

    older_url = ""
    if has_older and raw_messages:
        older_params = {"before": raw_messages[0].pk}
        if parse_positive_id(request.GET.get("deal", "")) is not None and deal is not None:
            older_params["deal"] = deal.pk
        older_url = f"{chat_url}?{urlencode(older_params)}"

    lang_code, lang_label = _language(member)
    is_deleted = member.deleted_at is not None or not member.is_active
    person = {
        "id": member.pk,
        "name": display_name(member),
        "email": member.email,
        "language": lang_code,
        "language_label": lang_label,
        "verified": bool(member.is_kyc_verified),
        "deliveries_count": topics.deals_of(member.pk).count(),
        "url": (
            person_href(member.pk, source="support")
            if may_open_people(request.user)
            else ""
        ),
        "is_deleted": is_deleted,
    }
    chat = None
    if thread is not None:
        waiting = (
            thread.waiting_since
            if thread.state == SupportThread.State.WAITING_US
            else None
        )
        chat = {
            "state": thread.state,
            "waiting_since": waiting,
            "late": bool(waiting is not None and now >= hours.answer_due(waiting)),
            "assignee": display_name(thread.assignee) if thread.assignee_id else "",
            "mine": thread.assignee_id == request.user.pk,
            "assigned_to_other": thread.assignee_id not in (None, request.user.pk),
        }

    # A reply refused because the member wrote meanwhile: show what they wrote.
    new_ids: set[int] = set()
    held = None
    if refusal is not None and refusal["code"] == "support_newer_message":
        seen = _parse_nonnegative_int(request.POST.get("seen", "0")) or 0
        newer = [msg for msg in raw_messages if not msg.from_staff and msg.pk > seen]
        new_ids = {msg.pk for msg in newer}
        held = newer[-1] if newer else None

    if form is None:
        form = SupportReplyForm(
            initial={
                "deal": deal_info["id"] if deal_info else "",
                "seen": last_message_id,
                "client_message_id": uuid4(),
            }
        )
    else:
        data = form.data.copy()
        data["seen"] = str(last_message_id)
        if _parse_uuid(data.get("client_message_id")) is None:
            data["client_message_id"] = str(uuid4())
        form = SupportReplyForm(data)

    tabs, rows, _lines, _page_obj = _inbox_data(
        request,
        state=SupportThread.State.WAITING_US.value,
        query="",
        page_number=1,
        now=now,
    )

    first = short_name(member)
    other = None
    if deal is not None:
        other = deal.traveler if deal.sender_id == member.pk else deal.sender
    dispute_opened = None
    if deal_info and deal_info["dispute"] and deal_info["dispute"]["active"]:
        dispute_opened = (
            Dispute.objects.filter(pk=deal_info["dispute"]["id"])
            .values_list("opened_at", flat=True)
            .first()
        )
    payee = (
        first
        if deal is None or deal.traveler_id == member.pk
        else short_name(deal.traveler)
    )
    chat_bands = bands(
        chat and {**chat, "age": age_label(chat["waiting_since"]) if chat["late"] else ""},
        deal_info,
        payee=payee,
        dispute_opened=dispute_opened,
        now=now,
    )
    may_write = person["is_deleted"] is False and request.user.pk != member.pk
    open_chat = chat is not None and chat["state"] != SupportThread.State.SOLVED
    if person["is_deleted"]:
        mode = "deleted"
    elif request.user.pk == member.pk:
        mode = "own"
    elif refusal is None and chat and chat["state"] == "solved" and not request.GET.get("write"):
        mode = "solved"
    elif refusal is None and open_chat and chat["assigned_to_other"]:
        mode = "taken"
    else:
        mode = "reply"
    last_answer = next(
        (
            msg.created_at
            for msg in reversed(raw_messages)
            if msg.from_staff and msg.kind != SupportMessage.Kind.SOLVED
        ),
        None,
    )
    form.fields["body"].widget.attrs["placeholder"] = f"Write to {first}"
    return _render(
        request,
        "admin/console/support_chat.html",
        {
            "title": f"Support · {person['name']}",
            "person": person,
            "chat": chat,
            "messages_list": messages_list,
            "older_url": older_url,
            "last_message_id": last_message_id,
            "poll_url": reverse("admin_console:support-messages", args=(member.pk,)),
            "deal": deal_info,
            "other_deals": other_deals,
            "form": form,
            "buttons": buttons,
            "refusal": refusal,
            "may_reply": request.user.pk != member.pk,
            "notes_panel": notes_panel(request, AdminNote.TargetType.PERSON, member.pk),
            "tabs": tabs,
            "rows": rows,
            "first": first,
            "other_first": short_name(other) if other else "",
            "next_chat": _next_chat(rows, tabs, chat_url),
            "talk": talk(
                raw_messages,
                messages_list,
                viewer_id=request.user.pk,
                member=member,
                new_ids=new_ids,
                button_help={code: help_text for code, (_label, help_text) in BUTTON_COPY.items()},
            ),
            "may_view_deals": has_admin_permission(request.user, "view_deals"),
            "last_said": next(
                (msg.body for msg in reversed(raw_messages) if not msg.from_staff), ""
            ),
            "bands": chat_bands,
            "head_tag": state_tag(chat, deleted=person["is_deleted"], member_name=first),
            "head_facts": _head_facts(person, chat, deal_info, raw_messages, request.user.pk),
            "linked": _linked(request, member, person, other, deal_info),
            "mode": mode,
            "may_solve": bool(may_write and open_chat and not chat["assigned_to_other"]),
            "may_take": bool(may_write and open_chat and not chat["mine"]),
            "may_send_button": bool(may_write and mode == "reply" and deal_info and buttons),
            "evidence_locked": bool(
                deal_info
                and not (deal_info["dispute"] and deal_info["dispute"]["active"])
            ),
            "held": held,
            "photo_chosen": photo_chosen,
            "last_answer": at_words(last_answer) if last_answer else "",
            "chat_url": chat_url,
            "max_photo_bytes": stored_photos.MAX_UPLOAD_BYTES,
        },
        status=status,
    )


def _next_chat(rows: list[dict], tabs: list[dict], chat_url: str) -> dict:
    """Where this chat stands in the waiting list, and the one after it."""

    total = tabs[0]["count"]
    here = next((index for index, row in enumerate(rows) if row["url"] == chat_url), None)
    if here is None:
        words = f"{total} waiting for us" if total else "Nobody is waiting"
        following = rows[0] if rows else None
    else:
        words = f"{here + 1} of {total} waiting"
        following = rows[(here + 1) % len(rows)] if len(rows) > 1 else None
    return {
        "words": words,
        "name": following["name"].split()[0] if following else "",
        "url": following["url"] if following else "",
    }


def _head_facts(person, chat, deal_info, raw_messages, viewer_id) -> list[str]:
    facts = [deal_info["role"].title()] if deal_info else []
    facts.append(f"Writes in {person['language_label']}")
    if chat is None:
        return facts
    if chat["state"] == SupportThread.State.SOLVED:
        line = next(
            (m for m in reversed(raw_messages) if m.kind == SupportMessage.Kind.SOLVED), None
        )
        if line is not None:
            facts.append(f"Solved {solver_words(line, viewer_id)}")
    elif chat["mine"]:
        facts.append("You have this chat")
    elif chat["assignee"]:
        facts.append(f"{chat['assignee']} has this chat")
        if chat["waiting_since"]:
            facts.append(f"Waiting {age_label(chat['waiting_since'])}")
    else:
        facts.append("Nobody has this chat yet")
    return facts


def _linked(request, member, person, other, deal_info) -> list[dict]:
    """Person, the other side, delivery, dispute: only what this role may open."""

    count = person["deliveries_count"]
    words = [deal_info["role"].title() if deal_info else "Member"]
    if person["verified"]:
        words.append("Verified")
    words.append(f"{count} deliver{'y' if count == 1 else 'ies'}")
    rows = [
        {
            "person": member,
            "verified": person["verified"],
            "label": person["name"],
            "text": " · ".join(words),
            "small": person["email"],
            "url": person["url"],
        }
    ]
    if other is not None:
        role = "Traveler" if deal_info["role"] == "sender" else "Sender"
        rows.append(console_records.person_item(request, other, role, source="support"))
    if deal_info:
        rows.append(
            console_records.item(
                "box",
                "Delivery",
                ", ".join(filter(None, (deal_info["title"], deal_info["route"])))
                or deal_info["tracking_number"],
                deal_info["url"],
            )
        )
        if deal_info["dispute"]:
            rows.append(
                console_records.item(
                    "scales",
                    "Dispute",
                    deal_info["dispute"]["status_label"],
                    deal_info["dispute"]["url"],
                )
            )
    return rows


def _chat_redirect(member_id: int, deal_id: int | None):
    url = reverse("admin_console:support-chat", args=(member_id,))
    if deal_id is not None:
        url = f"{url}?{urlencode({'deal': deal_id})}"
    return redirect(url)


def _refuse(request, member, code: str, *, status: int, deal_id: int | None):
    thread = (
        SupportThread.objects.select_related("assignee")
        .filter(member_id=member.pk)
        .first()
    )
    return _render_chat(
        request,
        member,
        form=SupportReplyForm(request.POST),
        refusal=_refusal_for(code, member=member, thread=thread),
        selected_deal_id=deal_id,
        status=status,
        photo_chosen=bool(request.FILES.get("photo")),
    )


@csrf_protect
def _support_chat_csrf(request, person_id: int):
    refuse_own_subject(request.user.pk, person_id)
    member = get_object_or_404(User, pk=person_id, is_staff=False)
    if request.method != "POST":
        return _render_chat(request, member)

    action = request.POST.get("action", "")
    raw_deal = request.POST.get("deal", "").strip()
    deal_id = parse_positive_id(raw_deal) if raw_deal else None
    if raw_deal and deal_id is None:
        return _refuse(request, member, "support_delivery_unknown", status=400, deal_id=None)

    try:
        if action == "take":
            services.take(request.user, member.pk)
            messages.success(request, "You took this conversation.")
            return _chat_redirect(member.pk, deal_id)

        if action == "solve":
            seen = _parse_nonnegative_int(request.POST.get("seen", "0"))
            if seen is None:
                return _refuse(request, member, "support_invalid_request", status=400, deal_id=deal_id)
            services.solve(request.user, member.pk, seen=seen)
            messages.success(request, "Conversation marked as solved.")
            return _chat_redirect(member.pk, deal_id)

        if action in ("reply", "button"):
            seen = _parse_nonnegative_int(request.POST.get("seen", "0"))
            client_message_id = _parse_uuid(request.POST.get("client_message_id"))
            if seen is None or client_message_id is None:
                return _refuse(request, member, "support_invalid_request", status=400, deal_id=deal_id)
            if action == "reply":
                photo = stored_photos.received(request.FILES)
                draft = services.Draft(
                    client_message_id=client_message_id,
                    body=request.POST.get("body", "").strip(),
                    photo=photo,
                    deal_id=deal_id,
                )
                success = "Message sent."
            else:
                button = request.POST.get("button", "")
                if button not in BUTTON_COPY:
                    return _refuse(
                        request, member, "support_button_unavailable", status=409, deal_id=deal_id
                    )
                draft = services.Draft(
                    client_message_id=client_message_id,
                    button=button,
                    deal_id=deal_id,
                )
                success = "Button sent."
            services.reply(request.user, member.pk, draft, seen=seen)
            messages.success(request, success)
            return _chat_redirect(member.pk, deal_id)
    except services.SupportError as exc:
        return _refuse(request, member, exc.code, status=exc.status, deal_id=deal_id)
    except (PhotoInvalid, PhotoRefused):
        return _refuse(request, member, "support_photo_invalid", status=400, deal_id=deal_id)
    except PhotoStorageUnavailable:
        return _refuse(request, member, "support_storage_unavailable", status=503, deal_id=deal_id)

    return _refuse(request, member, "support_invalid_request", status=400, deal_id=deal_id)


@capability_required(services.ANSWER_PERMISSION)
# Set the memory-only upload handler before CSRF reads request.POST.
@csrf_exempt
def support_chat(request, person_id: int):
    if request.method == "POST" and (request.content_type or "").lower().startswith(
        "multipart/form-data"
    ):
        request.upload_handlers = [PhotoUploadHandler(request)]
    try:
        return _support_chat_csrf(request, person_id)
    except PhotoRefused:
        refuse_own_subject(request.user.pk, person_id)
        member = get_object_or_404(User, pk=person_id, is_staff=False)
        thread = (
            SupportThread.objects.select_related("assignee")
            .filter(member_id=member.pk)
            .first()
        )
        # The upload was cut off while it was read, so the typed words are gone too.
        refusal = _refusal_for("support_photo_invalid", member=member, thread=thread)
        refusal["message"] = refusal["message"].replace(" Your words are kept.", "")
        return _render_chat(
            request,
            member,
            refusal=refusal,
            status=400,
            photo_chosen=True,
        )


@require_GET
@capability_required(services.ANSWER_PERMISSION)
def support_messages(request, person_id: int):
    refuse_own_subject(request.user.pk, person_id)
    get_object_or_404(User, pk=person_id, is_staff=False)
    raw_after = request.GET.get("after", "")
    after_id = 0 if raw_after == "" else _parse_nonnegative_int(raw_after)
    if after_id is None:
        response = JsonResponse({"detail": "after must be a non-negative integer."}, status=400)
        response["Cache-Control"] = "no-store"
        return response
    thread = (
        SupportThread.objects.select_related("assignee")
        .filter(member_id=person_id)
        .first()
    )
    if thread is None:
        payload = {
            "messages": [],
            "last_message_id": 0,
            "state": None,
            "assignee": "",
            "mine": False,
        }
    else:
        rows = list(
            thread.messages.filter(pk__gt=after_id)
            .select_related("author", "deal__delivery_request")
            .order_by("pk")[:POLL_LIMIT]
        )
        deals_with_dispute = _deals_with_disputes(rows)
        last_id = (
            rows[-1].pk
            if rows
            else (thread.messages.order_by("-pk").values_list("pk", flat=True).first() or 0)
        )
        payload = {
            "messages": [
                _serialize_message(
                    msg,
                    member_id=person_id,
                    deals_with_dispute=deals_with_dispute,
                    iso_dates=True,
                )
                for msg in rows
            ],
            "last_message_id": last_id,
            "state": thread.state,
            "assignee": display_name(thread.assignee) if thread.assignee_id else "",
            "mine": thread.assignee_id == request.user.pk,
        }
    response = JsonResponse(payload)
    response["Cache-Control"] = "no-store"
    return response


@require_GET
@capability_required(services.ANSWER_PERMISSION)
def support_photo(request, person_id: int, message_id: int):
    refuse_own_subject(request.user.pk, person_id)
    target = get_object_or_404(
        SupportMessage.objects.select_related("thread__member"),
        pk=message_id,
        thread__member_id=person_id,
        thread__member__is_staff=False,
    )
    if not target.photo_key:
        raise Http404
    try:
        url = stored_photos.staff_url(target)
    except PhotoStorageUnavailable as exc:
        return HttpResponse(str(exc), status=503)
    response = HttpResponseRedirect(url)
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response
