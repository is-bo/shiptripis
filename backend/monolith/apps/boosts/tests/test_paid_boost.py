"""Incremental payment, stale checkout and financial race coverage."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.db import connections
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.boosts.models import BoostIntentEvent
from apps.boosts.services import boost_state, set_boost_intent
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.cancellation import cancel_funded_deal
from apps.finance import ledger
from apps.finance.jobs import EXPIRED_REQUEST_CHOICE_WINDOW, handle_deposit_expiry_refund
from apps.finance.models import (
    HELD_PAYMENT,
    LedgerAccount,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
)
from apps.finance.payout_execution import plan_source_slices
from apps.finance.payout_snapshots import applied_sources
from apps.finance.services import (
    RefundAppliedToDeal,
    reconcile_attempt,
    request_refund,
)
from apps.finance.settlement import assert_deal_reconciles
from apps.finance.tests.factories import (
    boost_order,
    build_scenario,
    enable_test_chargily,
    pay_boost,
    pay_posting_in_full,
    pending_test_capture,
    reconcile_test_capture,
    refund_posting_share,
)
from apps.parcels.models import DeliveryRequest
from apps.parcels.services import cancel_delivery_request, update_delivery_request

from .test_j2_boost import client_for, set_boost_commission

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class PrepaidBoostTests(TestCase):
    def setUp(self):
        self.world = build_scenario(prefix="paid-boost")
        self.request = self.world.delivery_request
        self.sender = self.world.sender
        self.args = (self.request.pk, self.sender.pk)

    def state(self):
        self.request.refresh_from_db()
        return boost_state(delivery_request=self.request, viewer_id=self.sender.pk)

    def test_increase_bills_the_difference_in_rounded_fees_without_repricing(self):
        pay_boost(*self.args, 501)
        set_boost_commission(9000)
        state = set_boost_intent(
            delivery_request_id=self.request.pk, actor_id=self.sender.pk, amount_eur_cents=502,
        )
        pending = state["pending_payment"]
        assert pending["increase_eur_cents"] == pending["amount_eur_cents"] == 1
        assert pending["platform_fee_eur_cents"] == 0
        assert state["boost_eur_cents"] == 501
        assert state["policy"]["boost_commission_rate_bps"] == 2500
        order = boost_order(*self.args, 502)
        assert str(order.public_reference) == pending["public_reference"]
        attempt = pending_test_capture(order, provider="stripe")
        reconcile_attempt(attempt_id=attempt.pk, outcome="failed")
        assert self.state()["boost_eur_cents"] == 501
        assert self.state()["pending_payment"] == pending
        # A new target replaces only the outstanding order.
        pay_boost(*self.args, 1111)
        assert reconcile_test_capture(attempt) == "unapplied_payment_refunded"
        assert attempt.refunds.get().amount_eur_cents == 1
        deal = self.world.accept()
        balance = self.world.balance_order()
        assert balance.credited_eur_cents == 2500 + 1111 + 278
        assert not balance.outstanding_eur_cents
        assert deal.terms.boost_platform_fee_minor == 278
        payout = Payout.objects.get(deal=deal)
        slices = plan_source_slices(
            payout, balance_order=balance, locked_sources=applied_sources(balance),
        )
        assert sum(part.amount_eur_cents for part in slices) == 3111
        assert {part.purpose for part in slices} == {"posting_deposit", "boost"}
        assert len(applied_sources(balance)) == 3
        assert ledger.account_balance(LedgerAccount.SENDER_DEPOSIT) == -1
        assert assert_deal_reconciles(deal.pk)["net"] == 0

    def test_failure_processing_and_wrong_amount_never_signal_or_rank(self):
        order = boost_order(*self.args, 500)
        self.world.propose()
        attempt = pending_test_capture(order, provider="stripe")
        with patch("apps.boosts.services._signal_open_offer_economics") as signal:
            reconcile_attempt(attempt_id=attempt.pk, outcome="processing")
            assert not self.state()["ranking_boost_active"]
            assert reconcile_attempt(
                attempt_id=attempt.pk, outcome="succeeded",
                provider_currency="EUR", provider_amount_minor=624,
            ) == "amount_mismatch"
            assert PaymentAttempt.objects.filter(HELD_PAYMENT, pk=attempt.pk).exists()
            assert not self.state()["ranking_boost_active"]
            signal.assert_not_called()
            assert reconcile_test_capture(attempt) == "applied"
            reconcile_test_capture(attempt)
            signal.assert_called_once()
        assert self.state()["boost_eur_cents"] == 500
        assert self.state()["ranking_boost_active"]

    def test_unmatched_auto_refund_returns_every_capture_once_and_closes_pending(self):
        pay_boost(*self.args, 500)
        pay_boost(*self.args, 1000)
        pending = boost_order(*self.args, 1200)
        attempt = pending_test_capture(pending, provider="stripe")
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            deadline_at=timezone.now() - EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(minutes=1),
        )
        with self.captureOnCommitCallbacks(execute=True):
            for _ in range(2):
                handle_deposit_expiry_refund({"delivery_request_id": self.request.pk})
            assert reconcile_test_capture(attempt) == "unapplied_payment_refunded"
            reconcile_test_capture(attempt)
        assert not self.state()["ranking_boost_active"]
        assert self.request.status == "expired"
        assert pending.attempts.get().is_unapplied
        assert PaymentRefund.objects.filter(reason="deposit_expiry").count() == 3
        assert attempt.refunds.get().amount_eur_cents == 250
        assert ledger.account_balance(LedgerAccount.PROVIDER_CLEARING) == 0
        assert ledger.account_balance(LedgerAccount.SENDER_DEPOSIT) == 0

    def test_extension_carries_only_the_paid_amount_at_no_cost(self):
        pay_boost(*self.args, 500)
        order = boost_order(*self.args, 1500)
        attempt = pending_test_capture(order, provider="stripe")
        at = timezone.now()
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            deadline_at=at - timedelta(minutes=1),
        )
        new_deadline = at + timedelta(days=2)
        update_delivery_request(
            request_id=self.request.pk, actor_id=self.sender.pk, changes={"deadline_at": new_deadline},
        )
        assert self.state()["ranking_boost_expires_at"] == new_deadline
        assert self.request.boost_eur_cents == 500
        assert self.state()["pending_payment"] is None
        assert PaymentOrder.objects.filter(purpose="boost").count() == 2
        assert not PaymentRefund.objects.exists()
        assert reconcile_test_capture(attempt) == "unapplied_payment_refunded"
        assert self.state()["boost_eur_cents"] == 500

    def test_independent_staff_refund_cannot_strip_paid_reward(self):
        pay_boost(*self.args, 500)
        order = PaymentOrder.objects.get(purpose="boost")
        with self.assertRaises(RefundAppliedToDeal):
            request_refund(
                order_id=order.pk, attempt_id=order.attempts.get().pk, amount_eur_cents=1,
                requested_by_id=self.world.admin.pk, reason="admin", standalone=True,
                idempotency_key=uuid4(),
            )
        assert not PaymentRefund.objects.exists()
        assert self.state()["boost_eur_cents"] == 500

    def test_refund_quote_uses_captured_dinars_less_amounts_already_promised(self):
        enable_test_chargily()
        world = build_scenario(prefix="dzd-quote", open_request=False)
        request = world.delivery_request
        posting = pay_posting_in_full(request, provider="chargily", rate=261234567)
        pay_boost(request.pk, world.sender.pk, 503)
        pay_boost(request.pk, world.sender.pk, 818)
        refund = refund_posting_share(request, shortfall=101)
        assert refund.status == "pending"
        price = client_for(world.sender).get(reverse("parcels-pricing", args=[request.pk])).data
        quote = price["payment"]
        assert quote["refundable_currency"] == "DZD"
        assert quote["refundable_eur_cents"] == posting.amount_eur_cents + 818 + 205 - 101
        cancel_delivery_request(request_id=request.pk, actor_id=world.sender.pk)
        refunds = list(PaymentRefund.objects.exclude(pk=refund.pk))
        assert len(refunds) == 3
        assert quote["refundable_amount_minor"] == sum(r.provider_amount_minor for r in refunds)

    def test_traveler_cancellation_unwinds_every_credit(self):
        pay_boost(*self.args, 500)
        pay_boost(*self.args, 1200)
        deal = self.world.accept()
        with self.captureOnCommitCallbacks(execute=True):
            quote = cancel_funded_deal(deal_id=deal.pk, actor_id=self.world.traveler.pk)
        assert quote.sender_refund_eur_cents == 4000
        assert PaymentRefund.objects.filter(status="succeeded").count() == 3
        assert self.world.balance_order().credited_eur_cents == 0
        assert ledger.account_balance(LedgerAccount.SENDER_DEPOSIT) == 0
        assert ledger.account_balance(LedgerAccount.PROVIDER_CLEARING) == 0
        assert assert_deal_reconciles(deal.pk)["net"] == 0


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("action", ["accept", "cancel", "duplicate"])
def test_confirmation_races(action):
    seed_business_settings()
    with patch("apps.core.redis_bus.publish_after_commit"):
        world = build_scenario(prefix="boost-race")
        world.propose()
        request = world.delivery_request
        order = boost_order(request.pk, world.sender.pk, 500)
        attempt = pending_test_capture(order, provider="stripe")
        gate = Barrier(2)

        def run(job):
            try:
                gate.wait(timeout=10)
                return job()
            finally:
                connections.close_all()

        def confirm():
            return reconcile_test_capture(attempt)

        def cancel():
            cancel_delivery_request(request_id=request.pk, actor_id=world.sender.pk)

        with ThreadPoolExecutor(max_workers=2) as workers:
            other = {"accept": world.accept, "cancel": cancel, "duplicate": confirm}[action]
            result, deal = list(workers.map(run, (confirm, other)))
        request.refresh_from_db()
        assert BoostIntentEvent.objects.filter(reason="sender_set").count() <= 1
        if action == "cancel":
            assert request.status == "cancelled"
            assert attempt.refunds.get().amount_eur_cents == 625
            assert not request.boost_eur_cents
        elif action == "duplicate":
            assert request.boost_eur_cents == 500
            assert BoostIntentEvent.objects.filter(reason="sender_set").count() == 1
            assert not attempt.refunds.exists()
        else:
            assert deal.funded_at and not world.balance_order().outstanding_eur_cents
            if result == "applied":
                assert deal.terms.boost_amount_minor == 500
                assert not attempt.refunds.exists()
            else:
                assert result == "unapplied_payment_refunded"
                assert deal.terms.boost_amount_minor == 0
                assert attempt.refunds.get().amount_eur_cents == 625
