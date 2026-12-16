"""Finance can approve only a specific, current confirmation from the traveler."""

from uuid import uuid4

import pytest
from django.test import Client, override_settings
from django.urls import reverse

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.tests.payout_execution_harness import H3_SETTINGS
from apps.finance.tests.test_payout_destination import confirm, replacement

pytestmark = pytest.mark.django_db


@pytest.fixture
def payout_case():
    with override_settings(
        **H3_SETTINGS,
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
        },
    ):
        yield replacement()


def approval_url(payout, reference):
    return reverse("admin_console:payout-approve-destination", args=(payout.pk, reference))


def test_finance_reviews_only_the_confirmed_account_and_records_a_reason(client, payout_case):
    scenario, payout, old, account = payout_case
    staff_login(client, scenario.admin)
    detail = reverse("admin_console:payout-detail", args=(payout.pk,))
    assert "Approve new destination" not in client.get(detail).content.decode()
    confirmation = confirm(scenario, payout)
    url = approval_url(payout, confirmation.public_reference)
    page = client.get(detail).content.decode()
    assert url in page and "Approve new destination" in page
    assert "FR •••• 9876" in page
    assert "Retired account" in page and "New account" in page
    assert "Account holder country" in page and "New account readiness" in page
    assert "Traveler confirmed" in page and "Last checked" in page
    assert old.external_account_id not in page and account.external_account_id not in page
    assert old.provider_account_id not in page and account.provider_account_id not in page
    assert client.get(url).status_code == 405
    for reason in (" ", "a" * 501):
        assert client.post(url, {"reason": reason}).status_code == 302
    assert client.post(approval_url(payout, uuid4()), {"reason": "Stale"}).status_code == 302
    assert not payout.instruction_amendments.exists()

    data = {"reason": "Reviewed the replacement account"}
    response = client.post(url, data)
    assert response.status_code == 302 and response.url == detail
    assert url not in client.get(detail).content.decode()
    assert client.post(url, data).status_code == 302
    assert payout.instruction_amendments.get().new_version.stripe_account_id == account.pk
    audit = AdminAuditLog.objects.get(action="payout.instruction_amended")
    assert audit.reason == data["reason"] and audit.actor_id == scenario.admin.pk


@pytest.mark.parametrize("subject", ["traveler", "sender"])
def test_finance_cannot_approve_either_side_of_own_payout(client, payout_case, subject):
    scenario, payout, _, _ = payout_case
    confirmation = confirm(scenario, payout)
    user = getattr(scenario, subject)
    assign_admin_roles(user, (AdminRole.FINANCE,))
    staff_login(client, user)
    detail = client.get(reverse("admin_console:payout-detail", args=(payout.pk,)))
    url = approval_url(payout, confirmation.public_reference)
    assert detail.status_code == 200 and url not in detail.content.decode()
    assert client.post(url, {"reason": "Own case"}).status_code == 403
    assert not payout.instruction_amendments.exists()


def test_destination_action_requires_finance_sign_in_and_csrf(client, payout_case):
    scenario, payout, _, _ = payout_case
    confirmation = confirm(scenario, payout)
    url = approval_url(payout, confirmation.public_reference)
    data = {"reason": "Account confirmed"}
    assert client.post(url, data).status_code == 302
    browser = Client(enforce_csrf_checks=True)
    staff_login(browser, scenario.admin)
    assert browser.post(url, data).status_code == 403
    assign_admin_roles(scenario.admin, (AdminRole.SUPPORT,))
    staff_login(client, scenario.admin)
    assert client.post(url, data).status_code == 403
    assert not payout.instruction_amendments.exists()
