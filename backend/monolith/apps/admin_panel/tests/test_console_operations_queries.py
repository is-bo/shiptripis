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
from apps.finance.models import PaymentRefund
from apps.finance.tests.factories import build_scenario, posting_order_for
from apps.parcels.tests.test_l11a_tracking_number import _second_deal

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]


CONSOLE_SETTINGS = override_settings(
    PASSWORD_HASHERS=["django.contrib.auth.hashers.MD5PasswordHasher"],
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {
            "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
        },
    },
)


def _measure(client, urls):
    counts = {}
    for name, url in urls.items():
        warm = client.get(url)
        assert warm.status_code == 200
        with CaptureQueriesContext(connection) as captured:
            page = client.get(url)
        assert page.status_code == 200
        rows = len(page.context["table"]["rows"])
        counts[name] = (rows, len(captured), [query["sql"] for query in captured])
    return counts


@CONSOLE_SETTINGS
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


@CONSOLE_SETTINGS
def test_the_refund_list_costs_the_same_with_more_rows():
    seed_business_settings()
    world = build_scenario(prefix="query-refund")
    payment = posting_order_for(world.delivery_request).attempts.get(status="succeeded")
    admin = User.objects.create_superuser(
        username="query-refund-admin@example.test",
        email="query-refund-admin@example.test",
        password="TestPassword123!",
    )
    client = Client()
    staff_login(client, admin)

    def add_refunds(keys):
        for key in keys:
            PaymentRefund.objects.create(
                order=payment.order,
                attempt=payment,
                provider=payment.provider,
                provider_mode=payment.provider_mode,
                provider_status="pending",
                amount_eur_cents=1,
                provider_amount_minor=1,
                idempotency_key=f"query-refund-{key}",
                reason=PaymentRefund.Reason.ADMIN,
                status=PaymentRefund.Status.PENDING,
                requires_manual_action=True,
            )

    urls = {"refunds": reverse("admin_console:refunds")}
    # The heading is worded differently for one refund, so start from two.
    add_refunds(range(2))
    small_rows, small_queries, _ = _measure(client, urls)["refunds"]
    add_refunds(range(2, 10))
    large_rows, large_queries, sql = _measure(client, urls)["refunds"]
    assert (small_rows, large_rows) == (2, 10)
    assert large_queries == small_queries, sql
