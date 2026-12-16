"""Work emails to staff: when they are sent, to whom, and what they say."""

from __future__ import annotations

from dataclasses import replace
from datetime import datetime, timedelta
from datetime import timezone as dt_timezone
from unittest.mock import patch

import pytest
from django.test import Client, override_settings
from django.urls import reverse

from apps.accounts.models import User
from apps.admin_panel import staff_alerts, worklist
from apps.admin_panel.models import StaffAlertSetting
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.notifications import outbox
from apps.notifications.models import OutboundMessage

pytestmark = pytest.mark.django_db

#: 08:00 in Algiers (UTC+1): before the daily summary hour.
MORNING = datetime(2026, 12, 14, 7, 0, tzinfo=dt_timezone.utc)

ITEM = worklist.WorkItem(
    code="disputes",
    permission=("view_disputes",),
    title="Open disputes",
    hint="",
    next_step="",
    count=1,
    oldest_waiting_since=MORNING - timedelta(hours=1),
    severity=worklist.URGENT,
    route="admin_console:disputes",
    query="",
    queue_type=None,
)
WAITING = replace(ITEM, code="id_checks", title="ID checks to review", severity=worklist.TODAY)


def make_staff(email="owner@example.test", role="super_admin") -> User:
    user = User.objects.create_user(
        username=email, email=email, password="Sup3rStrongPass!", is_staff=True
    )
    assign_admin_roles(user, [role])
    return user


def run(at, *items):
    with patch.object(worklist, "work_items", return_value=list(items)):
        return staff_alerts.run_due(at)


def alerts():
    return list(OutboundMessage.objects.filter(kind=OutboundMessage.Kind.STAFF_ALERT).order_by("pk"))


def test_new_urgent_work_is_emailed_once_and_again_only_when_it_grows():
    staff = make_staff()
    assert run(MORNING, ITEM, WAITING) == 1
    [message] = alerts()
    assert message.to_email == staff.email and message.recipient_user_id == staff.pk
    assert message.context == {
        "summary": False,
        "items": [{"title": "Open disputes", "count": 1, "waiting_since": "2026-12-14T06:00:00+00:00"}],
    }
    # Checked again too soon: nothing is computed.
    assert run(MORNING + timedelta(minutes=1), replace(ITEM, count=5)) == 0
    # The same urgent work: no second email.
    assert run(MORNING + timedelta(minutes=10), ITEM) == 0
    # More of it, but within 30 minutes of the last email: held...
    assert run(MORNING + timedelta(minutes=20), replace(ITEM, count=2)) == 0
    # ...and sent once the gap has passed.
    assert run(MORNING + timedelta(minutes=31), replace(ITEM, count=2)) == 1
    assert [m.context["items"][0]["count"] for m in alerts()] == [1, 2]


def test_work_that_clears_and_comes_back_is_emailed_again():
    make_staff()
    run(MORNING, ITEM)
    assert run(MORNING + timedelta(minutes=10)) == 0
    assert run(MORNING + timedelta(minutes=40), ITEM) == 1


def test_waiting_work_is_not_urgent_and_waits_for_the_summary():
    make_staff()
    assert run(MORNING, WAITING) == 0
    nine = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
    assert run(nine, WAITING) == 1
    [summary] = alerts()
    assert summary.context["summary"] is True
    assert summary.key.endswith(":daily:2026-12-14")
    # One summary a day.
    assert run(nine + timedelta(hours=3), WAITING) == 0
    assert run(nine + timedelta(days=1), WAITING) == 1


def test_no_summary_on_a_day_with_nothing_waiting():
    make_staff()
    nine = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
    assert run(nine) == 0
    assert StaffAlertSetting.objects.get().last_summary_on.isoformat() == "2026-12-14"
    assert run(nine + timedelta(hours=1), WAITING) == 0


@pytest.mark.parametrize(
    ("mode", "expected"),
    [
        (StaffAlertSetting.Mode.OFF, 0),
        (StaffAlertSetting.Mode.URGENT, 1),
        (StaffAlertSetting.Mode.URGENT_DAILY, 2),
    ],
)
def test_each_mode(mode, expected):
    staff = make_staff()
    StaffAlertSetting.objects.create(user=staff, mode=mode)
    nine = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
    assert run(nine, ITEM, WAITING) == expected


def test_only_active_staff_are_emailed():
    make_staff()
    User.objects.create_user(username="m@example.test", email="m@example.test", password="Sup3rStrongPass!")
    banned = make_staff("banned@example.test", "ops")
    banned.is_banned = True
    banned.save(update_fields=["is_banned"])
    run(MORNING, ITEM)
    assert [m.to_email for m in alerts()] == ["owner@example.test"]


def test_the_real_work_list_is_read_for_each_role():
    """Unpatched: a Support member's empty work list sends nothing."""

    make_staff("support@example.test", "support")
    assert staff_alerts.run_due(MORNING) == 0
    assert StaffAlertSetting.objects.get().last_checked_at == MORNING


@pytest.mark.parametrize("language", ["en", "fr", "ar"])
@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_the_email_names_queues_and_links_the_console(language):
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        language=language,
        context={
            "summary": False,
            "items": [
                {"title": "Open disputes", "count": 2, "waiting_since": "2026-12-14T06:00:00+00:00"},
                {"title": "Failed transactional email", "count": 1, "waiting_since": ""},
            ],
        },
    )
    subject, text, html = outbox.render_parts(message)
    assert "Open disputes" in text and "Failed transactional email" in text
    assert "https://wassla.example/admin/" in html
    if language == "en":
        assert subject == "Wassla: work needs you now"
        assert "2 waiting, the oldest since 14 December 2026" in text
        assert "1 waiting" in text


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
def test_the_console_saves_the_admins_own_choice():
    staff = make_staff()
    client = Client()
    staff_login(client, staff)
    page = client.get(reverse("admin_console:overview"))
    assert b'id="st-work-emails"' in page.content
    url = reverse("admin_console:staff-alerts")
    assert client.post(url, {"mode": "urgent"}).status_code == 302
    assert StaffAlertSetting.objects.get(user=staff).mode == "urgent"
    client.post(url, {"mode": "everything"})
    assert StaffAlertSetting.objects.get(user=staff).mode == "urgent"
    assert client.get(url).status_code == 302
