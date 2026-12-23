"""Staff pages for Wassla Support (`docs/handoff/SUPPORT_CHAT_ADMIN_CONTRACT.md`)."""

from __future__ import annotations

from datetime import datetime, timedelta
from datetime import timezone as dt_timezone
from io import BytesIO
from unittest.mock import patch
from uuid import uuid4

import pytest
from PIL import Image
from django.contrib.auth import get_user_model
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import connection
from django.test import Client, TestCase, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel import console_menu, staff_alerts, worklist
from apps.admin_panel.models import AdminAuditLog, StaffAlertSetting
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core import stored_photos
from apps.core.stored_photos import PhotoStorageUnavailable
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.tests.phase4_factories import delivered_scenario, fund_scenario
from apps.disputes.models import Dispute
from apps.disputes.services import open_dispute
from apps.notifications.models import OutboundMessage
from apps.support import services
from apps.support.models import SupportMessage, SupportThread

pytestmark = pytest.mark.usefixtures("simulated_stripe")

User = get_user_model()
STATIC_STORES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
}

INBOX_ROW_KEYS = {
    "url",
    "name",
    "language",
    "language_label",
    "preview",
    "has_photo",
    "from_staff",
    "last_message_at",
    "waiting_since",
    "waiting_label",
    "late",
    "assignee",
    "mine",
    "topic",
}
TOPIC_KEYS = {"label", "kind", "tracking_number", "deadline"}
PERSON_KEYS = {
    "id",
    "name",
    "email",
    "language",
    "language_label",
    "verified",
    "deliveries_count",
    "url",
    "is_deleted",
}
CHAT_KEYS = {"state", "waiting_since", "late", "assignee", "mine", "assigned_to_other"}
MESSAGE_KEYS = {
    "id",
    "at",
    "kind",
    "from_staff",
    "author",
    "body",
    "photo_url",
    "photo_expired",
    "tracking_number",
    "button",
    "read",
}
POLL_KEYS = {"messages", "last_message_id", "state", "assignee", "mine"}
DEAL_KEYS = {
    "id",
    "tracking_number",
    "title",
    "route",
    "status",
    "status_label",
    "role",
    "other_name",
    "delivered_at",
    "dispute_deadline",
    "can_open_dispute",
    "dispute",
    "url",
}


def make_jpeg(color=(120, 40, 20), size=(24, 18)) -> bytes:
    buf = BytesIO()
    Image.new("RGB", size, color=color).save(buf, format="JPEG")
    return buf.getvalue()


def make_staff(email: str, role: str, *, full_name: str = "") -> User:
    user = User.objects.create_user(
        username=email,
        email=email,
        password="Strong-Password-123!",
        full_name=full_name or email.split("@")[0].title(),
        is_staff=True,
    )
    assign_admin_roles(user, (role,), elevate_super_admin=role == AdminRole.SUPER_ADMIN)
    return user


def make_member(email: str, *, full_name: str = "Amina Benali", language: str = "fr") -> User:
    return User.objects.create_user(
        username=email,
        email=email,
        password="Strong-Password-123!",
        full_name=full_name,
        preferred_language=language,
    )


def make_thread(member, *, state=SupportThread.State.WAITING_US, waiting_since=None, assignee=None, last_message_at=None):
    now = timezone.now()
    if waiting_since is None and state == SupportThread.State.WAITING_US:
        waiting_since = now - timedelta(minutes=15)
    return SupportThread.objects.create(
        member=member,
        state=state,
        waiting_since=waiting_since if state == SupportThread.State.WAITING_US else None,
        assignee=None if state == SupportThread.State.SOLVED else assignee,
        last_message_at=last_message_at or waiting_since or now,
    )


def make_message(
    thread,
    *,
    author=None,
    from_staff=False,
    kind=SupportMessage.Kind.TEXT,
    body="Hello support",
    button="",
    deal=None,
    photo_key="",
    photo_width=None,
    photo_height=None,
    read_at=None,
):
    return SupportMessage.objects.create(
        thread=thread,
        author=author or (thread.member if not from_staff else None),
        from_staff=from_staff,
        kind=kind,
        body=body,
        button=button,
        deal=deal,
        photo_bucket="private-media" if photo_key else "",
        photo_key=photo_key,
        photo_width=photo_width,
        photo_height=photo_height,
        client_message_id=uuid4() if author or not from_staff else None,
        read_at=read_at,
    )


def _fake_store():
    class FakeStore:
        def require_bucket(self):
            return "private-media"

        def put(self, key, body, content_type):
            return None

        def delete(self, key):
            return None

        def presigned_get(self, key, expires_in=600, content_disposition=None):
            return f"https://media.example.test/{key}?ttl={expires_in}"

    return FakeStore()


