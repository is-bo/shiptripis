"""Email each staff member when their work list needs them.

The work list (`worklist.work_items`) already decides what needs staff and
when it is urgent; this module only decides when to email about it:

* **Immediate**: every worker pass compares the active alert cases of each
  visible queue with the previous pass. New cases send one email per staff
  member, grouped by queue, whatever their urgency and whenever the last email
  went out. ``notified`` holds those active identities per queue, replaced on
  every pass so equal-count replacements, clearing and restarts are noticed.
* **Urgent**: as soon as an urgent item has more rows than the last urgent
  email reported, at most one email per ``URGENT_GAP``. Counts that go down
  lower the baseline, so work that comes back is reported again.
* **Daily summary**: once a day from ``SUMMARY_HOUR`` (Algeria time), every
  raised item, and nothing on a day with nothing waiting. Immediate mode has
  the summary too.

Each staff member chooses off, urgent only, urgent and the summary, or new work
immediately and the summary on the console overview (`StaffAlertSetting`); a
Super Admin's missing setting starts as immediate. The email names queues,
counts and waiting times only, never a member or a record.
"""

from __future__ import annotations

import hashlib
import json
import logging
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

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
# Support sends its own instant emails and reminder (`apps.support.follow_ups`).
OWN_EMAIL_QUEUES = frozenset({"support"})
logger = logging.getLogger(__name__)


def run_due(now: datetime | None = None) -> int:
    """Check every staff member due a pass.

    Immediate settings are checked every pass; the others at most once per
    ``CHECK_EVERY``. A missing setting starts in ``default_mode(user)``; an
    existing setting keeps its mode. Returns how many emails were armed. Safe
    to run from several workers: each setting row is claimed with a
    skip-locked row lock.
    """

    now = now or timezone.now()
    users = list(users_with_admin_permission("view_dashboard"))
    staff_ids = {user.pk for user in users}
    existing = set(
        StaffAlertSetting.objects.filter(user_id__in=staff_ids).values_list("user_id", flat=True)
    )
    StaffAlertSetting.objects.bulk_create(
        [
            StaffAlertSetting(user=user, mode=StaffAlertSetting.default_mode(user))
            for user in users
            if user.pk not in existing
        ],
        ignore_conflicts=True,
    )
    sent = 0
    first_error: Exception | None = None
    for user in users:
        try:
            with transaction.atomic():
                setting = (
                    StaffAlertSetting.objects.select_for_update(skip_locked=True)
                    .filter(user=user)
                    .filter(
                        Q(mode=StaffAlertSetting.Mode.IMMEDIATE_DAILY)
                        | Q(last_checked_at__isnull=True)
                        | Q(last_checked_at__lte=now - CHECK_EVERY)
                    )
                    .first()
                )
                if setting is not None:
                    sent += _check(setting, user, now)
        except Exception as exc:
            logger.warning(
                "staff alert check failed for user_id=%s (%s)",
                user.pk,
                type(exc).__name__,
            )
            if first_error is None:
                first_error = exc
    if first_error is not None:
        raise first_error
    return sent


def _check(setting: StaffAlertSetting, user, now: datetime) -> int:
    before = (setting.notified, setting.last_urgent_at, setting.last_summary_on)
    setting.last_checked_at = now
    sent = 0
    if setting.mode == StaffAlertSetting.Mode.OFF:
        setting.notified = {}
    elif setting.mode == StaffAlertSetting.Mode.IMMEDIATE_DAILY:
        cases = worklist.alert_cases(user)
        sent += _immediate(setting, user, cases, now)
        sent += _summary(setting, user, _case_items(cases, now), now)
    else:
        raised = [
            item
            for item in worklist.work_items(user, now=now, for_alerts=True)
            if item.raised
        ]
        sent += _urgent(setting, user, raised, now)
        if setting.mode == StaffAlertSetting.Mode.URGENT_DAILY:
            sent += _summary(setting, user, [_mail_row(item) for item in raised], now)
    fields = ["last_checked_at"]
    if setting.notified != before[0]:
        fields.append("notified")
    if setting.last_urgent_at != before[1]:
        fields.append("last_urgent_at")
    if setting.last_summary_on != before[2]:
        fields.append("last_summary_on")
    setting.save(update_fields=fields)
    return sent


