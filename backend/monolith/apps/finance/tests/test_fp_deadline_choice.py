"""No traveler by the deadline: the sender chooses, then a full refund (FP).

Ismail, 2026-12-16: if nobody takes the parcel by its deadline, the sender
chooses between a new deadline and a full refund, Wassla's fee included. The
deadline job tells the sender once per deadline and waits
`EXPIRED_REQUEST_CHOICE_WINDOW`; a new deadline moves the job; cancelling
refunds in full; choosing nothing refunds in full when the window ends.
"""

from __future__ import annotations

from datetime import timedelta

import pytest
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.core import channels
from apps.finance import jobs
from apps.finance.jobs import EXPIRED_REQUEST_CHOICE_WINDOW, JobDeferred
from apps.finance.models import PaymentOrder, PaymentRefund, ScheduledJob
from apps.notifications.models import Notification
from apps.parcels.models import DeliveryRequest, ParcelRequest

from .factories import build_scenario


class DeadlineChoiceTests(TestCase):
    def setUp(self):
        self.scenario = build_scenario(prefix="fpdl")
        self.request = self.scenario.delivery_request
        self.order = self.scenario.deposit_order()
        assert self.request.status == ParcelRequest.Status.OPEN
        assert self.order.status == PaymentOrder.Status.PAID
        self.client = APIClient()
        self.client.force_authenticate(user=self.scenario.sender)
        self.job_key = f"deposit_expiry_refund:request:{self.request.pk}"

    def pass_deadline(self, *, ago=timedelta(minutes=1)):
        now = timezone.now()
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            ready_window_start=now - ago - timedelta(hours=3),
            ready_window_end=now - ago - timedelta(hours=2),
            deadline_at=now - ago,
        )
        self.request.refresh_from_db()
        # The job was armed at the real deadline; it is due at the moved one.
        ScheduledJob.objects.filter(key=self.job_key).update(run_at=now - ago)
        return self.request.deadline_at

    def run_job(self):
        with self.captureOnCommitCallbacks(execute=True):
            return jobs.handle_deposit_expiry_refund(
                {"delivery_request_id": self.request.pk}
            )

    def notices(self):
        return Notification.objects.filter(
            recipient=self.scenario.sender, channel=channels.PARCEL_DEADLINE_PASSED
        )

    def assert_untouched(self):
        self.request.refresh_from_db()
        self.order.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.OPEN
        assert self.order.status == PaymentOrder.Status.PAID
        assert self.order.refunded_eur_cents == 0
        assert not PaymentRefund.objects.filter(order=self.order).exists()

    def assert_refunded_in_full(self, reason):
        self.order.refresh_from_db()
        assert self.order.paid_eur_cents == self.order.amount_eur_cents
        # Wassla's fee included: the refund is the whole amount the sender paid.
        refunded = sum(
            row.amount_eur_cents
            for row in PaymentRefund.objects.filter(order=self.order, reason=reason)
        )
        assert refunded == self.order.paid_eur_cents

    def test_paying_arms_the_check_at_the_deadline(self):
        job = ScheduledJob.objects.get(key=self.job_key)
        assert job.kind == ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND
        assert job.run_at == self.request.deadline_at

    def test_before_the_deadline_the_job_waits(self):
        with pytest.raises(JobDeferred) as caught:
            self.run_job()
        assert caught.value.code == "request_deadline_open"
        assert not self.notices().exists()
        self.assert_untouched()

    def test_after_the_deadline_the_sender_is_told_once_and_nothing_is_refunded(self):
        deadline = self.pass_deadline()
        for _ in range(3):
            with pytest.raises(JobDeferred) as caught:
                self.run_job()
            assert caught.value.code == "sender_choice_open"
            remaining = deadline + EXPIRED_REQUEST_CHOICE_WINDOW - timezone.now()
            assert abs(caught.value.delay - remaining) < timedelta(seconds=30)
        notice = self.notices().get()
        assert notice.payload["parcel_id"] == self.request.pk
        assert notice.payload["tracking_number"] == self.request.tracking_number
        assert notice.payload["auto_refund_at"] == (
            deadline + EXPIRED_REQUEST_CHOICE_WINDOW
        ).isoformat()
        self.assert_untouched()

    def test_the_pricing_read_offers_the_choice(self):
        deadline = self.pass_deadline()
        response = self.client.get(reverse("parcels-pricing", args=[self.request.pk]))
        assert response.status_code == 200, response.content
        body = response.json()
        assert body["deadline_passed"] is True
        assert body["auto_refund_at"] is not None
        assert timezone.datetime.fromisoformat(
            body["auto_refund_at"].replace("Z", "+00:00")
        ) == deadline + EXPIRED_REQUEST_CHOICE_WINDOW
        assert body["actions"]["can_extend_deadline"] is True
        assert body["actions"]["can_cancel"] is True
        assert body["actions"]["can_edit_boost"] is False
        assert body["actions"]["can_pay"] is False

    def test_the_pricing_read_is_the_senders_only(self):
        url = reverse("parcels-pricing", args=[self.request.pk])
        assert APIClient().get(url).status_code == 401
        for stranger in (self.scenario.outsider, self.scenario.traveler):
            other = APIClient()
            other.force_authenticate(user=stranger)
            assert other.get(url).status_code == 403
        assert self.client.get(url).status_code == 200

    def test_nothing_chosen_refunds_in_full_when_the_window_ends(self):
        self.pass_deadline(ago=EXPIRED_REQUEST_CHOICE_WINDOW + timedelta(minutes=1))
        result = self.run_job()
        assert result.startswith("refunds_raised=")
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.EXPIRED
        self.assert_refunded_in_full(PaymentRefund.Reason.DEPOSIT_EXPIRY)
        # A replay refunds nothing more.
        before = PaymentRefund.objects.filter(order=self.order).count()
        self.run_job()
        assert PaymentRefund.objects.filter(order=self.order).count() == before

    def test_the_runner_waits_the_window_then_refunds(self):
        deadline = self.pass_deadline()
        with self.captureOnCommitCallbacks(execute=True):
            jobs.run_due_jobs(limit=50, at=timezone.now())
        job = ScheduledJob.objects.get(key=self.job_key)
        assert job.status == ScheduledJob.Status.PENDING
        assert job.run_at >= deadline + EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(
            seconds=30
        )
        self.assert_untouched()

        # The window ends: the same deadline, seen a week later.
        self.pass_deadline(ago=EXPIRED_REQUEST_CHOICE_WINDOW + timedelta(minutes=1))
        with self.captureOnCommitCallbacks(execute=True):
            jobs.run_due_jobs(limit=50, at=timezone.now())
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.EXPIRED
        self.assert_refunded_in_full(PaymentRefund.Reason.DEPOSIT_EXPIRY)
        assert self.notices().count() == 1

    def test_a_new_deadline_keeps_the_request_and_moves_the_check(self):
        self.pass_deadline()
        with pytest.raises(JobDeferred):
            self.run_job()
        now = timezone.now()
        new_deadline = now + timedelta(days=2)
        response = self.client.patch(
            reverse("parcels-detail", args=[self.request.pk]),
            {
                "ready_window_start": (now + timedelta(hours=1)).isoformat(),
                "ready_window_end": (now + timedelta(hours=20)).isoformat(),
                "deadline_at": new_deadline.isoformat(),
            },
            format="json",
        )
        assert response.status_code == 200, response.content
        self.request.refresh_from_db()
        assert self.request.deadline_at == new_deadline
        job = ScheduledJob.objects.get(key=self.job_key)
        assert job.run_at == new_deadline
        self.assert_untouched()

        # The old window no longer refunds: the new deadline is still ahead.
        with pytest.raises(JobDeferred) as caught:
            self.run_job()
        assert caught.value.code == "request_deadline_open"
        self.assert_untouched()

        # The new deadline passes too: a second notice, for the new deadline.
        self.pass_deadline()
        with pytest.raises(JobDeferred):
            self.run_job()
        assert self.notices().count() == 2

    def test_the_price_weight_and_an_invalid_route_are_refused_with_the_deadline(self):
        self.pass_deadline()
        for field, value in (
            ("traveler_reward_eur_cents", 1),
            # Same place as delivery: refused by the shared route rule.
            ("pickup_place_id", self.request.delivery_place_id),
            ("actual_weight_kg", "1.00"),
        ):
            response = self.client.patch(
                reverse("parcels-detail", args=[self.request.pk]),
                {
                    field: value,
                    "deadline_at": (timezone.now() + timedelta(days=2)).isoformat(),
                },
                format="json",
            )
            assert response.status_code == 400, (field, response.content)
        self.request.refresh_from_db()
        assert self.request.deadline_at < timezone.now()

    def test_cancelling_after_the_deadline_refunds_in_full(self):
        self.pass_deadline()
        with pytest.raises(JobDeferred):
            self.run_job()
        response = self.client.post(
            reverse("parcels-cancel", args=[self.request.pk]), {}, format="json"
        )
        assert response.status_code == 200, response.content
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.CANCELLED
        self.assert_refunded_in_full(PaymentRefund.Reason.SENDER_CANCELLED)
        # The window ends later: nothing more is refunded.
        before = PaymentRefund.objects.filter(order=self.order).count()
        self.pass_deadline(ago=EXPIRED_REQUEST_CHOICE_WINDOW + timedelta(minutes=1))
        self.run_job()
        assert PaymentRefund.objects.filter(order=self.order).count() == before
