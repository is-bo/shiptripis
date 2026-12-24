"""SC section 1: photos in the sender-traveler chat."""

from __future__ import annotations

import hashlib
import json
import uuid
from datetime import timedelta
from io import BytesIO
from unittest.mock import patch
from urllib.parse import parse_qs, urlparse

import pytest
from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, connection, transaction
from django.test import Client, TestCase, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone
from PIL import Image
from rest_framework.throttling import ScopedRateThrottle

from apps.accounts.models import UserBlock
from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder
from apps.admin_helper import tasks as helper_tasks
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.chat.models import CHAT_PHOTO_PREFIX, ChatMessage, ChatMessageReport
from apps.chat.moderation import available_decisions, decide, file_report
from apps.core import channels
from apps.core.contact_retention import purge_chat
from apps.core.models import RetentionHold
from apps.core.storage import make_key, storage_for
from apps.core.stored_photos import (
    MAX_UPLOAD_BYTES,
    OBJECT_JOB_PREFIX,
    UPLOAD_CHECK_DELAY,
    delete_if_unreferenced,
    handle_object_delete_job,
)
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.test_stored_images_without_metadata import (
    animated_png,
    bomb_png,
    corrupt_jpeg,
    metadata_left,
    photo_with_gps,
)
from apps.core.tests.test_throttles import base_rates
from apps.discovery.tests.support import STATIC_STORES
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.jobs import PermanentJobError, run_due_jobs
from apps.finance.models import PaymentOrder, ScheduledJob
from apps.finance.tests.factories import build_scenario, pay_order_with_mock, refund_posting_share
from apps.notifications.models import Notification, PushDevice
from apps.notifications.push import enqueue_fcm_for_event
from apps.notifications.tests.factories import push_device
from apps.notifications.tests.test_push import _RedisRecorder

from .test_chat import _client, _funded_thread, _user

pytestmark = pytest.mark.usefixtures("simulated_stripe")

MESSAGE_KEYS = {
    "id",
    "match_id",
    "sender_id",
    "body",
    "removed",
    "photo",
    "photo_expired",
    "client_message_id",
    "created_at",
    "read_at",
}
EVENT_KEYS = {
    "message_id",
    "match_id",
    "sender_id",
    "body",
    "has_photo",
    "created_at",
    "client_message_id",
}


def upload_file(body: bytes, content_type: str = "image/jpeg", name: str = "pic.jpg"):
    return SimpleUploadedFile(name, body, content_type=content_type)


def _seed_chat_roles() -> None:
    """Restore admin role groups if an earlier TransactionTestCase truncated them."""

    from importlib import import_module

    from django.apps import apps as registry
    from django.contrib.auth.models import Group

    if Group.objects.filter(
        name="Trust / Verification", permissions__codename="moderate_chat"
    ).exists():
        return
    with connection.schema_editor() as editor:
        import_module("apps.admin_panel.migrations.0002_seed_roles").seed_roles(
            registry, editor
        )
        import_module(
            "apps.admin_panel.migrations.0009_moderate_chat_capability"
        ).seed(registry, editor)


class ChatPhotoTestBase(TestCase):
    def setUp(self):
        super().setUp()
        cache.clear()
        seed_business_settings()
        _seed_chat_roles()
        self.store = StoreRecorder()
        patcher = self.store.patch()
        patcher.start()
        self.addCleanup(patcher.stop)
        self.scenario, self.match = _funded_thread(self.client, f"chatp-{uuid.uuid4().hex[:6]}")
        self.sender = self.scenario.sender
        self.traveler = self.scenario.traveler
        self.url = reverse("chat-messages", args=[self.match.pk])

    def send_photo(
        self,
        user=None,
        *,
        body: str | None = None,
        photo=None,
        client_id: str | None = "auto",
        extra_files: dict | None = None,
        url: str | None = None,
    ):
        payload: dict = {}
        if body is not None:
            payload["body"] = body
        if client_id == "auto":
            payload["client_message_id"] = str(uuid.uuid4())
        elif client_id is not None:
            payload["client_message_id"] = client_id
        if photo is not None:
            payload["photo"] = photo
        if extra_files:
            payload.update(extra_files)
        return _client(user or self.sender).post(url or self.url, payload, format="multipart")


