"""L6A: the staff verification inbox (spec 13).

One menu line, IDs and tickets, with the total; its tabs carry their own counters; one review screen for both kinds with three
decisions: approve, ask for a new upload, reject.
"""

from __future__ import annotations

import json
import re
from datetime import timedelta
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth.models import Group, Permission
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import connection
from django.test import RequestFactory, TestCase, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from rest_framework.test import APIClient

from apps.admin_panel import console_menu
from apps.admin_panel import verification_inbox as inbox
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import has_admin_permission
from apps.admin_panel.services import (
    AdminReviewError,
    review_flight_proof,
    review_kyc_submission,
)
from apps.core.channels import KYC_STATUS_CHANGED, LEG_PROOF_STATUS_CHANGED
from apps.discovery.tests.support import STATIC_STORES
from apps.kyc.grpc_gen import kyc_pb2
from apps.kyc.grpc_server import KYCSubmissionServicer
from apps.kyc.models import KycSubmission
from apps.notifications import outbox
from apps.notifications.models import Notification, OutboundMessage, PushDevice
from apps.notifications.push import enqueue_fcm_for_event
from apps.notifications.tests.factories import push_device
from apps.notifications.tests.test_push import _RedisRecorder
from apps.notifications.tests.test_push import _user as _push_user
from apps.trips.models import Journey, JourneyLegProof
from apps.trips.proofs import STATE_REJECTED, leg_proof_satisfied, leg_proof_state
from apps.trips.tests.sea_world import FLIGHT, SEA

from .test_l3b_console import ConsoleWorld
from apps.admin_panel.tests.two_step_helpers import staff_login

ASK = inbox.RESUBMISSION_REQUESTED


def shown_decision(html: str) -> str:
    """The words of the state in a decided record's Decision card."""

    return re.search(
        r'<dt>Decision</dt><dd><span class="st[^"]*"><svg[^>]*>.*?</svg>([^<]+)</span></dd>',
        html,
        re.S,
    ).group(1)


class InboxWorld(ConsoleWorld):
    def build_inbox_world(self) -> None:
        self.build_console_world()
        self.set_sea_switch(True)
        self.applicants = [
            self.person(f"l6a-applicant-{index}@example.com", verified=False)
            for index in range(3)
        ]
        self.journey = self.make_journey(
            self.traveler,
            [(SEA, self.marseille, self.algiers), (FLIGHT, self.algiers, self.setif)],
            approve_tickets=False,
        )
        self.sea_leg, self.flight_leg = self.journey.legs.order_by("position")

    def submission(self, user, status=KycSubmission.Status.PENDING) -> KycSubmission:
        return KycSubmission.objects.create(
            user=user,
            document_type=KycSubmission.DocumentType.PASSPORT,
            idempotency_key=uuid4().hex,
            front_image_key=f"kyc/l6a/{uuid4().hex}.jpg",
            status=status,
        )

    def only(self, email: str, *codes: str):
        """A staff member holding exactly these capabilities, no role."""

        user = self.person(email, verified=False)
        user.is_staff = True
        user.save(update_fields=["is_staff"])
        group = Group.objects.create(name=f"l6a-{email}")
        group.permissions.add(
            *Permission.objects.filter(
                content_type__app_label="admin_panel", codename__in=codes
            )
        )
        user.groups.add(group)
        return user

    def request_for(self, user):
        request = RequestFactory().get("/admin/")
        request.user = user
        return request


# ---------------------------------------------------------------------------
# Counters, navigation, tabs and landing
# ---------------------------------------------------------------------------


