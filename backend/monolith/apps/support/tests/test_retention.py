"""Retention tests for Wassla Support messages (Task B)."""

from __future__ import annotations

import uuid
from datetime import timedelta

import pytest
from django.core.cache import cache
from django.db.models import Q
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder
from apps.core.contact_retention import purge_support
from apps.core.models import RetentionHold
from apps.core.retention import purge_case_data
from apps.core.storage import make_key, storage_for
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.models import PaymentAttempt, PaymentOrder, Payout
from apps.finance.tests.factories import build_scenario, pay_order_with_mock
from apps.support.models import SupportMessage, SupportThread
from apps.support.services import PHOTO_PREFIX

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class SupportRetentionTests(TestCase):
    def setUp(self):
        super().setUp()
        cache.clear()
        seed_business_settings()
        self.store = StoreRecorder()
        patcher = self.store.patch()
        patcher.start()
        self.addCleanup(patcher.stop)

        enable_mock_rail()
        self.scenario = build_scenario(prefix=f"sup-ret-{uuid.uuid4().hex[:6]}")
        self.deal = self.scenario.accept()
        self.deal.refresh_from_db()
        if self.deal.status != Deal.Status.FUNDED:
            order = PaymentOrder.objects.get(
                deal=self.deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
            )
            pay_order_with_mock(APIClient(), order)
            self.deal.refresh_from_db()
        self.sender = self.scenario.sender
        self.traveler = self.scenario.traveler
        self.bucket = storage_for("media").require_bucket()
        self.thread = SupportThread.objects.create(
            member=self.sender,
            state=SupportThread.State.SOLVED,
            last_message_at=timezone.now(),
        )

    def _photo_message(self, *, deal=None, body="text", age_days=200) -> tuple[SupportMessage, str]:
        key = make_key(PHOTO_PREFIX, "jpg")
        self.store.objects[key] = b"jpeg-bytes"
        msg = SupportMessage.objects.create(
            thread=self.thread,
            author=self.sender,
            from_staff=False,
            body=body,
            deal=deal,
            photo_bucket=self.bucket,
            photo_key=key,
            photo_sha256="a" * 64,
            photo_width=640,
            photo_height=480,
            client_message_id=uuid.uuid4(),
        )
        SupportMessage.objects.filter(pk=msg.pk).update(
            created_at=timezone.now() - timedelta(days=age_days)
        )
        msg.refresh_from_db()
        return msg, key

    def _make_deal_due(self) -> None:
        long_ago = timezone.now() - timedelta(days=200)
        Deal.objects.filter(pk=self.deal.pk).update(
            status=Deal.Status.CANCELLED, cancelled_at=long_ago
        )
        orders = PaymentOrder.objects.filter(
            Q(deal_id=self.deal.pk)
            | Q(credited_into__deal_id=self.deal.pk)
            | Q(delivery_request_id=self.deal.delivery_request_id)
        )
        orders.update(status=PaymentOrder.Status.PAID, updated_at=long_ago)
        Payout.objects.filter(deal_id=self.deal.pk).update(
            status=Payout.Status.CANCELLED, updated_at=long_ago
        )
        PaymentAttempt.objects.filter(order__in=orders).update(
            succeeded_at=long_ago, updated_at=long_ago
        )

    def test_deal_linked_messages_follow_deal_due_and_holds_and_release_photo(self):
        msg, key = self._photo_message(deal=self.deal, body="deal issue", age_days=200)
        now = timezone.now()
        cutoff = now - timedelta(days=90)

        # Open deal keeps the message.
        with self.captureOnCommitCallbacks(execute=True):
            purge_support(cutoff=cutoff, now=now, limit=10)
        msg.refresh_from_db()
        self.assertEqual(msg.photo_key, key)
        self.assertIn(key, self.store.objects)

        self._make_deal_due()
        # Hold on either party of the delivery keeps it.
        hold = RetentionHold.objects.create(user=self.traveler, reference="ret-traveler")
        with self.captureOnCommitCallbacks(execute=True):
            purge_support(cutoff=cutoff, now=now, limit=10)
        msg.refresh_from_db()
        self.assertEqual(msg.photo_key, key)

        hold.released_at = now
        hold.save(update_fields=("released_at",))
        with self.captureOnCommitCallbacks(execute=True):
            purge_support(cutoff=cutoff, now=now, limit=10)
        msg.refresh_from_db()
        self.assertEqual((msg.body, msg.photo_bucket, msg.photo_key, msg.photo_sha256), ("", "", "", ""))
        self.assertEqual((msg.photo_width, msg.photo_height), (640, 480))
        self.assertIsNotNone(msg.cleared_at)
        self.assertNotIn(key, self.store.objects)
        self.assertIn(key, self.store.deleted)

        # API reports photo_expired true and photo null.
        client = APIClient()
        client.force_authenticate(user=self.sender)
        row = client.get(reverse("support-messages")).data["results"][0]
        self.assertIsNone(row["photo"])
        self.assertTrue(row["photo_expired"])
        self.assertEqual(row["body"], "")

    def test_plain_messages_wait_for_90_days_not_waiting_us_and_no_hold(self):
        old_msg, old_key = self._photo_message(deal=None, body="general old", age_days=91)
        young_msg, young_key = self._photo_message(deal=None, body="general young", age_days=89)
        now = timezone.now()
        cutoff = now - timedelta(days=90)

        # Waiting for us keeps plain messages even when older than 90 days.
        self.thread.state = SupportThread.State.WAITING_US
        self.thread.waiting_since = now - timedelta(days=91)
        self.thread.save(update_fields=("state", "waiting_since"))
        with self.captureOnCommitCallbacks(execute=True):
            purge_support(cutoff=cutoff, now=now, limit=10)
        old_msg.refresh_from_db()
        self.assertEqual(old_msg.photo_key, old_key)

        # Hold keeps plain messages even once solved.
        self.thread.state = SupportThread.State.SOLVED
        self.thread.waiting_since = None
        self.thread.save(update_fields=("state", "waiting_since"))
        hold = RetentionHold.objects.create(user=self.sender, reference="ret-plain")
        with self.captureOnCommitCallbacks(execute=True):
            purge_support(cutoff=cutoff, now=now, limit=10)
        old_msg.refresh_from_db()
        self.assertEqual(old_msg.photo_key, old_key)

        # Released hold clears old message via purge_case_data, keeps young message.
        hold.released_at = now
        hold.save(update_fields=("released_at",))
        with self.captureOnCommitCallbacks(execute=True):
            purge_case_data(now=now, limit=10)
        old_msg.refresh_from_db()
        young_msg.refresh_from_db()
        self.assertEqual((old_msg.body, old_msg.photo_key, old_msg.photo_bucket, old_msg.photo_sha256), ("", "", "", ""))
        self.assertEqual((old_msg.photo_width, old_msg.photo_height), (640, 480))
        self.assertIsNotNone(old_msg.cleared_at)
        self.assertNotIn(old_key, self.store.objects)
        self.assertEqual(young_msg.body, "general young")
        self.assertEqual(young_msg.photo_key, young_key)
        self.assertIn(young_key, self.store.objects)

    def test_waiting_member_plain_message_older_than_90_days_is_cleared(self):
        msg, key = self._photo_message(deal=None, body="waiting member", age_days=95)
        self.thread.state = SupportThread.State.WAITING_MEMBER
        self.thread.waiting_since = None
        self.thread.save(update_fields=("state", "waiting_since"))
        now = timezone.now()
        with self.captureOnCommitCallbacks(execute=True):
            purge_support(cutoff=now - timedelta(days=90), now=now, limit=10)
        msg.refresh_from_db()
        self.assertEqual(msg.body, "")
        self.assertEqual(msg.photo_key, "")
        self.assertEqual((msg.photo_width, msg.photo_height), (640, 480))
        self.assertIsNotNone(msg.cleared_at)
        self.assertNotIn(key, self.store.objects)
