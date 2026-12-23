"""The Stripe payout page says what stops it and where it stopped."""

import pytest
from django.test import Client, override_settings
from django.urls import reverse

from apps.disputes.services import open_dispute
from apps.finance.models import Payout
from apps.finance.payout_execution import execute_payout
from apps.finance.tests.payout_execution_harness import (
    H3_SETTINGS,
    FakeConnect,
    authorise_auto_stripe,
    build_stripe_payout,
)
from apps.finance.tests.test_phase8fh41_console import console_staticfiles  # noqa: F401

from .two_step_helpers import staff_login

pytestmark = pytest.mark.django_db


def _page(scenario, payout):
    client = Client()
    staff_login(client, scenario.admin)
    response = client.get(reverse("admin_console:payout-detail", args=[payout.pk]))
    assert response.status_code == 200
    return response


def test_a_disputed_payout_says_to_decide_the_dispute_first():
    with override_settings(**H3_SETTINGS):
        s, payout, _account, _capture = build_stripe_payout(
            prefix="pd-frozen", protection_expired=False
        )
        Payout.objects.filter(pk=payout.pk).update(status="not_eligible", eligible_at=None)
        open_dispute(
            deal_id=payout.deal_id,
            actor_id=s.sender.pk,
            category="damaged",
            reason_text="The lens is cracked.",
        )
        response = _page(s, payout)
    assert response.context["next"]["title"] == "Decide the dispute first"
    assert payout.deal.disputes.get().pk


def test_a_failed_bank_payout_is_stuck_at_the_bank_step():
    with override_settings(**H3_SETTINGS):
        authorise_auto_stripe(True)
        s, payout, _account, _capture = build_stripe_payout(prefix="pd-failed")
        gateway = FakeConnect(reference_prefix="f", balance_available=10_000_000)
        gateway.payout_status = "failed"
        for _ in range(2):
            execute_payout(payout.pk, gateway=gateway)
        response = _page(s, payout)
    payout.refresh_from_db()
    assert payout.status != Payout.Status.PAID
    states = [step for step in response.context["progress"] if "Bank" in str(step)]
    assert states and "stuck" in str(states[0])
    assert response.context["next"] is None
