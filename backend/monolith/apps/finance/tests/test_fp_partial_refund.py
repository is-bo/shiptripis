"""A posting payment partly refunded by staff is credited or returned in full (FP).

The fixed price is paid before posting. If staff refund part of it before a
traveler accepts, acceptance credits only what is left and the sender pays the
difference; every way the request ends without a delivery returns the rest,
once, and never more than was paid.
"""

from datetime import timedelta
from uuid import uuid4

import pytest
from django.utils import timezone

from apps.admin_helper.tests.world import make_staff
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.staff_actions import request_refund
from apps.deals.services import release_pending_deal_reservation
from apps.finance.jobs import EXPIRED_REQUEST_CHOICE_WINDOW, handle_deposit_expiry_refund
from apps.finance.models import PaymentRefund
from apps.parcels.models import DeliveryRequest
from apps.parcels.services import cancel_delivery_request

from .factories import enable_test_chargily, pay_order_with_mock, pending_test_capture, posting_order_for, reconcile_test_capture
from .test_fp_posting_payment import PostingPaymentTestCase

pytestmark = pytest.mark.usefixtures("simulated_stripe")

STAFF_REFUND = 200


class PartialRefundTests(PostingPaymentTestCase):
    prefix = "partial-posting"

    def setUp(self):
        super().setUp()
        self.staff = make_staff("posting-refund@example.test", AdminRole.FINANCE)

    def refund(self, capture, amount):
        return request_refund(
            actor=self.staff, attempt_id=capture.pk, amount_eur_cents=amount, reason="admin",
            idempotency_key=uuid4(),
        )

    def _partly_refunded(self):
        posting = posting_order_for(self.scenario.delivery_request)
        capture = pay_order_with_mock(self.client, posting)
        self.scenario.delivery_request.refresh_from_db()
        with self.captureOnCommitCallbacks(execute=True):
            refund = self.refund(capture, STAFF_REFUND)
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        posting.refresh_from_db()
        return posting

    def test_acceptance_credits_only_what_is_left_and_the_sender_pays_the_rest(self):
        posting = self._partly_refunded()
        left = posting.paid_eur_cents - STAFF_REFUND
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        assert order.credit_source_id == posting.pk
        assert order.credited_eur_cents == left
        assert order.outstanding_eur_cents == deal.terms.sender_total_minor - left == STAFF_REFUND
        pay_order_with_mock(self.client, order)
        deal.refresh_from_db()
        assert deal.funded_at
        assert handle_deposit_expiry_refund({"delivery_request_id": posting.delivery_request_id}) == "request_matched"
        assert posting.refunds.get().amount_eur_cents == STAFF_REFUND

    def test_the_automatic_refund_returns_the_rest_once(self):
        posting = self._partly_refunded()
        DeliveryRequest.objects.filter(pk=posting.delivery_request_id).update(
            ready_window_start=timezone.now() - EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(hours=3),
            ready_window_end=timezone.now() - EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(hours=2),
            deadline_at=timezone.now() - EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(minutes=1),
        )
        with self.captureOnCommitCallbacks(execute=True):
            for _ in range(2):
                handle_deposit_expiry_refund({"delivery_request_id": posting.delivery_request_id})
        posting.refresh_from_db()
        assert posting.refunded_eur_cents == posting.paid_eur_cents
        assert posting.refunds.get(reason="deposit_expiry").amount_eur_cents == (
            posting.paid_eur_cents - STAFF_REFUND
        )

    def test_cancel_after_a_lapsed_match_returns_the_rest(self):
        posting = self._partly_refunded()
        deal = self.scenario.accept()
        assert self.scenario.balance_order().credited_eur_cents == posting.paid_eur_cents - STAFF_REFUND
        release_pending_deal_reservation(deal_id=deal.pk, reason="payment_grace_expired")
        with self.captureOnCommitCallbacks(execute=True):
            cancel_delivery_request(request_id=posting.delivery_request_id, actor_id=self.scenario.sender.pk)
        posting.refresh_from_db()
        assert posting.refunded_eur_cents == posting.paid_eur_cents
        assert posting.refunds.get(reason="sender_cancelled").amount_eur_cents == (
            posting.paid_eur_cents - STAFF_REFUND
        )

    def test_a_pending_dinar_refund_is_reserved_before_cancel_refunds_the_rest(self):
        enable_test_chargily()
        posting = posting_order_for(self.scenario.delivery_request)
        capture = pending_test_capture(posting, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        # Chargily refunds wait in the manual queue: this one stays pending.
        assert self.refund(capture, STAFF_REFUND).status == PaymentRefund.Status.PENDING
        cancel_delivery_request(request_id=posting.delivery_request_id, actor_id=self.scenario.sender.pk)
        posting.refresh_from_db()
        assert posting.refunds.get(reason="sender_cancelled").amount_eur_cents == (
            posting.paid_eur_cents - STAFF_REFUND
        )
        assert sum(r.provider_amount_minor for r in capture.refunds.all()) == capture.provider_amount_minor

    def test_a_pending_dinar_refund_reduces_what_acceptance_can_credit(self):
        from apps.finance.models import TravelerPayoutMethod
        from apps.finance.payout_profiles import set_preference

        enable_test_chargily()
        posting = posting_order_for(self.scenario.delivery_request)
        capture = pending_test_capture(posting, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        posting.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        self.refund(capture, STAFF_REFUND)
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision)
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        assert order.credited_eur_cents == posting.paid_eur_cents - STAFF_REFUND
        rest = pending_test_capture(order, provider="chargily", rate=capture.fx_rate_micros)
        assert reconcile_test_capture(rest) == "applied"
        deal.refresh_from_db()
        assert deal.funded_at
        assert posting.refunds.get().amount_eur_cents == STAFF_REFUND