class ChatPhotoSendTests(ChatPhotoTestBase):
    def test_send_photo_only_strips_metadata_schedules_job_and_publishes_minimal_event(self):
        raw = photo_with_gps(orientation=6)
        cid = str(uuid.uuid4())
        seen_before_put: list[tuple[str, str]] = []

        def before_put(key):
            job = ScheduledJob.objects.get(key=f"{OBJECT_JOB_PREFIX}:upload:{key}")
            seen_before_put.append((job.status, key))

        self.store.before_put = before_put
        with patch("apps.chat.views.redis_bus.publish_after_commit") as pub:
            resp = self.send_photo(photo=upload_file(raw), client_id=cid)

        self.assertEqual(resp.status_code, 201, resp.data)
        self.assertEqual(set(resp.data), MESSAGE_KEYS)
        msg = ChatMessage.objects.get(pk=resp.data["id"])
        self.assertEqual(msg.body, "")
        self.assertEqual(msg.photo_sha256, hashlib.sha256(raw).hexdigest())
        self.assertTrue(msg.photo_key.startswith(f"{CHAT_PHOTO_PREFIX}/"))
        self.assertNotIn(str(self.sender.pk), msg.photo_key.split("/"))
        self.assertNotIn(str(self.match.pk), msg.photo_key.split("/"))
        self.assertEqual(seen_before_put, [(ScheduledJob.Status.PENDING, msg.photo_key)])

        stored = self.store.objects[msg.photo_key]
        self.assertEqual(metadata_left(stored), [])
        with Image.open(BytesIO(stored)) as img:
            self.assertEqual(img.format, "JPEG")
            self.assertEqual(img.size, (600, 800))
        self.assertEqual((msg.photo_width, msg.photo_height), (600, 800))

        self.assertEqual(resp.data["photo"]["width"], 600)
        self.assertEqual(resp.data["photo"]["height"], 800)
        self.assertFalse(resp.data["photo_expired"])
        self.assertFalse(resp.data["removed"])
        parsed = urlparse(resp.data["photo"]["url"])
        self.assertTrue(parsed.path.endswith("/" + msg.photo_key))
        qs = parse_qs(parsed.query)
        self.assertEqual(qs.get("X-Amz-Expires", qs.get("Expires")), ["600"])

        args, kwargs = pub.call_args
        self.assertEqual(args[0], channels.CHAT_MESSAGE_NEW)
        self.assertEqual(set(args[1]), EVENT_KEYS)
        self.assertEqual(args[1]["has_photo"], True)
        self.assertEqual(args[1]["body"], "")
        self.assertNotIn(msg.photo_key, json.dumps(args[1]))
        self.assertNotIn(msg.photo_bucket, json.dumps(args[1]))
        self.assertEqual(kwargs["targets"], [self.traveler.pk, self.sender.pk])

        # The upload check job keeps a live row's object.
        report = run_due_jobs(at=timezone.now() + UPLOAD_CHECK_DELAY * 2)
        self.assertEqual(report.failed, 0)
        job = ScheduledJob.objects.get(key=f"{OBJECT_JOB_PREFIX}:upload:{msg.photo_key}")
        self.assertEqual(job.last_result, "referenced")
        self.assertIn(msg.photo_key, self.store.objects)

    def test_send_photo_with_text_and_json_text_unchanged(self):
        with patch("apps.chat.views.redis_bus.publish_after_commit") as pub:
            resp = self.send_photo(body="  here it is  ", photo=upload_file(photo_with_gps()))
        self.assertEqual(resp.status_code, 201, resp.data)
        self.assertEqual(set(resp.data), MESSAGE_KEYS)
        self.assertEqual(resp.data["body"], "here it is")
        self.assertIsNotNone(resp.data["photo"])
        self.assertEqual(set(pub.call_args.args[1]), EVENT_KEYS)
        self.assertTrue(pub.call_args.args[1]["has_photo"])

        with patch("apps.chat.views.redis_bus.publish_after_commit") as pub_text:
            text_resp = _client(self.sender).post(
                self.url, {"body": "plain text"}, format="json"
            )
        self.assertEqual(text_resp.status_code, 201, text_resp.data)
        self.assertEqual(set(text_resp.data), MESSAGE_KEYS)
        self.assertIsNone(text_resp.data["photo"])
        self.assertFalse(text_resp.data["photo_expired"])
        self.assertEqual(set(pub_text.call_args.args[1]), EVENT_KEYS)
        self.assertFalse(pub_text.call_args.args[1]["has_photo"])

    def test_replay_and_conflicts_skip_decode_and_storage(self):
        raw = photo_with_gps()
        cid = str(uuid.uuid4())
        first = self.send_photo(body="box", photo=upload_file(raw), client_id=cid)
        self.assertEqual(first.status_code, 201, first.data)
        self.assertEqual(len(self.store.objects), 1)

        with (
            patch("apps.core.stored_photos.jpeg_without_metadata") as clean,
            patch("apps.core.stored_photos.storage_for") as store_for,
        ):
            replay = self.send_photo(body="box", photo=upload_file(raw), client_id=cid)
            other_photo = self.send_photo(
                body="box", photo=upload_file(photo_with_gps(size=(400, 300))), client_id=cid
            )
            other_body = self.send_photo(body="other", photo=upload_file(raw), client_id=cid)
            clean.assert_not_called()
            store_for.assert_not_called()

        self.assertEqual(replay.status_code, 200)
        self.assertEqual(replay.data["id"], first.data["id"])
        self.assertEqual((other_photo.status_code, other_photo.data["code"]), (409, "chat_idempotency_conflict"))
        self.assertEqual((other_body.status_code, other_body.data["code"]), (409, "chat_idempotency_conflict"))

        text_conflict = _client(self.sender).post(
            self.url, {"body": "box", "client_message_id": cid}, format="json"
        )
        self.assertEqual(
            (text_conflict.status_code, text_conflict.data["code"]),
            (409, "chat_idempotency_conflict"),
        )
        self.assertEqual(len(self.store.objects), 1)

    def test_rejects_bad_images_multiple_files_missing_client_id_and_oversize(self):
        for bad in (corrupt_jpeg(), animated_png(), bomb_png(), b""):
            with self.subTest(kind=len(bad)):
                resp = self.send_photo(photo=upload_file(bad))
                self.assertEqual(resp.status_code, 400, resp.data)
                self.assertEqual(resp.data["code"], "chat_photo_invalid")

        two_same = self.send_photo(photo=[upload_file(photo_with_gps()), upload_file(photo_with_gps())])
        two_diff = self.send_photo(
            photo=upload_file(photo_with_gps()),
            extra_files={"other": upload_file(photo_with_gps())},
        )
        wrong_field = self.send_photo(extra_files={"other": upload_file(photo_with_gps())})
        for resp in (two_same, two_diff, wrong_field):
            self.assertEqual(resp.status_code, 400, resp.data)

        for missing in (None, ""):
            resp = self.send_photo(photo=upload_file(photo_with_gps()), client_id=missing)
            self.assertEqual(resp.status_code, 400, resp.data)
            self.assertEqual(resp.data["code"], "chat_photo_needs_client_id")

        with patch(
            "django.core.files.uploadhandler.TemporaryUploadedFile",
            side_effect=AssertionError("spilled to disk"),
        ):
            over = self.send_photo(photo=upload_file(b"\xff\xd8\xff" + b"\0" * MAX_UPLOAD_BYTES))
        self.assertEqual(over.status_code, 400, over.data)
        self.assertEqual(over.data["code"], "chat_photo_invalid")
        self.assertEqual(self.store.objects, {})
        self.assertEqual(ChatMessage.objects.count(), 0)

    def test_access_gates_fail_before_decode_or_storage(self):
        stranger = _user("chatp-stranger@example.com", "8")
        missing_url = reverse("chat-messages", args=[999_999_999])
        unpaid_scenario = build_scenario(prefix="chatp-unpaid")
        refund_posting_share(unpaid_scenario.delivery_request)
        unpaid_deal = unpaid_scenario.accept()
        unpaid_url = reverse("chat-messages", args=[unpaid_deal.match_id])

        with (
            patch("apps.core.stored_photos.jpeg_without_metadata") as clean,
            patch("apps.core.stored_photos.storage_for") as store_for,
        ):
            self.assertEqual(
                self.send_photo(photo=upload_file(photo_with_gps()), url=missing_url).status_code,
                404,
            )
            self.assertEqual(
                self.send_photo(user=stranger, photo=upload_file(photo_with_gps())).status_code,
                403,
            )
            unpaid = self.send_photo(
                user=unpaid_scenario.sender,
                photo=upload_file(photo_with_gps()),
                url=unpaid_url,
            )
            self.assertEqual((unpaid.status_code, unpaid.data["reason"]), (402, "payment_pending"))

            UserBlock.objects.create(blocker=self.traveler, blocked=self.sender)
            blocked = self.send_photo(photo=upload_file(photo_with_gps()))
            self.assertEqual((blocked.status_code, blocked.data["reason"]), (403, "blocked"))
            clean.assert_not_called()
            store_for.assert_not_called()

        self.assertEqual(self.store.objects, {})

    def test_eligibility_lost_between_storing_and_locking_releases_object(self):
        uploaded_keys: list[str] = []

        def block_during_put(key):
            uploaded_keys.append(key)
            UserBlock.objects.create(blocker=self.traveler, blocked=self.sender)

        self.store.before_put = block_during_put
        with self.captureOnCommitCallbacks(execute=True):
            resp = self.send_photo(photo=upload_file(photo_with_gps()))

        self.assertEqual((resp.status_code, resp.data["reason"]), (403, "blocked"))
        self.assertEqual(len(uploaded_keys), 1)
        self.assertEqual(self.store.objects, {})
        self.assertIn(uploaded_keys[0], self.store.deleted)
        self.assertEqual(ChatMessage.objects.count(), 0)

    def test_throttle_scope_defaults_and_isolation(self):
        rates = base_rates()
        self.assertEqual(rates["chat_photo"], "60/hour")
        self.assertEqual(rates["chat_message"], "60/min")

        with patch.dict(
            ScopedRateThrottle.THROTTLE_RATES, {"chat_photo": "1/hour", "chat_message": "5/min"}
        ):
            self.assertEqual(self.send_photo(photo=upload_file(photo_with_gps())).status_code, 201)
            self.assertEqual(self.send_photo(photo=upload_file(photo_with_gps())).status_code, 429)
            self.assertEqual(
                _client(self.sender).post(self.url, {"body": "still allowed"}, format="json").status_code,
                201,
            )