@override_settings(STORAGES=STATIC_STORES)
class SupportConsoleAccessTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        seed_business_settings()
        cls.member = make_member("amina@example.test")
        cls.thread = make_thread(cls.member)
        cls.photo_msg = make_message(
            cls.thread,
            body="",
            photo_key="support-photos/test-photo.jpg",
            photo_width=100,
            photo_height=80,
        )
        cls.roles = {
            role: make_staff(f"{role}@example.test", role)
            for role in (
                AdminRole.OPS,
                AdminRole.SUPPORT,
                AdminRole.FINANCE,
                AdminRole.TRUST,
                AdminRole.SUPER_ADMIN,
            )
        }
        cls.inbox_url = reverse("admin_console:support")
        cls.chat_url = reverse("admin_console:support-chat", args=(cls.member.pk,))
        cls.poll_url = reverse("admin_console:support-messages", args=(cls.member.pk,))
        cls.photo_url = reverse(
            "admin_console:support-photo", args=(cls.member.pk, cls.photo_msg.pk)
        )

    def test_role_matrix_and_anonymous_and_two_step(self):
        anon = Client()
        for url in (self.inbox_url, self.chat_url, self.poll_url, self.photo_url):
            assert anon.get(url).status_code == 302

        no_two_step = Client()
        no_two_step.force_login(self.roles[AdminRole.SUPPORT])
        for url in (self.inbox_url, self.chat_url, self.poll_url, self.photo_url):
            response = no_two_step.get(url)
            assert response.status_code == 302
            assert response["Location"].startswith(reverse("admin_console:two-step"))

        allowed_roles = {AdminRole.SUPPORT, AdminRole.TRUST, AdminRole.SUPER_ADMIN}
        with patch.object(stored_photos, "store_for_bucket", return_value=_fake_store()):
            for role, user in self.roles.items():
                client = Client()
                staff_login(client, user)
                expected_page = 200 if role in allowed_roles else 403
                expected_photo = 302 if role in allowed_roles else 403
                assert client.get(self.inbox_url).status_code == expected_page, role
                assert client.get(self.chat_url).status_code == expected_page, role
                assert client.get(self.poll_url).status_code == expected_page, role
                assert client.get(self.photo_url).status_code == expected_photo, role

    def test_own_chat_refused_and_other_staff_404(self):
        support = self.roles[AdminRole.SUPPORT]
        trust = self.roles[AdminRole.TRUST]
        own_thread = make_thread(support)
        own_photo = make_message(
            own_thread, photo_key="support-photos/own.jpg", photo_width=10, photo_height=10
        )
        client = Client()
        staff_login(client, support)
        for url in (
            reverse("admin_console:support-chat", args=(support.pk,)),
            reverse("admin_console:support-messages", args=(support.pk,)),
            reverse("admin_console:support-photo", args=(support.pk, own_photo.pk)),
        ):
            assert client.get(url).status_code == 403
        assert (
            client.post(
                reverse("admin_console:support-chat", args=(support.pk,)),
                {"action": "reply", "body": "Hi", "seen": 0, "client_message_id": str(uuid4())},
            ).status_code
            == 403
        )
        # Another staff member is not a member thread.
        assert client.get(reverse("admin_console:support-chat", args=(trust.pk,))).status_code == 404
        assert client.get(reverse("admin_console:support-messages", args=(trust.pk,))).status_code == 404

    def test_no_store_headers_and_photo_scoped_and_not_audited(self):
        client = Client()
        staff_login(client, self.roles[AdminRole.SUPPORT])
        for url in (self.inbox_url, self.chat_url, self.poll_url):
            response = client.get(url)
            assert "no-store" in response["Cache-Control"]

        other = make_member("other-photo@example.test")
        other_thread = make_thread(other)
        other_photo = make_message(
            other_thread, photo_key="support-photos/other.jpg", photo_width=10, photo_height=10
        )
        assert (
            client.get(
                reverse("admin_console:support-photo", args=(self.member.pk, other_photo.pk))
            ).status_code
            == 404
        )
        audits_before = AdminAuditLog.objects.count()
        with patch.object(stored_photos, "store_for_bucket", return_value=_fake_store()):
            photo = client.get(self.photo_url)
        assert photo.status_code == 302
        assert photo["Location"].startswith("https://media.example.test/support-photos/test-photo.jpg")
        assert photo["Cache-Control"] == "no-store"
        assert photo["Referrer-Policy"] == "no-referrer"
        assert AdminAuditLog.objects.count() == audits_before

        with patch.object(stored_photos, "store_for_bucket", side_effect=PhotoStorageUnavailable("down")):
            assert client.get(self.photo_url).status_code == 503

        expired_msg = make_message(
            self.thread, body="", photo_key="", photo_width=120, photo_height=90
        )
        assert (
            client.get(
                reverse("admin_console:support-photo", args=(self.member.pk, expired_msg.pk))
            ).status_code
            == 404
        )

    def test_csrf_enforced_including_multipart(self):
        client = Client(enforce_csrf_checks=True)
        staff_login(client, self.roles[AdminRole.SUPPORT])
        assert (
            client.post(
                self.chat_url,
                {
                    "action": "reply",
                    "body": "No token",
                    "seen": self.photo_msg.pk,
                    "client_message_id": str(uuid4()),
                },
            ).status_code
            == 403
        )
        assert (
            client.post(
                self.chat_url,
                {
                    "action": "reply",
                    "body": "No token multipart",
                    "photo": SimpleUploadedFile("a.jpg", make_jpeg(), content_type="image/jpeg"),
                    "seen": self.photo_msg.pk,
                    "client_message_id": str(uuid4()),
                },
            ).status_code
            == 403
        )
        get_page = client.get(self.chat_url)
        token = client.cookies["csrftoken"].value
        with patch.object(stored_photos, "storage_for", return_value=_fake_store()):
            sent = client.post(
                self.chat_url,
                {
                    "csrfmiddlewaretoken": token,
                    "action": "reply",
                    "body": "With token",
                    "photo": SimpleUploadedFile("a.jpg", make_jpeg(), content_type="image/jpeg"),
                    "seen": get_page.context["last_message_id"],
                    "client_message_id": get_page.context["form"].initial["client_message_id"],
                },
            )
        assert sent.status_code == 302


