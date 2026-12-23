"""What the Messages pages say: a line of the list, and the parts around one chat.

Pure presentation over rows `console_support` has already loaded. Nothing here
decides who may answer or what may be sent.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from django.utils import timezone

from apps.core.templatetags.console import day_label
from apps.matching.find_travelers import first_name
from apps.parcels.projection import parcel_title
from apps.support import hours
from apps.support.models import SupportMessage, SupportThread

from .people_links import display_name


def day_words(value: datetime) -> str:
    """`day_label` inside a sentence: "today", "yesterday", "20 Dec"."""

    label = day_label(value)
    return label.lower() if label in ("Today", "Yesterday") else label


def at_words(value: datetime) -> str:
    return f"{day_words(value)}, {timezone.localtime(value):%H:%M}"


def left_words(delta: timedelta) -> str:
    total = max(0, int(delta.total_seconds())) // 60
    return f"{total // 60} h {total % 60:02d} min" if total >= 60 else f"{total} min"


def short_name(user) -> str:
    """A first name to address somebody by, or their email."""

    return first_name(user.full_name) or display_name(user)


def solver_words(line, viewer_id: int) -> str:
    """Who wrote a "Solved" line; nobody did when the chat ended by itself."""

    if line.author_id is None:
        return "on its own"
    return "by you" if line.author_id == viewer_id else f"by {short_name(line.author)}"


def inbox_line(thread, row: dict, *, last, said, deal, viewer_id: int, preview: str) -> dict:
    """What one row of the list shows beyond the contract's row."""

    parcel = deal.delivery_request if deal is not None else None
    who = ""
    if said is not None and said.from_staff:
        who = "You" if said.author_id == viewer_id else short_name(said.author)
    topic = row["topic"]
    status = None
    if row["late"]:
        status = ("needs", "clock", f"Since {at_words(row['waiting_since'])}")
    elif topic is not None:
        kind, deadline = topic["kind"], topic["deadline"]
        if kind == "dispute_open":
            status = ("needs", "scales", "Dispute open")
        elif kind == "dispute_possible":
            until = f" until {at_words(deadline)}" if deadline else ""
            status = ("needs", "clock", f"Dispute possible{until}")
        elif kind == "on_the_way":
            status = ("on", "plane", "On the way")
        else:
            status = ("", "box", deal.get_status_display())
    since = row["waiting_since"]
    after_hours = (
        status is None
        and since is not None
        and hours.answer_due(since).astimezone(hours.ZONE).date()
        != since.astimezone(hours.ZONE).date()
    )
    solved_by = ""
    if thread.state == SupportThread.State.SOLVED and last is not None:
        solved_by = solver_words(last, viewer_id)
    button_only = bool(
        said is not None and said.kind == SupportMessage.Kind.BUTTON and not said.body
    )
    return {
        "row": row,
        "member": thread.member,
        "urgent": getattr(thread, "priority", 1) == 0,
        "who": who,
        "button_only": button_only,
        "words": "" if button_only else preview,
        "photo": bool(said and said.photo_key),
        "parcel": parcel_title(parcel),
        "request": parcel,
        "tracking_number": topic["tracking_number"] if topic else "",
        "status": status,
        "after_hours": after_hours,
        "answered": at_words(row["last_message_at"]),
        "holder": (
            "Nobody has it yet"
            if thread.assignee_id is None
            else "You have it"
            if thread.assignee_id == viewer_id
            else f"{short_name(thread.assignee)} has it"
        ),
        "solved_by": solved_by,
    }


