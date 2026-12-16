"""Manual EUR payouts in the staff console: list, detail, reveal, review and switch."""

from __future__ import annotations

from contextlib import nullcontext
from unittest.mock import patch

import pytest
from django.test import Client, override_settings
from django.urls import reverse

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.admin_display import format_eur
from apps.core.business_settings import get_active_business_settings
from apps.finance.models import PayoutProfileReview
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    configured_h4,  # noqa: F401
    deliver_and_release,
    make_bic,
    make_iban,
    make_manual_eur_scenario,
    make_traveler,
)

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def unhashed_static():
    with override_settings(
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        yield


def test_manual_eur_list_and_detail_show_currency_and_reveal(configured_h4):  # noqa: F811
    scenario, payout, method, profile, admin, capture = build_funded_manual_eur(
        "eur-console"
    )
    payout = deliver_and_release(scenario, payout)
    client = Client()
    staff_login(client, admin)
    iban = make_iban("AE")
    bic = make_bic("AE")

    with override_settings(FINANCE_DASHBOARD_ENABLED=True), patch(
        "apps.admin_panel.finance_operations.consistent_read", nullcontext
    ):
        listing = client.get("/admin/finance/manual-dzd/", {"mode": "test"})
    assert listing.status_code == 200
    listing_body = listing.content.decode()
    assert "Manual EUR" in listing_body
    assert format_eur(payout.amount_eur_cents) in listing_body
    assert iban not in listing_body and bic not in listing_body
    assert "Synthetic Bank" not in listing_body

    detail_url = reverse("admin_console:payout-detail", args=[payout.pk])
    detail = client.get(detail_url)
    assert detail.status_code == 200
    body = detail.content.decode()
    assert "Manual EUR transfer" in body
    assert format_eur(payout.amount_eur_cents) in body
    assert "Send by international bank transfer in EUR; Wassla pays its sending fee (SHA)" in body
    assert "Bank account document" in body
    assert f"•••• {iban[-4:]}" in body
    assert iban not in body and bic not in body and "Synthetic Bank" not in body
    assert "QA Synthetic" not in body

    revealed = client.post(detail_url, {"action": "reveal", "reason": "Process the transfer"})
    assert revealed.status_code == 200
    shown = revealed.content.decode()
    assert iban in shown and bic in shown and "Synthetic Bank" in shown
    assert "AE" in shown
    audit = AdminAuditLog.objects.get(
        action="payout_profile.revealed", actor=admin
    )
    assert audit.reason == "Process the transfer"
    assert iban not in client.get(detail_url).content.decode()

    outsider = scenario.outsider
    for role in ("support", "ops", "trust_verification"):
        assign_admin_roles(outsider, [role])
        staff_login(client, outsider)
        assert client.get(detail_url).status_code == 403
        assert client.post(detail_url, {"action": "reveal"}).status_code == 403


def test_manual_eur_profile_review_shows_bank_document_and_reveals(configured_h4):  # noqa: F811
    scenario, method, profile, admin, _reviewer, proof = make_manual_eur_scenario(
        "eur-console-review", approve=False
    )
    client = Client()
    staff_login(client, admin)
    iban = make_iban("AE")
    bic = make_bic("AE")

    queue = client.get(reverse("admin_console:payout-reviews"))
    assert queue.status_code == 200
    queue_body = queue.content.decode()
    assert scenario.traveler.email in queue_body
    assert "EUR" in queue_body
    assert iban not in queue_body and bic not in queue_body

    review_url = reverse(
        "admin_console:payout-review-detail", args=[profile.public_reference]
    )
    page = client.get(review_url)
    assert page.status_code == 200
    body = page.content.decode()
    assert "Manual EUR" in body
    assert "Bank account document" in body
    assert f"•••• {iban[-4:]}" in body
    assert iban not in body and bic not in body and "Synthetic Bank" not in body

    revealed = client.post(review_url, {"action": "reveal", "reason": "Check the account"})
    assert revealed.status_code == 200
    shown = revealed.content.decode()
    assert iban in shown and bic in shown and "Synthetic Bank" in shown
    assert AdminAuditLog.objects.filter(
        action="payout_profile.revealed", actor=admin
    ).count() == 1

    evidence_url = reverse(
        "admin_console:payout-review-evidence", args=[profile.public_reference]
    )
    assert client.get(evidence_url).status_code == 200

    decided = client.post(
        review_url, {"action": "decide", "decision": "approved"}
    )
    assert decided.status_code == 302
    profile.refresh_from_db()
    assert (
        PayoutProfileReview.objects.filter(profile=profile)
        .order_by("-pk")
        .first()
        .status
        == "approved"
    )


def test_manual_eur_switch_is_editable_in_console_with_audit(configured_h4):  # noqa: F811
    operator = make_traveler("eur-console-settings")
    operator.is_staff = True
    operator.save(update_fields=["is_staff"])
    assign_admin_roles(operator, ["super_admin"], elevate_super_admin=True)
    client = Client()
    staff_login(client, operator)
    response = client.post(
        reverse("admin_console:settings"),
        {
            "action": "payout",
            "reason": "Pause manual euro payouts",
            "confirm": "on",
        },
    )
    assert response.status_code == 302
    active = get_active_business_settings()
    assert active.policy["payments"]["payout"]["manual_eur_enabled"] is False
    audit = AdminAuditLog.objects.filter(action="settings.version_created").first()
    assert audit is not None
    assert audit.after["payments.payout.manual_eur_enabled"] is False
    # The seeded revisions never set the key; absent reads as on.
    assert audit.before["payments.payout.manual_eur_enabled"] is None
