"""Finance releases a card chargeback's hold only once that chargeback is closed.

Every dispute here arrives through the real platform webhook. The hold the
webhook opens sits on the card capture, not on the payout, so these tests also
prove the payout page and `clear_hold` reach it through `active_holds`.
"""

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.test import Client
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.models import FinanceHold, PaymentAttempt, PaymentOrder
from apps.finance.payout_domain import active_holds, clear_hold
from .factories import deliver_stripe_dispute, refundable_deposit
from .test_phase8fh41_console import console_staticfiles  # noqa: F401
from .test_phase8fh4_manual import build_manual, configured_h4  # noqa: F401

REASON = "Chargeback closed; the parcel was delivered, Wassla carries the loss."


def card_deposit(s):
    """A card deposit credited into the Deal's balance, as a sender pays one."""

    balance = s.balance_order()
    deposit = PaymentOrder.objects.create(
        owner_id=s.sender.pk,
        purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        amount_eur_cents=500,
        paid_eur_cents=500,
        status=PaymentOrder.Status.PAID,
        delivery_request_id=s.delivery_request.pk,
        paid_at=timezone.now(),
    )
    PaymentOrder.objects.filter(pk=balance.pk).update(
        credit_source=deposit,
        credited_eur_cents=500,
        amount_eur_cents=balance.amount_eur_cents + 500,
    )
    return PaymentAttempt.objects.create(
        order=deposit,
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
    s, payout, _ = build_manual(prefix=f"a4-{outcome}")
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
    s, payout, _ = build_manual(prefix="a4-two")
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
    s, payout, _ = build_manual(prefix="a4-console")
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