def talk(
    raw_messages, serialized, *, viewer_id: int, member, new_ids: set[int], button_help: dict
) -> list[dict]:
    """The chat as the page draws it: earlier solved topics folded, then the rest.

    Each block is ``{"past": words or "", "entries": [...]}``; an entry is a day,
    the delivery a run of messages is about, a message, or a "Solved" line.
    """

    blocks: list[list] = [[]]
    for message, data in zip(raw_messages, serialized):
        blocks[-1].append((message, data))
        if message.kind == SupportMessage.Kind.SOLVED:
            blocks.append([])
    if not blocks[-1]:
        blocks.pop()

    result = []
    shown_day = shown_deal = None
    for index, block in enumerate(blocks):
        solved = block[-1][0] if block[-1][0].kind == SupportMessage.Kind.SOLVED else None
        past = solved is not None and index < len(blocks) - 1
        entries = []
        for message, data in block:
            local = timezone.localtime(message.created_at)
            if message.kind == SupportMessage.Kind.SOLVED:
                by = solver_words(message, viewer_id)
                entries.append({"type": "solved", "text": f"Solved {by}, {at_words(message.created_at)}"})
                continue
            if not past and local.date() != shown_day:
                shown_day = local.date()
                entries.append({"type": "day", "text": day_label(message.created_at)})
            if message.deal_id and message.deal_id != shown_deal:
                shown_deal = message.deal_id
                request = message.deal.delivery_request
                entries.append(
                    {
                        "type": "topic",
                        "deal_id": message.deal_id,
                        "request": request,
                        "title": parcel_title(request) or "Delivery",
                        "tracking_number": data["tracking_number"],
                    }
                )
            clock = f"{local:%H:%M}"
            when = f"{day_label(message.created_at)}, {clock}" if past else clock
            if message.from_staff:
                who = "You" if message.author_id == viewer_id else short_name(message.author)
                sent = " sent a button" if message.kind == SupportMessage.Kind.BUTTON else ""
                line = f"{who}{sent}, {when}"
            else:
                who = short_name(member)
                line = f"{who}, {when}"
            entries.append(
                {
                    "type": "message",
                    "side": "us" if message.from_staff else "them",
                    "message": data,
                    "by": line,
                    "alt": f"Photo from {who}, {clock}",
                    "width": message.photo_width or 320,
                    "height": message.photo_height or 240,
                    "new": message.pk in new_ids,
                    "help": button_help.get(message.button, ""),
                }
            )
        words = ""
        if past:
            about = next((m for m, _data in reversed(block) if m.deal_id), None)
            title = (parcel_title(about.deal.delivery_request) if about else "") or "Earlier chat"
            words = f"{title}, solved {solver_words(solved, viewer_id)}, {day_words(solved.created_at)}"
        result.append({"past": words, "entries": entries})
    return result


def state_tag(chat: dict | None, *, deleted: bool, member_name: str) -> dict | None:
    """The state of the chat, once, beside the member's name."""

    if deleted:
        return {"words": "Account deleted", "tone": "bad", "icon": "off"}
    if chat is None:
        return None
    if chat["state"] == SupportThread.State.SOLVED:
        return {"words": "Solved", "tone": "ok", "icon": "done"}
    if chat["late"]:
        return {"words": "Late", "tone": "needs", "icon": "alert"}
    if chat["assigned_to_other"]:
        return {"words": f"{chat['assignee']} has this chat", "tone": "", "icon": "person"}
    if chat["state"] == SupportThread.State.WAITING_US:
        return {"words": "Waiting for your answer", "tone": "needs", "icon": "clock"}
    return {"words": f"Waiting for {member_name}", "tone": "on", "icon": "clock"}


def bands(chat: dict | None, deal: dict | None, *, payee: str, dispute_opened, now) -> list[dict]:
    """The lines that cannot be missed: a late answer, then a dispute or its deadline."""

    result = []
    if chat is not None and chat["late"]:
        result.append(
            {
                "tone": "needs",
                "icon": "alert",
                "strong": f"Late, waiting {chat['age']}",
                "text": f"since {at_words(chat['waiting_since'])}. We promised an answer the same day.",
                "short": "Late",
                "sub": f"Waiting {chat['age']}, since {at_words(chat['waiting_since'])}",
            }
        )
    if deal is None:
        return result
    if deal["can_open_dispute"] and deal["dispute_deadline"]:
        until = at_words(deal["dispute_deadline"])
        left = f"{left_words(deal['dispute_deadline'] - now)} left"
        result.append(
            {
                "tone": "needs",
                "icon": "clock",
                "strong": left,
                "text": f"to open a dispute, until {until}. After that the payout to {payee} can go out.",
                "short": left,
                "sub": f"to open a dispute, until {until}",
            }
        )
    elif deal["dispute"] and deal["dispute"]["active"]:
        since = f"since {at_words(dispute_opened)}. " if dispute_opened else ""
        result.append(
            {
                "tone": "",
                "icon": "scales",
                "strong": "Dispute open",
                "text": f"{since}Nothing is paid out while it is open.",
                "short": "Dispute open",
                "sub": since.rstrip(". ") or "Nothing is paid out while it is open",
            }
        )
    return result
