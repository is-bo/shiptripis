"""Account deletion tests for Wassla Support conversations (Task B)."""

from __future__ import annotations

import uuid

import pytest
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder
from apps.admin_helper.tests.world import PAYOUT_KEYS
from apps.core.storage import make_key, storage_for
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.models import Deal
from apps.finance.models import Payout
from apps.finance.tests.factories import build_scenario
from apps.notifications.models import OutboundMessage
from apps.parcels.models import ParcelRequest
from apps.support.follow_ups import STEP_REMIND, handle_job
from apps.support.models import SupportMessage, SupportThread
from apps.support.services import PHOTO_PREFIX

pytestmark = pytest.mark.usefixtures("simulated_stripe")

DELETION_URL = reverse("me-deletion")
PASSWORD = "Correct-horse-42"


def _client(user: User) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


@override_settings(**PAYOUT_KEYS)  # a member who paid keeps a sealed name
class SupportAccountDeletionTests(TestCase):
    def setUp(self):
        super().setUp()
        cache.clear()
        seed_business_settings()
        self.store = StoreRecorder()
        patcher = self.store.patch()
        patcher.start()
        self.addCleanup(patcher.stop)

        scenario = build_scenario(prefix=f"sup-del-{uuid.uuid4().hex[:6]}")
        self.deal = scenario.accept()
        self.member = scenario.sender
        self.member.set_password(PASSWORD)
        self.member.save(update_fields=("password",))
        self.agent = User.objects.create_user(
            username="sup-del-agent@example.com",
            email="sup-del-agent@example.com",
            password=PASSWORD,
            full_name="Support Agent",
            phone="+213555000499",
            wilaya="16",
            is_staff=True,
        )
        # Close the delivery and its parcel/payout so deletion can proceed.
        now = timezone.now()
        Deal.objects.filter(pk=self.deal.pk).update(
            status=Deal.Status.CANCELLED, cancelled_at=now
        )
        ParcelRequest.objects.filter(pk=self.deal.delivery_request_id).update(
            status=ParcelRequest.Status.CANCELLED
        )
        Payout.objects.filter(deal_id=self.deal.pk).update(status=Payout.Status.CANCELLED)
        self.deal.refresh_from_db()
        self.bucket = storage_for("media").require_bucket()

    def test_deletion_is_not_blocked_clears_plain_member_messages_keeps_deal_and_staff_and_solves(
        self,
    ):
        since = timezone.now()
        thread = SupportThread.objects.create(
            member=self.member,
            state=SupportThread.State.WAITING_US,
            waiting_since=since,
            assignee=self.agent,
            last_message_at=since,
        )
        plain_key = make_key(PHOTO_PREFIX, "jpg")
        deal_key = make_key(PHOTO_PREFIX, "jpg")
        self.store.objects[plain_key] = b"plain-img"
        self.store.objects[deal_key] = b"deal-img"

        plain_msg = SupportMessage.objects.create(
            thread=thread,
            author=self.member,
            from_staff=False,
            body="Private question",
            photo_bucket=self.bucket,
            photo_key=plain_key,
            photo_sha256="1" * 64,
            photo_width=320,
            photo_height=240,
            client_message_id=uuid.uuid4(),
        )
        deal_msg = SupportMessage.objects.create(
            thread=thread,
            author=self.member,
            from_staff=False,
            body="Delivery issue",
            deal=self.deal,
            photo_bucket=self.bucket,
            photo_key=deal_key,
            photo_sha256="2" * 64,
            photo_width=800,
            photo_height=600,
            client_message_id=uuid.uuid4(),
        )
        staff_msg = SupportMessage.objects.create(
            thread=thread,
            author=self.agent,
            from_staff=True,
            body="Agent reply",
            client_message_id=uuid.uuid4(),
        )
        OutboundMessage.objects.create(
            kind=OutboundMessage.Kind.SUPPORT_ANSWER,
            key=f"support_answer:{staff_msg.pk}",
            to_email=self.member.email,
            recipient_user=self.member,
            status=OutboundMessage.Status.PENDING,
        )

        check_resp = _client(self.member).get(DELETION_URL)
        self.assertEqual(check_resp.status_code, 200)
        self.assertEqual(check_resp.data["blockers"], [])

        with self.captureOnCommitCallbacks(execute=True):
            resp = _client(self.member).post(DELETION_URL, {"password": PASSWORD}, format="json")
        self.assertEqual(resp.status_code, 204, resp.data)

        thread.refresh_from_db()
        self.assertEqual(thread.state, SupportThread.State.SOLVED)
        self.assertIsNone(thread.waiting_since)
        self.assertIsNone(thread.assignee_id)

        plain_msg.refresh_from_db()
        self.assertEqual(
            (plain_msg.body, plain_msg.photo_bucket, plain_msg.photo_key, plain_msg.photo_sha256),
            ("", "", "", ""),
        )
        self.assertEqual((plain_msg.photo_width, plain_msg.photo_height), (320, 240))
        self.assertIsNotNone(plain_msg.cleared_at)
        self.assertNotIn(plain_key, self.store.objects)
        self.assertIn(plain_key, self.store.deleted)

        # Deal-linked message stays for delivery retention.
        deal_msg.refresh_from_db()
        self.assertEqual(deal_msg.body, "Delivery issue")
        self.assertEqual(deal_msg.photo_key, deal_key)
        self.assertIsNone(deal_msg.cleared_at)
        self.assertIn(deal_key, self.store.objects)

        # Staff message stays intact.
        staff_msg.refresh_from_db()
        self.assertEqual(staff_msg.body, "Agent reply")
        self.assertIsNone(staff_msg.cleared_at)

        # Follow-up reminder becomes a no-op because waiting_since was cleared.
        self.assertEqual(
            handle_job({"step": STEP_REMIND, "id": thread.pk, "waiting_since": since.isoformat()}),
            "answered",
        )
