"""Finance registers keep provider environments separate and foreign records read-only."""

from unittest.mock import patch

import pytest
from django.contrib.auth.models import Group, Permission
from django.test import Client, override_settings
from django.urls import reverse

from apps.admin_panel import worklist
from apps.admin_panel.console_views import _payment_parcel
from apps.admin_panel.permissions import admin_permission, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.finance.models import (
    LedgerTransaction,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    StripePayoutAccount,
)
from apps.finance.tests.factories import refundable_deposit
from apps.finance.tests.payout_execution_harness import H3_SETTINGS, build_stripe_payout
from apps.finance.tests.test_phase8fh5_control_plane import no_provider_network  # noqa: F401
from apps.notifications.models import OutboundMessage

pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture
def finance_world():
    seed_business_settings()
    with override_settings(
        **H3_SETTINGS,
        PAYMENTS_ENVIRONMENT="test",
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        },
    ):
        scenario, payout, _, attempt = build_stripe_payout(prefix="register")
        assign_admin_roles(scenario.admin, ["finance"])
        client = Client()
        staff_login(client, scenario.admin)
        yield client, payout, attempt, scenario.admin


def test_registers_and_worklist_separate_modes(finance_world):
    client, payout, attempt, admin = finance_world
    live = PaymentAttempt.objects.create(
        order=attempt.order,
        provider=attempt.provider,
        provider_mode="live",
        amount_eur_cents=attempt.amount_eur_cents,
        payment_currency=attempt.payment_currency,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-live-attempt",
        status=PaymentAttempt.Status.SUCCEEDED,
        is_unapplied=True,
    )
    PaymentAttempt.objects.filter(pk=attempt.pk).update(is_unapplied=True)
    refund = PaymentRefund.objects.create(
        order=attempt.order,
        attempt=attempt,
        provider=attempt.provider,
        provider_mode="live",
        amount_eur_cents=attempt.amount_eur_cents,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-live-refund",
        reason=PaymentRefund.Reason.ADMIN,
        requires_manual_action=True,
    )
    ledger = LedgerTransaction.objects.create(
        key="register-live-ledger",
        kind=LedgerTransaction.Kind.CORRECTION,
        provider_mode="live",
    )
    for route, present in (
        ("payments", live.pk),
        ("refunds", refund.pk),
        ("ledger", ledger.pk),
    ):
        url = reverse("admin_console:" + route)
        default = client.get(url)
        selected = client.get(url, {"mode": "live"})
        assert default.status_code == selected.status_code == 200
        assert present not in [
            obj.pk for obj in default.context["page_obj"].object_list
        ]
        assert present in [obj.pk for obj in selected.context["page_obj"].object_list]
        assert client.get(url, {"mode": "invalid"}).status_code == 400
        assert client.get(url + "?mode=test&mode=live").status_code == 400
        assert client.get(url, {"mode": ""}).status_code == 200
    assert set(worklist.rows("payments", admin).values_list("pk", flat=True)) == {
        attempt.pk
    }
    assert refund.pk not in worklist.rows("refunds", admin).values_list("pk", flat=True)
    assert payout.pk not in worklist.rows("payouts", admin).values_list("pk", flat=True)
    url = reverse("admin_console:payouts")
    assert payout.pk in client.get(url).context["page_obj"].object_list.values_list(
        "pk", flat=True
    )
    assert payout.pk not in client.get(url, {"mode": "live"}).context[
        "page_obj"
    ].object_list.values_list("pk", flat=True)


def test_payment_and_refund_lists_name_the_parcel_without_record_ids(finance_world):
    client, _, attempt, _ = finance_world
    order = attempt.order
    PaymentAttempt.objects.filter(pk=attempt.pk).update(provider="mock")
    PaymentRefund.objects.create(
        order=order,
        attempt=attempt,
        provider="mock",
        provider_mode="test",
        amount_eur_cents=500,
        provider_amount_minor=500,
        idempotency_key="register-row-refund",
        reason=PaymentRefund.Reason.ADMIN,
    )
    url = reverse("admin_console:payments")
    for route in ("payments", "refunds"):
        page = client.get(reverse("admin_console:" + route)).content.decode()
        table = page[page.index("<main") :]
        assert order.tracking_number in table
        assert str(order.public_reference) not in table
        assert "the test provider" in table and "Mock" not in table
        assert "Posting payment" not in table
    # The reference left the list, not the search.
    found = client.get(url, {"q": str(order.public_reference)})
    assert attempt.pk in [row.pk for row in found.context["page_obj"].object_list]
    PaymentOrder.objects.filter(pk=order.pk).update(purpose=PaymentOrder.Purpose.BOOST)
    assert ", boost</b>" in client.get(url).content.decode()