@override_settings(STORAGES=STATIC_STORES)
class SupportConsoleContractTests(TestCase):
    def setUp(self):
        seed_business_settings()
        self.lina = make_staff("lina@example.test", AdminRole.SUPPORT, full_name="Lina Support")
        self.omar = make_staff("omar@example.test", AdminRole.TRUST, full_name="Omar Trust")
        self.client = Client()
        staff_login(self.client, self.lina)

    def test_empty_chat_variables_and_poll_and_no_audit_on_read(self):
        member = make_member("empty@example.test", full_name="Youssef", language="ar")
        audits_before = AdminAuditLog.objects.count()
        response = self.client.get(reverse("admin_console:support-chat", args=(member.pk,)))
        assert response.status_code == 200
        ctx = response.context
        assert set(ctx["person"]) == PERSON_KEYS
        assert ctx["person"]["language"] == "ar"
        assert ctx["person"]["language_label"] == "Arabic"
        assert ctx["person"]["url"]
        assert ctx["person"]["is_deleted"] is False
        assert ctx["chat"] is None
        assert ctx["messages_list"] == []
        assert ctx["older_url"] == ""
        assert ctx["last_message_id"] == 0
        assert ctx["poll_url"] == reverse("admin_console:support-messages", args=(member.pk,))
        assert ctx["deal"] is None
        assert ctx["other_deals"] == []
        assert ctx["buttons"] == []
        assert ctx["refusal"] is None
        assert ctx["may_reply"] is True
        assert ctx["notes_panel"]["target_type"] == "person"
        assert "rows" in ctx and "tabs" in ctx
        assert AdminAuditLog.objects.count() == audits_before

        poll = self.client.get(ctx["poll_url"], {"after": 0})
        assert poll.status_code == 200
        assert poll.json() == {
            "messages": [],
            "last_message_id": 0,
            "state": None,
            "assignee": "",
            "mine": False,
        }
        assert self.client.get(ctx["poll_url"], {"after": "bad"}).status_code == 400

    def test_states_photo_expired_button_and_deal_context_and_poll_keys(self):
        scenario = delivered_scenario(self.client, prefix="sup-contract")
        member = scenario.sender
        deal = scenario.deal
        staff_login(self.client, self.lina)
        thread = make_thread(
            member,
            state=SupportThread.State.WAITING_US,
            waiting_since=timezone.now() - timedelta(days=2),
            assignee=self.omar,
        )
        m1 = make_message(thread, body="Bonjour، هل الطرد بخير؟", deal=deal)
        m2 = make_message(
            thread, body="", photo_key="support-photos/pic.jpg", photo_width=640, photo_height=480
        )
        m3 = make_message(thread, body="", photo_key="", photo_width=640, photo_height=480)
        m4 = make_message(
            thread,
            author=self.omar,
            from_staff=True,
            kind=SupportMessage.Kind.BUTTON,
            body="",
            button=SupportMessage.Button.OPEN_DISPUTE,
            deal=deal,
            read_at=timezone.now(),
        )
        m5 = make_message(
            thread,
            author=self.omar,
            from_staff=True,
            kind=SupportMessage.Kind.BUTTON,
            body="",
            button=SupportMessage.Button.OPEN_DELIVERY,
            deal=deal,
        )

        url = reverse("admin_console:support-chat", args=(member.pk,))
        response = self.client.get(url)
        assert response.status_code == 200
        ctx = response.context
        assert set(ctx["chat"]) == CHAT_KEYS
        assert ctx["chat"]["state"] == "waiting_us"
        assert ctx["chat"]["late"] is True
        assert ctx["chat"]["assignee"] == "Omar Trust"
        assert ctx["chat"]["mine"] is False
        assert ctx["chat"]["assigned_to_other"] is True
        assert set(ctx["deal"]) == DEAL_KEYS
        assert ctx["deal"]["id"] == deal.pk
        assert ctx["deal"]["role"] == "sender"
        assert ctx["deal"]["can_open_dispute"] is True
        assert ctx["deal"]["dispute"] is None
        assert ctx["deal"]["url"]
        assert [b["action"] for b in ctx["buttons"]] == ["open_dispute", "open_delivery"]
        assert all(set(b) == {"action", "label", "help"} for b in ctx["buttons"])

        msgs = ctx["messages_list"]
        assert [m["id"] for m in msgs] == [m1.pk, m2.pk, m3.pk, m4.pk, m5.pk]
        assert all(set(m) == MESSAGE_KEYS for m in msgs)
        assert msgs[0]["tracking_number"] == deal.delivery_request.tracking_number
        assert msgs[1]["photo_url"] == reverse("admin_console:support-photo", args=(member.pk, m2.pk))
        assert msgs[1]["photo_expired"] is False
        assert msgs[2]["photo_url"] == ""
        assert msgs[2]["photo_expired"] is True
        assert msgs[3]["button"] == {"action": "open_dispute", "label": "Open a dispute", "done": False}
        assert msgs[3]["read"] is True
        assert msgs[4]["button"] == {"action": "open_delivery", "label": "Open the delivery", "done": False}
        assert msgs[4]["read"] is False
        assert 'dir="auto"' in response.content.decode()

        # Once a dispute exists on the deal, open_dispute button becomes done=True; open_delivery stays False.
        open_dispute(
            deal_id=deal.pk,
            actor_id=member.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Damaged box.",
        )
        after_dispute = self.client.get(url)
        msgs_after = after_dispute.context["messages_list"]
        assert msgs_after[3]["button"]["done"] is True
        assert msgs_after[4]["button"]["done"] is False
        assert after_dispute.context["deal"]["dispute"]["active"] is True
        assert [b["action"] for b in after_dispute.context["buttons"]] == ["add_evidence", "open_delivery"]

        # Poll returns exact keys and never marks messages read.
        poll = self.client.get(ctx["poll_url"], {"after": m3.pk})
        assert poll.status_code == 200
        data = poll.json()
        assert set(data) == POLL_KEYS
        assert [m["id"] for m in data["messages"]] == [m4.pk, m5.pk]
        assert all(set(m) == MESSAGE_KEYS for m in data["messages"])
        assert data["last_message_id"] == m5.pk
        assert data["state"] == "waiting_us"
        assert data["assignee"] == "Omar Trust"
        assert data["mine"] is False
        m5.refresh_from_db()
        assert m5.read_at is None

        # Solved state.
        thread.state = SupportThread.State.SOLVED
        thread.waiting_since = None
        thread.assignee = None
        thread.save()
        make_message(thread, author=self.omar, from_staff=True, kind=SupportMessage.Kind.SOLVED, body="")
        solved = self.client.get(url)
        assert solved.context["chat"]["state"] == "solved"
        assert solved.context["chat"]["late"] is False
        assert solved.context["chat"]["assignee"] == ""
        assert solved.context["messages_list"][-1]["kind"] == "solved"

    def test_pagination_older_url_on_chat(self):
        member = make_member("history@example.test")
        thread = make_thread(member)
        for i in range(55):
            make_message(thread, body=f"Message {i}")
        url = reverse("admin_console:support-chat", args=(member.pk,))
        page1 = self.client.get(url)
        assert len(page1.context["messages_list"]) == 50
        assert page1.context["older_url"]
        page2 = self.client.get(page1.context["older_url"])
        assert len(page2.context["messages_list"]) == 5
        assert page2.context["older_url"] == ""
        assert page2.context["last_message_id"] == page1.context["last_message_id"]

    def test_actions_refusals_double_submit_and_photo_upload(self):
        scenario = delivered_scenario(self.client, prefix="sup-actions")
        member = scenario.sender
        deal = scenario.deal
        staff_login(self.client, self.lina)
        thread = make_thread(member)
        first = make_message(thread, body="Need help", deal=deal)
        url = reverse("admin_console:support-chat", args=(member.pk,))

        # Empty reply refused (400).
        empty = self.client.post(
            url, {"action": "reply", "body": "   ", "seen": first.pk, "client_message_id": str(uuid4())}
        )
        assert empty.status_code == 400
        assert empty.context["refusal"]["code"] == "support_message_empty"

        # Invalid photo refused (400) and typed text kept.
        bad_photo = self.client.post(
            url,
            {
                "action": "reply",
                "body": "Keep this text",
                "photo": SimpleUploadedFile("bad.txt", b"not an image", content_type="image/jpeg"),
                "seen": first.pk,
                "client_message_id": str(uuid4()),
            },
        )
        assert bad_photo.status_code == 400
        assert bad_photo.context["refusal"]["code"] == "support_photo_invalid"
        assert bad_photo.context["form"]["body"].value() == "Keep this text"
        assert "select it again" in bad_photo.content.decode()

        # Oversized multipart refused cleanly (400) without touching disk.
        oversized = SimpleUploadedFile(
            "huge.jpg", b"x" * (stored_photos.MAX_UPLOAD_BYTES + 10), content_type="image/jpeg"
        )
        too_big = self.client.post(
            url,
            {
                "action": "reply",
                "body": "Too big",
                "photo": oversized,
                "seen": first.pk,
                "client_message_id": str(uuid4()),
            },
        )
        assert too_big.status_code == 400
        assert too_big.context["refusal"]["code"] == "support_photo_invalid"

        # Too long message refused (400) and typed text kept.
        long_text = "x" * (services.MAX_BODY + 1)
        too_long = self.client.post(
            url,
            {"action": "reply", "body": long_text, "seen": first.pk, "client_message_id": str(uuid4())},
        )
        assert too_long.status_code == 400
        assert too_long.context["refusal"]["code"] == "support_message_too_long"
        assert too_long.context["form"]["body"].value() == long_text

        # Newer message stops reply (409) and keeps typed text + client_message_id.
        newer = make_message(thread, body="Wait, one more thing")
        cid = str(uuid4())
        stale = self.client.post(
            url, {"action": "reply", "body": "Draft answer", "seen": first.pk, "client_message_id": cid}
        )
        assert stale.status_code == 409
        assert stale.context["refusal"]["code"] == "support_newer_message"
        assert stale.context["form"]["body"].value() == "Draft answer"
        assert stale.context["form"]["client_message_id"].value() == cid
        assert "Draft answer" in stale.content.decode()

        # Assigned to another stops reply (409) and keeps text; take over fixes it.
        thread.assignee = self.omar
        thread.save(update_fields=("assignee",))
        taken = self.client.post(
            url, {"action": "reply", "body": "Draft answer", "seen": newer.pk, "client_message_id": cid}
        )
        assert taken.status_code == 409
        assert taken.context["refusal"]["code"] == "support_taken"
        assert taken.context["form"]["body"].value() == "Draft answer"
        assert "Omar Trust" in taken.context["refusal"]["message"]

        take_resp = self.client.post(url, {"action": "take"})
        assert take_resp.status_code == 302
        thread.refresh_from_db()
        assert thread.assignee_id == self.lina.pk

        # Double submit with the same client_message_id sends once.
        r1 = self.client.post(
            url,
            {
                "action": "reply",
                "body": "Draft answer",
                "seen": newer.pk,
                "client_message_id": cid,
            },
        )
        r2 = self.client.post(
            url,
            {
                "action": "reply",
                "body": "Draft answer",
                "seen": newer.pk,
                "client_message_id": cid,
            },
        )
        assert r1.status_code == 302 and r2.status_code == 302
        assert SupportMessage.objects.filter(thread=thread, client_message_id=cid).count() == 1
        assert AdminAuditLog.objects.filter(action="support.replied").count() == 1
        assert AdminAuditLog.objects.filter(action="support.taken").count() == 1

        # Unavailable button refused (409).
        bad_btn = self.client.post(
            url,
            {
                "action": "button",
                "button": "add_evidence",
                "deal": deal.pk,
                "seen": newer.pk,
                "client_message_id": str(uuid4()),
            },
        )
        assert bad_btn.status_code == 409
        assert bad_btn.context["refusal"]["code"] == "support_button_unavailable"

        # Available button succeeds.
        ok_btn = self.client.post(
            url,
            {
                "action": "button",
                "button": "open_dispute",
                "deal": deal.pk,
                "seen": SupportMessage.objects.filter(thread=thread).order_by("-pk").first().pk,
                "client_message_id": str(uuid4()),
            },
        )
        assert ok_btn.status_code == 302

        # Solve succeeds.
        last_id = SupportMessage.objects.filter(thread=thread).order_by("-pk").first().pk
        solved = self.client.post(url, {"action": "solve", "seen": last_id})
        assert solved.status_code == 302
        thread.refresh_from_db()
        assert thread.state == SupportThread.State.SOLVED
        assert AdminAuditLog.objects.filter(action="support.solved").count() == 1

        # Deleted account refused (410).
        deleted = make_member("gone@example.test")
        deleted.is_active = False
        deleted.deleted_at = timezone.now()
        deleted.save(update_fields=("is_active", "deleted_at"))
        deleted_resp = self.client.post(
            reverse("admin_console:support-chat", args=(deleted.pk,)),
            {
                "action": "reply",
                "body": "Trying deleted",
                "seen": 0,
                "client_message_id": str(uuid4()),
            },
        )
        assert deleted_resp.status_code == 410
        assert deleted_resp.context["refusal"]["code"] == "support_member_unavailable"
        assert deleted_resp.context["form"]["body"].value() == "Trying deleted"


