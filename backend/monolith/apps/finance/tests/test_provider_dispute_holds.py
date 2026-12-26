"""Finance releases a card chargeback's hold only once that chargeback is closed.

Every dispute here arrives through the real platform webhook. The hold the
webhook opens sits on the card capture, not on the payout, so these tests also
prove the payout page and `clear_hold` reach it through `active_holds`.
"""

from datetime import timedelta

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.deals.models import Deal
from apps.finance.models import FinanceHold, PaymentAttempt, PaymentOrder, PaymentRefund, Payout
from apps.finance.payout_domain import active_holds, clear_hold
from apps.finance.payout_release import evaluate_payout_release
from apps.finance.services import FundingRefused, RefundNotPermitted, settle_refund_manually
from apps.parcels.services import cancel_delivery_request
from .factories import (
    build_scenario,
    deliver_stripe_dispute,
    enable_test_chargily,
    pending_test_capture,
    posting_order_for,
    reconcile_test_capture,
    refundable_deposit,
    visible_page_text,
)
from .test_fp_payout_paths import _reviewed_dzd_traveler
from .test_phase8fh41_console import console_staticfiles  # noqa: F401
from .test_phase8fh4_manual import configured_h4  # noqa: F401

REASON = "Chargeback closed; the parcel was delivered, Wassla carries the loss."


def dispute_world(prefix):
    """A delivered manual DZD Deal with a payout and a finance admin."""

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(
            prefix=prefix, reward_eur_cents=6000, open_request=False
        )
    enable_test_chargily()
    posting = posting_order_for(scenario.delivery_request)
    capture = pending_test_capture(posting, provider="chargily")
    assert reconcile_test_capture(capture) == "applied"
    scenario.delivery_request.refresh_from_db()
    with override_settings(PAYOUT_PROFILES_ENABLED=True):
        _reviewed_dzd_traveler(scenario)
        deal = scenario.accept()
    payout = Payout.objects.get(deal=deal)
    now = timezone.now()
    Deal.objects.filter(pk=deal.pk).update(
        status="protection_window",
        pickup_confirmed_at=now - timedelta(hours=96),
        delivery_code_available_at=now - timedelta(hours=95),
        delivery_code_released_at=now - timedelta(hours=95),
        delivery_confirmed_at=now - timedelta(hours=72),
        funded_scheduled_arrival_floor_at=now - timedelta(hours=73),
        protection_ends_at=now - timedelta(hours=24),
    )
    evaluate_payout_release(deal_id=deal.pk)
    payout.refresh_from_db()
    return scenario, payout


def card_deposit(s):
    """A card capture credited into the Deal's balance, as a sender pays one."""

    posting = PaymentOrder.objects.get(
        delivery_request_id=s.deal.delivery_request_id,
        purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
    )
    return PaymentAttempt.objects.create(
        order=posting,
        provider="stripe",
        provider_mode="test",
        amount_eur_cents=500,
        payment_currency="EUR",
        provider_amount_minor=500,
        provider_payment_id=f"pi_{s.deal.pk}_deposit",
        provider_charge_id=f"ch_{s.deal.pk}_deposit",
        idempotency_key=f"{s.deal.pk}-deposit-capture",
        status=PaymentAttempt.Status.SUCCEEDED,
        succeeded_at=timezone.now(),
    )


