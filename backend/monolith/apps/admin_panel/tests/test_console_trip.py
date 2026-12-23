import pytest

from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.console_trips import journey_deliveries
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.discovery.tests.support import STATIC_STORES
from apps.kyc.models import KycSubmission
from apps.problems.models import ShipmentProblem
from apps.problems.tests.test_l9a_problems import ProblemWorld
from apps.trips.models import Journey
from apps.trips.tests.sea_world import DRIVE

pytestmark = pytest.mark.usefixtures("simulated_stripe")


@override_settings(STORAGES=STATIC_STORES)
class TripConsoleTests(ProblemWorld, TestCase):
    def setUp(self):
        self.build_problem_world()
        self.ops = self.staff_user("trip-ops@example.com", "ops")
        self.support = self.staff_user("trip-support@example.com", "support")
        self.url = reverse("admin_console:journey-detail", args=(self.journey.pk,))

    def test_segment_uses_actual_allocations(self):
        first = {
            deal.pk
            for _, rows in journey_deliveries(self.journey, self.first)
            for deal in rows
        }
        second = {
            deal.pk
            for _, rows in journey_deliveries(self.journey, self.second)
            for deal in rows
        }
        assert first == {self.deal_a.pk}
        assert second == {self.deal_a.pk, self.deal_b.pk}
        other = self.make_journey(self.traveler, [(DRIVE, self.algiers, self.setif)])
        staff_login(self.client, self.ops)
        page = self.client.get(self.url, {"leg": self.first.pk})
        assert page.status_code == 200
        link = reverse("admin_console:deal-detail", args=(self.deal_a.pk,))
        assert f'href="{link}"' in page.content.decode()
        assert (
            self.client.get(self.url, {"leg": other.legs.get().pk}).status_code == 404
        )
        assert self.client.get(self.url, {"tab": "unknown"}).status_code == 404

    def test_tab_permissions_and_filter_independence(self):
        staff_login(self.client, self.support)
        assert self.client.get(self.url, {"tab": "requests"}).status_code == 403
        assert self.client.get(self.url, {"tab": "verification"}).status_code == 403
        assert (
            self.client.get(
                self.url, {"status": "cancelled", "q": "unrelated"}
            ).status_code
            == 200
        )
        staff_login(self.client, self.ops)
        assert self.client.get(self.url, {"tab": "requests"}).status_code == 200

    def test_verification_and_issue_first(self):
        root = self.staff_user("trip-root@example.com", "super_admin")
        check = KycSubmission.objects.create(
            user=self.traveler,
            document_type=KycSubmission.DocumentType.PASSPORT,
            idempotency_key="trip-check",
            front_image_key="test/trip-check",
        )
        response = self.report(
            self.traveler_client, ShipmentProblem.Kind.TRIP_DISRUPTED
        )
        assert response.status_code == 201
        staff_login(self.client, root)
        verification = self.client.get(
            self.url, {"tab": "verification"}
        ).content.decode()
        link = reverse("admin_console:kyc-detail", args=(check.pk,))
        assert f'href="{link}"' in verification
        response = self.client.get(self.url, {"leg": self.second.pk})
        rows = response.context["table"]["rows"]
        assert [row["cells"][0]["href"] for row in rows] == [
            reverse("admin_console:deal-detail", args=(deal.pk,))
            for deal in (self.deal_a, self.deal_b)
        ]
        assert [row["cells"][2]["primary"] for row in rows] == ["Issue", "Awaiting confirmation"]
        page = response.content.decode()
        assert "Trip cancelled or delayed" in page
        assert f"tab=verification&amp;leg={self.second.pk}" in page

    def test_the_list_opens_exactly_the_stage_it_counts(self):
        S = Journey.Status
        legs = [(DRIVE, self.algiers, self.setif)]
        for status in (S.IN_PROGRESS, S.COMPLETED, S.CANCELLED, S.DRAFT):
            self.make_journey(self.traveler, legs, status=status)
        paused = self.make_journey(self.traveler, legs)
        Journey.objects.filter(pk=paused.pk).update(paused_at=timezone.now())
        assert self.report(
            self.traveler_client, ShipmentProblem.Kind.TRIP_DISRUPTED
        ).status_code == 201
        staff_login(self.client, self.ops)
        listing = reverse("admin_console:journeys")
        tabs = self.client.get(listing).context["tabs"]
        counts = {tab["label"]: tab["count"] for tab in tabs}
        assert list(counts) == [
            "All", "With an issue", "On the way", "Open", "Paused", "Finished or cancelled",
        ]
        assert counts["All"] == Journey.objects.count()
        assert [counts[label] for label in ("With an issue", "On the way", "Paused")] == [1, 1, 1]
        assert counts["Finished or cancelled"] == 2
        # A draft is in no stage but All.
        assert counts["All"] - sum(list(counts.values())[2:]) == 1
        for tab in tabs:
            page = self.client.get(listing + tab["url"])
            assert len(page.context["table"]["rows"]) == tab["count"], tab["label"]
