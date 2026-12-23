"""A2: reporting and blocking public listings, and staff hiding a request.

A member reports a public profile, trip or request and blocks its owner from
the same target (App Store 1.2 extended beyond chat). Staff decide the reports
with an audited reason, and may hide a parcel request from discovery and
matching. None of this cancels a deal, refunds money or moves a payment.
"""

from __future__ import annotations

from datetime import timedelta
from urllib.parse import urlencode
from uuid import uuid4

import pytest

from django.core.exceptions import PermissionDenied
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import ProfilePhoto, User, UserBlock
from apps.admin_panel import worklist
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.tests.l10_world import DRIVE, AcceptanceWorld, api
from apps.deals.models import Deal
from apps.discovery.models import ListingReport, PublicProfile
from apps.discovery.tests.support import STATIC_STORES, DiscoveryWorld
from apps.finance.models import PaymentOrder, PaymentRefund
from apps.matching.compatibility import evaluate_compatibility
from apps.matching.discovery import phase2_policy
from apps.parcels import tracking
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.moderation import set_request_hidden
from apps.trips.models import Journey

REPORTS = "discovery-reports"
BLOCKS = "discovery-blocks"
TRIPS = "discovery-trips"
REQUESTS = "discovery-requests"
PEOPLE = "discovery-people"
PERSON = "discovery-person"
PERSON_REVIEWS = "discovery-person-reviews"


def make_staff(email: str, role: str) -> User:
    user = User.objects.create_user(
        username=email, email=email, password="Sup3rStrongPass!", is_staff=True
    )
    assign_admin_roles(user, [role])
    return user


class ListingWorld(DiscoveryWorld):
    """The canonical world with both sides' public profiles visible."""

    def build_listing_world(self) -> None:
        self.build_discovery_world()
        self.traveler_profile = self.opt_in(self.traveler, (self.algiers, self.jijel))
        self.sender_profile = self.opt_in(self.sender, (self.paris, self.jijel))

    # -- API clients -------------------------------------------------------

    def report(self, user, kind: str, *, public_id=None, target_id=None, **body):
        payload = {"kind": kind, "reason": body.pop("reason", "spam"), **body}
        if public_id is not None:
            payload["public_id"] = str(public_id)
        if target_id is not None:
            payload["id"] = target_id
        return api(user).post(reverse(REPORTS), payload, format="json")

    def block(self, user, kind: str, *, public_id=None, target_id=None):
        payload = {"kind": kind}
        if public_id is not None:
            payload["public_id"] = str(public_id)
        if target_id is not None:
            payload["id"] = target_id
        return api(user).post(reverse(BLOCKS), payload, format="json")

    # -- public reads ------------------------------------------------------

    def listing_ids(self, user, url_name: str, key: str, **query) -> list[int]:
        return [row[key] for row in api(user).get(reverse(url_name), query).data["results"]]

    def person_ids(self, user, role: str) -> list[str]:
        return [
            row["id"]
            for row in api(user).get(reverse(PEOPLE), {"role": role}).data["results"]
        ]

    def compat_codes(self) -> tuple[str, ...]:
        # Re-read the request: a staff hide writes the row, not this instance.
        return evaluate_compatibility(
            delivery_request=DeliveryRequest.objects.get(pk=self.request.pk),
            journey=self.journey,
            policy=phase2_policy(),
        ).rejection_codes


