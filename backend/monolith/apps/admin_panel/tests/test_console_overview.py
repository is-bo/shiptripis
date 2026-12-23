from datetime import timedelta
from unittest.mock import patch

import pytest
from django.db import connection, transaction
from django.test import RequestFactory
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_helper.tests.world import build_world
from apps.admin_panel import console_menu, console_views, worklist
from apps.admin_panel.console_presenters import age_label
from apps.admin_panel.permissions import assign_admin_roles

pytestmark = pytest.mark.django_db


def request_for(role):
    user = User.objects.create_user(
        username=f"overview-{role}", email=f"overview-{role}@example.test", is_staff=True
    )
    assign_admin_roles(user, [role])
    request = RequestFactory().get("/admin/")
    request.user = user
    return request


def test_overview_computes_visible_work_once_and_shares_the_counts_with_the_menu():
    request = request_for("super_admin")
    expected = worklist.work_items(request.user)
    with (
        patch.object(worklist, "_measure", wraps=worklist._measure) as measure,
        patch.object(worklist, "work_items", wraps=worklist.work_items) as compute,
        CaptureQueriesContext(connection) as queries,
    ):
        context = console_views.overview_context(request)
        with patch.object(worklist, "counts", side_effect=AssertionError("recount")):
            counts = console_menu.waiting(request)
    assert compute.call_count == 1
    assert measure.call_count == len(expected)
    selects = [query for query in queries if query["sql"].lstrip().upper().startswith("SELECT")]
    assert len(selects) < 65
    assert [item.code for item in context["items"]] == [item.code for item in expected]
    assert counts == {item.code: item.count for item in expected}
    raised = [item.code for item in context["urgent_items"] + context["today_items"]]
    assert raised == [item.code for item in expected if item.count]
    assert context["unavailable_items"] == []


def test_overview_isolates_failed_and_missing_sources_without_faking_clear():
    request = request_for("super_admin")
    original = worklist._measure

    def measure(queue, *args):
        if queue.code == "id_checks":
            with connection.cursor() as cursor:
                cursor.execute("SELECT * FROM wassla_missing_overview_test_table")
        if queue.code == "tickets":
            raise worklist.WorkSourceUnavailable(queue.code)
        return original(queue, *args)

    with patch.object(worklist, "_measure", side_effect=measure):
        context = console_views.overview_context(request)
        with pytest.raises(worklist.DatabaseError), transaction.atomic():
            worklist.work_items(request.user)
    states = {row["code"]: row["state"] for row in context["unavailable_items"]}
    assert states["id_checks"] == "Failed to load"
    assert states["tickets"] == "Unavailable"
    assert all(item.code not in states for item in context["clear_items"])
    # The menu shows no number for a queue nobody could read, never a zero.
    assert not {"id_checks", "tickets"} & set(console_menu.waiting(request))
    assert User.objects.exists()


def test_the_menu_counts_every_queue_in_one_statement_and_equals_the_work_list():
    request = request_for("super_admin")
    build_world(prefix="menu-counts")
    expected = {
        queue.code: worklist._measure(queue, request.user, ())[0] or 0
        for queue in worklist.QUEUES
        if queue.code in console_menu.QUEUES
    }
    with CaptureQueriesContext(connection) as queries:
        assert worklist.counts(request.user, console_menu.QUEUES) == expected
    assert sum(" COUNT(*) FROM (" in query["sql"] for query in queries) == 1
    assert any(expected.values())


def test_a_queue_that_cannot_be_read_costs_the_menu_only_its_own_number():
    request = request_for("super_admin")
    every = worklist.counts(request.user, console_menu.QUEUES)
    with (
        patch.object(worklist, "_count_together", side_effect=worklist.DatabaseError),
        patch.object(worklist, "_measure", side_effect=_measure_without("disputes")),
    ):
        found = worklist.counts(request.user, console_menu.QUEUES)
    assert found == {code: count for code, count in every.items() if code != "disputes"}


def _measure_without(code):
    def measure(queue, *args):
        if queue.code == code:
            raise worklist.DatabaseError
        return 0, None

    return measure


def test_overview_only_measures_authorized_queues():
    request = request_for("support")
    with patch.object(worklist, "_measure", wraps=worklist._measure) as measure:
        context = console_views.overview_context(request)
    visible = {queue.code for queue in worklist.QUEUES if worklist.visible(queue, request.user)}
    assert {call.args[0].code for call in measure.call_args_list} == visible
    assert {item.code for item in context["items"]} == visible
    assert {row["code"] for row in context["unavailable_items"]} <= visible


def test_overview_does_not_hide_programming_errors():
    request = request_for("super_admin")
    with patch.object(worklist, "_measure", side_effect=ValueError("bad code")):
        with pytest.raises(ValueError, match="bad code"):
            console_views.overview_context(request)


def test_age_label_uses_singular_day():
    assert age_label(timezone.now() - timedelta(days=1, minutes=1)) == "1 day"
    assert age_label(timezone.now() - timedelta(days=2, minutes=1)) == "2 days"


def test_table_labels_follow_columns_after_lifting_open_control():
    request = request_for("support")
    rows = [{"cells": [
        {"kind": "text", "value": "Name", "is_primary": True},
        {"kind": "open", "href": "/admin/example", "aria_label": "Open"},
        {"kind": "money", "value": "12"},
    ]}]
    with patch.object(console_views, "_render") as render:
        console_views._table(
            request, title="Example", description="", columns=("Person", "Amount"),
            rows=rows, page_obj=None, empty_title="", empty_text="",
        )
    context = render.call_args.args[2]
    assert [cell["label"] for cell in context["table"]["rows"][0]["cells"]] == ["Person", "Amount"]
    assert context["table"]["rows"][0]["open"]["href"] == "/admin/example"
    assert context["table"]["rows"][0]["openable"]
    assert context["table"]["columns"][1]["numeric"]
