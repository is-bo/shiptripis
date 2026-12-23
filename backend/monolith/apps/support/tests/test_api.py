"""Member API tests for Wassla Support (Task B)."""

from __future__ import annotations

import json
import uuid
from datetime import datetime, timedelta
from unittest.mock import patch
from urllib.parse import urlparse

import pytest
from django.core.cache import cache
from django.db import connection
from django.test import TestCase
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient
from rest_framework.throttling import ScopedRateThrottle
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import User
from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder
from apps.chat.tests.test_chat_photos import upload_file
from apps.core.business_settings import get_active_business_settings
from apps.core.marketplace_policy import MarketplacePolicy
from apps.core.models import BusinessSettingsVersion
from apps.core.storage import ObjectStore, make_key, storage_for
from apps.core.stored_photos import MAX_UPLOAD_BYTES, PhotoStorageUnavailable
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.test_stored_images_without_metadata import (
    corrupt_jpeg,
    metadata_left,
    photo_with_gps,
)
from apps.core.tests.test_throttles import base_rates
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.disputes.models import Dispute, DisputeEvidence
from apps.disputes.services import open_dispute
from apps.finance.models import PaymentOrder
from apps.finance.tests.factories import build_scenario, pay_order_with_mock, refund_posting_share
from apps.support.models import SupportMessage, SupportThread
from apps.support.services import PHOTO_PREFIX, SupportError

pytestmark = pytest.mark.usefixtures("simulated_stripe")

CHAT_URL = reverse("support-chat")
MESSAGES_URL = reverse("support-messages")
CONTACT_URL = reverse("support-contact")

SUMMARY_KEYS = {
    "enabled",
    "state",
    "unread_count",
    "last_message",
    "waiting",
    "reply",
    "is_open",
    "opens_at",
    "deals",
}
LAST_MESSAGE_KEYS = {"body", "from_staff", "kind", "button", "has_photo", "created_at"}
PAGE_KEYS = {
    "count",
    "results",
    "has_more",
    "next",
    "oldest_id",
    "latest_id",
    "state",
    "reply",
    "is_open",
    "opens_at",
    "deals",
}
MESSAGE_KEYS = {
    "id",
    "from_staff",
    "kind",
    "body",
    "button",
    "deal_id",
    "photo",
    "photo_expired",
    "evidence",
    "button_done",
    "client_message_id",
    "created_at",
    "read_at",
}
PHOTO_KEYS = {"url", "width", "height"}
CARD_KEYS = {
    "other_name",
    "id",
    "tracking_number",
    "title",
    "category",
    "pickup_city",
    "delivery_city",
    "status",
    "role",
    "delivered_at",
    "can_open_dispute",
    "dispute_deadline",
    "dispute",
}
DISPUTE_KEYS = {"id", "status", "active"}


def _user(email: str, name: str, suffix: str, *, is_staff: bool = False) -> User:
    return User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name=name,
        phone=f"+2135550004{suffix}",
        wilaya="16",
        is_staff=is_staff,
    )


def _client(user: User) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def _bearer(user: User) -> APIClient:
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {RefreshToken.for_user(user).access_token}")
    return client


def _funded_deal(prefix: str):
    enable_mock_rail()
    scenario = build_scenario(prefix=prefix)
    deal = scenario.accept()
    deal.refresh_from_db()
    if deal.status != Deal.Status.FUNDED:
        order = PaymentOrder.objects.get(deal=deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE)
        pay_order_with_mock(APIClient(), order)
        deal.refresh_from_db()
    return scenario, deal


def _set_support_enabled(enabled: bool) -> None:
    version = get_active_business_settings()
    policy = dict(version.policy or {})
    marketplace = dict(policy.get("marketplace") or {})
    marketplace["support_chat_enabled"] = enabled
    policy["marketplace"] = marketplace
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)
    version.policy = policy
    cache.clear()
    assert MarketplacePolicy.from_settings(version).support_chat_enabled is enabled


def _mark_delivered_in_window(deal: Deal) -> None:
    now = timezone.now()
    Deal.objects.filter(pk=deal.pk).update(
        status=Deal.Status.DELIVERY_CONFIRMED,
        pickup_confirmed_at=now - timedelta(hours=3),
        delivery_code_available_at=now - timedelta(hours=2, minutes=30),
        delivery_code_released_at=now - timedelta(hours=2),
        delivery_confirmed_at=now - timedelta(hours=1),
        protection_ends_at=now + timedelta(hours=47),
    )
    deal.refresh_from_db()


