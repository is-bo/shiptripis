"""A2: payouts deferred on a hold or pending refund wake and release once clear."""

from datetime import timedelta
from unittest.mock import patch

import pytest
from django.test import Client
from django.utils import timezone

from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.deals.tests.phase4_factories import (
    Phase4Scenario,
    confirm_delivery,
    confirm_pickup,
    enable_mock_rail,
    past_protection,
    record_recipient,
    release_delivery_code,
)
from apps.finance.jobs import (
    HOLD_OR_REFUND_DEFER_DELAY,
    JobDeferred,
    handle_payout_release_check,
    handle_protection_expiry,
    run_due_jobs,
)
from apps.finance.models import (
    FinanceHold,
    PaymentAttempt,
    PaymentOrder,
    Payout,
    ScheduledJob,
)
from apps.finance.payout_domain import (
    active_holds,
    clear_hold,
)
from apps.finance.payout_provider_events import _open_source_hold
from apps.finance.services import _settle_refund_with_provider
from apps.finance.tests.factories import (
    build_scenario,
    deliver_stripe_dispute,
    pay_boost,
    pay_order_with_mock,
    reconcile_test_capture,
)
from apps.finance.tests.test_phase8fh4_manual import configured_h4  # noqa: F401

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]


def _deliver_past_protection(world):
    phase4 = Phase4Scenario(base=world)
    record_recipient(phase4)
    confirm_pickup(phase4)
    release_delivery_code(phase4)
    confirm_delivery(phase4)
    past_protection(phase4)


def _due_non_refund_jobs():
    ScheduledJob.objects.filter(status="pending").exclude(
        kind="refund_reconcile"
    ).update(run_at=timezone.now() - timedelta(seconds=5))
    ScheduledJob.objects.filter(kind="refund_reconcile").update(
        run_at=timezone.now() + timedelta(hours=1)
    )


def _create_pending_refund_on(order):
    extra = PaymentAttempt.objects.create(
        order=order,
        provider="stripe",
        provider_mode="test",
        amount_eur_cents=100,
        payment_currency="EUR",
        provider_amount_minor=100,
        provider_amount_exponent=2,
        idempotency_key=f"a2-extra-{order.pk}",
        status="checkout_pending",
    )
    reconcile_test_capture(extra)
    return extra.refunds.get()


def test_handlers_defer_for_hold_and_refund_only():
    enable_mock_rail()
    world = build_scenario(prefix="a2-defer")
    deal = world.accept()
    payout = Payout.objects.get(deal=deal)

    for result, expected_code in (
        ("finance_hold_active", "finance_hold_active"),
        ("financial_state_refund_in_flight", "financial_state_refund_in_flight"),
    ):
        with patch(
            "apps.finance.payout_release.evaluate_payout_release", return_value=result
        ):
            with pytest.raises(JobDeferred) as prot_exc:
                handle_protection_expiry({"deal_id": deal.pk})
            with pytest.raises(JobDeferred) as check_exc:
                handle_payout_release_check({"payout_id": payout.pk})
        assert prot_exc.value.code == expected_code
        assert prot_exc.value.delay == HOLD_OR_REFUND_DEFER_DELAY
        assert check_exc.value.code == expected_code
        assert check_exc.value.delay == HOLD_OR_REFUND_DEFER_DELAY

    for other in (
        "financial_state_balance_order_missing",
        "financial_state_balance_outstanding",
        "financial_state_balance_refunded",
    ):
        with patch(
            "apps.finance.payout_release.evaluate_payout_release", return_value=other
        ):
            assert handle_protection_expiry({"deal_id": deal.pk}) == other
            assert handle_payout_release_check({"payout_id": payout.pk}) == other


