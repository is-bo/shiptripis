"""Email each staff member when their work list needs them.

The work list (`worklist.work_items`) already decides what needs staff and
when it is urgent; this module only decides when to email about it:

* **Urgent**: as soon as an urgent item has more rows than the last urgent
  email reported, at most one email per ``URGENT_GAP``. Counts that go down
  lower the baseline, so work that comes back is reported again.
* **Daily summary**: once a day from ``SUMMARY_HOUR`` (Algeria time), every
  raised item, and nothing on a day with nothing waiting.

Each staff member chooses off, urgent only, or urgent and the summary on the
console overview (`StaffAlertSetting`). The email names queues, counts and
waiting times only, never a member or a record.
"""

from __future__ import annotations

from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from django.contrib.auth import get_user_model
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import enqueue_message

from . import worklist
from .models import StaffAlertSetting
from .permissions import users_with_admin_permission

CHECK_EVERY = timedelta(minutes=5)
URGENT_GAP = timedelta(minutes=30)
SUMMARY_HOUR = 9
SUMMARY_ZONE = ZoneInfo("Africa/Algiers")


def run_due(now: datetime | None = None) -> int:
    """Check every staff member not checked in the last ``CHECK_EVERY``.

    Returns how many emails were armed. Safe to run from several workers: each
    setting row is claimed with a skip-locked row lock.
    """

    now = now or timezone.now()
    staff_ids = set(users_with_admin_permission("view_dashboard").values_list("pk", flat=True))
    StaffAlertSetting.objects.bulk_create(
        [StaffAlertSetting(user_id=pk) for pk in staff_ids], ignore_conflicts=True
    )
    sent = 0
    for user in get_user_model().objects.filter(pk__in=staff_ids):
        with transaction.atomic():
            setting = (
                StaffAlertSetting.objects.select_for_update(skip_locked=True)
                .filter(user=user)
                .filter(Q(last_checked_at__isnull=True) | Q(last_checked_at__lte=now - CHECK_EVERY))
                .first()
            )
            if setting is not None:
                sent += _check(setting, user, now)
    return sent


def _check(setting: StaffAlertSetting, user, now: datetime) -> int:
    setting.last_checked_at = now
    sent = 0
    if setting.mode == StaffAlertSetting.Mode.OFF:
        # Switched back on, the first check reports what is urgent then.
        setting.notified = {}
    else:
        raised = [item for item in worklist.work_items(user, now=now) if item.raised]
        urgent = [item for item in raised if item.severity == worklist.URGENT]
        counts = {item.code: item.count for item in urgent}
        new = any(count > setting.notified.get(code, 0) for code, count in counts.items())
        if not new:
            setting.notified = counts
        elif setting.last_urgent_at is None or now - setting.last_urgent_at >= URGENT_GAP:
            _send(user, urgent, key=f"urgent:{now.isoformat()}", summary=False)
            setting.notified = counts
            setting.last_urgent_at = now
            sent += 1
        # Otherwise the baseline stays, so the new work is reported once the gap ends.

        today = now.astimezone(SUMMARY_ZONE)
        if (
            setting.mode == StaffAlertSetting.Mode.URGENT_DAILY
            and today.hour >= SUMMARY_HOUR
            and setting.last_summary_on != today.date()
        ):
            setting.last_summary_on = today.date()
            if raised:
                _send(user, raised, key=f"daily:{today.date().isoformat()}", summary=True)
                sent += 1
    setting.save(
        update_fields=("last_checked_at", "notified", "last_urgent_at", "last_summary_on")
    )
    return sent


def _send(user, items, *, key: str, summary: bool) -> None:
    enqueue_message(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        key=f"staff_alert:{user.pk}:{key}",
        to_email=user.email,
        recipient_user_id=user.pk,
        context={
            "summary": summary,
            "items": [
                {
                    "title": item.title,
                    "count": item.count,
                    "waiting_since": (
                        item.oldest_waiting_since.isoformat() if item.oldest_waiting_since else ""
                    ),
                }
                for item in items
            ],
        },
    )