@override_settings(STORAGES=STATIC_STORES)
class SupportInboxNavAndAlertsTests(TestCase):
    def setUp(self):
        seed_business_settings()
        self.lina = make_staff("inbox-lina@example.test", AdminRole.SUPPORT, full_name="Lina")
        self.owner = make_staff("inbox-owner@example.test", AdminRole.SUPER_ADMIN, full_name="Owner")
        self.client = Client()
        staff_login(self.client, self.lina)

    def test_inbox_order_tabs_counts_search_paging_and_query_budget(self):
        now = timezone.now()
        # Priority 0: in carriage, arrived 1h ago.
        carriage_sc = fund_scenario(self.client, prefix="sup-car")
        from apps.deals.models import Deal
        carriage_sc.deal.status = Deal.Status.IN_TRANSIT
        Deal.objects.filter(pk=carriage_sc.deal.pk).update(status=Deal.Status.IN_TRANSIT)
        staff_login(self.client, self.lina)
        t_carriage = make_thread(carriage_sc.sender, waiting_since=now - timedelta(hours=1))
        make_message(t_carriage, body="Where is my parcel?", deal=carriage_sc.deal)

        # Priority 0: dispute deadline open, arrived 3h ago (older -> first!).
        deadline_sc = delivered_scenario(self.client, prefix="sup-dead")
        staff_login(self.client, self.lina)
        t_deadline = make_thread(deadline_sc.sender, waiting_since=now - timedelta(hours=3))
        make_message(t_deadline, body="Box is broken", deal=deadline_sc.deal)

        # Priority 0: active dispute, arrived 2h ago.
        dispute_sc = delivered_scenario(self.client, prefix="sup-disp")
        open_dispute(
            deal_id=dispute_sc.deal.pk,
            actor_id=dispute_sc.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Broken.",
        )
        staff_login(self.client, self.lina)
        t_dispute = make_thread(dispute_sc.sender, waiting_since=now - timedelta(hours=2))
        make_message(t_dispute, body="Help with dispute", deal=dispute_sc.deal)

        # Priority 1: plain conversation, waited 10h (still after priority 0!).
        plain_member = make_member("plain@example.test", full_name="Karim")
        t_plain = make_thread(plain_member, waiting_since=now - timedelta(hours=10))
        make_message(t_plain, body="Question about fees")

        # Waiting for member & solved.
        other_member = make_member("waiting-them@example.test", full_name="Nadia")
        t_them = make_thread(other_member, state=SupportThread.State.WAITING_MEMBER, assignee=self.lina)
        make_message(t_them, author=self.lina, from_staff=True, body="Sent info")

        solved_member = make_member("solved-one@example.test", full_name="Sami")
        t_solved = make_thread(solved_member, state=SupportThread.State.SOLVED)
        make_message(t_solved, author=self.lina, from_staff=True, kind=SupportMessage.Kind.SOLVED, body="")

        # Own thread excluded everywhere.
        t_own = make_thread(self.lina, waiting_since=now - timedelta(hours=20))
        make_message(t_own, body="My own note")

        inbox_url = reverse("admin_console:support")
        response = self.client.get(inbox_url)
        assert response.status_code == 200
        ctx = response.context
        assert [t["state"] for t in ctx["tabs"]] == ["waiting_us", "waiting_member", "solved"]
        assert [t["count"] for t in ctx["tabs"]] == [4, 1, None]
        assert ctx["state"] == "waiting_us"
        assert [r["name"] for r in ctx["rows"]] == [
            deadline_sc.sender.full_name or deadline_sc.sender.email,
            dispute_sc.sender.full_name or dispute_sc.sender.email,
            carriage_sc.sender.full_name or carriage_sc.sender.email,
            "Karim",
        ]
        assert all(set(r) == INBOX_ROW_KEYS for r in ctx["rows"])
        assert [r["topic"]["kind"] for r in ctx["rows"][:3]] == [
            "dispute_possible",
            "dispute_open",
            "on_the_way",
        ]
        assert all(set(r["topic"]) == TOPIC_KEYS for r in ctx["rows"][:3])
        assert ctx["rows"][0]["topic"]["deadline"] == deadline_sc.deal.protection_ends_at
        assert ctx["rows"][3]["topic"] is None

        # Tabs & search (name, email, tracking number).
        them = self.client.get(inbox_url, {"state": "waiting_member"})
        assert [r["name"] for r in them.context["rows"]] == ["Nadia"]
        assert them.context["rows"][0]["mine"] is True
        solved = self.client.get(inbox_url, {"state": "solved"})
        assert [r["name"] for r in solved.context["rows"]] == ["Sami"]

        assert len(self.client.get(inbox_url, {"q": "Karim"}).context["rows"]) == 1
        assert len(self.client.get(inbox_url, {"q": "plain@example.test"}).context["rows"]) == 1
        by_tracking = self.client.get(
            inbox_url, {"q": carriage_sc.deal.delivery_request.tracking_number}
        )
        assert [r["topic"]["tracking_number"] for r in by_tracking.context["rows"]] == [
            carriage_sc.deal.delivery_request.tracking_number
        ]
        # Console search also finds support thread without own thread.
        search_resp = self.client.get(reverse("admin_console:search"), {"q": "Karim"})
        groups = {g["label"]: g["results"] for g in search_resp.context["groups"]}
        assert groups["Support messages"][0]["url"] == reverse(
            "admin_console:support-chat", args=(plain_member.pk,)
        )

        # Navigation badge shows 4 waiting (excludes own).
        nav_sections = {
            s["heading"]: {item["label"]: item for item in s["items"]}
            for s in console_menu.menu(response.wsgi_request)["sections"]
        }
        assert nav_sections["Support"]["Messages"]["count"] == 4
        assert (
            '<span class="t">Messages</span><span class="n">4<span class="hid"> waiting</span></span>'
            in response.content.decode()
        )

        # Paging & bounded query budget for a full page of 25.
        for idx in range(25):
            extra = make_member(f"bulk-{idx}@example.test", full_name=f"Bulk {idx}")
            t = make_thread(extra, waiting_since=now - timedelta(minutes=idx + 1))
            make_message(t, body=f"Bulk msg {idx}")
        with CaptureQueriesContext(connection) as captured:
            page1 = self.client.get(inbox_url)
        assert len(page1.context["rows"]) == 25
        assert page1.context["page_obj"].has_next()
        selects = [q for q in captured if q["sql"].lstrip().upper().startswith("SELECT")]
        assert len(selects) <= 20, len(selects)
        page2 = self.client.get(inbox_url, {"page": 2})
        assert len(page2.context["rows"]) == 4

    def test_worklist_and_alerts_not_doubled_and_daily_summary_keeps_support(self):
        # 08:00 UTC = 09:00 Algiers (daily summary window).
        nine_algiers = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
        member = make_member("alert-member@example.test")
        make_thread(member, waiting_since=nine_algiers - timedelta(hours=3))
        make_thread(self.owner, waiting_since=nine_algiers - timedelta(hours=5))

        item = worklist.work_item("support", self.owner, now=nine_algiers)
        assert item is not None
        assert item.title == "Members waiting for an answer"
        assert item.permission == ("answer_support",)
        assert item.count == 1
        assert item.severity == worklist.URGENT
        assert item.queue_type is None

        fresh_item = worklist.work_item("support", self.owner, now=nine_algiers - timedelta(hours=2))
        assert fresh_item.severity == worklist.TODAY

        StaffAlertSetting.objects.create(
            user=self.owner, mode=StaffAlertSetting.Mode.IMMEDIATE_DAILY
        )
        StaffAlertSetting.objects.create(
            user=self.lina, mode=StaffAlertSetting.Mode.OFF
        )
        sent = staff_alerts.run_due(nine_algiers)
        mails = list(OutboundMessage.objects.filter(kind=OutboundMessage.Kind.STAFF_ALERT))
        # No immediate email for support; only the daily summary (which includes support).
        assert sent == 1
        assert len(mails) == 1
        assert mails[0].recipient_user_id == self.owner.pk
        assert mails[0].context["summary"] is True
        assert any(row["title"] == "Members waiting for an answer" for row in mails[0].context["items"])

        OutboundMessage.objects.filter(kind=OutboundMessage.Kind.STAFF_ALERT).delete()
        StaffAlertSetting.objects.filter(user=self.owner).update(
            mode=StaffAlertSetting.Mode.URGENT, last_checked_at=None, last_urgent_at=None, notified={}
        )
        assert staff_alerts.run_due(nine_algiers) == 0
        assert not OutboundMessage.objects.filter(kind=OutboundMessage.Kind.STAFF_ALERT).exists()


