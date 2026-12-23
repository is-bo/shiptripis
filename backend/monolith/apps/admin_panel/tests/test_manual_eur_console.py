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


def test_pdf_review_keeps_navigation_and_scopes_evidence(configured_h4):  # noqa: F811
    from django.core.files.uploadedfile import SimpleUploadedFile

    from apps.finance.tests.test_manual_eur_payouts import setup_manual_eur
    from apps.parcels.tests.test_product_proofs import _pdf

    def pdf_upload():
        return SimpleUploadedFile("bank.pdf", _pdf(), content_type="application/pdf")

    with patch("apps.finance.tests.test_manual_eur_payouts.image_upload", side_effect=pdf_upload):
        _, _, profile, admin, reviewer, proof = setup_manual_eur("pdf-review", approve=False)
        _, _, other, _, _, other_proof = setup_manual_eur("pdf-other", approve=False)
    client = Client()
    staff_login(client, admin)
    detail = reverse("admin_console:payout-review-detail", args=[profile.public_reference])
    evidence = reverse("admin_console:payout-review-evidence", args=[profile.public_reference])
    query = "?bucket=waiting&page=2&from=person&next=https://example.test/"
    page = client.get(detail + query)
    body = page.content.decode()
    assert page.status_code == 200
    assert "Open PDF document" in body
    assert body.count(evidence) == 1
    assert f'<img src="{evidence}"' not in body
    assert "Back to profile" in body and "example.test/" not in body
    assert "Approval makes this method available" in body
    response = client.get(evidence + f"?reference={other_proof.public_reference}")
    assert response.status_code == 200 and response.content.startswith(b"%PDF")
    assert response["Content-Type"] == "application/pdf"
    assert response["Cache-Control"] == "no-store, private"
    assert response["X-Content-Type-Options"] == "nosniff"
    assert response["Referrer-Policy"] == "no-referrer"
    assert response["Content-Disposition"] == 'inline; filename="payout-evidence"'
    wrong = reverse("admin_console:payout-review-evidence", args=[other_proof.public_reference])
    assert client.get(wrong).status_code == 404
    restricted = Client()
    staff_login(restricted, reviewer)
    assert restricted.get(evidence).status_code == 403
    result = client.post(detail + query, {"action": "decide", "decision": "approved"})
    assert result.status_code == 302
    assert "bucket=waiting" in result.url and "page=2" in result.url
    assert "from=person" in result.url and "next=" not in result.url
    assert profile.reviews.order_by("-pk").first().status == "approved"
    assert not other.reviews.exists()
    traveler = profile.method.traveler
    assign_admin_roles(traveler, ["finance"])
    own = Client()
    staff_login(own, traveler)
    own_page = own.get(detail)
    own_body = own_page.content.decode()
    assert own_page.status_code == 200
    assert "Your own payout method" in own_body
    assert evidence not in own_body and 'name="action" value="decide"' not in own_body
    assert own.get(evidence).status_code == 403
    for action in ("decide", "reveal", "assign", "confirm_identity"):
        assert own.post(detail, {"action": action}).status_code == 403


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
    assert "In euros" in listing_body
    assert format_eur(payout.amount_eur_cents) in listing_body
    assert iban not in listing_body and bic not in listing_body
    assert "Synthetic Bank" not in listing_body

    detail_url = reverse("admin_console:payout-detail", args=[payout.pk])
    detail = client.get(detail_url)
    assert detail.status_code == 200
    body = detail.content.decode()
    assert "Manual EUR transfer" in body
    name = payout.traveler.full_name or payout.traveler.email
    total = format_eur(payout.payout_amount_minor)
    assert f'<h1>{total} to <span dir="auto">{name}</span></h1>' in body
    owed = format_eur(payout.amount_eur_cents)
    assert f"<dt>Owed to {name.split()[0]} (EUR)</dt><dd>{owed}</dd>" in body
    assert f'<div class="total"><dt>To send</dt><dd>{total}</dd></div>' in body
    assert "<h2>Claim it, then start the transfer</h2>" in body
    assert 'name="action" value="prepare" type="submit">Claim this payout</button>' in body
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
    assert "Euro, bank account" in queue_body
    assert iban not in queue_body and bic not in queue_body

    review_url = reverse(
        "admin_console:payout-review-detail", args=[profile.public_reference]
    )
    page = client.get(review_url)
    assert page.status_code == 200
    body = page.content.decode()
    assert "Manual EUR" in body
    assert "Bank account document" in body
    img_tag = body.split('<img src="', 1)[1].split(">", 1)[0]
    assert "<bdi" not in img_tag and "</bdi>" not in img_tag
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
            "expected_version": get_active_business_settings().version,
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