def test_foreign_records_are_readable_but_direct_actions_are_denied(finance_world, settings):
    client, payout, attempt, admin = finance_world
    settings.PAYMENTS_ENVIRONMENT = "live"
    detail = reverse("admin_console:payment-detail", args=[attempt.pk])
    response = client.get(
        detail, {"mode": "test", "q": "parcel", "attention": "1", "page": "2"}
    )
    assert response.status_code == 200
    assert b"read-only in the console" in response.content
    assert b"mode=test" in response.content and b"attention=1" in response.content
    assert reverse("admin_console:payment-reconcile", args=[attempt.pk]).encode() not in response.content
    assert (
        client.get(
            reverse("admin_console:payout-detail", args=[payout.pk]), {"mode": "test"}
        ).status_code
        == 200
    )
    with patch(
        "apps.admin_panel.console_views.queue_payment_reconciliation"
    ) as reconcile:
        for route in ("payment-reconcile", "payment-resolve", "refund-new"):
            assert (
                client.post(
                    reverse("admin_console:" + route, args=[attempt.pk]), {}
                ).status_code
                == 403
            )
        assert (
            client.post(
                reverse("admin_console:payout-detail", args=[payout.pk]), {}
            ).status_code
            == 403
        )
        reconcile.assert_not_called()


def test_register_links_keep_validated_filters_and_reject_unauthorized(finance_world):
    client, payout, attempt, _ = finance_world
    response = client.get(reverse("admin_console:payments"), {"attention": "1"})
    assert response.status_code == 200
    detail = client.get(
        reverse("admin_console:payment-detail", args=[attempt.pk]),
        {
            "mode": "test",
            "q": "parcel",
            "attention": "1",
            "page": "2",
            "next": "https://example.org",
        },
    )
    assert detail.status_code == 200
    assert b"attention=1" in detail.content and b"page=2" in detail.content
    assert b"https://example.org" not in detail.content
    assert Client().get(reverse("admin_console:payouts")).status_code in (302, 403)


def test_payout_accounts_are_scoped(finance_world):
    client, payout, _, _ = finance_world
    live = StripePayoutAccount.objects.create(
        traveler_id=payout.traveler_id,
        platform_id="register-live-platform",
        provider_account_id="register-live-account",
        provider_mode="live",
        declared_country="FR",
        creation_operation_key="register-live-account",
    )
    url = reverse("admin_console:payout-accounts")
    for mode, expected in (("test", False), ("live", True)):
        response = client.get(url, {"mode": mode})
        assert response.status_code == 200
        assert (live.pk in response.context["page_obj"].object_list.values_list("pk", flat=True)) is expected


def test_an_email_page_links_the_refund_it_is_about_only_for_who_may_open_it(finance_world):
    client, _payout, attempt, admin = finance_world
    refund = PaymentRefund.objects.create(
        order=attempt.order,
        attempt=attempt,
        provider=attempt.provider,
        provider_mode="test",
        amount_eur_cents=attempt.amount_eur_cents,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-email-refund",
        reason=PaymentRefund.Reason.ADMIN,
    )
    email = OutboundMessage.objects.create(
        key=f"refund_status:refund:{refund.pk}:succeeded:guest",
        kind=OutboundMessage.Kind.REFUND_STATUS,
        to_email="guest@example.test",
        status=OutboundMessage.Status.FAILED,
        last_error="provider_permanent",
    )
    url = reverse("admin_console:email-detail", args=[email.pk])
    links = [
        reverse("admin_console:refund-detail", args=[refund.pk]),
        reverse("admin_console:payment-detail", args=[attempt.pk]),
        reverse("admin_console:request-detail", args=[_payment_parcel(attempt.order).pk]),
    ]
    admin.is_superuser = True
    admin.save(update_fields=["is_superuser"])
    page = client.get(url).content.decode()
    assert [link for link in links if f'href="{link}"' not in page] == []
    assert "The email service refused it." in page

    admin.is_superuser = False
    admin.save(update_fields=["is_superuser"])
    app, code = admin_permission("view_provider_health").split(".")
    health = Group.objects.create(name="health-only")
    health.permissions.set(
        Permission.objects.filter(content_type__app_label=app, codename=code)
    )
    admin.groups.set([health])
    page = client.get(url)
    assert page.status_code == 200
    assert not any(link in page.content.decode() for link in links)