@override_settings(STORAGES=STATIC_STORES)
class InboxCountTests(InboxWorld, TestCase):
    def setUp(self):
        self.build_inbox_world()
        for applicant in self.applicants:
            self.submission(applicant)
        self.submission(self.applicants[0], KycSubmission.Status.REJECTED)
        self.ticket(self.sea_leg, JourneyLegProof.Status.PENDING)
        self.ticket(self.flight_leg, JourneyLegProof.Status.APPROVED)
        self.kyc_only = self.only("l6a-kyc-only@example.com", "view_dashboard", "view_kyc")
        self.tickets_only = self.only(
            "l6a-tickets-only@example.com", "view_dashboard", "view_flight_proofs"
        )

    def queue_rows(self, user, route: str) -> int:
        response = self.get(user, reverse(route), status=inbox.WAITING_STATUS)
        return self.body(response).count("data-row-link")

    def menu_line(self, user):
        request = self.request_for(user)
        for section in console_menu.menu(request)["sections"]:
            for item in section["items"]:
                if item["label"] == "IDs and tickets":
                    return item, console_menu.waiting(request)
        return None, console_menu.waiting(request)

    def test_each_counter_and_the_total_equal_the_queues_own_rows_for_every_role(self):
        for user, expected in (
            (self.trust, {"id_checks": 3, "tickets": 1}),
            (self.root, {"id_checks": 3, "tickets": 1}),
            (self.kyc_only, {"id_checks": 3}),
            (self.tickets_only, {"tickets": 1}),
            (self.support, {}),
            (self.ops, {}),
        ):
            with self.subTest(user.email):
                line, counts = self.menu_line(user)
                self.assertEqual(
                    {code: counts[code] for code in ("id_checks", "tickets") if code in counts},
                    expected,
                )
                if expected:
                    self.assertEqual(line["count"], sum(expected.values()))
                else:
                    self.assertIsNone(line)
                for code, tab in zip(("id_checks", "tickets"), inbox.TABS):
                    if code in expected:
                        self.assertEqual(self.queue_rows(user, tab.route), counts[code])

    def test_the_menu_has_one_line_with_the_total(self):
        body = self.body(self.get(self.trust, reverse("admin_console:overview")))

        self.assertNotIn("KYC review", body)
        self.assertNotIn(">Ticket proofs<", body)
        self.assertIn(
            '<span class="t">IDs and tickets</span><span class="n">4<span class="hid"> waiting</span></span>',
            body,
        )

    def test_the_menu_total_falls_when_a_decision_is_saved(self):
        pending = KycSubmission.objects.filter(status="pending").first()
        review_kyc_submission(actor=self.trust, submission_id=pending.pk, decision="approved")

        self.assertEqual(self.menu_line(self.trust)[0]["count"], 3)

    def test_a_role_with_one_capability_sees_only_that_tab(self):
        body = self.body(self.get(self.kyc_only, reverse("admin_console:kyc-queue")))
        self.assertNotIn('aria-label="Sections"', body)
        self.assertNotIn(reverse("admin_console:proof-queue"), body)

        body = self.body(self.get(self.tickets_only, reverse("admin_console:proof-queue")))
        self.assertNotIn('aria-label="Sections"', body)
        self.assertNotIn(reverse("admin_console:kyc-queue"), body)
        self.assertEqual(
            self.get(self.tickets_only, reverse("admin_console:kyc-queue")).status_code, 403
        )

    def test_a_role_with_neither_capability_cannot_open_the_inbox(self):
        staff_login(self.client, self.ops)
        self.assertEqual(self.client.get(reverse("admin_console:verification")).status_code, 403)

    def test_the_tabs_open_exactly_what_they_count(self):
        body = self.body(self.get(self.trust, reverse("admin_console:proof-queue")))

        self.assertIn('href="/admin/verification/kyc/?status=pending"', body)
        self.assertIn('href="/admin/verification/flight-proofs/?status=pending"', body)
        self.assertIn('ID checks<span class="n">3</span>', body)
        self.assertIn('aria-current="page">Tickets<span class="n">1</span>', body)

    def test_opening_verification_lands_on_the_first_tab_with_work(self):
        landing = reverse("admin_console:verification")
        staff_login(self.client, self.trust)
        self.assertRedirects(
            self.client.get(landing),
            "/admin/verification/kyc/?status=pending",
            fetch_redirect_response=False,
        )

        KycSubmission.objects.filter(status="pending").delete()
        self.assertRedirects(
            self.client.get(landing),
            "/admin/verification/flight-proofs/?status=pending",
            fetch_redirect_response=False,
        )

        JourneyLegProof.objects.filter(status="pending").delete()
        self.assertRedirects(
            self.client.get(landing),
            "/admin/verification/kyc/?status=pending",
            fetch_redirect_response=False,
        )

    def test_a_tickets_only_role_lands_on_tickets(self):
        staff_login(self.client, self.tickets_only)
        self.assertRedirects(
            self.client.get(reverse("admin_console:verification")),
            "/admin/verification/flight-proofs/?status=pending",
            fetch_redirect_response=False,
        )

    def test_the_overview_keeps_one_work_item_per_tab_from_the_same_counts(self):
        body = self.body(self.get(self.trust, reverse("admin_console:overview")))

        self.assertEqual(body.count("<b>ID checks</b>"), 1)
        self.assertEqual(body.count("<b>Tickets</b>"), 1)
        self.assertNotIn("KYC", body)

    def test_the_counts_cost_one_measure_whatever_reads_them(self):
        request = self.request_for(self.kyc_only)
        request.resolver_match = SimpleNamespace(url_name="kyc-queue")
        # The user's permission cache is warm on every real console request
        # (the view's own guard reads it first), so it is not counted here.
        self.assertTrue(has_admin_permission(self.kyc_only, "view_kyc"))
        with CaptureQueriesContext(connection) as queries:
            console_menu.waiting(request)
        with self.assertNumQueries(0):
            console_menu.menu(request)
            console_menu.tabs(request)
            console_menu.ids_and_tickets_url(request)
        self.assertLessEqual(len(queries.captured_queries), 4)

    def test_the_queue_page_costs_the_same_however_many_rows_wait(self):
        def cost() -> int:
            staff_login(self.client, self.trust)
            url = reverse("admin_console:kyc-queue")
            with CaptureQueriesContext(connection) as queries:
                self.client.get(url, {"status": "pending"})
            return len(queries.captured_queries)

        before = cost()
        for index in range(4):
            self.submission(self.person(f"l6a-more-{index}@example.com", verified=False))
        self.assertEqual(cost(), before)


