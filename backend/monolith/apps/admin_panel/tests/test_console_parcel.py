from types import SimpleNamespace

import pytest
from django.test import override_settings
from django.urls import reverse

from apps.admin_panel import console_requests
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.tests.test_parcel_review import make_staff, signed_in, TEST_STORAGES
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.test_l10_staff_and_accounts import seed_admin_roles
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.tests import factories
from apps.finance.services import reconcile_attempt
from apps.parcels.models import DeliveryRequest

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]


@pytest.fixture(autouse=True)
def business_policy(simulated_stripe):
    seed_business_settings()
    seed_admin_roles()
    enable_mock_rail()


@override_settings(STORAGES=TEST_STORAGES)
def test_parcel_snapshot_totals_and_accessible_relationships():
    world = factories.build_scenario(prefix="console-parcel")
    parcel = world.delivery_request
    DeliveryRequest.objects.filter(pk=parcel.pk).update(products=[{
        "category": "electronics", "category_labels": {"en": "Electronics"},
        "subcategory": "laptops", "subcategory_labels": {"en": "Laptops"},
        "quantity": 2, "total_weight_kg": "2.00", "total_value_eur_cents": 10000,
        "description": "Private product description",
    }, {"category": "documents"}])
    world.accept()
    parcel.refresh_from_db()
    ops = make_staff("parcel-ops@example.test", AdminRole.OPS)
    support = make_staff("parcel-support@example.test", AdminRole.SUPPORT)
    url = reverse("admin_console:request-detail", args=(parcel.pk,))
    page = signed_in(ops).get(url)
    assert page.status_code == 200
    assert page.context["products"][0]["weight"] == "2.00"
    assert page.context["products"][0]["value"] == 10000
    assert page.context["products"][1]["quantity"] == 1
    assert page.context["relationships"]["deliveries"][0]["trip_url"] == reverse(
        "admin_console:journey-detail", args=(world.journey.pk,)
    )
    assert page.context["relationships"]["deliveries"][0]["deal_url"] == reverse(
        "admin_console:deal-detail", args=(world.deal.pk,)
    )
    assert page.context["finance"]["may_order"] is False
    assert b"Private product description" in page.content
    page = signed_in(support).get(url)
    assert page.context["finance"] is None
    assert page.context["relationships"]["deliveries"][0]["deal_url"]
    assert b"Private product description" in page.content


def test_finance_shows_paid_and_failed_topup_only_to_authorized_staff():
    world = factories.build_scenario(prefix="console-boost")
    parcel = world.delivery_request
    factories.pay_boost(parcel.pk, world.sender.pk, 500)
    order = factories.boost_order(parcel.pk, world.sender.pk, 1000)
    attempt = factories.pending_test_capture(order, provider="stripe")
    reconcile_attempt(attempt_id=attempt.pk, outcome="failed")
    parcel.refresh_from_db()
    finance = make_staff("parcel-finance@example.test", AdminRole.FINANCE)
    ops = make_staff("parcel-no-finance@example.test", AdminRole.OPS)
    request = SimpleNamespace(user=finance)
    data = console_requests._parcel_finance(request, parcel)
    assert data["boost"]["amount"] == 500
    assert data["boost"]["pending"]["increment"] == 500
    assert data["boost"]["pending"]["fee"] == 125
    assert any(attempt["state"] == "Failed" for row in data["orders"] for attempt in row["attempts"])
    ops_data = console_requests._parcel_finance(SimpleNamespace(user=ops), parcel)
    assert ops_data["boost"]["amount"] == 500
    assert not ops_data["orders"] and ops_data["boost"]["pending"] is None


def test_funded_and_refunded_boost_use_frozen_orders_and_terms():
    from datetime import timedelta

    from django.utils import timezone

    from apps.finance.jobs import EXPIRED_REQUEST_CHOICE_WINDOW, handle_deposit_expiry_refund

    staff = make_staff("parcel-settlement@example.test", AdminRole.FINANCE)
    request = SimpleNamespace(user=staff)
    funded = factories.build_scenario(prefix="console-funded")
    factories.pay_boost(funded.delivery_request.pk, funded.sender.pk, 500)
    factories.pay_boost(funded.delivery_request.pk, funded.sender.pk, 1000)
    funded.accept()
    funded.delivery_request.refresh_from_db()
    data = console_requests._parcel_finance(request, funded.delivery_request)
    assert data["settlement"]["reward"] == funded.deal.terms.traveler_total_minor
    assert [row["increment"] for row in data["orders"] if row["increment"] is not None] == [500, 500]
    expired = factories.build_scenario(prefix="console-expired")
    factories.pay_boost(expired.delivery_request.pk, expired.sender.pk, 500)
    factories.pay_boost(expired.delivery_request.pk, expired.sender.pk, 1000)
    DeliveryRequest.objects.filter(pk=expired.delivery_request.pk).update(
        deadline_at=timezone.now() - EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(minutes=1)
    )
    handle_deposit_expiry_refund({"delivery_request_id": expired.delivery_request.pk})
    expired.delivery_request.refresh_from_db()
    data = console_requests._parcel_finance(request, expired.delivery_request)
    assert data["settlement"] is None
    assert sorted(refund["amount"] for row in data["orders"] for refund in row["refunds"]) == [625, 625, 2500]
    # The page draws each refund with its amount and a link to it.
    root = make_staff("parcel-refunds@example.test", AdminRole.SUPER_ADMIN)
    with override_settings(STORAGES=TEST_STORAGES):
        html = signed_in(root).get(
            reverse("admin_console:request-detail", args=(expired.delivery_request.pk,))
        ).content.decode()
    for row in data["orders"]:
        for refund in row["refunds"]:
            assert f'href="{refund["url"]}"' in html
    assert "€25.00" in html and "€6.25" in html