@pytest.mark.parametrize("target", ["boost", "balance"])
def test_payout_releases_after_pending_refund_finishes(target):
    enable_mock_rail()
    world = build_scenario(prefix=f"a2-refund-{target}")
    if target == "boost":
        pay_boost(world.delivery_request.pk, world.sender.pk, 500)
        deal = world.accept()
        order = PaymentOrder.objects.get(purpose="boost")
    else:
        deal = world.accept_with_balance_due()
        pay_order_with_mock(Client(), world.balance_order())
        order = world.balance_order()
    _deliver_past_protection(world)
    refund = _create_pending_refund_on(order)
    payout = Payout.objects.get(deal=deal)

    _due_non_refund_jobs()
    run_due_jobs(limit=200)
    jobs = {
        row.kind: row
        for row in ScheduledJob.objects.filter(
            kind__in=("protection_expiry", "payout_release_check")
        )
    }
    assert jobs["protection_expiry"].status == ScheduledJob.Status.PENDING
    assert jobs["payout_release_check"].status == ScheduledJob.Status.PENDING
    assert jobs["protection_expiry"].run_at > timezone.now() + timedelta(minutes=50)
    payout.refresh_from_db()
    assert payout.status == "not_eligible"

    _settle_refund_with_provider(refund_id=refund.pk)
    refund.refresh_from_db()
    assert refund.status == "succeeded"

    run_due_jobs(limit=200, at=timezone.now() + timedelta(hours=2))
    payout.refresh_from_db()
    assert payout.status != "not_eligible"


def test_won_dispute_webhook_wakes_covered_payout_and_respects_other_holds():
    enable_mock_rail()
    world = build_scenario(prefix="a2-dispute")
    pay_boost(world.delivery_request.pk, world.sender.pk, 500)
    capture = PaymentAttempt.objects.get(order__purpose="boost", status="succeeded")
    PaymentAttempt.objects.filter(pk=capture.pk).update(provider_charge_id="ch_a2_win")
    capture.refresh_from_db()
    # The bank's dispute comes after the acceptance: held money funds no deal.
    payout = Payout.objects.get(deal=world.accept())
    hold = _open_source_hold(
        capture,
        kind="provider_dispute",
        reason="charge_dispute_open",
        reference="stripe_dispute:dp_a2_win",
        amount=625,
    )
    assign_admin_roles(world.admin, (AdminRole.FINANCE,))
    other_hold = FinanceHold.objects.create(
        payout=payout,
        opened_by=world.admin,
        kind="compliance",
        reason_code="second_review",
        source_reference="a2-second",
    )
    _deliver_past_protection(world)
    _due_non_refund_jobs()
    run_due_jobs(limit=200)

    prot_job = ScheduledJob.objects.get(key=f"protection_expiry:{payout.deal_id}")
    check_job = ScheduledJob.objects.get(key=f"payout_release_check:{payout.pk}")
    assert prot_job.status == ScheduledJob.Status.PENDING
    assert check_job.status == ScheduledJob.Status.PENDING
    assert prot_job.run_at > timezone.now() + timedelta(minutes=50)

    # Winning the dispute clears only its own hold; the second hold still blocks.
    deliver_stripe_dispute(
        Client(), capture, "dp_a2_win", "won", "charge.dispute.closed"
    )
    hold.refresh_from_db()
    assert hold.cleared_at is not None
    assert active_holds(payout).filter(pk=other_hold.pk).exists()
    run_due_jobs(limit=200)
    prot_job.refresh_from_db()
    payout.refresh_from_db()
    assert payout.status == "not_eligible"
    assert prot_job.run_at > timezone.now() + timedelta(minutes=50)

    # Clearing the remaining hold wakes both pending jobs immediately (no time jump).
    clear_hold(
        actor=world.admin,
        payout_id=payout.pk,
        hold_id=other_hold.pk,
        expected_generation=other_hold.generation,
        reason="Reviewed and cleared.",
    )
    prot_job.refresh_from_db()
    check_job.refresh_from_db()
    assert prot_job.run_at <= timezone.now()
    assert check_job.run_at <= timezone.now()

    run_due_jobs(limit=200)
    payout.refresh_from_db()
    assert payout.status != "not_eligible"
