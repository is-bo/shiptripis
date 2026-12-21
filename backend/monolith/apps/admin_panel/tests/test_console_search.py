"""Console search respects the current staff capabilities and payment environment."""

import pytest
from django.contrib.auth.models import Group, Permission
from django.test import Client, override_settings
from django.urls import reverse

from apps.admin_helper.tests.world import CHAT, KYC_FILE, PHONE, RIP, STREET, build_world, make_staff
from apps.admin_panel.permissions import AdminRole, ROLE_PERMISSIONS, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.finance.models import PaymentAttempt
from apps.finance.tests.test_phase8fh4_manual import configured_h4  # noqa: F401

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]


@pytest.fixture
def world():
    seed_business_settings()
    with override_settings(
        PAYMENTS_ENVIRONMENT="test",
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
        },
    ):
        yield build_world(prefix="search7")


@pytest.mark.parametrize(("role", "expected"), [
    (AdminRole.OPS, {"Parcels", "Deliveries", "Disputes"}),
    (AdminRole.SUPPORT, {"Parcels", "Deliveries", "Disputes"}),
    (AdminRole.FINANCE, {"Deliveries", "Disputes", "Payments", "Payouts"}),
    (AdminRole.TRUST, {"Deliveries", "Disputes"}),
    (AdminRole.SUPER_ADMIN, {"Parcels", "Deliveries", "Disputes", "Payments", "Payouts"}),
])
def test_tracking_results_follow_role(world, role, expected):
    staff = make_staff(f"search-{role}@example.test", role)
    client = Client()
    staff_login(client, staff)
    url = reverse("admin_console:search")
    tracking = world.deal.delivery_request.tracking_number
    response = client.get(url, {"q": tracking.lower()})
    assert response.status_code == 200
    groups = {group["label"]: group["results"] for group in response.context["groups"]}
    assert set(groups) == expected
    assert groups["Deliveries"][0]["url"] == reverse("admin_console:deal-detail", args=[world.deal.pk])
    assert not client.get(url, {"q": tracking[:-1]}).context["groups"]
    for cap, route, pk in (
        ("view_requests", "request-detail", world.deal.delivery_request_id),
        ("view_journeys", "journey-detail", world.journey.pk),
        ("view_deals", "deal-detail", world.deal.pk),
        ("view_disputes", "dispute-detail", world.dispute.pk),
        ("view_payment_attempts", "payment-detail", world.payment.pk),
        ("view_payouts", "payout-detail", world.payout.pk),
    ):
        if cap not in ROLE_PERMISSIONS[role]:
            assert client.get(reverse("admin_console:" + route, args=[pk])).status_code == 403


def test_directory_typed_ids_and_revocation(world):
    staff = make_staff("search-finance@example.test", AdminRole.FINANCE)
    client = Client()
    staff_login(client, staff)
    url = reverse("admin_console:search")
    payment = reverse("admin_console:payment-detail", args=[world.payment.pk])
    response = client.get(url, {"q": f"Payment {world.payment.pk}"})
    assert [g["label"] for g in response.context["groups"]] == ["Payments"]
    assert response.context["groups"][0]["results"][0]["url"] == payment
    reference = client.get(url, {"q": str(world.payment.order.public_reference)})
    assert reference.context["groups"][0]["results"][0]["url"] == payment
    assign_admin_roles(staff, [AdminRole.SUPPORT])
    response = client.get(url, {"q": f"Payment {world.payment.pk}"})
    assert response.status_code == 200 and not response.context["groups"]
    assert client.get(payment).status_code == 403
    response = client.get(url, {"q": world.sender.email})
    assert "People" in {group["label"] for group in response.context["groups"]}
    assert client.post(url, {"q": "test"}).status_code == 405
    assert Client().get(url, {"q": "test"}).status_code in (302, 403)
    assign_admin_roles(staff, [])
    assert client.get(url, {"q": "test"}).status_code in (302, 403)


def test_empty_private_and_foreign_mode_searches(world):
    staff = make_staff("search-owner@example.test", AdminRole.SUPER_ADMIN)
    client = Client()
    staff_login(client, staff)
    url = reverse("admin_console:search")
    for query in ("", "x", "9" * 100, "Trip " + "9" * 100, CHAT, KYC_FILE, PHONE, RIP, STREET):
        response = client.get(url, {"q": query})
        assert response.status_code == 200
        assert not response.context["groups"]
    foreign = PaymentAttempt.objects.create(
        order=world.payment.order, provider=world.payment.provider, provider_mode="live",
        amount_eur_cents=world.payment.amount_eur_cents,
        payment_currency=world.payment.payment_currency,
        provider_amount_minor=world.payment.provider_amount_minor,
        idempotency_key="search-foreign",
    )
    response = client.get(url, {"q": f"Payment {foreign.pk}"})
    assert not response.context["groups"]
    response = client.get(url, {"q": f"Trip {world.journey.pk}"})
    assert response.context["groups"][0]["results"][0]["url"] == reverse(
        "admin_console:journey-detail", args=[world.journey.pk]
    )


@pytest.mark.usefixtures("configured_h4")
@override_settings(STORAGES={
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
})
def test_versioned_manual_payout_search_requires_detail_access():
    from apps.finance.tests.test_phase8fh4_manual import build_manual

    with override_settings(PAYOUT_PROFILES_ENABLED=True):
        _, payout, _ = build_manual(prefix="search-manual")
    limited = make_staff("search-limited@example.test", None)
    group = Group.objects.create(name="limited-payout-search")
    group.permissions.add(Permission.objects.get(
        content_type__app_label="admin_panel", codename="view_payouts"
    ))
    limited.groups.add(group)
    finance = make_staff("search-full-finance@example.test", AdminRole.FINANCE)
    url = reverse("admin_console:search")
    detail = reverse("admin_console:payout-detail", args=[payout.pk])
    query = {"q": f"Payout {payout.pk}"}
    client = Client()
    staff_login(client, limited)
    with override_settings(PAYOUT_PROFILES_ENABLED=True):
        response = client.get(url, query)
        assert not response.context["groups"]
        assert client.get(detail).status_code == 403
        staff_login(client, finance)
        assert client.get(url, query).context["groups"][0]["results"][0]["url"] == detail
    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        assert not client.get(url, query).context["groups"]


def test_limited_payout_search_keeps_legacy_results(world):
    limited = make_staff("search-legacy@example.test", None)
    group = Group.objects.create(name="legacy-payout-search")
    group.permissions.add(Permission.objects.get(
        content_type__app_label="admin_panel", codename="view_payouts"
    ))
    limited.groups.add(group)
    client = Client()
    staff_login(client, limited)
    response = client.get(reverse("admin_console:search"), {"q": f"Payout {world.payout.pk}"})
    assert response.context["groups"][0]["results"][0]["url"] == reverse(
        "admin_console:payout-detail", args=[world.payout.pk]
    )