def release(s, payout, hold, *, actor=None, reason=REASON):
    return clear_hold(
        actor=actor or s.admin,
        payout_id=payout.pk,
        hold_id=hold.pk,
        expected_generation=hold.generation,
        reason=reason,
    )


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("outcome", "event"),
    [
        ("lost", "charge.dispute.closed"),
        ("warning_closed", "charge.dispute.closed"),
        # Stripe may say "won" before `closed`; only `closed` clears it by itself.
        ("won", "charge.dispute.funds_reinstated"),
    ],
)
def test_finance_releases_a_closed_chargeback_hold_with_an_audited_reason(
    configured_h4, outcome, event  # noqa: F811
):
    s, payout = dispute_world(prefix=f"a4-{outcome}")
    capture = card_deposit(s)
    deliver_stripe_dispute(Client(), capture, "dp_a4", "needs_response", "charge.dispute.created")
    hold = FinanceHold.objects.get(kind="provider_dispute")
    assert hold.source_attempt_id == capture.pk and hold.payout_id is None
    assert active_holds(payout).filter(pk=hold.pk).exists()
    with pytest.raises(PermissionDenied, match="closed provider dispute"):
        release(s, payout, hold)

    deliver_stripe_dispute(Client(), capture, "dp_a4", outcome, event)
    hold.refresh_from_db()
    payout.refresh_from_db()
    assert hold.cleared_at is None
    before = (payout.status, payout.amount_eur_cents, payout.attempts.count())
    with pytest.raises(ValidationError, match="reason"):
        release(s, payout, hold, reason="   ")
    assign_admin_roles(s.outsider, ["support"])
    with pytest.raises(PermissionDenied, match="capability"):
        release(s, payout, hold, actor=s.outsider)
    assign_admin_roles(s.sender, ["finance"])
    with pytest.raises(PermissionDenied, match="your own account"):
        release(s, payout, hold, actor=s.sender)
    assert not AdminAuditLog.objects.filter(action="payout.hold_cleared").exists()

    release(s, payout, hold)
    hold.refresh_from_db()
    payout.refresh_from_db()
    assert hold.cleared_at and hold.cleared_by_id == s.admin.pk and hold.generation == 2
    assert not active_holds(payout).exists()
    # Releasing moves no money: the payout is exactly where it was.
    assert (payout.status, payout.amount_eur_cents, payout.attempts.count()) == before
    assert payout.events.filter(reason_code="hold_cleared", actor=s.admin).exists()
    log = AdminAuditLog.objects.get(action="payout.hold_cleared")
    assert (log.actor_id, log.target_id, log.reason) == (s.admin.pk, str(hold.pk), REASON)
    assert log.before == {"cleared_at": None, "generation": 1}
    assert log.after["generation"] == 2 and log.after["cleared_at"]


@pytest.mark.django_db
def test_only_the_closed_disputes_own_hold_on_this_payout_is_released(configured_h4):  # noqa: F811
    s, payout = dispute_world(prefix="a4-two")
    capture = card_deposit(s)
    elsewhere = refundable_deposit("a4-elsewhere")
    for attempt, dispute in ((capture, "dp_closed"), (capture, "dp_open"), (elsewhere, "dp_other")):
        deliver_stripe_dispute(
            Client(), attempt, dispute, "needs_response", "charge.dispute.created"
        )
    for attempt, dispute in ((capture, "dp_closed"), (elsewhere, "dp_other")):
        deliver_stripe_dispute(Client(), attempt, dispute, "lost", "charge.dispute.closed")
    closed, still_open, other = (
        FinanceHold.objects.get(source_reference=f"stripe_dispute:{dispute}")
        for dispute in ("dp_closed", "dp_open", "dp_other")
    )
    with pytest.raises(PermissionDenied, match="closed provider dispute"):
        release(s, payout, still_open)
    with pytest.raises(PermissionDenied, match="closed provider dispute"):
        release(s, payout, other)
    release(s, payout, closed)
    assert list(active_holds(payout)) == [still_open]
    assert FinanceHold.objects.get(pk=other.pk).cleared_at is None


@pytest.mark.django_db
def test_payout_page_offers_the_release_only_once_the_dispute_is_closed(configured_h4):  # noqa: F811
    s, payout = dispute_world(prefix="a4-console")
    capture = card_deposit(s)
    deliver_stripe_dispute(Client(), capture, "dp_page", "needs_response", "charge.dispute.created")
    hold = FinanceHold.objects.get(kind="provider_dispute")
    url = reverse("admin_console:payout-detail", args=(payout.pk,))
    offered = f'name="hold_id" value="{hold.pk}"'
    client = Client()
    staff_login(client, s.admin)
    page = client.get(url).content.decode()
    assert "charge_dispute_open" in page and offered not in page
    post = {"action": "clear_hold", "hold_id": hold.pk, "generation": 1, "reason": REASON}
    refused = client.post(url, post, follow=True).content.decode()
    assert "Releasing the hold was refused." in refused
    assert active_holds(payout).filter(pk=hold.pk).exists()

    deliver_stripe_dispute(Client(), capture, "dp_page", "lost", "charge.dispute.closed")
    page = client.get(url).content.decode()
    assert offered in page and 'name="reason" required' in page
    assign_admin_roles(s.sender, ["finance"])
    own = Client()
    staff_login(own, s.sender)
    assert offered not in own.get(url).content.decode()

    missing = client.post(url, {**post, "reason": ""}, follow=True).content.decode()
    assert "Enter the reason for releasing this hold." in missing
    released = client.post(url, post)
    assert released.status_code == 302
    assert not active_holds(payout).exists()
    assert AdminAuditLog.objects.get(action="payout.hold_cleared").reason == REASON