# ---------------------------------------------------------------------------
# The three decisions, for both kinds
# ---------------------------------------------------------------------------


@override_settings(STORAGES=STATIC_STORES)
class DecisionTests(InboxWorld, TestCase):
    def setUp(self):
        self.build_inbox_world()
        self.applicant = self.applicants[0]

    def decide_kyc(self, decision, reason=""):
        submission = self.submission(self.applicant)
        with patch("apps.core.redis_bus.publish_after_commit") as publish:
            review_kyc_submission(
                actor=self.trust, submission_id=submission.pk, decision=decision, reason=reason
            )
        submission.refresh_from_db()
        return submission, publish

    def decide_ticket(self, decision, reason="", leg=None):
        proof = self.ticket(leg or self.sea_leg, JourneyLegProof.Status.PENDING)
        with patch("apps.core.redis_bus.publish_after_commit") as publish:
            review_flight_proof(
                actor=self.trust, proof_id=proof.pk, expected_leg_revision=proof.leg.updated_at, decision=decision, reason=reason
            )
        proof.refresh_from_db()
        return proof, publish

    def audit(self, record) -> AdminAuditLog:
        meta = record._meta
        return AdminAuditLog.objects.get(
            target_type=f"{meta.app_label}.{meta.model_name}", target_id=str(record.pk)
        )

    def test_each_decision_writes_its_status_audit_and_notification_for_an_id(self):
        cases = (
            ("approved", "", "approved", "approved", "kyc.approved"),
            (ASK, "Photo is blurred", "rejected", "action_required", "kyc.rejected"),
            ("rejected", "Not a valid document", "rejected", "action_required", "kyc.rejected"),
        )
        for decision, reason, status, notified, action in cases:
            with self.subTest(decision):
                submission, publish = self.decide_kyc(decision, reason)

                self.assertEqual(submission.status, status)
                self.assertEqual(submission.rejection_reason, reason)
                audit = self.audit(submission)
                self.assertEqual(audit.action, action)
                self.assertEqual(audit.actor, self.trust)
                self.assertEqual(audit.reason, reason)
                self.assertEqual(audit.before["status"], "pending")
                self.assertEqual(audit.after["status"], status)
                self.assertEqual(audit.metadata, {"outcome": decision})
                message = OutboundMessage.objects.get(
                    key=f"kyc_status:{submission.pk}:{status}"
                )
                self.assertEqual(message.context["status"], notified)
                self.assertEqual(message.context["outcome"], decision)
                channel, payload = publish.call_args.args
                self.assertEqual(channel, KYC_STATUS_CHANGED)
                self.assertEqual((payload["status"], payload["outcome"]), (status, decision))
                self.assertEqual(publish.call_args.kwargs["targets"], [self.applicant.pk])

    def test_each_decision_writes_its_status_audit_and_notification_for_a_ticket(self):
        cases = (
            ("approved", "", "approved", "flight_proof.approved"),
            (ASK, "Wrong sailing date", "rejected", "flight_proof.rejected"),
            ("rejected", "Not a ticket", "rejected", "flight_proof.rejected"),
        )
        for decision, reason, status, action in cases:
            with self.subTest(decision):
                proof, publish = self.decide_ticket(decision, reason)

                self.assertEqual(proof.status, status)
                audit = self.audit(proof)
                self.assertEqual(audit.action, action)
                self.assertEqual(audit.reason, reason)
                self.assertEqual(audit.metadata, {"outcome": decision})
                message = OutboundMessage.objects.get(
                    key=f"leg_proof_status:{proof.pk}:{status}"
                )
                self.assertEqual(message.context["outcome"], decision)
                self.assertEqual(message.context["mode"], SEA)
                channel, payload = publish.call_args.args
                self.assertEqual(channel, LEG_PROOF_STATUS_CHANGED)
                self.assertEqual(payload["outcome"], decision)

    def test_asking_for_more_or_rejecting_needs_a_reason(self):
        for decision in (ASK, "rejected"):
            with self.subTest(decision):
                submission = self.submission(self.applicant)
                proof = self.ticket(self.sea_leg, JourneyLegProof.Status.PENDING)
                with self.assertRaises(AdminReviewError):
                    review_kyc_submission(
                        actor=self.trust, submission_id=submission.pk, decision=decision, reason="  "
                    )
                with self.assertRaises(AdminReviewError):
                    review_flight_proof(actor=self.trust, proof_id=proof.pk, expected_leg_revision=proof.leg.updated_at, decision=decision)
                submission.refresh_from_db()
                proof.refresh_from_db()
                self.assertEqual((submission.status, proof.status), ("pending", "pending"))

    def test_an_unknown_decision_is_refused(self):
        submission = self.submission(self.applicant)
        with self.assertRaises(AdminReviewError):
            review_kyc_submission(
                actor=self.trust, submission_id=submission.pk, decision="expired", reason="x"
            )

    def test_a_replay_of_the_same_decision_is_silent_and_a_different_one_is_refused(self):
        submission, _ = self.decide_kyc(ASK, "Blurred")

        # The same form posted twice: nothing new is written.
        review_kyc_submission(
            actor=self.trust, submission_id=submission.pk, decision=ASK, reason="Blurred"
        )
        self.assertEqual(AdminAuditLog.objects.filter(target_id=str(submission.pk), target_type="kyc.kycsubmission").count(), 1)
        # A second reviewer choosing "reject" on the same row is told it is
        # already decided, although both store the rejected status.
        with self.assertRaises(AdminReviewError):
            review_kyc_submission(
                actor=self.trust, submission_id=submission.pk, decision="rejected", reason="No"
            )
        proof, _ = self.decide_ticket("rejected", "No")
        with self.assertRaises(AdminReviewError):
            review_flight_proof(actor=self.trust, proof_id=proof.pk, expected_leg_revision=proof.leg.updated_at, decision=ASK, reason="Again")

    def test_asking_for_more_keeps_the_leg_unmatchable_and_approval_still_opens_it(self):
        proof, _ = self.decide_ticket(ASK, "Blurred", leg=self.flight_leg)
        self.flight_leg.refresh_from_db()

        self.assertFalse(leg_proof_satisfied(self.flight_leg))
        self.assertEqual(leg_proof_state(self.flight_leg), STATE_REJECTED)

        self.decide_ticket("approved", leg=self.flight_leg)
        self.flight_leg.refresh_from_db()
        self.assertTrue(leg_proof_satisfied(self.flight_leg))

    def test_the_api_takes_the_same_three_decisions(self):
        api = APIClient()
        staff_login(api, self.trust)
        submission = self.submission(self.applicant)
        url = reverse("admin-kyc-review", args=(submission.pk,))

        refused = api.post(url, {"decision": ASK}, format="json")
        self.assertEqual(refused.status_code, 400)
        self.assertIn("reason", refused.data)

        response = api.post(url, {"decision": ASK, "reason": "Blurred"}, format="json")
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(self.audit(submission).metadata, {"outcome": ASK})


