"""A posting deposit is entirely credited or returned, including partial staff refunds."""

from datetime import timedelta
from uuid import uuid4

import pytest
from django.utils import timezone

from apps.admin_helper.tests.world import make_staff
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.staff_actions import request_refund
from apps.deals.services import release_pending_deal_reservation
from apps.finance.jobs import handle_deposit_expiry_refund
from apps.finance.models import PaymentRefund
from apps.finance.serializers import deposit_credit_payload
from apps.finance.services import ensure_posting_deposit_order
from apps.parcels.models import DeliveryRequest
from apps.parcels.services import cancel_delivery_request

from .factories import enable_test_chargily, pay_order_with_mock
from .test_p_series_cross_currency_deposit import CrossCurrencyCase

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class PartialDepositTests(CrossCurrencyCase):
    prefix = "partial-deposit"

    def setUp(self):
        super().setUp()
        enable_test_chargily()
        self.staff = make_staff("deposit-refund@example.test", AdminRole.FINANCE)

    def refund(self, capture, amount):
        return request_refund(
            actor=self.staff, attempt_id=capture.pk, amount_eur_cents=amount, reason="admin",
            idempotency_key=uuid4(),
        )

    def _partly_refunded_deposit(self):
        deposit = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request, chosen_amount_eur_cents=500,
        )
        capture = pay_order_with_mock(self.client, deposit)
        self.scenario.delivery_request.refresh_from_db()
        with self.captureOnCommitCallbacks(execute=True):
            refund = self.refund(capture, 200)
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        return deposit

    def test_match_credits_only_the_remaining_deposit(self):
        deposit = self._partly_refunded_deposit()
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        assert order.credit_source_id == deposit.pk
        assert order.credited_eur_cents == 300
        assert order.outstanding_eur_cents == deal.terms.sender_total_minor - 300
        pay_order_with_mock(self.client, order)
        deal.refresh_from_db()
        assert deal.funded_at
        assert handle_deposit_expiry_refund({"delivery_request_id": deposit.delivery_request_id}) == "request_matched"
        assert deposit.refunds.get().amount_eur_cents == 200

    def test_expiry_returns_the_remainder_once(self):
        deposit = self._partly_refunded_deposit()
        DeliveryRequest.objects.filter(pk=deposit.delivery_request_id).update(
            deadline_at=timezone.now() - timedelta(minutes=1),
        )
        with self.captureOnCommitCallbacks(execute=True):
            for _ in range(2):
                handle_deposit_expiry_refund({"delivery_request_id": deposit.delivery_request_id})
        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents == 500
        assert deposit.refunds.get(reason="deposit_expiry").amount_eur_cents == 300

    def test_cancel_after_lapsed_match_returns_the_remainder(self):
        deposit = self._partly_refunded_deposit()
        deal = self.scenario.accept()
        assert self.scenario.balance_order().credited_eur_cents == 300
        release_pending_deal_reservation(deal_id=deal.pk, reason="payment_grace_expired")
        with self.captureOnCommitCallbacks(execute=True):
            cancel_delivery_request(request_id=deposit.delivery_request_id, actor_id=self.scenario.sender.pk)
        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents == 500
        assert deposit.refunds.get(reason="sender_cancelled").amount_eur_cents == 300

    def test_cancel_before_match_refunds_only_the_unreserved_remainder(self):
        deposit, capture = self.pay_chargily_deposit(amount=500)
        self.refund(capture, 200)
        cancel_delivery_request(request_id=deposit.delivery_request_id, actor_id=self.scenario.sender.pk)
        assert deposit.refunds.get(reason="sender_cancelled").amount_eur_cents == 300
        assert sum(r.provider_amount_minor for r in capture.refunds.all()) == capture.provider_amount_minor

    def test_pending_refund_reduces_the_amount_available_to_credit(self):
        deposit, capture = self.pay_chargily_deposit(amount=500)
        self.refund(capture, 200)
        self.scenario.accept(reward_eur_cents=3200)
        order = self.scenario.balance_order()
        assert order.credited_eur_cents == 300
        pay_order_with_mock(self.client, order)
        assert deposit.refunds.get().amount_eur_cents == 200
        assert order.deal.funded_at

    def test_pending_refund_is_reserved_before_fee_credit_and_unused_return(self):
        deposit, capture = self.pay_chargily_deposit(amount=1000)
        assert self.refund(capture, 100).status == PaymentRefund.Status.PENDING
        deal = self.scenario.accept(reward_eur_cents=3200)
        order = self.scenario.balance_order()
        assert order.credited_eur_cents == 800
        assert deposit_credit_payload(order)["deposit_unused_eur_cents"] == 100
        pay_order_with_mock(self.client, order)
        deal.refresh_from_db()
        assert deal.funded_at
        assert deposit.refunds.get(reason="deposit_unused").amount_eur_cents == 100
        assert deposit_credit_payload(order)["deposit_unused_eur_cents"] == 0

    def test_fee_only_deposit_with_zero_fee_returns_the_full_remainder(self):
        settings = self.scenario.policy.settings_version
        type(settings).objects.filter(pk=settings.pk).update(commission_rate_bps=0)
        deposit, capture = self.pay_chargily_deposit(amount=500)
        self.refund(capture, 200)
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        assert deal.terms.platform_total_minor == order.credited_eur_cents == 0
        pay_order_with_mock(self.client, order)
        deal.refresh_from_db()
        assert deal.funded_at
        assert deposit.refunds.get(reason="deposit_unused").amount_eur_cents == 300