def _assert_no_private_leak(payload, *, staff: User, other: User) -> None:
    assert staff.phone and other.phone
    blob = json.dumps(payload, default=str)
    for forbidden in (
        staff.full_name,
        staff.email,
        staff.phone,
        other.full_name,
        other.email,
        other.phone,
        "photo_key",
        "photo_bucket",
        "photo_sha256",
        "author",
        "assignee",
    ):
        assert forbidden not in blob, f"leaked {forbidden!r} in {blob}"


class SupportApiTestBase(TestCase):
    def setUp(self):
        super().setUp()
        cache.clear()
        seed_business_settings()
        self.store = StoreRecorder()
        patcher = self.store.patch()
        patcher.start()
        self.addCleanup(patcher.stop)
        self.scenario, self.deal = _funded_deal(f"sup-{uuid.uuid4().hex[:6]}")
        self.sender = self.scenario.sender
        self.traveler = self.scenario.traveler
        self.stranger = _user("sup-stranger@example.com", "Stranger Secret", "91")
        self.staff = _user("sup-staff@example.com", "Nadia SupportAgent", "92", is_staff=True)
        # Keep distinctive names/emails/phones to catch accidental leaks.
        self.sender.full_name = "Alice SenderUnique"
        self.sender.phone = "+213555000401"
        self.sender.save(update_fields=("full_name", "phone"))
        self.traveler.full_name = "Karim TravelerUnique"
        self.traveler.phone = "+213555000402"
        self.traveler.save(update_fields=("full_name", "phone"))

    def send(self, user=None, *, body=None, photo=None, deal_id=None, client_id="auto", fmt="json"):
        data: dict = {}
        if client_id == "auto":
            data["client_message_id"] = str(uuid.uuid4())
        elif client_id is not None:
            data["client_message_id"] = client_id
        if body is not None:
            data["body"] = body
        if photo is not None:
            data["photo"] = photo
        if deal_id is not None:
            data["deal_id"] = deal_id
        return _client(user or self.sender).post(MESSAGES_URL, data, format=fmt)

    def staff_message(
        self,
        member: User,
        *,
        body: str = "We checked.",
        kind: str = SupportMessage.Kind.TEXT,
        button: str = "",
        deal: Deal | None = None,
        read_at=None,
    ) -> SupportMessage:
        thread, _ = SupportThread.objects.get_or_create(
            member=member,
            defaults={
                "state": SupportThread.State.WAITING_MEMBER,
                "last_message_at": timezone.now(),
            },
        )
        return SupportMessage.objects.create(
            thread=thread,
            author=self.staff,
            from_staff=True,
            kind=kind,
            body=body,
            button=button,
            deal=deal,
            client_message_id=uuid.uuid4(),
            read_at=read_at,
        )