@override_settings(STORAGES=STATIC_STORES, S3_BUCKET_PROOF="shiptrip-proof-test")
class ResubmissionTests(InboxWorld, TestCase):
    def setUp(self):
        self.build_inbox_world()

    def test_an_applicant_can_submit_a_new_id_after_ask_for_more(self):
        applicant = self.applicants[0]
        first = self.submission(applicant)
        review_kyc_submission(
            actor=self.trust, submission_id=first.pk, decision=ASK, reason="Blurred"
        )
        servicer = KYCSubmissionServicer()

        response = servicer.RecordSubmission(
            kyc_pb2.RecordSubmissionRequest(
                user_id=applicant.pk,
                document_type=kyc_pb2.DOCUMENT_TYPE_PASSPORT,
                idempotency_key=uuid4().hex,
                front_image_key="kyc-docs/l6a/new-front.jpg",
            ),
            None,
        )

        self.assertTrue(response.created)
        again = KycSubmission.objects.get(pk=response.submission_id)
        self.assertEqual(again.status, "pending")
        self.assertEqual(console_menu.waiting(self.request_for(self.trust))["id_checks"], 1)

    def test_a_traveler_can_upload_a_new_ticket_after_ask_for_more(self):
        from apps.trips.tests.test_phase8fa_journey_editing import PNG_2x2

        # A journey waits in verification until its tickets are approved; that
        # is where a traveler sends a ticket again.
        journey = self.make_journey(
            self.traveler,
            [(FLIGHT, self.algiers, self.setif)],
            approve_tickets=False,
            status=Journey.Status.PENDING_VERIFICATION,
        )
        leg = journey.legs.get()
        first = self.ticket(leg, JourneyLegProof.Status.PENDING)
        review_flight_proof(
            actor=self.trust, proof_id=first.pk, expected_leg_revision=first.leg.updated_at, decision=ASK, reason="Blurred"
        )
        api = APIClient()
        api.force_authenticate(self.traveler)
        with patch("apps.trips.views.put_object"):
            response = api.post(
                reverse("journey-leg-proof-create", args=(journey.pk, leg.pk)),
                {
                    "kind": "boarding_pass",
                    "photo": SimpleUploadedFile("pass.png", PNG_2x2, content_type="image/png"),
                },
                format="multipart",
            )

        self.assertEqual(response.status_code, 201, response.data)
        self.assertEqual(JourneyLegProof.objects.filter(leg=leg, status="pending").count(), 1)