class ChatPhotoReadPushModerationTests(ChatPhotoTestBase):
    def test_both_parties_get_signed_url_stranger_refused_and_queries_flat(self):
        stranger = _user("chatp-read-stranger@example.com", "9")
        first = self.send_photo(photo=upload_file(photo_with_gps()))
        self.assertEqual(first.status_code, 201)
        msg = ChatMessage.objects.get(pk=first.data["id"])

        for viewer in (self.sender, self.traveler):
            resp = _client(viewer).get(self.url)
            self.assertEqual(resp.status_code, 200)
            row = resp.data["results"][0]
            self.assertEqual(set(row), MESSAGE_KEYS)
            self.assertTrue(urlparse(row["photo"]["url"]).path.endswith("/" + msg.photo_key))
            for secret in ("photo_key", "photo_bucket", "photo_sha256"):
                self.assertNotIn(secret, row)

        self.assertEqual(_client(stranger).get(self.url).status_code, 403)

        # Warm caches then measure 1 photo message vs 5 photo messages.
        _client(self.sender).get(self.url)
        with CaptureQueriesContext(connection) as one_ctx:
            self.assertEqual(_client(self.sender).get(self.url).status_code, 200)
        for _ in range(4):
            self.assertEqual(self.send_photo(photo=upload_file(photo_with_gps())).status_code, 201)
        with CaptureQueriesContext(connection) as five_ctx:
            resp = _client(self.sender).get(self.url)
            self.assertEqual(resp.status_code, 200)
            self.assertEqual(sum(1 for row in resp.data["results"] if row["photo"]), 5)
        self.assertEqual(len(five_ctx.captured_queries), len(one_ctx.captured_queries))

    def test_threads_last_message_has_photo_tracks_last_visible_message(self):
        def row():
            rows = _client(self.traveler).get(reverse("chat-threads")).data["results"]
            return next(item for item in rows if item["match_id"] == self.match.pk)

        self.assertFalse(row()["last_message_has_photo"])
        _client(self.sender).post(self.url, {"body": "text only"}, format="json")
        self.assertFalse(row()["last_message_has_photo"])
        photo_msg = self.send_photo(photo=upload_file(photo_with_gps()))
        self.assertEqual(photo_msg.status_code, 201)
        self.assertTrue(row()["last_message_has_photo"])

    @override_settings(FCM_ENABLED=True)
    @patch("apps.core.redis_bus.get_client")
    def test_push_copy_for_photo_only_message_in_all_languages(self, get_client):
        recorder = _RedisRecorder()
        get_client.return_value = recorder
        for lang, expected_title in (
            ("en", "The sender sent you a photo"),
            ("fr", "L’expéditeur vous a envoyé une photo"),
            ("ar", "أرسل إليك المُرسِل صورة"),
        ):
            member = _user(f"chatp-push-{lang}@example.com", lang)
            member.preferred_language = lang
            member.save(update_fields=["preferred_language"])
            push_device(
                user=member,
                installation_id=uuid.uuid4(),
                token=f"tok-{lang}-1234567890",
                platform=PushDevice.Platform.ANDROID,
            )
            event_id = f"photo-{lang}"
            Notification.objects.create(
                recipient=member, channel=channels.CHAT_MESSAGE_NEW, event_id=event_id
            )
            count = enqueue_fcm_for_event(
                channel=channels.CHAT_MESSAGE_NEW,
                event_id=event_id,
                payload={
                    "match_id": self.match.pk,
                    "message_id": 1,
                    "body": "",
                    "has_photo": True,
                    "photo_key": "chat-photos/secret.jpg",
                    "photo_bucket": "media",
                    "url": "https://secret.invalid/signed",
                },
                targets=[member.pk],
            )
            self.assertEqual(count, 1)
            payload = json.loads(recorder.entries[-1][1]["payload"])
            self.assertEqual((payload["title"], payload["body"]), (expected_title, ""))
            dumped = json.dumps(payload["data"])
            for secret in ("secret", "photo_key", "photo_bucket", "url"):
                self.assertNotIn(secret, dumped)

    def test_report_remove_and_restore_photo_only_message(self):
        sent = self.send_photo(photo=upload_file(photo_with_gps()))
        self.assertEqual(sent.status_code, 201)
        msg = ChatMessage.objects.get(pk=sent.data["id"])
        inbox = Notification.objects.create(
            recipient=self.traveler,
            channel=channels.CHAT_MESSAGE_NEW,
            event_id="evt-photo-mod",
            payload={"message_id": msg.pk, "body": "", "has_photo": True},
        )
        report, created = file_report(
            message=msg, reporter=self.traveler, reason="inappropriate", note="bad photo"
        )
        self.assertTrue(created)
        self.assertEqual(report.status, ChatMessageReport.Status.OPEN)

        trust = _user("chatp-trust@example.com", "t")
        trust.is_staff = True
        trust.save(update_fields=["is_staff"])
        assign_admin_roles(trust, [AdminRole.TRUST])

        decide(message_id=msg.pk, actor=trust, action="remove", reason="Offensive")
        msg.refresh_from_db()
        inbox.refresh_from_db()
        self.assertIsNotNone(msg.removed_at)
        self.assertIn(msg.photo_key, self.store.objects)
        self.assertNotIn("has_photo", inbox.payload)

        for viewer in (self.sender, self.traveler):
            row = _client(viewer).get(self.url).data["results"][0]
            self.assertEqual((row["body"], row["removed"], row["photo"], row["photo_expired"]), ("", True, None, False))
        thread = next(
            r for r in _client(self.traveler).get(reverse("chat-threads")).data["results"]
            if r["match_id"] == self.match.pk
        )
        self.assertEqual((thread["last_message_has_photo"], thread["last_message_removed"]), (False, True))

        # Staff can still restore the photo message and its stored object.
        decide(message_id=msg.pk, actor=trust, action="restore", reason="Mistake")
        row = _client(self.sender).get(self.url).data["results"][0]
        self.assertFalse(row["removed"])
        self.assertIsNotNone(row["photo"])
        self.assertTrue(urlparse(row["photo"]["url"]).path.endswith("/" + msg.photo_key))

    def test_purge_clears_photo_and_object_respects_holds_and_marks_photo_expired(self):
        sent = self.send_photo(body="with caption", photo=upload_file(photo_with_gps()))
        self.assertEqual(sent.status_code, 201)
        msg = ChatMessage.objects.get(pk=sent.data["id"])
        original_key = msg.photo_key
        inbox = Notification.objects.create(
            recipient=self.traveler,
            channel=channels.CHAT_MESSAGE_NEW,
            event_id="evt-purge",
            payload={"message_id": msg.pk, "body": "with caption", "has_photo": True},
        )
        from django.db.models import Q

        from apps.finance.models import PaymentAttempt, Payout

        deal = Deal.objects.get(match=self.match)
        long_ago = timezone.now() - timedelta(days=200)
        Deal.objects.filter(pk=deal.pk).update(
            status=Deal.Status.CANCELLED,
            cancelled_at=long_ago,
        )
        ChatMessage.objects.filter(pk=msg.pk).update(created_at=long_ago)
        orders = PaymentOrder.objects.filter(
            Q(deal_id=deal.pk)
            | Q(credited_into__deal_id=deal.pk)
            | Q(delivery_request_id=deal.delivery_request_id)
        )
        orders.update(status=PaymentOrder.Status.PAID, updated_at=long_ago)
        Payout.objects.filter(deal_id=deal.pk).update(
            status=Payout.Status.CANCELLED, updated_at=long_ago
        )
        PaymentAttempt.objects.filter(order__in=orders).update(
            succeeded_at=long_ago, updated_at=long_ago
        )
        now = timezone.now()
        cutoff = now - timedelta(days=90)

        hold = RetentionHold.objects.create(user=self.sender, reference="hold-1")
        with self.captureOnCommitCallbacks(execute=True):
            purge_chat(cutoff=cutoff, now=now, limit=10)
        msg.refresh_from_db()
        self.assertEqual(msg.photo_key, original_key)
        self.assertIn(original_key, self.store.objects)

        hold.released_at = now
        hold.save(update_fields=["released_at"])
        with self.captureOnCommitCallbacks(execute=True):
            purge_chat(cutoff=cutoff, now=now, limit=10)
        msg.refresh_from_db()
        inbox.refresh_from_db()
        self.assertEqual((msg.body, msg.photo_key, msg.photo_bucket, msg.photo_sha256), ("", "", "", ""))
        self.assertIsNotNone(msg.removed_at)
        self.assertIsNotNone(msg.photo_width)
        self.assertNotIn(original_key, self.store.objects)
        self.assertNotIn("body", inbox.payload)
        self.assertNotIn("has_photo", inbox.payload)

        row = _client(self.sender).get(self.url).data["results"][0]
        self.assertEqual((row["body"], row["removed"], row["photo"], row["photo_expired"]), ("", True, None, True))
        self.assertFalse(any(available_decisions(msg, 0).values()))
        with self.assertRaises(Exception) as exc:
            file_report(message=msg, reporter=self.traveler, reason="spam", note="")
        self.assertEqual(getattr(exc.exception, "code", None), "message_expired")

    def test_db_constraint_and_shared_registry(self):
        with self.assertRaises(IntegrityError), transaction.atomic():
            ChatMessage.objects.create(
                match=self.match, sender=self.sender, body="bad", photo_key="chat-photos/a.jpg"
            )
        with self.assertRaises(IntegrityError), transaction.atomic():
            ChatMessage.objects.create(
                match=self.match,
                sender=self.sender,
                body="bad",
                photo_key="",
                photo_width=10,
                photo_height=10,
            )

        bucket = storage_for("media").require_bucket()
        key = make_key(CHAT_PHOTO_PREFIX, "jpg")
        self.store.objects[key] = b"img"
        msg = ChatMessage.objects.create(
            match=self.match,
            sender=self.sender,
            photo_bucket=bucket,
            photo_key=key,
            photo_width=10,
            photo_height=10,
        )
        self.assertEqual(delete_if_unreferenced(bucket, key), "referenced")
        self.assertEqual(handle_object_delete_job({"bucket": bucket, "key": key}), "referenced")
        ChatMessage.objects.filter(pk=msg.pk).update(
            photo_key="", photo_bucket="", removed_at=timezone.now()
        )
        self.assertEqual(delete_if_unreferenced(bucket, key), "deleted")
        self.assertNotIn(key, self.store.objects)
        with self.assertRaises(ValueError):
            delete_if_unreferenced(bucket, "unknown/abc.jpg")
        with self.assertRaises(PermanentJobError):
            handle_object_delete_job({"bucket": bucket, "key": "unknown/abc.jpg"})