class SupportAuthAndSummaryTests(SupportApiTestBase):
    def test_anonymous_and_staff_are_refused_and_public_contact_stays_unchanged(self):
        contact = APIClient().get(CONTACT_URL)
        self.assertEqual(contact.status_code, 200)
        self.assertEqual(contact.json(), {"email": "contact@wassla.eu"})

        evidence_url = reverse("support-evidence", args=[1])
        for method, url, payload in (
            ("get", CHAT_URL, None),
            ("get", MESSAGES_URL, None),
            ("post", MESSAGES_URL, {"client_message_id": str(uuid.uuid4()), "body": "hi"}),
            ("post", evidence_url, {"add": True}),
        ):
            with self.subTest(method=method, url=url):
                anon = getattr(APIClient(), method)(url, payload, format="json")
                self.assertEqual(anon.status_code, 401)

                staff_jwt = getattr(_bearer(self.staff), method)(url, payload, format="json")
                self.assertEqual(staff_jwt.status_code, 401)
                self.assertEqual(staff_jwt.data["detail"].code, "staff_account")

                staff_forced = getattr(_client(self.staff), method)(url, payload, format="json")
                self.assertEqual(staff_forced.status_code, 403)
                self.assertEqual(staff_forced.data["detail"].code, "staff_account")

        self.assertFalse(SupportThread.objects.filter(member=self.staff).exists())

    def test_summary_and_messages_before_first_message_and_with_switch_off(self):
        summary = _client(self.sender).get(CHAT_URL)
        self.assertEqual(summary.status_code, 200, summary.data)
        self.assertEqual(set(summary.data), SUMMARY_KEYS)
        self.assertTrue(summary.data["enabled"])
        self.assertEqual(summary.data["state"], "none")
        self.assertEqual(summary.data["unread_count"], 0)
        self.assertIsNone(summary.data["last_message"])
        self.assertFalse(summary.data["waiting"])
        self.assertIn(summary.data["reply"], ("today", "tomorrow", "late"))
        self.assertIsInstance(summary.data["is_open"], bool)
        datetime.fromisoformat(summary.data["opens_at"])
        self.assertEqual(len(summary.data["deals"]), 1)
        card = summary.data["deals"][0]
        self.assertEqual(set(card), CARD_KEYS)
        self.assertEqual(card["id"], self.deal.pk)
        self.assertEqual(card["role"], "sender")
        _assert_no_private_leak(summary.data, staff=self.staff, other=self.traveler)

        empty_page = _client(self.sender).get(MESSAGES_URL)
        self.assertEqual(empty_page.status_code, 200, empty_page.data)
        self.assertEqual(set(empty_page.data), PAGE_KEYS)
        self.assertEqual(empty_page.data["count"], 0)
        self.assertEqual(empty_page.data["results"], [])
        self.assertFalse(empty_page.data["has_more"])
        self.assertIsNone(empty_page.data["next"])
        self.assertIsNone(empty_page.data["oldest_id"])
        self.assertIsNone(empty_page.data["latest_id"])
        self.assertEqual(empty_page.data["state"], "none")
        self.assertEqual(empty_page.data["deals"], {})

        _set_support_enabled(False)
        off_summary = _client(self.sender).get(CHAT_URL)
        self.assertEqual(off_summary.status_code, 200)
        self.assertEqual(set(off_summary.data), SUMMARY_KEYS)
        self.assertFalse(off_summary.data["enabled"])

        refused = self.send(body="Please help")
        self.assertEqual(refused.status_code, 409)
        self.assertEqual(
            refused.data,
            {"code": "support_chat_off", "detail": "Please write to us by email."},
        )

    def test_summary_does_not_mark_read_and_shows_last_message_and_waiting(self):
        first = self.send(body="First question", deal_id=self.deal.pk)
        self.assertEqual(first.status_code, 201)
        summary = _client(self.sender).get(CHAT_URL)
        self.assertEqual(summary.data["state"], SupportThread.State.WAITING_US)
        self.assertTrue(summary.data["waiting"])
        self.assertEqual(summary.data["unread_count"], 0)
        self.assertEqual(set(summary.data["last_message"]), LAST_MESSAGE_KEYS)
        self.assertEqual(summary.data["last_message"]["body"], "First question")
        self.assertFalse(summary.data["last_message"]["from_staff"])
        self.assertFalse(summary.data["last_message"]["has_photo"])

        staff_msg = self.staff_message(self.sender, body="Reply from team")
        photo_msg = self.staff_message(self.sender, body="", read_at=None)
        SupportMessage.objects.filter(pk=photo_msg.pk).update(
            photo_bucket=storage_for("media").require_bucket(),
            photo_key=make_key(PHOTO_PREFIX, "jpg"),
            photo_width=100,
            photo_height=100,
        )
        summary = _client(self.sender).get(CHAT_URL)
        self.assertEqual(summary.data["unread_count"], 2)
        self.staff_message(self.sender, body="", kind=SupportMessage.Kind.SOLVED)
        solved = _client(self.sender).get(CHAT_URL)
        self.assertEqual(solved.data["unread_count"], 2)
        self.assertEqual(summary.data["last_message"]["from_staff"], True)
        self.assertEqual(summary.data["last_message"]["has_photo"], True)
        _assert_no_private_leak(summary.data, staff=self.staff, other=self.traveler)

        staff_msg.refresh_from_db()
        photo_msg.refresh_from_db()
        self.assertIsNone(staff_msg.read_at)
        self.assertIsNone(photo_msg.read_at)

        self.staff_message(
            self.sender,
            body="",
            kind=SupportMessage.Kind.BUTTON,
            button=SupportMessage.Button.OPEN_DELIVERY,
            deal=self.deal,
        )
        button = _client(self.sender).get(CHAT_URL)
        self.assertEqual(button.data["last_message"]["button"], "open_delivery")