# ---------------------------------------------------------------------------
# The one review screen
# ---------------------------------------------------------------------------


@override_settings(STORAGES=STATIC_STORES)
class ReviewScreenTests(InboxWorld, TestCase):
    def setUp(self):
        self.build_inbox_world()
        self.kyc = self.submission(self.applicants[0])
        self.proof = self.ticket(self.sea_leg, JourneyLegProof.Status.PENDING)
        self.kyc_url = reverse("admin_console:kyc-detail", args=(self.kyc.pk,))
        self.proof_url = reverse("admin_console:proof-detail", args=(self.proof.pk,))

    def test_next_waiting_links_keep_filters_and_exclude_current_and_own(self):
        from html import unescape
        from urllib.parse import parse_qs, urlsplit

        other = self.submission(self.applicants[1])
        own = self.submission(self.trust)
        query = "?q=l6a&status=pending&page=2&next=https://example.org"
        response = self.post(self.trust, self.kyc_url + query, {
            "decision": "approved", "confirm": "on",
        })
        assert response.status_code == 302
        assert "next=" not in response.url
        with patch("apps.admin_panel.console_views.readable_many",
                   side_effect=lambda store, keys: {key: True for key in keys}):
            page = self.get(self.trust, response.url)
        next_url = page.context["next_url"]
        assert urlsplit(next_url).path == reverse("admin_console:kyc-detail", args=(other.pk,))
        assert parse_qs(urlsplit(next_url).query) == {"q": ["l6a"], "status": ["pending"], "page": ["2"]}
        assert str(own.pk) != str(other.pk)
        assert unescape(next_url) in unescape(page.content.decode())
        # The same link, now named for the queue it walks.
        assert "Next ID" in page.content.decode()

    def test_ticket_next_keeps_mode_and_own_review_is_denied(self):
        from urllib.parse import parse_qs, urlsplit
        from apps.admin_panel.permissions import AdminRole, assign_admin_roles

        other = self.ticket(self.flight_leg, JourneyLegProof.Status.PENDING)
        with patch("apps.admin_panel.console_views.store_for_bucket") as store:
            store.return_value.readable.return_value = True
            response = self.post(self.trust, self.proof_url + "?status=pending&mode=FLIGHT", {
                "decision": "approved", "confirm": "on",
                "expected_leg_revision": self.sea_leg.updated_at.isoformat(),
            })
            assert response.status_code == 302
            # The flight filter excludes the sea proof currently being reviewed.
            page = self.get(self.trust, response.url)
        assert urlsplit(page.context["next_url"]).path == reverse("admin_console:proof-detail", args=(other.pk,))
        assert parse_qs(urlsplit(page.context["next_url"]).query)["mode"] == ["FLIGHT"]

        traveler = self.traveler
        traveler.is_staff = True
        traveler.save(update_fields=["is_staff"])
        assign_admin_roles(traveler, [AdminRole.TRUST])
        with patch("apps.admin_panel.console_views.store_for_bucket") as store:
            own_page = self.get(traveler, self.proof_url)
            assert own_page.status_code == 200
            store.assert_not_called()
        assert "You cannot open or review your own evidence" in own_page.content.decode()
        assert self.post(traveler, self.proof_url, {"decision": "approved", "confirm": "on",
            "expected_leg_revision": self.sea_leg.updated_at.isoformat()}).status_code == 403
        evidence = reverse("admin_console:proof-evidence", args=(self.proof.pk,))
        assert self.get(traveler, evidence).status_code == 403

    def test_ticket_decision_is_bound_to_the_leg_that_was_reviewed(self):
        leg = self.proof.leg
        revision = leg.updated_at.isoformat()
        self.assertIn(revision, self.body(self.get(self.trust, self.proof_url)))
        api = APIClient()
        staff_login(api, self.trust)
        url = reverse("admin-flight-proof-review", args=(self.proof.pk,))
        data = {"decision": "approved"}
        assert api.post(url, data, format="json").status_code == 400
        data["expected_leg_revision"] = revision
        leg.save(update_fields=["updated_at"])
        stale = api.post(url, data, format="json")
        assert stale.status_code == 409, stale.data
        assert stale.data["code"] == "leg_changed_since_opened"
        screen = self.post(self.trust, self.proof_url, {**data, "confirm": "on"})
        self.assertIn("Reload the ticket", screen.content.decode())
        self.proof.refresh_from_db()
        assert self.proof.status == "pending"
        data["expected_leg_revision"] = leg.updated_at.isoformat()
        approved = api.post(url, data, format="json")
        assert approved.status_code == 200, approved.data
        assert approved.data["status"] == "approved"
        assert "leg_revision" in approved.data

    def test_both_kinds_offer_the_same_three_decisions(self):
        for url in (self.kyc_url, self.proof_url):
            with self.subTest(url):
                body = self.body(self.get(self.trust, url))
                self.assertIn('name="decision" value="approved"', body)
                self.assertIn('name="decision" value="resubmission_requested"', body)
                self.assertIn('name="decision" value="rejected"', body)
                self.assertIn("Ask for a new upload", body)
                self.assertIn("Reason, required unless you approve", body)
                # The way back to the queue the record belongs to.
                label = "ID checks" if url == self.kyc_url else "Tickets"
                queue = reverse(
                    "admin_console:kyc-queue" if url == self.kyc_url
                    else "admin_console:proof-queue"
                )
                self.assertRegex(body, rf'<a class="back" href="{queue}"><svg.*?</svg>{label}</a>')

    def test_ask_for_more_from_the_screen_needs_a_reason_and_then_reads_as_such(self):
        refused = self.post(
            self.trust,
            self.proof_url,
            {"expected_leg_revision": self.proof.leg.updated_at.isoformat(), "decision": ASK, "reason": "", "confirm": "on"},
        )
        self.assertEqual(refused.status_code, 200)
        self.assertIn("Say what is wrong", refused.content.decode())
        self.proof.refresh_from_db()
        self.assertEqual(self.proof.status, "pending")

        saved = self.post(
            self.trust,
            self.proof_url,
            {"expected_leg_revision": self.proof.leg.updated_at.isoformat(), "decision": ASK, "reason": "Wrong sailing date", "confirm": "on"},
        )
        self.assertEqual(saved.status_code, 302)
        self.proof.refresh_from_db()
        self.assertEqual(self.proof.status, "rejected")

        detail = self.body(self.get(self.trust, self.proof_url))
        self.assertIn("New upload requested", detail)
        self.assertEqual(shown_decision(detail), "New upload requested")
        self.assertIn("It cannot be decided again.", detail)
        queue = self.body(
            self.get(self.trust, reverse("admin_console:proof-queue"), status="rejected")
        )
        self.assertIn("New upload requested", queue)

    def test_a_rejection_still_reads_as_rejected(self):
        self.post(
            self.trust,
            self.kyc_url,
            {"decision": "rejected", "reason": "Not a document", "confirm": "on"},
        )
        detail = self.body(self.get(self.trust, self.kyc_url))

        self.assertEqual(shown_decision(detail), "Rejected")
        self.assertIn("It cannot be decided again.", detail)
        self.assertNotIn("New upload requested", detail)

    def test_a_viewer_without_review_rights_sees_no_decision_buttons(self):
        viewer = self.only("l6a-viewer@example.com", "view_dashboard", "view_kyc")
        body = self.body(self.get(viewer, self.kyc_url))

        self.assertNotIn('value="resubmission_requested"', body)
        self.assertIn("cannot decide it", body)
        denied = self.post(
            viewer, self.kyc_url, {"decision": "approved", "confirm": "on"}
        )
        self.assertEqual(denied.status_code, 403)