@override_settings(STORAGES=STATIC_STORES)
class StaffChatReportPhotoTests(ChatPhotoTestBase):
    def setUp(self):
        super().setUp()
        self.bucket = storage_for("media").require_bucket()
        self.messages = []
        for idx in range(15):
            kwargs = {}
            if idx in (0, 2, 7, 12, 14):
                key = make_key(CHAT_PHOTO_PREFIX, "jpg")
                self.store.objects[key] = b"jpeg"
                kwargs = {
                    "photo_bucket": self.bucket,
                    "photo_key": key,
                    "photo_sha256": f"{idx:064d}",
                    "photo_width": 100,
                    "photo_height": 100,
                }
            self.messages.append(
                ChatMessage.objects.create(
                    match=self.match,
                    sender=self.traveler if idx % 2 else self.sender,
                    body="" if idx == 7 else f"msg {idx}",
                    **kwargs,
                )
            )
        self.reported = self.messages[7]
        file_report(message=self.reported, reporter=self.sender, reason="inappropriate", note="check")

        enable_mock_rail()
        other_scenario = build_scenario(prefix="chatp-other")
        other_deal = other_scenario.accept()
        if other_deal.status != Deal.Status.FUNDED:
            order = PaymentOrder.objects.get(
                deal=other_deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
            )
            pay_order_with_mock(self.client, order)
        other_key = make_key(CHAT_PHOTO_PREFIX, "jpg")
        self.other_msg = ChatMessage.objects.create(
            match=other_deal.match,
            sender=other_scenario.sender,
            photo_bucket=self.bucket,
            photo_key=other_key,
            photo_width=100,
            photo_height=100,
        )

        self.trust = _user("chatp-staff-trust@example.com", "st")
        self.trust.is_staff = True
        self.trust.save(update_fields=["is_staff"])
        assign_admin_roles(self.trust, [AdminRole.TRUST])
        self.ops = _user("chatp-staff-ops@example.com", "so")
        self.ops.is_staff = True
        self.ops.save(update_fields=["is_staff"])
        assign_admin_roles(self.ops, [AdminRole.OPS])

    def _console(self, user):
        client = Client()
        staff_login(client, user)
        return client

    def _photo_url(self, reported_id, target_id):
        return reverse("admin_console:chat-report-photo", args=(reported_id, target_id))

    def test_route_refused_in_helper_tasks(self):
        self.assertIn("chat-report-photo", helper_tasks.NO_TASK)

    def test_allowed_messages_redirect_with_headers_and_audit_and_template_renders_img(self):
        client = self._console(self.trust)
        detail = client.get(reverse("admin_console:chat-report-detail", args=(self.reported.pk,)))
        self.assertEqual(detail.status_code, 200)
        self.assertContains(detail, f'src="{self._photo_url(self.reported.pk, self.reported.pk)}"')
        self.assertContains(detail, 'alt="Photo attached to the reported message"')
        self.assertContains(detail, f'src="{self._photo_url(self.reported.pk, self.messages[2].pk)}"')

        for idx in (2, 7, 12):
            target = self.messages[idx]
            resp = client.get(self._photo_url(self.reported.pk, target.pk))
            self.assertEqual(resp.status_code, 302)
            self.assertTrue(urlparse(resp["Location"]).path.endswith("/" + target.photo_key))
            self.assertEqual(resp["Cache-Control"], "no-store")
            self.assertEqual(resp["Referrer-Policy"], "no-referrer")
            audit = AdminAuditLog.objects.get(action="chat.photo_viewed", target_id=str(target.pk))
            self.assertNotIn(target.photo_key, json.dumps(audit.metadata))
            self.assertNotIn(self.bucket, json.dumps(audit.metadata))

    def test_out_of_context_other_match_text_only_and_unauthorized_are_refused(self):
        client = self._console(self.trust)
        for bad_target in (self.messages[0], self.messages[14], self.other_msg, self.messages[6]):
            self.assertEqual(client.get(self._photo_url(self.reported.pk, bad_target.pk)).status_code, 404)
        self.assertEqual(
            client.get(self._photo_url(self.messages[2].pk, self.messages[2].pk)).status_code,
            404,
        )

        self.assertEqual(
            self._console(self.ops).get(self._photo_url(self.reported.pk, self.reported.pk)).status_code,
            403,
        )

        self.sender.is_staff = True
        self.sender.save(update_fields=["is_staff"])
        assign_admin_roles(self.sender, [AdminRole.TRUST])
        own = self._console(self.sender)
        self.assertEqual(own.get(self._photo_url(self.reported.pk, self.reported.pk)).status_code, 403)
        own_page = own.get(reverse("admin_console:chat-report-detail", args=(self.reported.pk,)))
        self.assertNotContains(own_page, f"/trust/chat-reports/{self.reported.pk}/photo/")