@override_settings(STORAGES=TEST_STORAGES)
def test_super_admin_sees_description_deadline_boost_and_real_links():
    from datetime import timedelta

    from django.utils import timezone

    world = factories.build_scenario(prefix="console-render")
    parcel = world.delivery_request
    DeliveryRequest.objects.filter(pk=parcel.pk).update(description="Whole parcel description")
    factories.pay_boost(parcel.pk, world.sender.pk, 500)
    world.propose()
    order = factories.boost_order(parcel.pk, world.sender.pk, 1000)
    attempt = factories.pending_test_capture(order, provider="stripe")
    reconcile_attempt(attempt_id=attempt.pk, outcome="failed")
    DeliveryRequest.objects.filter(pk=parcel.pk).update(
        deadline_at=timezone.now() - timedelta(hours=1)
    )
    staff = make_staff("parcel-super@example.test", AdminRole.SUPER_ADMIN)
    page = signed_in(staff).get(reverse("admin_console:request-detail", args=(parcel.pk,)))
    assert page.status_code == 200
    html = page.content.decode()
    assert "Whole parcel description" in html
    assert "Deadline passed" in html and "extend free of charge" in html
    assert "Active Boost" in html and "Pending increase" in html
    assert reverse("admin_console:journey-detail", args=(world.journey.pk,)) in html
    assert reverse("admin_console:payment-detail", args=(attempt.pk,)) in html
    assert "Who asked to carry it" in html


def test_every_status_stands_under_exactly_one_tab():
    grouped = [
        status for _, statuses, *_ in console_requests.PARCEL_STAGES.values() for status in statuses
    ]
    assert sorted(grouped) == sorted(DeliveryRequest.Status.values)


@override_settings(STORAGES=TEST_STORAGES)
def test_the_list_opens_exactly_the_stage_it_counts():
    for index, status in enumerate(DeliveryRequest.Status.values):
        world = factories.build_scenario(prefix=f"console-stage-{index}")
        DeliveryRequest.objects.filter(pk=world.delivery_request.pk).update(status=status)
    client = signed_in(make_staff("parcel-stages@example.test", AdminRole.OPS))
    listing = reverse("admin_console:requests")
    tabs = client.get(listing).context["tabs"]
    assert [tab["label"] for tab in tabs] == [
        "All", "Not paid yet", "Waiting for approval", "Looking for a traveler",
        "Has a traveler", "On the way", "Delivered", "Closed",
    ]
    assert [tab["count"] for tab in tabs] == [10, 1, 1, 1, 1, 1, 2, 3]
    for tab in tabs:
        page = client.get(listing + tab["url"])
        assert len(page.context["table"]["rows"]) == tab["count"], tab["label"]
    # The approval stage stays with those who may approve.
    support = signed_in(make_staff("parcel-stages-support@example.test", AdminRole.SUPPORT))
    assert "Waiting for approval" not in [tab["label"] for tab in support.get(listing).context["tabs"]]
    assert support.get(listing, {"stage": "approval"}).status_code == 403
    assert support.get(listing, {"status": "pending_approval"}).status_code == 403


@override_settings(STORAGES=TEST_STORAGES)
def test_the_posting_payment_column_needs_the_payment_capability():
    factories.build_scenario(prefix="console-column")
    listing = reverse("admin_console:requests")
    ops = signed_in(make_staff("parcel-column-ops@example.test", AdminRole.OPS))
    finance_and_ops = signed_in(
        make_staff("parcel-column-root@example.test", AdminRole.SUPER_ADMIN)
    )
    assert "Posting payment" not in ops.get(listing).content.decode()
    assert "Posting payment" in finance_and_ops.get(listing).content.decode()