# ---------------------------------------------------------------------------
# What the person reads: email and push, three languages
# ---------------------------------------------------------------------------


@override_settings(STORAGES=STATIC_STORES)
class QueueShapeTests(InboxWorld, TestCase):
    """The lists (Waiting, longest first, then Decided) and a record's place in them."""

    def setUp(self):
        self.build_inbox_world()
        KycSubmission.objects.filter(status="pending").delete()
        self.older = self.submission(self.applicants[0])
        self.newer = self.submission(self.applicants[1])
        KycSubmission.objects.filter(pk=self.older.pk).update(
            created_at=self.now - timedelta(days=3)
        )
        self.queue = reverse("admin_console:kyc-queue")

    def detail(self, submission) -> str:
        return reverse("admin_console:kyc-detail", args=(submission.pk,))

    def sections(self, **query) -> list[str]:
        response = self.get(self.trust, self.queue, **query)
        return [section.get("heading", "") for section in response.context["sections"]]

    def test_the_longest_wait_comes_first_and_decided_rows_after_it(self):
        review_kyc_submission(actor=self.trust, submission_id=self.newer.pk, decision="approved")
        waiting = self.submission(self.applicants[2])

        body = self.body(self.get(self.trust, self.queue, q="l6a-applicant"))

        places = [body.index(f'href="{self.detail(row)}') for row in (self.older, waiting, self.newer)]
        self.assertEqual(places, sorted(places))
        self.assertIn("The limit is 24 hours", body)
        self.assertIn("Within 24 hours", body)
        self.assertEqual(self.sections(q="l6a-applicant"), ["Waiting", "Decided"])

    def test_a_state_filter_keeps_only_its_part(self):
        review_kyc_submission(actor=self.trust, submission_id=self.newer.pk, decision="approved")

        pending = self.body(self.get(self.trust, self.queue, status="pending", q="l6a"))

        self.assertEqual(self.sections(status="pending"), ["Waiting"])
        self.assertIn('href="?q=l6a">Every state</a>', pending)
        self.assertEqual(self.sections(status="approved", q="l6a"), ["Decided"])
        self.assertEqual(self.sections(status="expired"), [""])

    def test_the_review_page_says_where_the_record_stands(self):
        own = self.submission(self.trust)

        page = self.get(self.trust, self.detail(self.older))

        self.assertEqual(page.context["place"], {"position": 1, "total": 2})
        self.assertEqual(page.context["next_url"], self.detail(self.newer))
        self.assertNotIn(self.detail(own), page.content.decode())

    def test_a_decided_id_points_at_the_newer_upload(self):
        review_kyc_submission(
            actor=self.trust, submission_id=self.older.pk,
            decision=ASK, reason="The page is cut off.",
        )
        again = self.submission(self.applicants[0])

        body = self.body(self.get(self.trust, self.detail(self.older)))

        self.assertIn("has sent a new ID", body)
        self.assertIn(f'href="{self.detail(again)}"', body)
        self.assertIn("The page is cut off.", body)
        self.assertNotIn("has sent a new ID", self.body(self.get(self.trust, self.detail(again))))

    def test_who_decided_is_named_only_to_a_reader_of_the_audit_log(self):
        self.trust.full_name = "Lydia Reviewer"
        self.trust.save(update_fields=["full_name"])
        review_kyc_submission(actor=self.trust, submission_id=self.older.pk, decision="approved")
        viewer = self.only("l6a-viewer@example.com", "view_kyc")

        self.assertIn("Lydia Reviewer", self.body(self.get(self.trust, self.detail(self.older))))
        unnamed = self.body(self.get(viewer, self.detail(self.older)))

        self.assertNotIn("Lydia Reviewer", unnamed)
        self.assertNotIn("Decided by", unnamed)
        self.assertNotIn("Lydia Reviewer", self.body(self.get(viewer, self.queue)))