def _immediate(setting: StaffAlertSetting, user, cases, now: datetime) -> int:
    active = {
        code: sorted({identity for identity, _since in pairs})
        for code, pairs in cases.items()
        if pairs and code not in OWN_EMAIL_QUEUES
    }
    previous = setting.notified if isinstance(setting.notified, dict) else {}
    fresh: dict[str, set[str]] = {}
    for code, identities in active.items():
        before = previous.get(code, [])
        if not isinstance(before, list):
            before = []
        known = {str(identity) for identity in before}
        added = {identity for identity in identities if identity not in known}
        if added:
            fresh[code] = added
    setting.notified = active
    if not fresh:
        return 0
    digest = hashlib.sha256(
        json.dumps(sorted((code, sorted(ids)) for code, ids in fresh.items())).encode()
    ).hexdigest()[:16]
    _send(
        user,
        _case_items(cases, now, fresh=fresh),
        key=f"immediate:{now.isoformat()}:{digest}",
        immediate=True,
    )
    return 1


def _urgent(setting: StaffAlertSetting, user, raised, now: datetime) -> int:
    urgent = [
        item
        for item in raised
        if item.severity == worklist.URGENT and item.code not in OWN_EMAIL_QUEUES
    ]
    counts = {item.code: item.count for item in urgent}
    baseline = setting.notified if isinstance(setting.notified, dict) else {}
    new = False
    for code, count in counts.items():
        previous = baseline.get(code, 0)
        if not isinstance(previous, int):
            previous = 0
        if count > previous:
            new = True
    if not new:
        setting.notified = counts
    elif setting.last_urgent_at is None or now - setting.last_urgent_at >= URGENT_GAP:
        _send(user, [_mail_row(item) for item in urgent], key=f"urgent:{now.isoformat()}")
        setting.notified = counts
        setting.last_urgent_at = now
        return 1
    # Otherwise the baseline stays, so the new work is reported once the gap ends.
    return 0


def _summary(setting: StaffAlertSetting, user, rows, now: datetime) -> int:
    today = now.astimezone(SUMMARY_ZONE)
    if today.hour < SUMMARY_HOUR or setting.last_summary_on == today.date():
        return 0
    setting.last_summary_on = today.date()
    if not rows:
        return 0
    _send(user, rows, key=f"daily:{today.date().isoformat()}", summary=True)
    return 1


def _mail_row(item) -> dict:
    return {
        "title": item.title,
        "count": item.count,
        "waiting_since": (
            item.oldest_waiting_since.isoformat() if item.oldest_waiting_since else ""
        ),
    }


def _case_items(cases, now: datetime, *, fresh=None) -> list[dict]:
    positions = {queue.code: index for index, queue in enumerate(worklist.QUEUES)}
    rows = []
    for code, pairs in cases.items():
        if fresh is not None:
            chosen = fresh.get(code)
            if not chosen:
                continue
            pairs = [(identity, since) for identity, since in pairs if identity in chosen]
        if not pairs:
            continue
        queue = worklist.queue_definition(code)
        dates = [since for _identity, since in pairs if since is not None]
        oldest = min(dates) if dates else None
        severity = queue.severity.level(len(pairs), oldest, now)
        order = (
            worklist.SEVERITY_RANK[severity],
            oldest.timestamp() if oldest else float("inf"),
            positions[code],
        )
        rows.append(
            (
                order,
                {
                    "title": queue.title,
                    "count": len(pairs),
                    "waiting_since": oldest.isoformat() if oldest else "",
                },
            )
        )
    rows.sort(key=lambda entry: entry[0])
    return [row for _order, row in rows]


def _send(user, rows, *, key: str, summary: bool = False, immediate: bool = False) -> None:
    context = {"summary": summary, "items": rows}
    if immediate:
        context = {"immediate": True, "summary": False, "items": rows}
    enqueue_message(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        key=f"staff_alert:{user.pk}:{key}",
        to_email=user.email,
        recipient_user_id=user.pk,
        context=context,
        language="en",
    )