class ListingReportApiTests(ListingWorld, TestCase):
    def setUp(self):
        self.build_listing_world()

    def test_each_kind_is_reported_once_and_repeats_answer_the_first(self):
        cases = (
            (
                "profile",
                {"public_id": self.traveler_profile.public_id},
                self.traveler_profile.pk,
                self.traveler,
                self.sender,
            ),
            (
                "trip",
                {"target_id": self.journey.pk},
                self.journey.pk,
                self.traveler,
                self.sender,
            ),
            (
                "request",
                {"target_id": self.request.pk},
                self.request.pk,
                self.sender,
                self.traveler,
            ),
        )
        for kind, target, expected_target, subject, reporter in cases:
            with self.subTest(kind):
                first = self.report(reporter, kind, note="Please look", **target)
                again = self.report(reporter, kind, reason="scam", **target)

                self.assertEqual(first.status_code, 201, first.data)
                self.assertEqual(first.data, {"reported": True})
                self.assertEqual(again.status_code, 200, again.data)
                self.assertEqual(again.data, {"reported": True})
                report = ListingReport.objects.get(kind=kind, target_id=expected_target)
                self.assertEqual(report.subject, subject)
                self.assertEqual(report.reporter, reporter)
                self.assertEqual(report.reason, "spam")
                self.assertEqual(report.note, "Please look")
                self.assertEqual(report.status, ListingReport.Status.OPEN)
        self.assertEqual(ListingReport.objects.count(), 3)

    def test_reporting_your_own_listing_is_refused(self):
        cases = (
            ("profile", {"public_id": self.sender_profile.public_id}, self.sender),
            ("trip", {"target_id": self.journey.pk}, self.traveler),
            ("request", {"target_id": self.request.pk}, self.sender),
        )
        for kind, target, owner in cases:
            with self.subTest(kind):
                response = self.report(owner, kind, **target)
                self.assertEqual(response.status_code, 400, response.data)
                self.assertEqual(response.data["code"], "own_content")
        self.assertFalse(ListingReport.objects.exists())

    def test_a_hidden_or_unknown_target_answers_not_found(self):
        self.assertEqual(
            self.report(self.sender, "profile", public_id=uuid4()).status_code, 404
        )
        self.assertEqual(
            self.report(self.sender, "trip", target_id=999_999).status_code, 404
        )
        self.assertEqual(
            self.report(self.traveler, "request", target_id=999_999).status_code, 404
        )

        PublicProfile.objects.filter(pk=self.traveler_profile.pk).update(
            hidden_at=timezone.now(), hidden_reason="Test hide"
        )
        hidden_profile = self.report(
            self.sender, "profile", public_id=self.traveler_profile.public_id
        )
        self.assertEqual(hidden_profile.status_code, 404)
        self.assertEqual(hidden_profile.data["code"], "not_found")

        Journey.objects.filter(pk=self.journey.pk).update(paused_at=timezone.now())
        paused = self.report(self.sender, "trip", target_id=self.journey.pk)
        self.assertEqual(paused.status_code, 404)
        self.assertEqual(paused.data["code"], "not_found")

        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            hidden_at=timezone.now()
        )
        hidden_request = self.report(
            self.traveler, "request", target_id=self.request.pk
        )
        self.assertEqual(hidden_request.status_code, 404)
        self.assertEqual(hidden_request.data["code"], "not_found")
        self.assertFalse(ListingReport.objects.exists())

    def test_guests_must_sign_in_and_a_reason_must_be_known(self):
        guest = APIClient()
        self.assertEqual(
            guest.post(
                reverse(REPORTS),
                {"kind": "trip", "id": self.journey.pk, "reason": "spam"},
                format="json",
            ).status_code,
            401,
        )
        self.assertEqual(
            guest.post(
                reverse(BLOCKS), {"kind": "trip", "id": self.journey.pk}, format="json"
            ).status_code,
            401,
        )
        bad = self.report(
            self.sender, "trip", target_id=self.journey.pk, reason="boring"
        )
        self.assertEqual(bad.status_code, 400)
        self.assertFalse(ListingReport.objects.exists())

    def test_the_identifier_must_match_the_kind(self):
        profile_with_id = api(self.sender).post(
            reverse(REPORTS),
            {"kind": "profile", "id": self.journey.pk, "reason": "spam"},
            format="json",
        )
        trip_with_public_id = api(self.sender).post(
            reverse(REPORTS),
            {
                "kind": "trip",
                "public_id": str(self.traveler_profile.public_id),
                "reason": "spam",
            },
            format="json",
        )
        self.assertEqual(profile_with_id.status_code, 400)
        self.assertEqual(trip_with_public_id.status_code, 400)

    def test_blocking_from_each_kind_blocks_the_owner_and_is_idempotent(self):
        cases = (
            ("profile", {"public_id": self.traveler_profile.public_id}, self.sender),
            ("trip", {"target_id": self.journey.pk}, self.other),
            ("request", {"target_id": self.request.pk}, self.traveler),
        )
        for kind, target, blocker in cases:
            with self.subTest(kind):
                self.assertEqual(
                    self.block(blocker, kind, **target).status_code, 204
                )
                self.assertEqual(
                    self.block(blocker, kind, **target).status_code, 204
                )
        self.assertEqual(UserBlock.objects.count(), 3)
        self.assertTrue(
            UserBlock.objects.filter(blocker=self.sender, blocked=self.traveler).exists()
        )
        self.assertTrue(
            UserBlock.objects.filter(blocker=self.other, blocked=self.traveler).exists()
        )
        self.assertTrue(
            UserBlock.objects.filter(blocker=self.traveler, blocked=self.sender).exists()
        )

    def test_blocking_your_own_listing_is_refused_and_an_unknown_one_is_not_found(self):
        own = self.block(
            self.sender, "profile", public_id=self.sender_profile.public_id
        )
        self.assertEqual(own.status_code, 400)
        self.assertEqual(own.data["code"], "own_content")
        unknown = self.block(self.sender, "trip", target_id=999_999)
        self.assertEqual(unknown.status_code, 404)
        self.assertEqual(unknown.data["code"], "not_found")
        self.assertFalse(UserBlock.objects.exists())

    def test_no_report_echoes_another_members_report(self):
        self.report(self.other, "trip", target_id=self.journey.pk, note="Private note")

        response = self.report(self.sender, "trip", target_id=self.journey.pk)

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data, {"reported": True})