class SupportSendAndRefusalTests(SupportApiTestBase):
    def test_json_and_multipart_send_replay_and_conflict(self):
        cid = str(uuid.uuid4())
        sent = self.send(body="  Hello support  ", deal_id=self.deal.pk, client_id=cid)
        self.assertEqual(sent.status_code, 201, sent.data)
        self.assertEqual(set(sent.data), MESSAGE_KEYS)
        self.assertFalse(sent.data["from_staff"])
        self.assertEqual(sent.data["kind"], "text")
        self.assertEqual(sent.data["body"], "Hello support")
        self.assertEqual(sent.data["deal_id"], self.deal.pk)
        self.assertEqual(sent.data["client_message_id"], cid)
        self.assertIsNone(sent.data["photo"])
        self.assertFalse(sent.data["photo_expired"])
        self.assertIsNone(sent.data["evidence"])
        self.assertFalse(sent.data["button_done"])

        replay = self.send(body="Hello support", deal_id=self.deal.pk, client_id=cid)
        self.assertEqual(replay.status_code, 200)
        self.assertEqual(replay.data["id"], sent.data["id"])

        conflict = self.send(body="Changed", deal_id=self.deal.pk, client_id=cid)
        self.assertEqual(conflict.status_code, 409)
        self.assertEqual(
            conflict.data,
            {"code": "support_idempotency_conflict", "detail": "This message was already sent."},
        )

        # Multipart photo-only strips metadata and returns signed link.
        raw = photo_with_gps(orientation=6)
        pcid = str(uuid.uuid4())
        photo_resp = self.send(photo=upload_file(raw), client_id=pcid, fmt="multipart")
        self.assertEqual(photo_resp.status_code, 201, photo_resp.data)
        self.assertEqual(set(photo_resp.data), MESSAGE_KEYS)
        self.assertEqual(set(photo_resp.data["photo"]), PHOTO_KEYS)
        self.assertEqual(photo_resp.data["body"], "")
        msg = SupportMessage.objects.get(pk=photo_resp.data["id"])
        self.assertEqual(metadata_left(self.store.objects[msg.photo_key]), [])
        self.assertTrue(urlparse(photo_resp.data["photo"]["url"]).path.endswith("/" + msg.photo_key))

        photo_replay = self.send(photo=upload_file(raw), client_id=pcid, fmt="multipart")
        self.assertEqual(photo_replay.status_code, 200)
        self.assertEqual(photo_replay.data["id"], photo_resp.data["id"])

        # Both parties may attach the funded delivery; stranger and unfunded are 404.
        traveler_sent = self.send(user=self.traveler, body="Traveler here", deal_id=self.deal.pk)
        self.assertEqual(traveler_sent.status_code, 201)
        traveler_summary = _client(self.traveler).get(CHAT_URL)
        self.assertEqual(traveler_summary.data["deals"][0]["role"], "traveler")
        _assert_no_private_leak(traveler_summary.data, staff=self.staff, other=self.sender)

    def test_every_send_refusal_code_and_status(self):
        # Empty / whitespace-only
        empty = self.send(body="   ")
        self.assertEqual(empty.status_code, 400)
        self.assertEqual(
            empty.data,
            {"code": "support_message_empty", "detail": "Write something or add a photo."},
        )

        # Too long
        too_long = self.send(body="x" * 2001)
        self.assertEqual(too_long.status_code, 400)
        self.assertEqual(
            too_long.data,
            {"code": "support_message_too_long", "detail": "This message is too long."},
        )

        # Missing client_message_id
        no_cid = self.send(body="hi", client_id=None)
        self.assertEqual(no_cid.status_code, 400)

        # Stranger delivery and unfunded delivery
        stranger_deal = self.send(user=self.stranger, body="not mine", deal_id=self.deal.pk)
        self.assertEqual(stranger_deal.status_code, 404)
        self.assertEqual(
            stranger_deal.data,
            {"code": "support_delivery_unknown", "detail": "This delivery isn't theirs."},
        )
        unpaid = build_scenario(prefix=f"sup-unp-{uuid.uuid4().hex[:4]}")
        refund_posting_share(unpaid.delivery_request)
        unpaid_deal = unpaid.accept()
        unpaid_resp = self.send(user=unpaid.sender, body="unpaid", deal_id=unpaid_deal.pk)
        self.assertEqual(unpaid_resp.status_code, 404)
        self.assertEqual(unpaid_resp.data["code"], "support_delivery_unknown")

        # Invalid photo (corrupt, oversize, wrong field, multiple files)
        for bad in (corrupt_jpeg(), b""):
            resp = self.send(photo=upload_file(bad), fmt="multipart")
            self.assertEqual(resp.status_code, 400)
            self.assertEqual(resp.data["code"], "support_photo_invalid")

        oversize = self.send(
            photo=upload_file(b"\xff\xd8\xff" + b"\0" * MAX_UPLOAD_BYTES), fmt="multipart"
        )
        self.assertEqual(oversize.status_code, 400)
        self.assertEqual(oversize.data["code"], "support_photo_invalid")

        two = self.send(
            photo=[upload_file(photo_with_gps()), upload_file(photo_with_gps())],
            fmt="multipart",
        )
        self.assertEqual(two.status_code, 400)
        self.assertEqual(two.data["code"], "support_photo_invalid")

        # Unavailable photo storage
        self.store.fail_put = True
        try:
            unavailable = self.send(photo=upload_file(photo_with_gps()), fmt="multipart")
        finally:
            self.store.fail_put = False
        self.assertEqual(unavailable.status_code, 503)
        self.assertEqual(
            unavailable.data,
            {
                "code": "support_photo_unavailable",
                "detail": "Photo storage is temporarily unavailable.",
            },
        )

        # Member unavailable (deleted account)
        with patch(
            "apps.support.views.services.send_from_member",
            side_effect=SupportError("support_member_unavailable", "This account was deleted.", status=410),
        ):
            gone = self.send(body="hi")
        self.assertEqual(gone.status_code, 410)
        self.assertEqual(gone.data["code"], "support_member_unavailable")

    def test_throttles_defaults_and_isolation(self):
        rates = base_rates()
        self.assertEqual(rates["support_message"], "60/min")
        self.assertEqual(rates["chat_photo"], "60/hour")

        with patch.dict(
            ScopedRateThrottle.THROTTLE_RATES,
            {"support_message": "1/min", "chat_photo": "1/hour"},
        ):
            self.assertEqual(self.send(body="first").status_code, 201)
            self.assertEqual(self.send(body="second").status_code, 429)
            # Photo uses chat_photo scope, still allowed.
            self.assertEqual(
                self.send(photo=upload_file(photo_with_gps()), fmt="multipart").status_code,
                201,
            )
            self.assertEqual(
                self.send(photo=upload_file(photo_with_gps()), fmt="multipart").status_code,
                429,
            )