def _email(kind, language, **context):
    return outbox.render(
        OutboundMessage(kind=kind, language=language, context={"reason": "Blurred", **context})
    )


class ResubmissionCopyTests(TestCase):
    def test_the_id_email_asks_for_a_new_upload_in_every_language(self):
        expected = {
            "en": "We need a new upload of your identity document",
            "fr": "Nous avons besoin d’un nouvel envoi de votre pièce d’identité",
            "ar": "نحتاج إلى إعادة رفع وثيقة هويتك",
        }
        for language, heading in expected.items():
            with self.subTest(language):
                _subject, body = _email(
                    OutboundMessage.Kind.KYC_STATUS,
                    language,
                    status="action_required",
                    outcome=ASK,
                )
                self.assertIn(heading, body)
                self.assertIn("Blurred", body)
        _subject, rejected = _email(
            OutboundMessage.Kind.KYC_STATUS, "en", status="action_required", outcome="rejected"
        )
        self.assertIn("Your identity verification needs attention", rejected)
        self.assertNotIn("new upload", rejected)

    def test_the_ticket_email_names_the_ticket_and_asks_for_a_new_upload(self):
        expected = {
            ("FLIGHT", "en"): "We need a new upload of your flight ticket",
            ("SEA", "en"): "We need a new upload of your ferry ticket",
            ("FLIGHT", "fr"): "Nous avons besoin d’un nouvel envoi de votre billet d’avion",
            ("SEA", "fr"): "Nous avons besoin d’un nouvel envoi de votre billet de ferry",
            ("FLIGHT", "ar"): "نحتاج إلى إعادة رفع تذكرة الطيران",
            ("SEA", "ar"): "نحتاج إلى إعادة رفع تذكرة العبّارة",
        }
        for (mode, language), heading in expected.items():
            with self.subTest(f"{mode}-{language}"):
                _subject, body = _email(
                    OutboundMessage.Kind.LEG_PROOF_STATUS,
                    language,
                    status="action_required",
                    outcome=ASK,
                    mode=mode,
                    journey_reference="J-7",
                )
                self.assertIn(heading, body)
                self.assertIn("J-7", body)


