"""A parcel nobody paid for closes 30 days after its deadline (Ismail, 2026-12-23)."""

from __future__ import annotations

from datetime import timedelta
from unittest.mock import Mock, patch

import pytest
from django.core.cache import cache
from django.test import TestCase
from django.utils import timezone

from apps.accounts.deletion import blockers_for
from apps.core.retention import purge_expired_media
from apps.finance import jobs
from apps.finance.models import PaymentAttempt, PaymentOrder, PaymentRefund
from apps.finance.tests.factories import (
    build_scenario,
    pay_posting_in_full,
    pending_test_capture,
    posting_order_for,
    reconcile_test_capture,
)
from apps.parcels.models import DeliveryRequest, ParcelProof, ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

Status = ParcelRequest.Status


class UnpaidRequestExpiryTests(TestCase):
    def setUp(self):
        cache.clear()
        self.request = build_scenario(prefix="unpaid", open_request=False).delivery_request
        self.order = posting_order_for(self.request)

    def deadline(self, ago):
        moment = timezone.now() - ago
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            ready_window_start=moment - timedelta(hours=3),
            ready_window_end=moment - timedelta(hours=2),
            deadline_at=moment,
        )

    def status(self):
        self.request.refresh_from_db()
        return self.request.status

    def test_it_closes_after_thirty_days_and_not_before(self):
        self.deadline(timedelta(days=29))
        assert jobs.expire_unpaid_requests() == 0 and self.status() == Status.AWAITING_DEPOSIT

        self.deadline(timedelta(days=30, minutes=1))
        assert jobs.expire_unpaid_requests() == 1 and self.status() == Status.EXPIRED
        self.order.refresh_from_db()
        assert self.order.status == PaymentOrder.Status.CANCELLED
        assert not PaymentRefund.objects.exists()
        assert blockers_for(self.request.sender) == ()
        assert jobs.expire_unpaid_requests() == 0

    def test_a_paid_parcel_is_left_to_its_own_deadline_rule(self):
        pay_posting_in_full(self.request)
        self.deadline(timedelta(days=60))
        assert jobs.expire_unpaid_requests() == 0 and self.status() == Status.OPEN

    def test_a_payment_that_arrives_after_the_closure_is_not_kept(self):
        attempt = pending_test_capture(self.order, provider="stripe")
        self.deadline(timedelta(days=31))
        assert jobs.expire_unpaid_requests() == 1

        reconcile_test_capture(attempt)
        attempt.refresh_from_db()
        assert attempt.status == PaymentAttempt.Status.SUCCEEDED and attempt.is_unapplied
        assert self.status() == Status.EXPIRED
        assert PaymentRefund.objects.get().amount_eur_cents == attempt.amount_eur_cents

    def test_one_failure_does_not_stop_the_others(self):
        other = build_scenario(prefix="unpaid-2", open_request=False).delivery_request
        self.deadline(timedelta(days=40))
        DeliveryRequest.objects.filter(pk=other.pk).update(
            deadline_at=timezone.now() - timedelta(days=31),
            ready_window_start=timezone.now() - timedelta(days=33),
            ready_window_end=timezone.now() - timedelta(days=32),
        )
        real = jobs._expire_and_refund

        def fail_first(graph, row):
            if row.pk == self.request.pk:
                raise RuntimeError("storage of errors")
            return real(graph, row)

        with patch.object(jobs, "_expire_and_refund", fail_first), self.assertLogs(
            "apps.finance.jobs", level="ERROR"
        ):
            assert jobs.expire_unpaid_requests() == 1
        other.refresh_from_db()
        assert other.status == Status.EXPIRED and self.status() == Status.AWAITING_DEPOSIT

    def test_its_private_proof_goes_ninety_days_after_it_closed(self):
        ParcelProof.objects.create(
            owner=self.request.sender, parcel_id=self.request.pk, line_index=0,
            bucket="proofs", object_key="prescription.jpg", mime_type="image/jpeg",
        )
        self.deadline(timedelta(days=31))
        with patch("apps.core.retention.store_for_bucket", Mock()):
            jobs.expire_unpaid_requests()
            assert purge_expired_media(now=timezone.now() + timedelta(days=89)) == 0
            assert purge_expired_media(now=timezone.now() + timedelta(days=91)) == 1
        assert not ParcelProof.objects.exists()

    def test_the_hourly_pass_runs_it(self):
        self.deadline(timedelta(days=31))
        with patch.object(jobs, "_media_purge_last_run", None):
            jobs._purge_expired_media()
        assert self.status() == Status.EXPIRED
