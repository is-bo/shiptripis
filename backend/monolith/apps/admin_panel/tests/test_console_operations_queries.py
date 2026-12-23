"""Rendered operations queues have constant query costs as records grow."""

import pytest
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse

from apps.accounts.models import User
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.tests.factories import build_scenario
from apps.parcels.tests.test_l11a_tracking_number import _second_deal

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]


def _measure(client, urls):
    counts = {}
    for name, url in urls.items():
        warm = client.get(url)
        assert warm.status_code == 200
        with CaptureQueriesContext(connection) as captured:
            page = client.get(url)
        assert page.status_code == 200
        rows = (
            sum(len(group) for _, group in page.context["delivery_groups"])
            if name == "trip"
            else len(page.context["table"]["rows"])
        )
        counts[name] = (rows, len(captured), [query["sql"] for query in captured])
    return counts


@override_settings(
    PASSWORD_HASHERS=["django.contrib.auth.hashers.MD5PasswordHasher"],
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {
            "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
        },
    },
)
def test_rendered_operations_queries_stay_constant_with_twenty_rows():
    seed_business_settings()
    enable_mock_rail()
    world = build_scenario(prefix="query-base")
    world.leg.capacity_kg = 1000
    world.leg.save(update_fields=["capacity_kg"])
    world.accept()
    admin = User.objects.create_superuser(
        username="query-admin@example.test",
        email="query-admin@example.test",
        password="TestPassword123!",
    )
    client = Client()
    staff_login(client, admin)
    urls = {
        "deliveries": reverse("admin_console:deals"),
        "trips": reverse("admin_console:journeys"),
        "parcels": reverse("admin_console:requests"),
        "trip": reverse("admin_console:journey-detail", args=(world.journey.pk,)),
    }
    small = _measure(client, urls)
    assert all(count == 1 for count, _, _ in small.values())

    for _ in range(19):
        _second_deal(world)
    for index in range(19):
        build_scenario(prefix=f"query-trip-{index}", open_request=False)

    large = _measure(client, urls)
    for name in urls:
        before_rows, before_queries, before_sql = small[name]
        after_rows, after_queries, after_sql = large[name]
        assert after_rows >= 20, (name, before_rows, after_rows)
        assert after_queries == before_queries, (
            name,
            before_queries,
            after_queries,
            before_sql,
            after_sql,
        )