class SupportPagingReadAndEvidenceTests(SupportApiTestBase):
    def test_paging_marks_only_returned_staff_messages_read_and_hides_staff_ids(self):
        m1 = self.send(body="Member 1").data["id"]
        s1 = self.staff_message(self.sender, body="Staff 1")
        s2 = self.staff_message(
            self.sender,
            body="Open dispute",
            kind=SupportMessage.Kind.BUTTON,
            button=SupportMessage.Button.OPEN_DISPUTE,
            deal=self.deal,
        )
        s3 = self.staff_message(self.sender, body="Staff 3")

        # Invalid cursors still return 400 without extra page keys.
        bad = _client(self.sender).get(MESSAGES_URL, {"latest": "1", "after_id": "0"})
        self.assertEqual(bad.status_code, 400)
        self.assertNotIn("state", bad.data)

        # Fetch latest 2: s2, s3. Only s2 and s3 become read.
        page = _client(self.sender).get(MESSAGES_URL, {"latest": "1", "page_size": "2"})
        self.assertEqual(page.status_code, 200, page.data)
        self.assertEqual(set(page.data), PAGE_KEYS)
        self.assertEqual([r["id"] for r in page.data["results"]], [s2.pk, s3.pk])
        self.assertTrue(page.data["has_more"])
        self.assertEqual(page.data["oldest_id"], s2.pk)
        self.assertEqual(page.data["latest_id"], s3.pk)
        self.assertEqual(set(page.data["deals"]), {self.deal.pk})
        self.assertEqual(set(page.data["deals"][self.deal.pk]), CARD_KEYS)
        for row in page.data["results"]:
            self.assertEqual(set(row), MESSAGE_KEYS)
            self.assertIsNone(row["client_message_id"])
            self.assertFalse(row["button_done"])
        _assert_no_private_leak(page.data, staff=self.staff, other=self.traveler)

        s1.refresh_from_db()
        s2.refresh_from_db()
        s3.refresh_from_db()
        m1_row = SupportMessage.objects.get(pk=m1)
        self.assertIsNone(m1_row.read_at)
        self.assertIsNone(s1.read_at)
        self.assertIsNotNone(s2.read_at)
        self.assertIsNotNone(s3.read_at)

        # before_id fetches older messages (m1, s1) and marks s1 read.
        older = _client(self.sender).get(MESSAGES_URL, {"before_id": str(s2.pk), "page_size": "2"})
        self.assertEqual([r["id"] for r in older.data["results"]], [m1, s1.pk])
        self.assertFalse(older.data["has_more"])
        self.assertIsNotNone(older.data["results"][0]["client_message_id"])
        s1.refresh_from_db()
        self.assertIsNotNone(s1.read_at)

        # after_id fetches newer messages.
        newer = _client(self.sender).get(MESSAGES_URL, {"after_id": str(s1.pk), "page_size": "5"})
        self.assertEqual([r["id"] for r in newer.data["results"]], [s2.pk, s3.pk])
        self.assertFalse(newer.data["has_more"])

        # button_done turns true once a dispute exists for that delivery.
        _mark_delivered_in_window(self.deal)
        open_dispute(
            deal_id=self.deal.pk,
            actor_id=self.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Damaged parcel",
        )
        after_dispute = _client(self.sender).get(MESSAGES_URL, {"after_id": str(s1.pk)})
        s2_row = next(r for r in after_dispute.data["results"] if r["id"] == s2.pk)
        self.assertTrue(s2_row["button_done"])
        self.assertEqual(set(after_dispute.data["deals"][self.deal.pk]["dispute"]), DISPUTE_KEYS)

    def test_evidence_endpoint_offer_add_decline_and_refusals(self):
        # Text-only member message cannot be added as evidence.
        text_id = self.send(body="no photo", deal_id=self.deal.pk).data["id"]
        no_photo = _client(self.sender).post(
            reverse("support-evidence", args=[text_id]), {"add": True}, format="json"
        )
        self.assertEqual(no_photo.status_code, 409)
        self.assertEqual(no_photo.data["code"], "support_evidence_unavailable")

        # Staff message and stranger message return 404.
        staff_msg = self.staff_message(self.sender, body="hi")
        for bad_id in (staff_msg.pk, 999_999_999):
            resp = _client(self.sender).post(
                reverse("support-evidence", args=[bad_id]), {"add": True}, format="json"
            )
            self.assertEqual(resp.status_code, 404)
            self.assertEqual(resp.data["code"], "support_message_unknown")

        # Photo without active dispute is unavailable.
        photo_add = self.send(
            photo=upload_file(photo_with_gps()), deal_id=self.deal.pk, fmt="multipart"
        )
        self.assertEqual(photo_add.status_code, 201)
        self.assertIsNone(photo_add.data["evidence"])
        no_dispute = _client(self.sender).post(
            reverse("support-evidence", args=[photo_add.data["id"]]),
            {"add": True},
            format="json",
        )
        self.assertEqual(no_dispute.status_code, 409)
        self.assertEqual(no_dispute.data["code"], "support_evidence_unavailable")

        # Open a dispute -> both photos become "offer".
        _mark_delivered_in_window(self.deal)
        dispute = open_dispute(
            deal_id=self.deal.pk,
            actor_id=self.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Broken",
        )
        photo_decline = self.send(
            photo=upload_file(photo_with_gps()), deal_id=self.deal.pk, fmt="multipart"
        )
        self.assertEqual(photo_decline.data["evidence"], "offer")
        page = _client(self.sender).get(MESSAGES_URL)
        by_id = {r["id"]: r for r in page.data["results"]}
        self.assertEqual(by_id[photo_add.data["id"]]["evidence"], "offer")
        self.assertEqual(by_id[photo_decline.data["id"]]["evidence"], "offer")

        # Stranger cannot act on sender's message.
        stranger_ev = _client(self.stranger).post(
            reverse("support-evidence", args=[photo_add.data["id"]]),
            {"add": True},
            format="json",
        )
        self.assertEqual(stranger_ev.status_code, 404)

        # Storage failure during read returns 503 support_photo_unavailable.
        with patch(
            "apps.support.services.stored_photos.read",
            side_effect=PhotoStorageUnavailable("Photo storage is temporarily unavailable."),
        ):
            down = _client(self.sender).post(
                reverse("support-evidence", args=[photo_add.data["id"]]),
                {"add": True},
                format="json",
            )
        self.assertEqual(down.status_code, 503)
        self.assertEqual(down.data["code"], "support_photo_unavailable")

        # Add photo to evidence -> 200, DisputeEvidence created once.
        add_url = reverse("support-evidence", args=[photo_add.data["id"]])
        with (
            patch.object(ObjectStore, "get", lambda _store, key: self.store.objects[key]),
            patch("apps.disputes.services.put_object") as stored_evidence,
        ):
            added = _client(self.sender).post(add_url, {"add": True}, format="json")
        self.assertEqual(added.status_code, 200, added.data)
        self.assertEqual(set(added.data), MESSAGE_KEYS)
        self.assertEqual(added.data["evidence"], "added")
        self.assertEqual(DisputeEvidence.objects.filter(dispute=dispute).count(), 1)
        stored_evidence.assert_called_once()

        # Repeating add=True is idempotent; flipping to false is 409.
        repeat = _client(self.sender).post(add_url, {"add": True}, format="json")
        self.assertEqual(repeat.status_code, 200)
        self.assertEqual(repeat.data["evidence"], "added")
        self.assertEqual(DisputeEvidence.objects.filter(dispute=dispute).count(), 1)

        flip = _client(self.sender).post(add_url, {"add": False}, format="json")
        self.assertEqual(flip.status_code, 409)
        self.assertEqual(flip.data["code"], "support_evidence_decided")

        # Decline second photo -> 200, idempotent repeat, conflict on flip.
        decline_url = reverse("support-evidence", args=[photo_decline.data["id"]])
        declined = _client(self.sender).post(decline_url, {"add": False}, format="json")
        self.assertEqual(declined.status_code, 200)
        self.assertEqual(declined.data["evidence"], "declined")
        self.assertEqual(_client(self.sender).post(decline_url, {"add": False}, format="json").status_code, 200)
        flip2 = _client(self.sender).post(decline_url, {"add": True}, format="json")
        self.assertEqual(flip2.status_code, 409)
        self.assertEqual(flip2.data["code"], "support_evidence_decided")

    def test_query_budget_is_bounded_for_1_and_20_messages_across_deliveries(self):
        # Create several funded deals for the same sender.
        deals = [self.deal]
        for idx in range(4):
            sc = build_scenario(prefix=f"sup-qb-{idx}-{uuid.uuid4().hex[:4]}")
            # Reuse sender by transferring parcel/deal to self.sender so all belong to sender.
            d = sc.accept()
            Deal.objects.filter(pk=d.pk).update(sender=self.sender)
            if d.status != Deal.Status.FUNDED:
                order = PaymentOrder.objects.get(deal=d, purpose=PaymentOrder.Purpose.DEAL_BALANCE)
                pay_order_with_mock(APIClient(), order)
                d.refresh_from_db()
            deals.append(d)

        thread = SupportThread.objects.create(
            member=self.sender,
            state=SupportThread.State.WAITING_MEMBER,
            last_message_at=timezone.now(),
        )
        SupportMessage.objects.create(
            thread=thread,
            author=self.sender,
            from_staff=False,
            body="One",
            deal=deals[0],
            client_message_id=uuid.uuid4(),
        )
        # Warm cache (active business settings / policy).
        _client(self.sender).get(MESSAGES_URL)
        with CaptureQueriesContext(connection) as one_ctx:
            one_resp = _client(self.sender).get(MESSAGES_URL, {"page_size": "50"})
        self.assertEqual(one_resp.status_code, 200)

        # Add 19 more messages across all 5 deliveries (including read staff messages).
        for idx in range(19):
            SupportMessage.objects.create(
                thread=thread,
                author=self.staff if idx % 2 else self.sender,
                from_staff=bool(idx % 2),
                body=f"Msg {idx}",
                deal=deals[idx % len(deals)],
                client_message_id=uuid.uuid4(),
                read_at=timezone.now() if idx % 2 else None,
            )
        with CaptureQueriesContext(connection) as twenty_ctx:
            twenty_resp = _client(self.sender).get(MESSAGES_URL, {"page_size": "50"})
        self.assertEqual(twenty_resp.status_code, 200)
        self.assertEqual(twenty_resp.data["count"], 20)
        self.assertEqual(len(twenty_resp.data["deals"]), 5)
        self.assertEqual(len(twenty_ctx.captured_queries), len(one_ctx.captured_queries))