def paid_by_card(scenario):
    """The posting capture of an open request, named as Stripe names it."""

    capture = posting_order_for(scenario.delivery_request).attempts.get(status="succeeded")
    capture.provider_payment_id, capture.provider_charge_id = f"pi_{capture.pk}", f"ch_{capture.pk}"
    capture.save(update_fields=["provider_payment_id", "provider_charge_id"])
    return capture


@pytest.mark.django_db
@pytest.mark.usefixtures("simulated_stripe")
def test_a_disputed_payment_funds_no_delivery_until_the_dispute_is_won():
    s = build_scenario(prefix="disputed-funding")
    capture = paid_by_card(s)
    deliver_stripe_dispute(Client(), capture, "dp_f", "needs_response", "charge.dispute.created")
    with pytest.raises(FundingRefused):
        s.accept()
    deliver_stripe_dispute(Client(), capture, "dp_f", "won", "charge.dispute.closed")
    deal = s.accept()
    deal.refresh_from_db()
    assert deal.funded_at is not None


@pytest.mark.django_db
@pytest.mark.usefixtures("simulated_stripe")
def test_an_event_handled_after_the_win_opens_no_hold():
    s = build_scenario(prefix="late-dispute")
    capture = paid_by_card(s)
    deliver_stripe_dispute(Client(), capture, "dp_late", "won", "charge.dispute.closed")
    deliver_stripe_dispute(Client(), capture, "dp_late", "won", "charge.dispute.created")
    assert not FinanceHold.objects.exists()


@pytest.mark.django_db
@pytest.mark.usefixtures("simulated_stripe")
@pytest.mark.parametrize("outcome", ["needs_response", "lost"])
def test_money_the_bank_takes_back_is_not_refunded_by_hand(console_staticfiles, outcome):  # noqa: F811
    s = build_scenario(prefix=f"disputed-refund-{outcome}")
    capture = paid_by_card(s)
    deliver_stripe_dispute(Client(), capture, "dp_r", outcome, "charge.dispute.created")
    cancel_delivery_request(request_id=s.delivery_request.pk, actor_id=s.sender.pk)
    refund = PaymentRefund.objects.get()
    PaymentRefund.objects.filter(pk=refund.pk).update(
        status="pending", provider_status="rejected", requires_manual_action=True
    )
    settle = {
        "refund_id": refund.pk,
        "admin_actor_id": s.admin.pk,
        "settled_amount_minor": refund.provider_amount_minor,
        "settlement_reference": "SEPA-1",
    }
    from apps.finance.services import take_refund_by_hand

    with pytest.raises(RefundNotPermitted, match="pay them twice"):
        settle_refund_manually(**settle)
    with pytest.raises(RefundNotPermitted, match="pay them twice"):
        take_refund_by_hand(
            refund_id=refund.pk, admin_actor_id=s.admin.pk, reason="Bank transfer"
        )
    assign_admin_roles(s.admin, ["finance"])
    client = Client()
    staff_login(client, s.admin)
    url = reverse("admin_console:refund-detail", args=(refund.pk,))
    page = visible_page_text(client.get(url).content.decode())
    assert "Do not send this money" in page
    assert "Mark refund settled" not in page and "I will send it by hand" not in page

    deliver_stripe_dispute(Client(), capture, "dp_r", "won", "charge.dispute.closed")
    page = visible_page_text(client.get(url).content.decode())
    assert "Do not send this money" not in page and "I will send it by hand" in page
    take_refund_by_hand(
        refund_id=refund.pk, admin_actor_id=s.admin.pk, reason="Bank transfer"
    )
    page = visible_page_text(client.get(url).content.decode())
    assert "Mark refund settled" in page
    assert settle_refund_manually(**settle).status == "succeeded"