@override_settings(FCM_ENABLED=True, FCM_STREAM="notif:fcm")
class ResubmissionPushTests(TestCase):
    def titles(self, channel, payload) -> set[str]:
        recorder = _RedisRecorder()
        users = [
            _push_user(f"l6a-{language}-{uuid4().hex[:6]}@example.com", language)
            for language in ("en", "fr", "ar")
        ]
        event_id = f"event-{uuid4().hex}"
        for user in users:
            push_device(
                user=user,
                installation_id=uuid4(),
                token=f"fcm-token-{uuid4().hex}",
                platform=PushDevice.Platform.ANDROID,
            )
            Notification.objects.create(
                recipient=user, channel=channel, event_id=event_id, payload={}
            )
        with patch("apps.core.redis_bus.get_client", return_value=recorder):
            enqueue_fcm_for_event(
                channel=channel,
                event_id=event_id,
                payload=payload,
                targets=[user.pk for user in users],
            )
        return {json.loads(entry[1]["payload"])["title"] for entry in recorder.entries}

    def test_an_id_ask_for_more_push_says_we_need_a_new_upload(self):
        self.assertEqual(
            self.titles(KYC_STATUS_CHANGED, {"status": "rejected", "outcome": ASK}),
            {
                "We need a new photo of your ID",
                "Nous avons besoin d’une nouvelle photo de votre pièce d’identité",
                "نحتاج إلى صورة جديدة لوثيقة هويتك",
            },
        )
        self.assertIn(
            "Your ID check was not accepted",
            self.titles(KYC_STATUS_CHANGED, {"status": "rejected", "outcome": "rejected"}),
        )

    def test_a_ticket_ask_for_more_push_names_the_ticket(self):
        self.assertEqual(
            self.titles(LEG_PROOF_STATUS_CHANGED, {"status": "rejected", "outcome": ASK, "mode": SEA}),
            {
                "We need a new ferry ticket",
                "Nous avons besoin d’un nouveau billet de ferry",
                "نحتاج إلى تذكرة عبّارة جديدة",
            },
        )
        self.assertIn(
            "We need a new flight ticket",
            self.titles(LEG_PROOF_STATUS_CHANGED, {"status": "rejected", "outcome": ASK, "mode": FLIGHT}),
        )
        self.assertIn(
            "Your flight ticket was not accepted",
            self.titles(
                LEG_PROOF_STATUS_CHANGED, {"status": "rejected", "outcome": "rejected", "mode": FLIGHT}
            ),
        )

