"""What happens later: staff emails, the unread email, a conversation that ends itself.

Each step is a durable job that reads the conversation again when it runs and does
nothing once it is no longer true. The emails say that somebody waits or that an
answer is there, never who or what.
"""

from __future__ import annotations

from datetime import timedelta

from django.contrib.auth import get_user_model
from django.db import transaction

from apps.admin_panel.models import StaffAlertSetting
from apps.admin_panel.permissions import users_with_admin_permission
from apps.finance.models import ScheduledJob
from apps.finance.services import schedule_job
from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import enqueue_message

from . import hours
from .models import SupportMessage, SupportThread

REMIND_AFTER = timedelta(minutes=20)
UNREAD_AFTER = timedelta(minutes=30)
SOLVED_AFTER = timedelta(days=7)

STEP_REMIND = "remind_staff"
STEP_UNREAD = "unread_email"
STEP_SOLVE = "solve"


def _later(step: str, record_id: int, run_at, **payload) -> None:
    stamp = f":{payload['waiting_since']}" if "waiting_since" in payload else ""
    schedule_job(
        kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
        key=f"support:{step}:{record_id}{stamp}",
        run_at=run_at,
        payload={"step": step, "id": record_id, **payload},
    )


def _email_staff(thread: SupportThread, *, everyone: bool, reminder: bool) -> None:
    from .services import ANSWER_PERMISSION

    staff = users_with_admin_permission(ANSWER_PERMISSION).exclude(pk=thread.member_id)
    if not everyone:
        # A colleague who lost the role answers nobody: then everyone is told.
        assigned = staff.filter(pk=thread.assignee_id)
        staff = assigned if assigned.exists() else staff
    off = StaffAlertSetting.objects.filter(mode=StaffAlertSetting.Mode.OFF).values("user_id")
    since = thread.waiting_since.isoformat()
    for user in staff.exclude(pk__in=off):
        enqueue_message(
            kind=OutboundMessage.Kind.SUPPORT_WAITING,
            key=f"support_waiting:{thread.pk}:{since}:{'again' if reminder else 'new'}:{user.pk}",
            to_email=user.email,
            recipient_user_id=user.pk,
            context={"thread_id": thread.pk, "waiting_since": since, "reminder": reminder},
            language="en",
        )


def tell_staff(thread: SupportThread) -> None:
    """The conversation started waiting: email now, and once more if nobody answers."""

    _email_staff(thread, everyone=False, reminder=False)
    _later(
        STEP_REMIND,
        thread.pk,
        hours.next_opening(thread.waiting_since + REMIND_AFTER),
        waiting_since=thread.waiting_since.isoformat(),
    )


def after_reply(message: SupportMessage) -> None:
    unread = SupportMessage.objects.filter(
        thread_id=message.thread_id, from_staff=True, read_at__isnull=True, pk__lt=message.pk
    ).exclude(kind=SupportMessage.Kind.SOLVED)
    if not unread.exists():
        _later(STEP_UNREAD, message.pk, message.created_at + UNREAD_AFTER)
    _later(STEP_SOLVE, message.pk, message.created_at + SOLVED_AFTER)


def still_waiting(thread_id: int, waiting_since: str) -> bool:
    since = SupportThread.objects.filter(pk=thread_id).values_list("waiting_since", flat=True).first()
    return since is not None and since.isoformat() == waiting_since


def handle_job(payload: dict) -> str:
    return {STEP_REMIND: _remind, STEP_UNREAD: _email_unread, STEP_SOLVE: _solve}[payload["step"]](
        payload
    )


@transaction.atomic
def _remind(payload: dict) -> str:
    thread = SupportThread.objects.select_for_update().get(pk=payload["id"])
    if thread.waiting_since is None or thread.waiting_since.isoformat() != payload["waiting_since"]:
        return "answered"
    _email_staff(thread, everyone=True, reminder=True)
    return "reminded"


@transaction.atomic
def _email_unread(payload: dict) -> str:
    message = SupportMessage.objects.select_related("thread").get(pk=payload["id"])
    member = (
        get_user_model()
        .objects.select_for_update(no_key=True)
        .get(pk=message.thread.member_id)
    )
    message.refresh_from_db(fields=("read_at",))
    if message.read_at is not None:
        return "read"
    if not member.is_active or not member.email:
        return "no_address"
    enqueue_message(
        kind=OutboundMessage.Kind.SUPPORT_ANSWER,
        key=f"support_answer:{message.pk}",
        to_email=member.email,
        recipient_user_id=member.pk,
    )
    return "emailed"


@transaction.atomic
def _solve(payload: dict) -> str:
    from .services import close

    message = SupportMessage.objects.get(pk=payload["id"])
    thread = SupportThread.objects.select_for_update().get(pk=message.thread_id)
    last = thread.messages.order_by("-pk").values_list("pk", flat=True).first()
    if thread.state != SupportThread.State.WAITING_MEMBER or last != message.pk:
        return "moved_on"
    close(thread, author_id=None)
    return "solved"
