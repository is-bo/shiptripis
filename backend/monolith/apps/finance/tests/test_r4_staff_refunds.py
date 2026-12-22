"""Standalone refunds cannot spend a deal's funding or exceed a capture (fixed price)."""

from uuid import uuid4

import pytest
from django.urls import reverse

from apps.admin_helper.tests.world import make_staff
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.staff_actions import request_refund
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.deals.services import release_pending_deal_reservation
from apps.finance.models import (
    LedgerTransaction,
    PaymentAttempt,
    PaymentRefund,
    ScheduledJob,
    TravelerPayoutMethod,
)
from apps.finance.payout_profiles import set_preference
from apps.finance.services import RefundAppliedToDeal, RefundNotPermitted
from .factories import (
    enable_test_chargily,
    pay_order_with_mock,
    pending_test_capture,
    posting_order_for,
    reconcile_test_capture,
    refundable_deposit,
)
from .test_fp_posting_payment import PostingPaymentTestCase

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class StaffRefundTests(PostingPaymentTestCase):
    prefix = "r4-funds"

    def setUp(self):
        super().setUp()
        enable_test_chargily()
        self.staff = make_staff("refund@example.test", AdminRole.FINANCE)
        staff_login(self.client, self.staff)

    def refund(self, capture, amount, key=None):
        return request_refund(
            actor=self.staff, attempt_id=capture.pk, amount_eur_cents=amount,
            reason="admin", idempotency_key=key or uuid4(),
        )

    def _posting_capture(self):
        posting = self._paid()
        return posting, posting.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)

    def _paid_in_dinars(self):
        """A dinar posting payment and a traveler paid in dinars (FP currency rule)."""

        posting = posting_order_for(self.scenario.delivery_request)
        capture = pending_test_capture(posting, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision
        )
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)
        posting.refresh_from_db()
        return posting, capture

    def test_a_staff_refund_before_acceptance_is_left_for_the_sender_to_pay(self):
        posting, capture = self._posting_capture()
        staff = self.refund(capture, 300)

        deal = self.scenario.accept()
        balance = self.scenario.balance_order()
        assert balance.credited_eur_cents == posting.paid_eur_cents - 300
        assert balance.outstanding_eur_cents == 300
        pay_order_with_mock(self.client, balance)
        deal.refresh_from_db()
        assert deal.funded_at
        # Funding never adds an automatic refund on top of the staff one.
        assert list(capture.refunds.all()) == [staff]

    def test_staff_apis_require_a_valid_request_id(self):
        capture = refundable_deposit("required", provider="chargily")
        data = {"amount_eur_cents": 100, "attempt_id": capture.pk, "reason": "admin"}
        for url in (
            reverse("admin-refund-request"),
            reverse("finance-admin-refund", args=[capture.order.public_reference]),
        ):
            assert self.client.post(url, data).status_code == 400
            for invalid in (None, "", "invalid", 1, True):
                result = self.client.post(url, {**data, "request_id": invalid}, content_type="application/json")
                assert result.status_code == 400, result.content
        assert not capture.refunds.exists()
        assert not AdminAuditLog.objects.filter(actor=self.staff, action="refund.requested").exists()

    def test_standalone_refund_never_invents_a_key(self):
        from apps.finance.services import request_refund as create_refund

        capture = refundable_deposit("no-key", provider="chargily")
        for extra in ({}, {"idempotency_key": ""}, {"idempotency_key": "invalid"}, {"idempotency_key": 10**31}):
            with pytest.raises(RefundNotPermitted, match="request ID"):
                create_refund(
                    order_id=capture.order_id, attempt_id=capture.pk, amount_eur_cents=100,
                    reason="admin", requested_by_id=self.staff.pk, standalone=True, **extra,
                )
        assert not capture.refunds.exists()

    def test_same_refund_through_both_apis_has_one_request_and_one_audit(self):
        capture = refundable_deposit("shared", provider="chargily")
        request_id = uuid4()
        data = {"amount_eur_cents": 100, "attempt_id": capture.pk, "reason": "admin"}
        first = self.client.post(reverse("admin-refund-request"), {**data, "request_id": str(request_id)})
        replay = self.client.post(
            reverse("finance-admin-refund", args=[capture.order.public_reference]),
            {**data, "request_id": request_id.hex.upper()},
        )
        assert first.status_code == replay.status_code == 201
        refund = capture.refunds.get()
        assert first.json()["id"] == replay.json()["refund"]["id"] == refund.pk
        audit = AdminAuditLog.objects.get(actor=self.staff, action="refund.requested")
        assert audit.target_id == str(refund.pk)
        assert audit.reason == "admin"
        assert audit.after["amount_eur_cents"] == 100

    def test_staff_apis_distinguish_new_requests_from_replays(self):
        capture = refundable_deposit("distinct", provider="chargily")
        for url in (
            reverse("admin-refund-request"),
            reverse("finance-admin-refund", args=[capture.order.public_reference]),
        ):
            data = {"amount_eur_cents": 100, "attempt_id": capture.pk, "reason": "admin"}
            before = capture.refunds.count()
            for _ in range(2):
                data["request_id"] = str(uuid4())
                assert self.client.post(url, data).status_code in (200, 201)
            data["request_id"] = str(uuid4())
            for _ in range(2):
                assert self.client.post(url, data).status_code in (200, 201)
            assert self.client.post(url, {**data, "amount_eur_cents": 99}).status_code == 409
            assert capture.refunds.count() == before + 3
        assert capture.refunds.filter(requested_by=self.staff, reason="admin").count() == 6
        assert AdminAuditLog.objects.filter(actor=self.staff, action="refund.requested").count() == 6

    def test_only_administrative_reasons_reach_standalone_refunds(self):
        capture = refundable_deposit("system", provider="chargily")
        for reason in set(PaymentRefund.Reason.values) - {"admin"}:
            with pytest.raises(RefundNotPermitted):
                request_refund(
                    actor=self.staff, attempt_id=capture.pk, amount_eur_cents=1,
                    reason=reason, idempotency_key=uuid4(),
                )
            for url in (
                reverse("admin-refund-request"),
                reverse("finance-admin-refund", args=[capture.order.public_reference]),
            ):
                response = self.client.post(url, {
                    "amount_eur_cents": 1, "attempt_id": capture.pk, "reason": reason, "request_id": uuid4(),
                })
                assert response.status_code == 400
        assert not capture.refunds.exists()
        assert not AdminAuditLog.objects.filter(action="refund.requested", actor=self.staff).exists()

    def test_staff_cannot_request_or_settle_their_own_refund(self):
        from apps.admin_panel.permissions import assign_admin_roles

        capture = refundable_deposit("own", provider="chargily")
        member = capture.order.owner
        member.is_staff = True
        member.save(update_fields=("is_staff",))
        assign_admin_roles(member, (AdminRole.FINANCE,))
        staff_login(self.client, member)
        response = self.client.post(
            reverse("admin-refund-request"),
            {"attempt_id": capture.pk, "amount_eur_cents": 100, "reason": "admin", "request_id": uuid4()},
        )
        assert response.status_code == 403
        assert not capture.refunds.exists()
        refund = self.refund(capture, 100)
        response = self.client.post(
            reverse("admin-refund-settle", args=[refund.pk]),
            {"settlement_reference": "bank", "settled_amount_minor": refund.provider_amount_minor},
        )
        assert response.status_code == 403
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.PENDING

    def test_funded_captures_refused_by_both_staff_apis(self):
        posting, posting_capture = self._posting_capture()
        boost = self._boost()
        boost_capture = pay_order_with_mock(self.client, boost)
        deal = self.scenario.accept()
        assert deal.funded_at
        counts = [PaymentRefund, ScheduledJob, LedgerTransaction, AdminAuditLog]
        before = [model.objects.count() for model in counts]
        for order, capture in ((posting, posting_capture), (boost, boost_capture)):
            for url in (
                reverse("finance-admin-refund", args=[order.public_reference]),
                reverse("admin-refund-request"),
            ):
                response = self.client.post(
                    url,
                    {
                        "attempt_id": capture.pk, "amount_eur_cents": 1,
                        "reason": "admin", "request_id": uuid4(),
                    },
                )
                assert response.status_code == 409, response.content
                assert response.json()["code"] == "refund_applied_to_deal"
        assert [model.objects.count() for model in counts] == before

    def test_extra_unapplied_capture_on_a_funded_delivery_remains_refundable(self):
        self._paid()
        boost = self._boost()
        pay_order_with_mock(self.client, boost)
        self.scenario.accept_with_balance_due(shortfall=300)
        order = self.scenario.balance_order()
        extra = pending_test_capture(order, provider="stripe")
        extra.status = extra.Status.SUCCEEDED
        extra.is_unapplied = True
        extra.save(update_fields=("status", "is_unapplied"))
        pay_order_with_mock(self.client, order)
        order.refresh_from_db()
        assert order.deal.funded_at
        assert self.refund(extra, 100).attempt_id == extra.pk

    def test_a_posting_payment_credited_at_acceptance_is_not_refundable(self):
        _, capture = self._posting_capture()
        deal = self.scenario.accept()
        assert deal.funded_at
        with pytest.raises(RefundAppliedToDeal):
            self.refund(capture, 1)
        assert not capture.refunds.exists()

    def test_full_credit_protected_until_the_reservation_lapses(self):
        posting, capture = self._posting_capture()
        partial = self.refund(capture, 300)
        deal = self.scenario.accept()
        assert deal.funded_at is None
        remaining = posting.paid_eur_cents - partial.amount_eur_cents
        with pytest.raises(RefundAppliedToDeal):
            self.refund(capture, remaining)
        assert capture.refunds.count() == 1
        release_pending_deal_reservation(deal_id=deal.pk, reason="payment_grace_expired")
        assert self.refund(capture, remaining).amount_eur_cents == remaining

    def test_failed_refund_retry_audits_the_transition_once(self):
        capture = refundable_deposit("failed-retry", provider="chargily")
        request_id = uuid4()
        refund = self.refund(capture, 100, request_id)
        refund.status = PaymentRefund.Status.FAILED
        refund.save(update_fields=["status"])

        for _ in range(2):
            retried = self.refund(capture, 100, request_id)
            assert retried.pk == refund.pk
            assert retried.status == PaymentRefund.Status.PENDING
        assert capture.refunds.count() == 1
        audit = AdminAuditLog.objects.filter(
            actor=self.staff, action="refund.requested", target_id=str(refund.pk),
        )
        assert audit.count() == 2
        assert audit.get(before__status="failed").after["status"] == "pending"

    def test_failed_retry_cannot_use_the_credit(self):
        posting, capture = self._paid_in_dinars()
        request_id = uuid4()
        failed = PaymentRefund.objects.create(
            order=capture.order, attempt=capture, provider=capture.provider,
            provider_mode=capture.provider_mode, amount_eur_cents=posting.paid_eur_cents,
            provider_amount_minor=capture.provider_amount_minor, reason="admin",
            requested_by=self.staff, idempotency_key=f"refund:staff:{self.staff.pk}:{capture.pk}:{request_id}",
            status=PaymentRefund.Status.FAILED,
        )
        deal = self.scenario.accept()
        assert deal.funded_at
        with pytest.raises(RefundAppliedToDeal):
            self.refund(capture, posting.paid_eur_cents, request_id)
        result = self.client.post(
            reverse("finance-admin-refund-settle", args=[failed.pk]),
            {"settlement_reference": "ref", "settled_amount_minor": failed.provider_amount_minor},
        )
        assert result.status_code == 409, result.content
        failed.refresh_from_db()
        assert failed.status == PaymentRefund.Status.FAILED

    def test_cumulative_dinar_refunds_match_the_original_charge(self):
        for rate in (280_000_000, 279_333_333):
            for parts in ((1,), (17, 202)):
                capture = refundable_deposit(
                    f"dzd-{rate}-{len(parts)}", provider="chargily", rate=rate
                )
                # The last refund takes the rest, so the parts add up to the charge.
                amounts = (*parts, int(capture.amount_eur_cents) - sum(parts))
                total = 0
                for amount in amounts:
                    refund = self.refund(capture, amount)
                    total += refund.provider_amount_minor
                    assert total <= capture.provider_amount_minor
                assert total == capture.provider_amount_minor

    def test_manual_settlement_requires_exact_amount_and_audits_it(self):
        capture = refundable_deposit("settle", provider="chargily")
        refund = self.refund(capture, 300)
        data = {"settlement_reference": "bank-123"}
        for name in ("finance-admin-refund-settle", "admin-refund-settle"):
            url = reverse(name, args=[refund.pk])
            assert self.client.post(url, data).status_code == 400
            wrong = self.client.post(url, {**data, "settled_amount_minor": 1})
            assert wrong.status_code == 409
            assert wrong.json()["code"] == "settled_amount_mismatch"
        data["settled_amount_minor"] = refund.provider_amount_minor
        assert self.client.post(url, data).status_code == 200
        audit = AdminAuditLog.objects.get(action="refund.manually_settled")
        assert audit.after["settled_amount_minor"] == refund.provider_amount_minor