def test_investigation_links_follow_permissions(finance_world):
    client, payout, attempt, admin = finance_world
    refund = PaymentRefund.objects.create(
        order=attempt.order,
        attempt=attempt,
        provider=attempt.provider,
        provider_mode="test",
        amount_eur_cents=attempt.amount_eur_cents,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-investigation-refund",
        reason=PaymentRefund.Reason.ADMIN,
    )
    payment_url = reverse("admin_console:payment-detail", args=[attempt.pk])
    refund_url = reverse("admin_console:refund-detail", args=[refund.pk])
    payment = client.get(payment_url)
    assert payment.status_code == 200
    assert refund_url.encode() in payment.content
    assert b"Provider amount" in payment.content and b"Capture state" in payment.content
    response = client.get(refund_url)
    assert response.status_code == 200
    assert payment_url.encode() in response.content
    assert b"Return not confirmed" in response.content
    payout_page = client.get(reverse("admin_console:payout-detail", args=[payout.pk]))
    assert payout_page.status_code == 200
    assert b"Mark payout paid" not in payout_page.content
    assign_admin_roles(admin, ["finance", "ops"])
    payout_page = client.get(reverse("admin_console:payout-detail", args=[payout.pk]))
    assert reverse("admin_console:deal-detail", args=[payout.deal_id]).encode() in payout_page.content
    assert reverse("admin_console:request-detail", args=[payout.deal.delivery_request_id]).encode() in payout_page.content

    from apps.admin_panel.permissions import has_admin_permission

    def restricted(user, code):
        if code in ("view_payment_attempts", "view_payment_orders", "view_deals", "view_requests"):
            return False
        return has_admin_permission(user, code)

    with patch("apps.admin_panel.console_views.has_admin_permission", side_effect=restricted):
        response = client.get(refund_url)
    assert response.status_code == 200
    assert payment_url.encode() not in response.content


    assert not any(label in ("Delivery", "Parcel") for label, _ in response.context["related_links"])

    foreign = PaymentRefund.objects.create(
        order=attempt.order,
        attempt=attempt,
        provider=attempt.provider,
        provider_mode="live",
        amount_eur_cents=attempt.amount_eur_cents,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-foreign-refund",
        reason=PaymentRefund.Reason.ADMIN,
    )
    payment = client.get(payment_url)
    foreign_url = reverse("admin_console:refund-detail", args=[foreign.pk])
    assert foreign_url.encode() not in payment.content
    response = client.get(foreign_url)
    assert response.status_code == 200
    assert payment_url.encode() not in response.content


def test_legacy_and_mismatched_refunds_cannot_be_settled(finance_world):
    client, _, attempt, admin = finance_world
    legacy = PaymentAttempt.objects.create(
        order=attempt.order,
        provider=attempt.provider,
        provider_mode="legacy_unknown",
        amount_eur_cents=attempt.amount_eur_cents,
        payment_currency=attempt.payment_currency,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-legacy-attempt",
        status=PaymentAttempt.Status.SUCCEEDED,
        is_unapplied=True,
    )
    refund = PaymentRefund.objects.create(
        order=attempt.order,
        attempt=legacy,
        provider=attempt.provider,
        provider_mode="legacy_unknown",
        amount_eur_cents=attempt.amount_eur_cents,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-legacy-refund",
        reason=PaymentRefund.Reason.ADMIN,
        requires_manual_action=True,
    )
    url = reverse("admin_console:refund-detail", args=[refund.pk])
    register = reverse("admin_console:refunds")
    assert refund.pk not in worklist.rows("refunds", admin).values_list("pk", flat=True)
    assert refund.pk not in client.get(register).context["page_obj"].object_list.values_list("pk", flat=True)
    assert refund.pk in client.get(register, {"mode": "legacy_unknown"}).context[
        "page_obj"
    ].object_list.values_list("pk", flat=True)
    assert client.post(url + "?mode=legacy_unknown", {}).status_code == 403

    mismatch = PaymentRefund.objects.create(
        order=attempt.order,
        attempt=legacy,
        provider=attempt.provider,
        provider_mode="test",
        amount_eur_cents=attempt.amount_eur_cents,
        provider_amount_minor=attempt.provider_amount_minor,
        idempotency_key="register-mismatch-refund",
        reason=PaymentRefund.Reason.ADMIN,
        requires_manual_action=True,
    )
    url = reverse("admin_console:refund-detail", args=[mismatch.pk])
    response = client.get(url)
    assert response.status_code == 200
    assert response.context["read_only"] and not response.context["may_act"]
    assert not response.context["payment_url"]
    assert b"read-only in the console" in response.content
    assert client.post(url, {}).status_code == 403


def test_a_refund_the_server_would_refuse_is_not_offered(finance_world):
    client, _, funded, admin = finance_world
    free = refundable_deposit("register-free")

    def assert_offer(attempt, refusal=""):
        url = reverse("admin_console:refund-new", args=[attempt.pk])
        page = client.get(reverse("admin_console:payment-detail", args=[attempt.pk])).content.decode()
        form = client.get(url).content.decode()
        assert (url in page) is (not refusal)
        assert ('name="amount_eur"' in form) is (not refusal)
        assert refusal in page and refusal in form

    assert_offer(free)
    assert_offer(funded, "This payment is part of a paid delivery.")
    PaymentRefund.objects.create(
        order=free.order,
        attempt=free,
        provider=free.provider,
        provider_mode="test",
        amount_eur_cents=free.amount_eur_cents,
        provider_amount_minor=free.provider_amount_minor,
        idempotency_key="register-all-back",
        reason=PaymentRefund.Reason.ADMIN,
    )
    assert_offer(free, "A refund cannot exceed the captured amount.")
    PaymentAttempt.objects.filter(pk=free.pk).update(payer=admin)
    assert_offer(free, "You cannot decide a case about your own account.")
