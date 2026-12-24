"""Tests for Wassla Support services, rules, evidence, events, push and switch."""

from __future__ import annotations

import json
import uuid
from unittest.mock import patch

import pytest
from django.core.cache import cache
from django.core.exceptions import PermissionDenied
from django.test import TestCase, override_settings

from apps.accounts.models import User
from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder
from apps.admin_panel.models import AdminAuditLog
from apps.core import channels
from apps.core.marketplace_policy import InvalidMarketplacePolicy, MarketplacePolicy
from apps.core.storage import ObjectStore
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.test_stored_images_without_metadata import metadata_left, photo_with_gps
from apps.disputes.models import DisputeEvidence
from apps.notifications.models import Notification, PushDevice
from apps.notifications.push import enqueue_fcm_for_event
from apps.notifications.wording import _COPY
from apps.notifications.resolution import resolved_notifications
from apps.notifications.tests.factories import push_device
from apps.notifications.tests.test_push import _RedisRecorder
from apps.support import services, topics
from apps.support.models import SupportMessage, SupportThread

from .world import (
    draft,
    make_deal,
    make_member,
    make_staff,
    make_unpaid_deal,
    mark_dispute_resolved,
    photo_upload,
    seed_support_roles,
    set_support_chat_enabled,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class SupportServiceTestBase(TestCase):
    def setUp(self):
        super().setUp()
        cache.clear()
        seed_business_settings()
        seed_support_roles()
        self.store = StoreRecorder()
        patcher = self.store.patch()
        patcher.start()
        self.addCleanup(patcher.stop)
        self.member = make_member("amina")
        self.other = make_member("karim", full_name="Karim Saidi")
        self.support = make_staff("support", "lina")
        self.trust = make_staff("trust_verification", "omar", full_name="Omar Mansour")
        self.ops = make_staff("ops", "ops")


class SupportSendTests(SupportServiceTestBase):
    def test_first_replay_and_conflict(self):
        cid = uuid.uuid4()
        raw = photo_with_gps(orientation=6)
        msg, created = services.send_from_member(
            self.member, draft("Where is my parcel?", photo=photo_upload(raw), client_id=cid)
        )
        self.assertTrue(created)
        thread = SupportThread.objects.get(member=self.member)
        self.assertEqual(thread.state, SupportThread.State.WAITING_US)
        self.assertEqual(thread.waiting_since, msg.created_at)
        self.assertEqual(thread.last_message_at, msg.created_at)
        self.assertTrue(msg.photo_key.startswith(f"{services.PHOTO_PREFIX}/"))
        self.assertEqual(metadata_left(self.store.objects[msg.photo_key]), [])

        with patch("apps.core.stored_photos.storage_for") as store_for:
            replay, replay_created = services.send_from_member(
                self.member, draft("Where is my parcel?", photo=photo_upload(raw), client_id=cid)
            )
            store_for.assert_not_called()
        self.assertFalse(replay_created)
        self.assertEqual(replay.pk, msg.pk)
        self.assertEqual(SupportMessage.objects.count(), 1)

        for bad in (
            draft("Changed body", photo=photo_upload(raw), client_id=cid),
            draft("Where is my parcel?", client_id=cid),
            draft("Where is my parcel?", photo=photo_upload(photo_with_gps(size=(300, 200))), client_id=cid),
        ):
            with self.assertRaises(services.SupportError) as exc:
                services.send_from_member(self.member, bad)
            self.assertEqual((exc.exception.code, exc.exception.status), ("support_idempotency_conflict", 409))

    def test_delivery_gates_empty_too_long_switch_off_and_deleted_member(self):
        foreign_scenario, _ = make_deal(self.client, "foreign")
        unpaid_scenario, unpaid_deal = make_unpaid_deal("unpaid")
        own_scenario, _ = make_deal(self.client, "own")

        for deal_id in (foreign_scenario.deal.pk, unpaid_deal.pk):
            target = self.member if deal_id == foreign_scenario.deal.pk else unpaid_scenario.sender
            with self.assertRaises(services.SupportError) as exc:
                services.send_from_member(target, draft("help", deal_id=deal_id))
            self.assertEqual((exc.exception.code, exc.exception.status), ("support_delivery_unknown", 404))

        msg, created = services.send_from_member(
            own_scenario.sender, draft("about mine", deal_id=own_scenario.deal.pk)
        )
        self.assertTrue(created)
        self.assertEqual(msg.deal_id, own_scenario.deal.pk)

        with self.assertRaises(services.SupportError) as exc:
            services.send_from_member(self.member, draft(""))
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_message_empty", 400))

        with self.assertRaises(services.SupportError) as exc:
            services.send_from_member(self.member, draft("x" * (services.MAX_BODY + 1)))
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_message_too_long", 400))

        set_support_chat_enabled(False)
        with self.assertRaises(services.SupportError) as exc:
            services.send_from_member(self.member, draft("hi", photo=photo_upload()))
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_chat_off", 409))
        self.assertEqual(self.store.objects, {})
        set_support_chat_enabled(True)

        User.objects.filter(pk=self.member.pk).update(is_active=False)
        with self.assertRaises(services.SupportError) as exc:
            services.send_from_member(self.member, draft("hi"))
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_member_unavailable", 410))

    def test_photo_stored_then_refused_is_released(self):
        uploaded_keys: list[str] = []

        def deactivate_during_put(key):
            uploaded_keys.append(key)
            User.objects.filter(pk=self.member.pk).update(is_active=False)

        self.store.before_put = deactivate_during_put
        with self.captureOnCommitCallbacks(execute=True):
            with self.assertRaises(services.SupportError) as exc:
                services.send_from_member(self.member, draft("hi", photo=photo_upload()))
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_member_unavailable", 410))
        self.assertEqual(len(uploaded_keys), 1)
        self.assertEqual(self.store.objects, {})
        self.assertIn(uploaded_keys[0], self.store.deleted)
        self.assertEqual(SupportMessage.objects.count(), 0)


class SupportStateAndStaffTests(SupportServiceTestBase):
    def test_state_machine_member_and_staff_and_assignee_cleared_on_solve(self):
        with self.assertRaises(services.SupportError) as exc:
            services.take(self.support, self.member.pk)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_nothing_open", 409))
        with self.assertRaises(services.SupportError) as exc:
            services.solve(self.support, self.member.pk, seen=0)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_nothing_open", 409))

        m1, _ = services.send_from_member(self.member, draft("First"))
        thread = SupportThread.objects.get(member=self.member)
        first_wait = thread.waiting_since

        m2, _ = services.send_from_member(self.member, draft("Second"))
        thread.refresh_from_db()
        self.assertEqual(thread.state, SupportThread.State.WAITING_US)
        self.assertEqual(thread.waiting_since, first_wait)
        self.assertEqual(thread.last_message_at, m2.created_at)

        r1, created = services.reply(
            self.support, self.member.pk, draft("Private answer text"), seen=m2.pk
        )
        self.assertTrue(created)
        thread.refresh_from_db()
        self.assertEqual(thread.state, SupportThread.State.WAITING_MEMBER)
        self.assertIsNone(thread.waiting_since)
        self.assertEqual(thread.assignee_id, self.support.pk)

        m3, _ = services.send_from_member(self.member, draft("Follow up"))
        thread.refresh_from_db()
        self.assertEqual(thread.state, SupportThread.State.WAITING_US)
        self.assertEqual(thread.waiting_since, m3.created_at)
        self.assertEqual(thread.assignee_id, self.support.pk)

        services.take(self.trust, self.member.pk)
        thread.refresh_from_db()
        self.assertEqual(thread.assignee_id, self.trust.pk)
        audit_count = AdminAuditLog.objects.count()
        services.take(self.trust, self.member.pk)
        self.assertEqual(AdminAuditLog.objects.count(), audit_count)

        services.solve(self.trust, self.member.pk, seen=m3.pk)
        thread.refresh_from_db()
        self.assertEqual(thread.state, SupportThread.State.SOLVED)
        self.assertIsNone(thread.waiting_since)
        self.assertIsNone(thread.assignee_id)
        self.assertEqual(
            SupportMessage.objects.filter(thread=thread, kind=SupportMessage.Kind.SOLVED).count(),
            1,
        )
        audit_count = AdminAuditLog.objects.count()
        services.solve(self.support, self.member.pk, seen=m3.pk)
        self.assertEqual(AdminAuditLog.objects.count(), audit_count)
        with self.assertRaises(services.SupportError) as exc:
            services.take(self.support, self.member.pk)
        self.assertEqual(exc.exception.code, "support_nothing_open")

        m4, _ = services.send_from_member(self.member, draft("Reopening"))
        thread.refresh_from_db()
        self.assertEqual(thread.state, SupportThread.State.WAITING_US)
        self.assertEqual(thread.waiting_since, m4.created_at)

        # Audit rows hold states and ids only, never message text or photo keys.
        dumped = json.dumps(
            list(AdminAuditLog.objects.values("before", "after", "metadata", "reason"))
        )
        for secret in ("Private answer text", "First", "Second", "Follow up", "Reopening", services.PHOTO_PREFIX):
            self.assertNotIn(secret, dumped)
        self.assertTrue(
            AdminAuditLog.objects.filter(action="support.replied").exists()
            and AdminAuditLog.objects.filter(action="support.taken").exists()
            and AdminAuditLog.objects.filter(action="support.solved").exists()
        )
        self.assertGreater(m4.pk, m1.pk)
        self.assertGreater(r1.pk, m2.pk)

    def test_staff_refusals_and_audit_has_no_photo_key(self):
        m1, _ = services.send_from_member(self.member, draft("Help"))
        for bad_actor in (self.ops, self.other):
            with self.assertRaises(services.SupportError) as exc:
                services.reply(bad_actor, self.member.pk, draft("no"), seen=m1.pk)
            self.assertEqual((exc.exception.code, exc.exception.status), ("permission_denied", 403))

        # Own case refused even for a colleague who holds answer_support.
        self.support_member = make_staff("support", "self")
        with self.assertRaises(PermissionDenied):
            services.reply(self.support_member, self.support_member.pk, draft("self"), seen=0)

        # Staff target refused.
        with self.assertRaises(services.SupportError) as exc:
            services.reply(self.support, self.trust.pk, draft("staff"), seen=0)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_member_unknown", 404))

        # Newer member message refuses reply (and releases photo) and solve.
        m2, _ = services.send_from_member(self.member, draft("Wait, also this"))
        with self.captureOnCommitCallbacks(execute=True):
            with self.assertRaises(services.SupportError) as exc:
                services.reply(
                    self.support,
                    self.member.pk,
                    draft("stale reply", photo=photo_upload()),
                    seen=m1.pk,
                )
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_newer_message", 409))
        self.assertEqual(self.store.objects, {})
        with self.assertRaises(services.SupportError) as exc:
            services.solve(self.support, self.member.pk, seen=m1.pk)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_newer_message", 409))

        # Reply with a photo writes no photo key/bucket to audit.
        reply_msg, _ = services.reply(
            self.support,
            self.member.pk,
            draft("secret staff text", photo=photo_upload()),
            seen=m2.pk,
        )
        audit = AdminAuditLog.objects.get(action="support.replied")
        dumped = json.dumps({"before": audit.before, "after": audit.after, "metadata": audit.metadata})
        for secret in ("secret staff text", reply_msg.photo_key, reply_msg.photo_bucket, reply_msg.photo_sha256):
            self.assertNotIn(secret, dumped)

        # Taken by another colleague refuses reply and solve.
        with self.assertRaises(services.SupportError) as exc:
            services.reply(self.trust, self.member.pk, draft("mine"), seen=m2.pk)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_taken", 409))
        with self.assertRaises(services.SupportError) as exc:
            services.solve(self.trust, self.member.pk, seen=m2.pk)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_taken", 409))

    def test_button_unavailable_for_each_reason(self):
        pre_pickup, _ = make_deal(self.client, "btn-pre")
        in_transit, _ = make_deal(self.client, "btn-tr", in_carriage=True)
        delivered, _ = make_deal(self.client, "btn-del", delivered=True)
        expired, _ = make_deal(self.client, "btn-exp", expired_window=True)
        disputed, dispute = make_deal(self.client, "btn-dsp", disputed=True)
        resolved_sc, resolved_dispute = make_deal(self.client, "btn-res", disputed=True)
        mark_dispute_resolved(resolved_dispute, self.trust)

        refused = (
            (pre_pickup.sender, "open_dispute", None),
            (pre_pickup.sender, "open_dispute", pre_pickup.deal.pk),
            (expired.sender, "open_dispute", expired.deal.pk),
            (disputed.sender, "open_dispute", disputed.deal.pk),
            (resolved_sc.sender, "open_dispute", resolved_sc.deal.pk),
            (in_transit.sender, "add_evidence", in_transit.deal.pk),
            (resolved_sc.sender, "add_evidence", resolved_sc.deal.pk),
            (pre_pickup.sender, "open_delivery", None),
        )
        for member, button, deal_id in refused:
            with self.subTest(button=button, deal_id=deal_id):
                with self.assertRaises(services.SupportError) as exc:
                    services.reply(
                        self.support,
                        member.pk,
                        draft(button=button, deal_id=deal_id),
                        seen=0,
                    )
                self.assertEqual((exc.exception.code, exc.exception.status), ("support_button_unavailable", 409))

        # Allowed buttons.
        for member, button, deal_id in (
            (in_transit.sender, "open_dispute", in_transit.deal.pk),
            (delivered.sender, "open_dispute", delivered.deal.pk),
            (disputed.sender, "add_evidence", disputed.deal.pk),
            (expired.sender, "open_delivery", expired.deal.pk),
        ):
            with self.subTest(allowed=button, deal_id=deal_id):
                msg, created = services.reply(
                    self.support, member.pk, draft(button=button, deal_id=deal_id), seen=0
                )
                self.assertTrue(created)
                self.assertEqual((msg.kind, msg.button), (SupportMessage.Kind.BUTTON, button))
        self.assertIsNotNone(dispute.pk)


class SupportEvidenceTests(SupportServiceTestBase):
    def test_offer_add_once_decline_decide_twice_and_refusals(self):
        disputed, dispute = make_deal(self.client, "ev-open", disputed=True)
        no_dispute, _ = make_deal(self.client, "ev-none", in_carriage=True)
        resolved_sc, resolved_dispute = make_deal(self.client, "ev-res", disputed=True)
        mark_dispute_resolved(resolved_dispute, self.trust)

        card = topics.cards([disputed.deal], disputed.sender.pk)[disputed.deal.pk]
        self.assertIn(SupportMessage.Button.ADD_EVIDENCE.value, topics.available_buttons(card))

        add_msg, _ = services.send_from_member(
            disputed.sender, draft(photo=photo_upload(), deal_id=disputed.deal.pk)
        )
        decline_msg, _ = services.send_from_member(
            disputed.sender, draft(photo=photo_upload(), deal_id=disputed.deal.pk)
        )
        text_msg, _ = services.send_from_member(
            disputed.sender, draft("only words", deal_id=disputed.deal.pk)
        )
        no_dispute_msg, _ = services.send_from_member(
            no_dispute.sender, draft(photo=photo_upload(), deal_id=no_dispute.deal.pk)
        )
        resolved_msg, _ = services.send_from_member(
            resolved_sc.sender, draft(photo=photo_upload(), deal_id=resolved_sc.deal.pk)
        )
        staff_msg, _ = services.reply(
            self.support, disputed.sender.pk, draft(photo=photo_upload()), seen=text_msg.pk
        )

        # Add once; repeating add is idempotent and leaves exactly one evidence row.
        def _put_evidence(*, bucket, key, body, content_type):
            self.store.objects[key] = body

        with (
            patch.object(ObjectStore, "get", lambda _store, key: self.store.objects[key]),
            patch("apps.disputes.services.put_object", side_effect=_put_evidence),
        ):
            added = services.decide_evidence(disputed.sender, add_msg.pk, add=True)
            self.assertIsNotNone(added.evidence_id)
            again = services.decide_evidence(disputed.sender, add_msg.pk, add=True)
            self.assertEqual(again.evidence_id, added.evidence_id)
            self.assertEqual(DisputeEvidence.objects.filter(dispute=dispute).count(), 1)

        # Opposite choice after add is refused.
        with self.assertRaises(services.SupportError) as exc:
            services.decide_evidence(disputed.sender, add_msg.pk, add=False)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_evidence_decided", 409))

        # Decline once; repeating decline is idempotent; opposite choice is refused.
        declined = services.decide_evidence(disputed.sender, decline_msg.pk, add=False)
        self.assertIsNotNone(declined.evidence_declined_at)
        self.assertEqual(
            services.decide_evidence(disputed.sender, decline_msg.pk, add=False).evidence_declined_at,
            declined.evidence_declined_at,
        )
        with self.assertRaises(services.SupportError) as exc:
            services.decide_evidence(disputed.sender, decline_msg.pk, add=True)
        self.assertEqual((exc.exception.code, exc.exception.status), ("support_evidence_decided", 409))
        self.assertEqual(DisputeEvidence.objects.filter(dispute=dispute).count(), 1)

        # Other member's message and staff message -> 404.
        for msg_id in (add_msg.pk, staff_msg.pk):
            with self.assertRaises(services.SupportError) as exc:
                services.decide_evidence(
                    self.other if msg_id == add_msg.pk else disputed.sender, msg_id, add=True
                )
            self.assertEqual((exc.exception.code, exc.exception.status), ("support_message_unknown", 404))

        # No dispute, resolved dispute, text message -> 409.
        for owner, msg_id in (
            (no_dispute.sender, no_dispute_msg.pk),
            (resolved_sc.sender, resolved_msg.pk),
            (disputed.sender, text_msg.pk),
        ):
            with self.assertRaises(services.SupportError) as exc:
                services.decide_evidence(owner, msg_id, add=True)
            self.assertEqual((exc.exception.code, exc.exception.status), ("support_evidence_unavailable", 409))


class SupportEventBellPushAndPolicyTests(SupportServiceTestBase):
    def test_event_and_bell_exact_key_set_and_resolved_once_read(self):
        with patch("apps.support.services.redis_bus.publish_after_commit", wraps=services.redis_bus.publish_after_commit) as pub:
            msg, _ = services.reply(
                self.support,
                self.member.pk,
                draft("Secret reply text", photo=photo_upload()),
                seen=0,
            )
        channel, payload = pub.call_args.args
        self.assertEqual(channel, channels.SUPPORT_MESSAGE_NEW)
        self.assertEqual(set(payload), {"message_id"})
        self.assertEqual(payload["message_id"], msg.pk)
        self.assertEqual(pub.call_args.kwargs["targets"], [self.member.pk])

        notice = Notification.objects.get(recipient=self.member, channel=channels.SUPPORT_MESSAGE_NEW)
        self.assertEqual(set(notice.payload), {"event_id", "ts", "targets", "message_id"})
        self.assertEqual(notice.payload["message_id"], msg.pk)
        self.assertNotIn("Secret reply text", json.dumps(notice.payload))

        self.assertFalse(resolved_notifications(self.member).get(pk=notice.pk).resolved)
        # Another member cannot mark it read.
        services.mark_read(self.other.pk, [msg.pk])
        self.assertFalse(resolved_notifications(self.member).get(pk=notice.pk).resolved)
        services.mark_read(self.member.pk, [msg.pk])
        self.assertTrue(resolved_notifications(self.member).get(pk=notice.pk).resolved)
        self.assertIsNotNone(SupportMessage.objects.get(pk=msg.pk).read_at)

    @override_settings(FCM_ENABLED=True)
    @patch("apps.core.redis_bus.get_client")
    def test_push_copy_in_three_languages_has_no_content(self, get_client):
        recorder = _RedisRecorder()
        get_client.return_value = recorder
        spec_copy = _COPY[channels.SUPPORT_MESSAGE_NEW]
        for lang in ("en", "fr", "ar"):
            member = make_member(f"push-{lang}", language=lang)
            push_device(
                user=member,
                installation_id=uuid.uuid4(),
                token=f"tok-sup-{lang}-12345678",
                platform=PushDevice.Platform.ANDROID,
            )
            event_id = f"sup-push-{lang}"
            Notification.objects.create(
                recipient=member, channel=channels.SUPPORT_MESSAGE_NEW, event_id=event_id
            )
            count = enqueue_fcm_for_event(
                channel=channels.SUPPORT_MESSAGE_NEW,
                event_id=event_id,
                payload={
                    "message_id": 7,
                    "body": "Secret message text",
                    "photo_key": "support-photos/secret.jpg",
                    "url": "https://secret.invalid/photo",
                },
                targets=[member.pk],
            )
            self.assertEqual(count, 1)
            sent = json.loads(recorder.entries[-1][1]["payload"])
            self.assertEqual((sent["title"], sent["body"]), spec_copy[lang])
            dumped = json.dumps(sent)
            for secret in ("Secret message text", "photo_key", "secret.jpg", "secret.invalid"):
                self.assertNotIn(secret, dumped)

    def test_support_chat_enabled_default_and_strictness(self):
        self.assertTrue(MarketplacePolicy.from_section(None).support_chat_enabled)
        self.assertTrue(MarketplacePolicy.from_section({}).support_chat_enabled)
        self.assertFalse(
            MarketplacePolicy.from_section({"support_chat_enabled": False}).support_chat_enabled
        )
        for bad in (
            {"support_chat_enabled": "true"},
            {"support_chat_enabled": "false"},
            {"support_chat_enabled": 1},
            {"support_chat_enabled": 0},
            {"support_chat_enabled": None},
            {"support_chat_enable": False},
        ):
            with self.subTest(bad=bad):
                with self.assertRaises(InvalidMarketplacePolicy):
                    MarketplacePolicy.from_section(bad)
