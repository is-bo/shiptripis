"""The reply promise: the same day, 9:00 to 22:00, every day (Ismail, 2026-12-22).

The hours are Algeria's, like the staff emails' (`admin_panel.staff_alerts`). A message
that arrives in the last two hours is promised for the next day: a promise the
team cannot keep is worse than an honest later one.
"""

from __future__ import annotations

from datetime import datetime, time, timedelta
from zoneinfo import ZoneInfo

ZONE = ZoneInfo("Africa/Algiers")
OPENS = time(9)
CLOSES = time(22)
SAME_DAY_UNTIL = time(20)


def _at(day, moment: time) -> datetime:
    return datetime.combine(day, moment, tzinfo=ZONE)


def is_open(now: datetime) -> bool:
    return OPENS <= now.astimezone(ZONE).time() < CLOSES


def next_opening(now: datetime) -> datetime:
    """The next 9:00 from ``now``; ``now`` itself while the team is there."""

    local = now.astimezone(ZONE)
    if is_open(now):
        return now
    day = local.date() if local.time() < OPENS else local.date() + timedelta(days=1)
    return _at(day, OPENS)


def answer_due(since: datetime) -> datetime:
    """When a member who has waited ``since`` was promised an answer by."""

    local = since.astimezone(ZONE)
    day = local.date() if local.time() < SAME_DAY_UNTIL else local.date() + timedelta(days=1)
    return _at(day, CLOSES)


def promise(*, waiting_since: datetime | None, now: datetime) -> dict:
    """What the app says about the answer: `today`, `tomorrow` or `late`.

    Without a waiting message it answers for one sent now.
    """

    due = answer_due(waiting_since or now)
    if now >= due:
        reply = "late"
    elif due.date() == now.astimezone(ZONE).date():
        reply = "today"
    else:
        reply = "tomorrow"
    return {
        "reply": reply,
        "is_open": is_open(now),
        "opens_at": next_opening(now).isoformat(),
    }