class ListingBlockVisibilityTests(ListingWorld, TestCase):
    def setUp(self):
        self.build_listing_world()

    def test_a_block_hides_the_two_members_from_each_other_but_not_from_guests(self):
        self.assertIn(self.journey.pk, self.listing_ids(self.sender, TRIPS, "journey_id"))
        self.assertIn(self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id"))
        self.assertIn(str(self.traveler_profile.public_id), self.person_ids(self.sender, "traveler"))
        self.assertIn(str(self.sender_profile.public_id), self.person_ids(self.traveler, "sender"))

        self.assertEqual(
            self.block(self.sender, "trip", target_id=self.journey.pk).status_code, 204
        )

        # Each member no longer finds the other in listings or people.
        self.assertNotIn(self.journey.pk, self.listing_ids(self.sender, TRIPS, "journey_id"))
        self.assertNotIn(self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id"))
        self.assertNotIn(
            str(self.traveler_profile.public_id), self.person_ids(self.sender, "traveler")
        )
        self.assertNotIn(
            str(self.sender_profile.public_id), self.person_ids(self.traveler, "sender")
        )
        for viewer, public_id in (
            (self.sender, self.traveler_profile.public_id),
            (self.traveler, self.sender_profile.public_id),
        ):
            profile = api(viewer).get(reverse(PERSON, args=(public_id,)))
            reviews = api(viewer).get(reverse(PERSON_REVIEWS, args=(public_id,)))
            self.assertEqual(profile.status_code, 404)
            self.assertEqual(profile.data["code"], "profile_not_found")
            self.assertEqual(reviews.status_code, 404)
            self.assertEqual(reviews.data["code"], "profile_not_found")

        # A guest is unchanged: no block applies to them.
        guest = APIClient()
        self.assertIn(
            self.journey.pk,
            [row["journey_id"] for row in guest.get(reverse(TRIPS)).data["results"]],
        )
        self.assertIn(
            self.request.pk,
            [row["request_id"] for row in guest.get(reverse(REQUESTS)).data["results"]],
        )
        self.assertIn(
            str(self.traveler_profile.public_id),
            [
                row["id"]
                for row in guest.get(reverse(PEOPLE), {"role": "traveler"}).data["results"]
            ],
        )
        self.assertEqual(
            guest.get(reverse(PERSON, args=(self.traveler_profile.public_id,))).status_code,
            200,
        )
        self.assertEqual(
            guest.get(
                reverse(PERSON_REVIEWS, args=(self.traveler_profile.public_id,))
            ).status_code,
            200,
        )

        # The blocker can lift the block with the existing endpoint.
        api(self.sender).delete(reverse("my-block", args=(self.traveler.pk,)))
        self.assertIn(self.journey.pk, self.listing_ids(self.sender, TRIPS, "journey_id"))


class RequestHiddenTests(ListingWorld, TestCase):
    def setUp(self):
        self.build_listing_world()
        self.ops = make_staff("a2-hidden-ops@example.test", "ops")

    def test_hiding_takes_the_request_out_of_listings_and_matching_until_shown(self):
        self.assertNotIn("request_not_hidden", self.compat_codes())
        self.assertIn(self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id"))

        set_request_hidden(
            actor=self.ops,
            request_id=self.request.pk,
            hidden=True,
            reason="Prohibited item",
        )

        hidden = DeliveryRequest.objects.get(pk=self.request.pk)
        self.assertIsNotNone(hidden.hidden_at)
        self.assertEqual(hidden.hidden_by, self.ops)
        self.assertEqual(hidden.hidden_reason, "Prohibited item")
        # The status is untouched: hiding is not cancelling or matching.
        self.assertEqual(hidden.status, ParcelRequest.Status.OPEN)
        self.assertIn("request_not_hidden", self.compat_codes())
        self.assertNotIn(
            self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id")
        )
        audit = AdminAuditLog.objects.get(action="request.hidden")
        self.assertEqual(
            (audit.actor, audit.reason, audit.before, audit.after),
            (self.ops, "Prohibited item", {"hidden": False}, {"hidden": True}),
        )

        set_request_hidden(
            actor=self.ops,
            request_id=self.request.pk,
            hidden=False,
            reason="Reviewed",
        )

        shown = DeliveryRequest.objects.get(pk=self.request.pk)
        self.assertIsNone(shown.hidden_at)
        self.assertEqual(shown.hidden_reason, "")
        self.assertNotIn("request_not_hidden", self.compat_codes())
        self.assertIn(self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id"))
        self.assertTrue(AdminAuditLog.objects.filter(action="request.shown").exists())

    def test_staff_without_the_capability_cannot_hide_a_request(self):
        support = make_staff("a2-hidden-support@example.test", "support")
        with self.assertRaises(PermissionDenied):
            set_request_hidden(
                actor=support,
                request_id=self.request.pk,
                hidden=True,
                reason="Try anyway",
            )
        self.assertIsNone(DeliveryRequest.objects.get(pk=self.request.pk).hidden_at)

    def test_staff_cannot_hide_their_own_request(self):
        assign_admin_roles(self.sender, ["ops"])
        with self.assertRaises(PermissionDenied):
            set_request_hidden(
                actor=self.sender,
                request_id=self.request.pk,
                hidden=True,
                reason="Own request",
            )
        self.assertIsNone(DeliveryRequest.objects.get(pk=self.request.pk).hidden_at)


@override_settings(STORAGES=STATIC_STORES)
class ListingReportConsoleTests(ListingWorld, TestCase):
    def setUp(self):
        self.build_listing_world()
        self.owner = make_staff("a2-report-owner@example.test", "super_admin")
        self.ops = make_staff("a2-report-ops@example.test", "ops")
        self.sender_report = self.report(
            self.sender, "trip", target_id=self.journey.pk, reason="scam"
        )
        self.assertEqual(self.sender_report.status_code, 201)
        self.request_report = self.report(
            self.traveler, "request", target_id=self.request.pk, reason="prohibited"
        )
        self.assertEqual(self.request_report.status_code, 201)

    def console(self, user) -> Client:
        client = Client()
        staff_login(client, user)
        return client

    def detail_url(self, kind="trip", target_id=None) -> str:
        return reverse(
            "admin_console:listing-report-detail",
            args=(kind, self.journey.pk if target_id is None else target_id),
        )

    def decide(self, client, action: str, *, kind="trip", target_id=None, reason="Checked"):
        return client.post(
            self.detail_url(kind, target_id),
            {"action": action, f"{action}-reason": reason},
        )

    def test_the_queue_and_detail_show_every_reported_listing(self):
        client = self.console(self.owner)

        queue = client.get(reverse("admin_console:listing-reports"))
        self.assertEqual(queue.status_code, 200)
        self.assertContains(queue, "<h1>Member reports</h1>")
        self.assertContains(
            queue,
            f'href="{reverse("admin_console:listing-reports")}" aria-current="page">Listings',
        )
        self.assertContains(queue, f"Trip {self.journey.pk}")
        self.assertContains(queue, f"Parcel {tracking.for_request(self.request)}")

        detail = client.get(self.detail_url())
        self.assertContains(detail, f"Trip {self.journey.pk}")
        self.assertContains(detail, self.traveler.full_name)
        self.assertContains(detail, self.sender.email)  # the reporter, staff only
        self.assertContains(detail, "Dismiss the reports")
        self.assertContains(detail, "Mark actioned")

    def test_a_reported_profile_links_to_the_persons_discovery_tab(self):
        reported = self.report(
            self.sender, "profile", public_id=self.traveler_profile.public_id
        )
        self.assertEqual(reported.status_code, 201, reported.data)

        detail = self.console(self.owner).get(
            self.detail_url(kind="profile", target_id=self.traveler_profile.pk)
        )

        self.assertEqual(detail.status_code, 200)
        self.assertContains(detail, "Public profile")
        self.assertContains(
            detail,
            f"{reverse('admin_console:user-detail', args=(self.traveler.pk,))}?tab=discovery",
        )

    def test_the_report_page_offers_only_the_actions_this_role_may_open(self):
        self.report(self.sender, "profile", public_id=self.traveler_profile.public_id)
        url = self.detail_url(kind="profile", target_id=self.traveler_profile.pk)
        ban = reverse("admin_console:user-ban", args=(self.traveler.pk,))

        page = self.console(self.owner).get(url)
        self.assertIn(ban, [row["url"] for row in page.context["actions"]])

        trust = make_staff("a2-report-noban@example.test", "trust_verification")
        page = self.console(trust).get(url)
        self.assertNotIn(ban, [row["url"] for row in page.context["actions"]])

    def test_a_decided_listing_says_how_it_ended_and_that_it_is_hidden(self):
        client = self.console(self.owner)
        url = self.detail_url(kind="request", target_id=self.request.pk)
        self.assertEqual(
            self.decide(client, "actioned", kind="request", target_id=self.request.pk).status_code,
            302,
        )
        DeliveryRequest.objects.filter(pk=self.request.pk).update(hidden_at=timezone.now())

        self.assertContains(client.get(url), "Hidden by staff")
        queue = client.get(reverse("admin_console:listing-reports"), {"status": "decided"})
        [decided] = queue.context["sections"]
        [row] = decided["table"]["rows"]
        self.assertEqual(row["cells"][3]["primary"], "Marked as actioned")
        self.assertIn(self.owner.email, row["cells"][3]["secondary"])

    def test_dismiss_closes_all_open_reports_of_one_target_with_one_audit_row(self):
        other = api(self.other).post(
            reverse(REPORTS),
            {"kind": "trip", "id": self.journey.pk, "reason": "harassment"},
            format="json",
        )
        self.assertEqual(other.status_code, 201)
        client = self.console(self.owner)

        response = self.decide(client, "dismiss", reason="Not against the rules")

        self.assertEqual(response.status_code, 302)
        self.assertEqual(
            ListingReport.objects.filter(
                kind="trip", target_id=self.journey.pk, status="dismissed"
            ).count(),
            2,
        )
        audit = AdminAuditLog.objects.get(action="discovery.listing_reports_dismissed")
        self.assertEqual(audit.reason, "Not against the rules")
        self.assertEqual(audit.actor, self.owner)
        self.assertEqual(audit.target_type, "discovery.listingreport")
        self.assertEqual(audit.target_id, f"trip:{self.journey.pk}")
        self.assertEqual(audit.metadata["reports_closed"], 2)
        # The request report is a different target and stays open.
        self.assertEqual(
            ListingReport.objects.get(
                kind="request", target_id=self.request.pk
            ).status,
            ListingReport.Status.OPEN,
        )

    def test_mark_actioned_closes_the_reports_and_a_reason_is_required(self):
        client = self.console(self.owner)

        missing = self.decide(
            client, "actioned", kind="request", target_id=self.request.pk, reason=""
        )
        self.assertEqual(missing.status_code, 200)
        self.assertEqual(
            ListingReport.objects.get(
                kind="request", target_id=self.request.pk
            ).status,
            ListingReport.Status.OPEN,
        )
        self.assertFalse(
            AdminAuditLog.objects.filter(
                action="discovery.listing_reports_actioned"
            ).exists()
        )

        response = self.decide(
            client, "actioned", kind="request", target_id=self.request.pk, reason="Prohibited"
        )
        self.assertEqual(response.status_code, 302)
        report = ListingReport.objects.get(kind="request", target_id=self.request.pk)
        self.assertEqual(report.status, ListingReport.Status.ACTIONED)
        self.assertEqual(report.decided_by, self.owner)
        self.assertEqual(report.decision_reason, "Prohibited")
        audit = AdminAuditLog.objects.get(action="discovery.listing_reports_actioned")
        self.assertEqual((audit.actor, audit.reason), (self.owner, "Prohibited"))

    def test_trust_staff_decide_reports(self):
        trust = make_staff("a2-report-trust@example.test", "trust_verification")
        response = self.decide(self.console(trust), "dismiss", reason="Fine")
        self.assertEqual(response.status_code, 302)
        self.assertEqual(
            ListingReport.objects.get(kind="trip", target_id=self.journey.pk).status,
            ListingReport.Status.DISMISSED,
        )

    def test_decision_preserves_filters_and_links_the_next_open_target(self):
        self.assertEqual(
            self.report(self.other, "trip", target_id=self.journey.pk).status_code, 201
        )
        client = self.console(self.owner)
        url = self.detail_url()
        query = "?" + urlencode({"q": self.sender.email, "status": "open", "page": "1"})
        self.assertIsNone(client.get(url + query).context["next_url"])
        response = client.post(url + query, {"action": "dismiss", "dismiss-reason": "Checked."})
        self.assertEqual(response["Location"], url + query)
        handled = client.get(response["Location"])
        self.assertEqual(handled.context["queue_url"], reverse("admin_console:listing-reports") + query)
        self.assertEqual(
            handled.context["next_url"],
            self.detail_url(kind="request", target_id=self.request.pk) + query,
        )
        self.assertContains(handled, "Next waiting listing")
        ListingReport.objects.create(
            kind=ListingReport.Kind.REQUEST, target_id=self.request.pk, subject=self.sender,
            reporter=self.owner, reason=ListingReport.Reason.OTHER,
        )
        self.assertIsNone(client.get(response["Location"]).context["next_url"])
        self.assertIsNone(client.get(url + "?status=decided").context["next_url"])

    def test_reporter_cannot_decide_their_own_report(self):
        from apps.discovery.reports import decide

        ListingReport.objects.create(
            kind=ListingReport.Kind.TRIP, target_id=self.journey.pk, subject=self.traveler,
            reporter=self.owner, reason=ListingReport.Reason.SCAM,
        )
        client = self.console(self.owner)
        page = client.get(self.detail_url())
        self.assertTrue(page.context["own_case"])
        self.assertEqual(page.context["decisions"], [])
        self.assertEqual(self.decide(client, "dismiss").status_code, 403)
        with self.assertRaises(PermissionDenied):
            decide(kind="trip", target_id=self.journey.pk, actor=self.owner,
                   action="dismiss", reason="Checked.")
        self.assertFalse(AdminAuditLog.objects.filter(action="discovery.listing_reports_dismissed").exists())

    def test_profile_actions_and_deletion_link_follow_permissions_and_photo_state(self):
        self.report(self.sender, "profile", public_id=self.traveler_profile.public_id)
        url = self.detail_url(kind="profile", target_id=self.traveler_profile.pk)
        trust = make_staff("a2-report-photo-trust@example.test", "trust_verification")
        client = self.console(trust)
        page = client.get(url)
        self.assertEqual(page.context["target"]["photo_url"], "")
        self.assertEqual(page.context["deletion_url"], worklist.queue_definition("deletion_requests").url)
        ProfilePhoto.objects.create(
            user=self.traveler, state=ProfilePhoto.State.ACTIVE, bucket="test",
            object_key="synthetic/photo.jpg", version=uuid4().hex, uploaded_at=timezone.now(),
        )
        page = client.get(url)
        self.assertEqual(page.context["target"]["photo_url"], reverse(
            "admin_console:user-photo-remove", args=(self.traveler.pk,)
        ))
        trust.groups.clear()
        from django.contrib.auth.models import Group, Permission
        from apps.admin_panel.permissions import admin_permission

        group = Group.objects.create(name="Listing review only")
        app_label, codename = admin_permission("review_safety").split(".", 1)
        group.permissions.add(Permission.objects.get(content_type__app_label=app_label, codename=codename))
        trust.groups.add(group)
        page = client.get(url)
        self.assertEqual(page.context["target"]["url"], "")
        self.assertEqual(page.context["target"]["photo_url"], "")
        self.assertIsNone(page.context["deletion_url"])

    def test_staff_cannot_decide_reports_about_their_own_listing(self):
        self.traveler.is_staff = True
        self.traveler.save(update_fields=["is_staff"])
        assign_admin_roles(self.traveler, ["trust_verification"])
        self.assertEqual(self.decide(self.console(self.traveler), "dismiss").status_code, 403)
        self.assertEqual(
            ListingReport.objects.get(kind="trip", target_id=self.journey.pk).status,
            ListingReport.Status.OPEN,
        )
        self.assertFalse(
            AdminAuditLog.objects.filter(action="discovery.listing_reports_dismissed").exists()
        )

    def test_staff_without_review_safety_cannot_read_or_decide(self):
        client = self.console(self.ops)
        self.assertEqual(
            client.get(reverse("admin_console:listing-reports")).status_code, 403
        )
        self.assertEqual(client.get(self.detail_url()).status_code, 403)
        self.assertEqual(self.decide(client, "dismiss").status_code, 403)
        self.assertEqual(
            ListingReport.objects.get(kind="trip", target_id=self.journey.pk).status,
            ListingReport.Status.OPEN,
        )

    def test_the_work_list_counts_targets_with_open_reports(self):
        item = next(
            item
            for item in worklist.work_items(self.owner)
            if item.code == "listing_reports"
        )
        self.assertEqual(item.count, 2)
        self.assertEqual(item.route, "admin_console:listing-reports")
        self.assertIsNone(item.queue_type)

        self.decide(self.console(self.owner), "dismiss", reason="Checked")
        item = worklist.work_item("listing_reports", self.owner)
        self.assertEqual(item.count, 1)

    def test_a_target_nobody_reported_is_not_on_the_console(self):
        self.assertEqual(
            self.console(self.owner)
            .get(self.detail_url(kind="trip", target_id=999_999))
            .status_code,
            404,
        )


@override_settings(STORAGES=STATIC_STORES)
class RequestVisibilityConsoleTests(ListingWorld, TestCase):
    def setUp(self):
        self.build_listing_world()
        self.ops = make_staff("a2-visibility-ops@example.test", "ops")
        self.support = make_staff("a2-visibility-support@example.test", "support")

    def console(self, user) -> Client:
        client = Client()
        staff_login(client, user)
        return client

    def detail_url(self) -> str:
        return reverse("admin_console:request-detail", args=(self.request.pk,))

    def action_url(self, action: str) -> str:
        return reverse(
            "admin_console:request-visibility", args=(self.request.pk, action)
        )

    def test_ops_hide_and_show_with_a_reason_and_each_writes_an_audit_row(self):
        client = self.console(self.ops)
        page = client.get(self.detail_url())
        self.assertEqual(page.status_code, 200)
        self.assertContains(page, "Hide this parcel")
        self.assertContains(page, self.action_url("hide"))

        hidden = client.post(self.action_url("hide"), {"reason": "Prohibited item"})
        self.assertEqual(hidden.status_code, 302)
        delivery_request = DeliveryRequest.objects.get(pk=self.request.pk)
        self.assertIsNotNone(delivery_request.hidden_at)
        self.assertEqual(delivery_request.hidden_by, self.ops)
        audit = AdminAuditLog.objects.get(action="request.hidden")
        self.assertEqual((audit.actor, audit.reason), (self.ops, "Prohibited item"))
        self.assertNotIn(
            self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id")
        )
        self.assertIn("request_not_hidden", self.compat_codes())

        page = client.get(self.detail_url())
        self.assertContains(page, "Hidden by staff")
        self.assertContains(page, "Show it again")
        self.assertContains(page, self.action_url("show"))

        shown = client.post(self.action_url("show"), {"reason": "Reviewed"})
        self.assertEqual(shown.status_code, 302)
        delivery_request.refresh_from_db()
        self.assertIsNone(delivery_request.hidden_at)
        self.assertEqual(
            AdminAuditLog.objects.filter(action="request.shown").count(), 1
        )
        self.assertIn(
            self.request.pk, self.listing_ids(self.traveler, REQUESTS, "request_id")
        )
        self.assertNotIn("request_not_hidden", self.compat_codes())

    def test_a_reason_is_required_to_hide(self):
        client = self.console(self.ops)
        response = client.post(self.action_url("hide"), {"reason": ""})
        self.assertEqual(response.status_code, 200)
        # The question stands over the parcel's page, with the field's own error.
        self.assertContains(response, "Hide this parcel?")
        self.assertContains(response, "This field is required.")
        self.assertIsNone(DeliveryRequest.objects.get(pk=self.request.pk).hidden_at)
        self.assertFalse(AdminAuditLog.objects.filter(action="request.hidden").exists())

    def test_support_cannot_hide_a_request(self):
        client = self.console(self.support)
        self.assertEqual(client.get(self.action_url("hide")).status_code, 403)
        self.assertEqual(
            client.post(self.action_url("hide"), {"reason": "Try anyway"}).status_code,
            403,
        )
        self.assertIsNone(DeliveryRequest.objects.get(pk=self.request.pk).hidden_at)

    def test_staff_may_not_act_on_their_own_request(self):
        assign_admin_roles(self.sender, ["ops"])
        client = self.console(self.sender)

        page = client.get(self.detail_url())
        self.assertNotContains(page, "Hide this parcel")
        self.assertNotContains(page, self.action_url("hide"))
        self.assertEqual(
            client.post(self.action_url("hide"), {"reason": "Mine"}).status_code, 403
        )
        self.assertIsNone(DeliveryRequest.objects.get(pk=self.request.pk).hidden_at)


@pytest.mark.usefixtures("simulated_stripe")
@override_settings(STORAGES=STATIC_STORES)
class ListingReportsMoveNoMoneyTests(AcceptanceWorld, TestCase):
    """A report or a block never cancels, refunds or changes a funded deal."""

    def setUp(self):
        self.build_acceptance_world()
        depart = self.now + timedelta(hours=4)
        self.journey = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        self.publish(self.journey)
        leg = self.journey.legs.get()
        parcel = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        self.pay_deposit(parcel)
        self.deal = self.accept(self.propose(parcel, self.journey, leg, leg))
        self.pay_balance(self.deal)
        self.parcel = DeliveryRequest.objects.get(pk=parcel.pk)

    def test_a_report_and_a_block_leave_the_deal_and_payments_untouched(self):
        deal_before = Deal.objects.filter(pk=self.deal.pk).values().first()
        orders_before = list(
            PaymentOrder.objects.filter(deal_id=self.deal.pk)
            .order_by("pk")
            .values()
        )
        refunds_before = PaymentRefund.objects.count()
        parcel_status = self.parcel.status

        reported = api(self.sender).post(
            reverse(REPORTS),
            {"kind": "trip", "id": self.journey.pk, "reason": "scam"},
            format="json",
        )
        blocked = api(self.sender).post(
            reverse(BLOCKS),
            {"kind": "trip", "id": self.journey.pk},
            format="json",
        )

        self.assertEqual(reported.status_code, 201, reported.data)
        self.assertEqual(blocked.status_code, 204)
        self.assertEqual(
            Deal.objects.filter(pk=self.deal.pk).values().first(), deal_before
        )
        self.assertEqual(
            list(
                PaymentOrder.objects.filter(deal_id=self.deal.pk)
                .order_by("pk")
                .values()
            ),
            orders_before,
        )
        self.assertEqual(PaymentRefund.objects.count(), refunds_before)
        self.assertEqual(
            DeliveryRequest.objects.get(pk=self.parcel.pk).status, parcel_status
        )
        self.assertTrue(
            UserBlock.objects.filter(blocker=self.sender, blocked=self.traveler).exists()
        )