@override_settings(STORAGES=STATIC_STORES)
class SupportConsolePageTests(TestCase):
    """What the pages say beyond the contract's rows: figures, modes and the held reply."""

    def setUp(self):
        seed_business_settings()
        self.lina = make_staff("page-lina@example.test", AdminRole.SUPPORT, full_name="Lina Support")
        self.omar = make_staff("page-omar@example.test", AdminRole.TRUST, full_name="Omar Trust")
        self.client = Client()
        staff_login(self.client, self.lina)
        self.inbox_url = reverse("admin_console:support")

    def chat_url(self, member):
        return reverse("admin_console:support-chat", args=(member.pk,))

    def test_late_and_due_today_and_sections(self):
        # 14:00 in Algiers: two days ago is late, this morning is due at 22:00.
        now = datetime(2026, 12, 14, 13, 0, tzinfo=dt_timezone.utc)
        late = make_member("late@example.test", full_name="Samir Haddad")
        make_thread(late, waiting_since=now - timedelta(days=2))
        due = make_member("due@example.test", full_name="Nadia")
        make_thread(due, waiting_since=now - timedelta(hours=2))
        with patch("apps.admin_panel.console_support.timezone.now", return_value=now):
            response = self.client.get(self.inbox_url)
        assert response.context["late"] == {
            "count": 1,
            "name": "Samir Haddad",
            "url": self.chat_url(late),
        }
        assert response.context["due_today"] == 1
        assert [s["title"] for s in response.context["sections"]] == ["Everyone else"]
        html = response.content.decode()
        assert "1 to answer before 22:00" in html
        assert "We answer the same day, 9:00 to 22:00." in html
        # The figures belong to the waiting list only.
        them = self.client.get(self.inbox_url, {"state": "waiting_member"})
        assert them.context["late"] is None and them.context["due_today"] == 0

    def test_solved_row_shows_the_last_words_and_who_solved(self):
        member = make_member("done@example.test", full_name="Sami")
        thread = make_thread(member, state=SupportThread.State.SOLVED)
        make_message(thread, body="Thank you, that works")
        make_message(
            thread, author=self.lina, from_staff=True, kind=SupportMessage.Kind.SOLVED, body=""
        )
        response = self.client.get(self.inbox_url, {"state": "solved"})
        line = response.context["sections"][0]["lines"][0]
        assert line["words"] == "Thank you, that works"
        assert line["solved_by"] == "by you"

    def test_solved_chat_opens_closed_and_can_be_written_again(self):
        member = make_member("again@example.test", full_name="Yasmine Cherfi")
        thread = make_thread(member, state=SupportThread.State.SOLVED)
        make_message(thread, body="Hello")
        make_message(
            thread, author=self.omar, from_staff=True, kind=SupportMessage.Kind.SOLVED, body=""
        )
        closed = self.client.get(self.chat_url(member))
        assert closed.context["mode"] == "solved"
        assert "Write to Yasmine again" in closed.content.decode()
        assert 'name="action" value="reply"' not in closed.content.decode()
        opened = self.client.get(self.chat_url(member), {"write": "1"})
        assert opened.context["mode"] == "reply"
        assert 'name="action" value="reply"' in opened.content.decode()
        assert opened.context["may_solve"] is False

    def test_a_colleagues_chat_is_closed_until_taken_over(self):
        member = make_member("held@example.test", full_name="Sofia Marchetti")
        thread = make_thread(member, assignee=self.omar)
        make_message(thread, body="Can we meet at 18:00?")
        page = self.client.get(self.chat_url(member))
        assert page.context["mode"] == "taken"
        assert page.context["may_solve"] is False
        html = page.content.decode()
        assert 'name="action" value="reply"' not in html
        assert "Take over this chat" in html
        assert 'name="action" value="take"' in html

    def test_a_reply_crossing_a_new_message_is_held_with_what_they_wrote(self):
        member = make_member("cross@example.test", full_name="Camille Roussel")
        thread = make_thread(member)
        first = make_message(thread, body="Is my parcel fine?")
        newer = make_message(thread, body="The mirror is cracked too")
        response = self.client.post(
            self.chat_url(member),
            {"action": "reply", "body": "Yes", "seen": first.pk, "client_message_id": str(uuid4())},
        )
        assert response.status_code == 409
        assert response.context["held"] == newer
        html = response.content.decode()
        assert "The mirror is cracked too" in html
        assert "I have read it, send to Camille" in html
        assert response.context["form"]["seen"].value() == str(newer.pk)

    def test_where_the_chat_stands_in_the_waiting_list(self):
        now = timezone.now()
        first = make_member("q1@example.test", full_name="Nadia Benali")
        second = make_member("q2@example.test", full_name="Karim Mansouri")
        make_thread(first, waiting_since=now - timedelta(hours=2))
        make_thread(second, waiting_since=now - timedelta(hours=1))
        page = self.client.get(self.chat_url(first))
        assert page.context["next_chat"] == {
            "words": "1 of 2 waiting",
            "name": "Karim",
            "url": self.chat_url(second),
        }
        elsewhere = make_member("q3@example.test", full_name="Sami")
        page = self.client.get(self.chat_url(elsewhere))
        assert page.context["next_chat"]["words"] == "2 waiting for us"
        assert page.context["next_chat"]["url"] == self.chat_url(first)
