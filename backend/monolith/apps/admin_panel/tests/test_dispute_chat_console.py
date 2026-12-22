"""SC: staff reading of the sender and traveler's chat during a dispute, links, and eligibility."""

from __future__ import annotations

import json
from unittest.mock import patch
from urllib.parse import urlparse

import pytest

from django.contrib.auth import get_user_model
from django.db import connection
from django.test import Client, TestCase
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.admin_helper import tasks as helper_tasks
from apps.admin_panel.console_dispute_chat import AUDIT_ACTION, AUDIT_REASON
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.test_phase8d_console import ConsoleHttpMixin, UNHASHED_STATIC
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.chat.models import CHAT_PHOTO_PREFIX, ChatMessage
from apps.core.storage import make_key
from apps.core.stored_photos import PhotoStorageUnavailable
from apps.deals.tests.phase4_factories import delivered_scenario
from apps.disputes.models import Dispute
from apps.disputes.services import open_dispute
from apps.matching.tests.test_matching import build_scenario

pytestmark = pytest.mark.usefixtures("simulated_stripe")

ALL_ROLES = (
    AdminRole.OPS,
    AdminRole.SUPPORT,
    AdminRole.FINANCE,
    AdminRole.TRUST,
    AdminRole.SUPER_ADMIN,
)


def _fake_support_href(person_id: int, *, deal_id: int | None = None) -> str:
    url = f"/admin/support/{person_id}/"
    return f"{url}?deal={deal_id}" if deal_id is not None else url


def _api(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


@UNHASHED_STATIC
class DisputeChatConsoleTests(ConsoleHttpMixin, TestCase):
    def setUp(self):
        self.owner = get_user_model().objects.create_superuser(
            username="dchat-owner@example.com",
            email="dchat-owner@example.com",
            password="Sup3rStrong!",
        )
        self.scenario = delivered_scenario(self.client, prefix="dchat")
        self.deal = self.scenario.deal
        self.match = self.deal.match
        self.sender = self.scenario.sender
        self.traveler = self.scenario.traveler
        self.sender.full_name = "Amina Sender"
        self.sender.save(update_fields=["full_name"])
        self.traveler.full_name = "Karim Traveler"
        self.traveler.save(update_fields=["full_name"])
        self.dispute = open_dispute(
            deal_id=self.deal.pk,
            actor_id=self.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Box arrived crushed.",
        )
        self.photo_key = make_key(CHAT_PHOTO_PREFIX, "jpg")
        self.text_msg = ChatMessage.objects.create(
            match=self.match,
            sender=self.sender,
            body="PRIVATE_SENDER_TEXT مرحبا",
        )
        self.removed_msg = ChatMessage.objects.create(
            match=self.match,
            sender=self.traveler,
            body="PRIVATE_REMOVED_TEXT",
            removed_at=timezone.now(),
            removed_by=self.owner,
        )
        self.photo_msg = ChatMessage.objects.create(
            match=self.match,
            sender=self.sender,
            body="PRIVATE_PHOTO_CAPTION",
            photo_bucket="private-media-bucket",
            photo_key=self.photo_key,
            photo_width=800,
            photo_height=600,
        )
        self.expired_msg = ChatMessage.objects.create(
            match=self.match,
            sender=self.traveler,
            body="",
            photo_bucket="",
            photo_key="",
            photo_width=640,
            photo_height=480,
            removed_at=timezone.now(),
        )
        self.chat_url = reverse("admin_console:dispute-chat", args=(self.dispute.pk,))
        self.photo_url = reverse(
            "admin_console:dispute-chat-photo", args=(self.dispute.pk, self.photo_msg.pk)
        )
        self.staff = {
            role: self.owner if role == AdminRole.SUPER_ADMIN else self.staff_user(role, prefix=f"dc-{role}")
            for role in ALL_ROLES
        }

    def _staff_client(self, user) -> Client:
        client = Client()
        staff_login(client, user)
        return client

    def _set_dispute_status(self, status: str) -> None:
        if status == Dispute.Status.RESOLVED:
            Dispute.objects.filter(pk=self.dispute.pk).update(
                status=Dispute.Status.RESOLVED,
                resolution=Dispute.Resolution.FULL_SENDER_REFUND,
                resolved_by=self.owner,
                resolved_at=timezone.now(),
            )
        elif status == Dispute.Status.CLOSED:
            Dispute.objects.filter(pk=self.dispute.pk).update(
                status=Dispute.Status.CLOSED,
                closed_at=timezone.now(),
            )
        else:
            Dispute.objects.filter(pk=self.dispute.pk).update(status=status)
        self.dispute.refresh_from_db()

    def test_permissions_roles_anonymous_non_staff_own_case_and_second_step(self):
        # Anonymous and non-staff are redirected to sign-in.
        for client in (Client(),):
            resp = client.get(self.chat_url)
            self.assertEqual(resp.status_code, 302)
            self.assertIn("/admin/login/", resp["Location"])
            resp_photo = client.get(self.photo_url)
            self.assertEqual(resp_photo.status_code, 302)
            self.assertIn("/admin/login/", resp_photo["Location"])

        member_client = Client()
        member_client.force_login(self.scenario.outsider)
        self.assertEqual(member_client.get(self.chat_url).status_code, 302)
        self.assertEqual(member_client.get(self.photo_url).status_code, 302)

        # Staff without second step are redirected to the two-step page.
        no_2fa = Client()
        no_2fa.force_login(self.staff[AdminRole.TRUST])
        resp_2fa = no_2fa.get(self.chat_url)
        self.assertEqual(resp_2fa.status_code, 302)
        self.assertTrue(resp_2fa["Location"].startswith(reverse("admin_console:two-step")))
        resp_photo_2fa = no_2fa.get(self.photo_url)
        self.assertEqual(resp_photo_2fa.status_code, 302)
        self.assertTrue(resp_photo_2fa["Location"].startswith(reverse("admin_console:two-step")))

        # Only Trust and Super Admin may open; Ops, Support, Finance get 403.
        with patch(
            "apps.admin_panel.people_links.support_chat_href",
            side_effect=_fake_support_href,
        ):
            for role, user in self.staff.items():
                client = self._staff_client(user)
                expected = 200 if role in (AdminRole.TRUST, AdminRole.SUPER_ADMIN) else 403
                self.assertEqual(client.get(self.chat_url).status_code, expected, role)
                with patch(
                    "apps.admin_panel.console_dispute_chat.staff_url",
                    return_value=f"https://storage.example/{self.photo_key}",
                ):
                    photo_resp = client.get(self.photo_url)
                self.assertEqual(
                    photo_resp.status_code,
                    302 if expected == 200 else 403,
                    role,
                )

        # Read-only: POST is refused.
        trust_client = self._staff_client(self.staff[AdminRole.TRUST])
        self.assertEqual(trust_client.post(self.chat_url).status_code, 405)
        self.assertEqual(trust_client.post(self.photo_url).status_code, 405)

        # Neither party can read their own dispute chat even as Trust / Super Admin.
        audits_before = AdminAuditLog.objects.filter(action=AUDIT_ACTION).count()
        for party, role in ((self.sender, AdminRole.TRUST), (self.traveler, AdminRole.SUPER_ADMIN)):
            party.is_staff = True
            party.is_superuser = role == AdminRole.SUPER_ADMIN
            party.save(update_fields=["is_staff", "is_superuser"])
            assign_admin_roles(party, [role])
            own_client = self._staff_client(party)
            self.assertEqual(own_client.get(self.chat_url).status_code, 403)
            self.assertEqual(own_client.get(self.photo_url).status_code, 403)
        self.assertEqual(
            AdminAuditLog.objects.filter(action=AUDIT_ACTION).count(),
            audits_before,
        )

    def test_404_when_closed_resolved_missing_wrong_match_or_no_photo(self):
        trust = self._staff_client(self.staff[AdminRole.TRUST])
        support = self._staff_client(self.staff[AdminRole.SUPPORT])

        # Active statuses all open.
        for active_status in Dispute.ACTIVE_STATUSES:
            self._set_dispute_status(active_status)
            self.assertEqual(trust.get(self.chat_url).status_code, 200)

        # Resolved and closed answer 404 (and 403 for unauthorized role so existence isn't leaked).
        for finished in (Dispute.Status.RESOLVED, Dispute.Status.CLOSED):
            self._set_dispute_status(finished)
            before = AdminAuditLog.objects.filter(action=AUDIT_ACTION).count()
            self.assertEqual(trust.get(self.chat_url).status_code, 404)
            self.assertEqual(trust.get(self.photo_url).status_code, 404)
            self.assertEqual(support.get(self.chat_url).status_code, 403)
            self.assertEqual(
                AdminAuditLog.objects.filter(action=AUDIT_ACTION).count(), before
            )

        self._set_dispute_status(Dispute.Status.OPEN)
        # Unknown dispute pk -> 404.
        self.assertEqual(
            trust.get(reverse("admin_console:dispute-chat", args=(999999,))).status_code,
            404,
        )
        # Message from another match, text-only message, and expired photo -> 404.
        other_scenario = build_scenario(prefix="dchat-other")
        other_msg = ChatMessage.objects.create(
            match=other_scenario.propose().match,
            sender=other_scenario.sender,
            photo_bucket="other",
            photo_key=make_key(CHAT_PHOTO_PREFIX, "jpg"),
            photo_width=100,
            photo_height=100,
        )
        for bad_id in (other_msg.pk, self.text_msg.pk, self.expired_msg.pk):
            before = AdminAuditLog.objects.filter(action=AUDIT_ACTION).count()
            self.assertEqual(
                trust.get(
                    reverse(
                        "admin_console:dispute-chat-photo",
                        args=(self.dispute.pk, bad_id),
                    )
                ).status_code,
                404,
            )
            self.assertEqual(
                AdminAuditLog.objects.filter(action=AUDIT_ACTION).count(), before
            )
        # Bad paging cursor -> 400 without auditing.
        before = AdminAuditLog.objects.filter(action=AUDIT_ACTION).count()
        for bad_cursor in ("abc", "0", "-5"):
            self.assertEqual(trust.get(f"{self.chat_url}?before={bad_cursor}").status_code, 400)
        self.assertEqual(AdminAuditLog.objects.filter(action=AUDIT_ACTION).count(), before)

    def test_audit_metadata_removed_photo_expired_headers_and_contract_keys(self):
        trust = self._staff_client(self.staff[AdminRole.TRUST])
        with patch(
            "apps.admin_panel.people_links.support_chat_href",
            side_effect=_fake_support_href,
        ):
            first = trust.get(self.chat_url)
            second = trust.get(self.chat_url)

        self.assertEqual(first.status_code, 200)
        self.assertEqual(second.status_code, 200)
        self.assertIn("no-store", first["Cache-Control"])
        self.assertEqual(
            set(first.context["dispute"]),
            {"id", "tracking_number", "title", "url"},
        )
        self.assertEqual(set(first.context["sender"]), {"id", "name", "support_url"})
        self.assertEqual(set(first.context["traveler"]), {"id", "name", "support_url"})
        self.assertIsNotNone(first.context["opened_at"])
        self.assertEqual(first.context["older_url"], "")
        self.assertEqual(
            first.context["sender"]["support_url"],
            f"/admin/support/{self.sender.pk}/?deal={self.deal.pk}",
        )
        self.assertEqual(
            first.context["traveler"]["support_url"],
            f"/admin/support/{self.traveler.pk}/?deal={self.deal.pk}",
        )

        msgs = first.context["messages_list"]
        self.assertEqual(
            [m["id"] for m in msgs],
            [self.text_msg.pk, self.removed_msg.pk, self.photo_msg.pk, self.expired_msg.pk],
        )
        for item in msgs:
            self.assertEqual(
                set(item),
                {"id", "at", "author", "side", "body", "photo_url", "photo_expired", "removed"},
            )
        self.assertEqual(msgs[0]["side"], "sender")
        self.assertFalse(msgs[0]["removed"])
        self.assertTrue(msgs[1]["removed"])
        self.assertEqual(msgs[1]["body"], "PRIVATE_REMOVED_TEXT")
        self.assertEqual(msgs[2]["photo_url"], self.photo_url)
        self.assertFalse(msgs[2]["photo_expired"])
        self.assertEqual(msgs[3]["photo_url"], "")
        self.assertTrue(msgs[3]["photo_expired"])

        html = first.content.decode()
        self.assertIn('dir="auto"', html)
        self.assertIn("Removed by Wassla", html)
        self.assertIn("PRIVATE_REMOVED_TEXT", html)
        self.assertIn(f'src="{self.photo_url}"', html)
        self.assertIn("Photo from Amina Sender,", html)
        self.assertIn("Photo expired", html)
        self.assertNotIn(self.photo_key, html)
        self.assertNotIn("private-media-bucket", html)

        # Storage failure returns 503 and does not audit.
        with patch(
            "apps.admin_panel.console_dispute_chat.staff_url",
            side_effect=PhotoStorageUnavailable("Storage down"),
        ):
            self.assertEqual(trust.get(self.photo_url).status_code, 503)

        # Opening the photo redirects with no-store/no-referrer and audits once.
        with patch(
            "apps.admin_panel.console_dispute_chat.staff_url",
            return_value=f"https://storage.example/{self.photo_key}",
        ):
            photo_resp = trust.get(self.photo_url)
        self.assertEqual(photo_resp.status_code, 302)
        self.assertTrue(urlparse(photo_resp["Location"]).path.endswith("/" + self.photo_key))
        self.assertEqual(photo_resp["Cache-Control"], "no-store")
        self.assertEqual(photo_resp["Referrer-Policy"], "no-referrer")

        logs = list(AdminAuditLog.objects.filter(action=AUDIT_ACTION).order_by("id"))
        self.assertEqual(len(logs), 3)
        for log in logs:
            self.assertEqual(log.actor_id, self.staff[AdminRole.TRUST].pk)
            self.assertEqual(log.reason, AUDIT_REASON)
            self.assertEqual(log.target_type, "disputes.dispute")
            self.assertEqual(log.target_id, str(self.dispute.pk))
            blob = json.dumps(
                {"meta": log.metadata, "before": log.before, "after": log.after}
            )
            for forbidden in (
                "PRIVATE_SENDER_TEXT",
                "PRIVATE_REMOVED_TEXT",
                "PRIVATE_PHOTO_CAPTION",
                self.photo_key,
                "private-media-bucket",
            ):
                self.assertNotIn(forbidden, blob)
        self.assertTrue(
            len([log for log in logs if not log.metadata.get("photo")]) == 2
        )
        photo_logs = [log for log in logs if log.metadata.get("photo")]
        self.assertEqual(len(photo_logs), 1)
        self.assertEqual(photo_logs[0].metadata["message_id"], self.photo_msg.pk)

    def test_paging_returns_newest_100_oldest_first_then_earlier_page(self):
        ChatMessage.objects.filter(match=self.match).delete()
        created = [
            ChatMessage.objects.create(
                match=self.match,
                sender=self.sender if idx % 2 == 0 else self.traveler,
                body=f"line-{idx:03d}",
            )
            for idx in range(105)
        ]
        trust = self._staff_client(self.staff[AdminRole.TRUST])
        page1 = trust.get(self.chat_url)
        self.assertEqual(page1.status_code, 200)
        bodies1 = [row["body"] for row in page1.context["messages_list"]]
        self.assertEqual(bodies1, [f"line-{idx:03d}" for idx in range(5, 105)])
        expected_older = f"{self.chat_url}?before={created[5].pk}"
        self.assertEqual(page1.context["older_url"], expected_older)
        self.assertContains(page1, f'href="{expected_older}"')

        page2 = trust.get(expected_older)
        self.assertEqual(page2.status_code, 200)
        bodies2 = [row["body"] for row in page2.context["messages_list"]]
        self.assertEqual(bodies2, [f"line-{idx:03d}" for idx in range(5)])
        self.assertEqual(page2.context["older_url"], "")

    def test_staff_can_read_on_chat_eligibility_and_no_extra_threads_query(self):
        eligibility_url = reverse("matches-chat-eligibility", args=(self.match.pk,))
        for active_status in Dispute.ACTIVE_STATUSES:
            self._set_dispute_status(active_status)
            self.assertTrue(_api(self.sender).get(eligibility_url).data["staff_can_read"])
            self.assertTrue(_api(self.traveler).get(eligibility_url).data["staff_can_read"])
            self.assertFalse(
                _api(self.scenario.outsider).get(eligibility_url).data["staff_can_read"]
            )

        # Threads list must not query disputes_dispute.
        with CaptureQueriesContext(connection) as ctx:
            resp = _api(self.sender).get(reverse("chat-threads"))
        self.assertEqual(resp.status_code, 200)
        self.assertFalse(
            any("disputes_dispute" in q["sql"] for q in ctx.captured_queries)
        )

        # Resolved and closed disputes report false.
        for finished in (Dispute.Status.RESOLVED, Dispute.Status.CLOSED):
            self._set_dispute_status(finished)
            self.assertFalse(_api(self.sender).get(eligibility_url).data["staff_can_read"])
            self.assertFalse(_api(self.traveler).get(eligibility_url).data["staff_can_read"])

        # Never-disputed match reports false.
        undisputed = build_scenario(prefix="dchat-nodispute")
        undisputed_match = undisputed.propose().match
        undisputed_url = reverse("matches-chat-eligibility", args=(undisputed_match.pk,))
        self.assertFalse(_api(undisputed.sender).get(undisputed_url).data["staff_can_read"])
        self.assertFalse(_api(undisputed.traveler).get(undisputed_url).data["staff_can_read"])

    def test_links_on_dispute_delivery_and_person_pages_per_role_and_self(self):
        dispute_page = reverse("admin_console:dispute-detail", args=(self.dispute.pk,))
        deal_page = reverse("admin_console:deal-detail", args=(self.deal.pk,))
        person_page = reverse("admin_console:user-detail", args=(self.sender.pk,))
        sender_deal_url = f"/admin/support/{self.sender.pk}/?deal={self.deal.pk}"
        traveler_deal_url = f"/admin/support/{self.traveler.pk}/?deal={self.deal.pk}"
        sender_plain_url = f"/admin/support/{self.sender.pk}/"

        # Unpatched (worker C route absent): returns empty cleanly without error.
        super_client = self._staff_client(self.staff[AdminRole.SUPER_ADMIN])
        unpatched = super_client.get(dispute_page)
        self.assertEqual(unpatched.status_code, 200)
        self.assertEqual(unpatched.context["support_links"], [])
        self.assertEqual(unpatched.context["dispute_chat_url"], self.chat_url)

        with patch(
            "apps.admin_panel.people_links.support_chat_href",
            side_effect=_fake_support_href,
        ):
            for role, user in self.staff.items():
                client = self._staff_client(user)
                can_answer = role in (AdminRole.SUPPORT, AdminRole.TRUST, AdminRole.SUPER_ADMIN)
                can_read_chat = role in (AdminRole.TRUST, AdminRole.SUPER_ADMIN)

                d_resp = client.get(dispute_page)
                self.assertEqual(d_resp.status_code, 200, role)
                self.assertEqual(
                    d_resp.context["dispute_chat_url"],
                    self.chat_url if can_read_chat else "",
                    role,
                )
                if can_read_chat:
                    self.assertContains(d_resp, f'href="{self.chat_url}"')
                else:
                    self.assertNotContains(d_resp, f'href="{self.chat_url}"')
                expected_links = (
                    [
                        {"role": "sender", "name": "Amina Sender", "url": sender_deal_url},
                        {"role": "traveler", "name": "Karim Traveler", "url": traveler_deal_url},
                    ]
                    if can_answer
                    else []
                )
                self.assertEqual(d_resp.context["support_links"], expected_links, role)
                if can_answer:
                    self.assertContains(d_resp, f'href="{sender_deal_url}"')
                    self.assertContains(d_resp, "Write to Amina Sender")
                else:
                    self.assertNotContains(d_resp, sender_deal_url)

                deal_resp = client.get(deal_page)
                self.assertEqual(deal_resp.status_code, 200, role)
                self.assertEqual(deal_resp.context["support_links"], expected_links, role)

                p_resp = client.get(person_page)
                self.assertEqual(p_resp.status_code, 200, role)
                self.assertEqual(
                    p_resp.context["support_url"],
                    sender_plain_url if can_answer else "",
                    role,
                )
                if can_answer:
                    self.assertContains(p_resp, f'href="{sender_plain_url}"')
                    self.assertContains(p_resp, "Messages with Wassla Support")
                else:
                    self.assertNotContains(p_resp, "Messages with Wassla Support")

            # Resolved dispute hides dispute_chat_url even for Super Admin.
            self._set_dispute_status(Dispute.Status.RESOLVED)
            resolved_resp = super_client.get(dispute_page)
            self.assertEqual(resolved_resp.context["dispute_chat_url"], "")
            self.assertNotContains(resolved_resp, f'href="{self.chat_url}"')
            self.assertEqual(len(resolved_resp.context["support_links"]), 2)

            # Never link to the staff member themself (or another staff account).
            self._set_dispute_status(Dispute.Status.OPEN)
            self.sender.is_staff = True
            self.sender.save(update_fields=["is_staff"])
            assign_admin_roles(self.sender, [AdminRole.SUPPORT])
            self_client = self._staff_client(self.sender)
            own_deal = self_client.get(deal_page)
            self.assertEqual(
                [item["role"] for item in own_deal.context["support_links"]],
                ["traveler"],
            )
            own_profile = self_client.get(person_page)
            self.assertEqual(own_profile.context["support_url"], "")
            self.assertNotContains(own_profile, "Messages with Wassla Support")

            # Another staff member's profile has no support link either.
            other_staff_profile = super_client.get(person_page)
            self.assertEqual(other_staff_profile.context["support_url"], "")

    def test_helper_refuses_dispute_chat_routes(self):
        covered = {name for task in helper_tasks.TASKS for name in task.covers}
        for route in ("dispute-chat", "dispute-chat-photo"):
            self.assertIn(route, helper_tasks.NO_TASK)
            self.assertNotIn(route, covered)
