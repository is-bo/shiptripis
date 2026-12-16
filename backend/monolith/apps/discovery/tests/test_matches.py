"""L2A Matches tier: a fan-in over the existing engines, never a second one."""

from __future__ import annotations

from dataclasses import replace
from datetime import timedelta

from django.test import TestCase
from django.urls import reverse

from apps.matching.discovery import compatible_requests_for_journey, phase2_policy
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.trips.models import Journey

from .support import DiscoveryWorld, client_for

MATCHES = "discovery-matches"


class MatchesTierTests(DiscoveryWorld, TestCase):
    def setUp(self):
        self.build_discovery_world()

    def matches(self, viewer, role):
        response = client_for(viewer).get(reverse(MATCHES), {"role": role})
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    def test_a_senders_group_is_the_find_travelers_first_page(self):
        payload = self.matches(self.sender, "sender")

        self.assertEqual(payload["state"], "results")
        [group] = payload["groups"]
        self.assertEqual(group["request"]["id"], self.request.pk)
        self.assertEqual(group["request"]["pickup"]["label"], "Paris")
        engine = client_for(self.sender).get(
            reverse("matches-find-travelers-v1"),
            {"parcel_id": self.request.pk, "limit": 3},
        )
        self.assertEqual(group["results"], engine.data["results"])
        self.assertEqual(
            [row["journey_id"] for row in group["results"]], [self.journey.pk]
        )
        self.assertFalse(group["more_available"])

    def test_a_travelers_group_is_the_compatible_requests_head(self):
        payload = self.matches(self.traveler, "traveler")

        [group] = payload["groups"]
        self.assertEqual(group["journey"]["id"], self.journey.pk)
        engine = client_for(self.traveler).get(
            reverse("matches-compatible-requests-v1"), {"journey_id": self.journey.pk}
        )
        self.assertEqual(group["results"], engine.data["results"][:3])
        self.assertEqual(len(group["results"]), 1)

    def test_handover_before_departure_surfaces_whole_trips_and_subroutes(self):
        self.request.ready_window_end = self.flight_leg.depart_at - timedelta(minutes=30)
        self.request.save(update_fields=["ready_window_end"])
        transfer = self._request(self.algiers, self.jijel, title="Transfer pickup")
        transfer.ready_window_start = self.flight_leg.arrive_at
        transfer.ready_window_end = self.drive_leg.depart_at - timedelta(minutes=30)
        transfer.save(update_fields=["ready_window_start", "ready_window_end"])

        sender_matches = self.matches(self.sender, "sender")
        self.assertEqual(sender_matches["state"], "results")
        sender_groups = {group["request"]["id"]: group for group in sender_matches["groups"]}
        sender = client_for(self.sender)
        for request, fit, start_leg in (
            (self.request, "excellent", self.flight_leg),
            (transfer, "good", self.drive_leg),
        ):
            with self.subTest(fit=fit):
                response = sender.get(
                    reverse("matches-find-travelers-v1"), {"parcel_id": request.pk}
                )
                self.assertEqual(response.status_code, 200, response.data)
                self.assertEqual(response.data["page"]["total"], 1)
                [candidate] = response.data["results"]
                self.assertEqual(candidate["route_fit"], fit)
                self.assertEqual(candidate["proposal"], {
                    "journey_id": self.journey.pk,
                    "start_leg_id": start_leg.pk,
                    "end_leg_id": self.drive_leg.pk,
                })
                self.assertEqual(sender_groups[request.pk]["results"], [candidate])

        twin = self._request(self.paris_twin, self.jijel, title="Different pickup city")
        late = self._request(self.algiers, self.jijel, title="Transfer deadline missed")
        late.deadline_at = self.flight_leg.depart_at
        # The trip leaves after this request's window and deadline, so the
        # date conflict and the pickup-city alternative stay behind both
        # direct fits.
        late.ready_window_start = late.deadline_at - timedelta(hours=2)
        late.ready_window_end = late.deadline_at - timedelta(hours=1)
        late.save(update_fields=["ready_window_start", "ready_window_end", "deadline_at"])
        response = client_for(self.traveler).get(
            reverse("matches-compatible-requests-v1"), {"journey_id": self.journey.pk}
        )
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["count"], 4)
        direct = response.data["results"][:2]
        date_conflict, alternative = response.data["results"][2:]
        self.assertCountEqual(
            [row["delivery_request"]["id"] for row in direct],
            [self.request.pk, transfer.pk],
        )
        self.assertEqual(date_conflict["delivery_request"]["id"], late.pk)
        self.assertIsNone(date_conflict["route_difference"])
        self.assertFalse(date_conflict["compatibility"]["compatible"])
        self.assertEqual(date_conflict["compatibility"]["covered_leg_ids"], [self.drive_leg.pk])
        self.assertCountEqual(date_conflict["compatibility"]["rejection_codes"], [
            "pickup_within_ready_window", "delivery_before_deadline",
        ])
        self.assertEqual(alternative["delivery_request"]["id"], twin.pk)
        self.assertFalse(alternative["compatibility"]["compatible"])
        self.assertEqual(
            alternative["route_difference"]["pickup"]["place"]["name"], "Paris"
        )
        [traveler_group] = self.matches(self.traveler, "traveler")["groups"]
        self.assertEqual(traveler_group["results"], response.data["results"][:3])
        self.assertTrue(traveler_group["more_available"])

        candidates = compatible_requests_for_journey(
            journey=self.journey,
            policy=replace(phase2_policy(), candidate_scan_limit=2, result_limit=2),
        )
        self.assertCountEqual(
            [row.delivery_request.pk for row in candidates],
            [self.request.pk, transfer.pk],
        )

    def test_a_traveler_sees_a_past_pickup_parcel_flagged_as_passed(self):
        [group] = self.matches(self.traveler, "traveler")["groups"]
        [before] = group["results"]
        self.assertFalse(before["delivery_request"]["pickup_window_passed"])

        self.request.ready_window_start = self.now - timedelta(hours=3)
        self.request.ready_window_end = self.now - timedelta(hours=2)
        self.request.save(
            update_fields=["ready_window_start", "ready_window_end"]
        )

        [group] = self.matches(self.traveler, "traveler")["groups"]
        [row] = group["results"]
        self.assertEqual(row["delivery_request"]["id"], self.request.pk)
        self.assertTrue(row["delivery_request"]["pickup_window_passed"])

    def test_a_request_with_a_past_pickup_window_still_finds_a_future_route(self):
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            ready_window_start=self.now - timedelta(hours=3),
            ready_window_end=self.now - timedelta(hours=2),
        )
        payload = self.matches(self.sender, "sender")
        self.assertEqual(payload["state"], "results")
        [candidate] = payload["groups"][0]["results"]
        self.assertEqual(candidate["journey_id"], self.journey.pk)
        self.assertIsNone(candidate["timing_fit"])
        self.assertEqual(candidate["differences"], ["pickup_within_ready_window"])
        self.assertIsNotNone(candidate["parcel_update"])

    def test_items_without_a_compatible_counterpart_answer_none(self):
        Journey.objects.filter(pk=self.journey.pk).update(status=Journey.Status.CANCELLED)

        payload = self.matches(self.sender, "sender")

        self.assertEqual(payload["state"], "none")
        self.assertEqual(payload["groups"][0]["results"], [])

    def test_no_open_items_answers_no_active_items(self):
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.CANCELLED
        )
        self.assertEqual(
            self.matches(self.sender, "sender"), {"state": "no_active_items", "groups": []}
        )
        self.assertEqual(self.matches(self.other, "traveler")["state"], "no_active_items")

    def test_at_most_three_items_and_three_results_each(self):
        for index in range(4):
            self._request(self.algiers, self.jijel, title=f"Extra {index}")
        for index in range(4):
            self.drive_journey(self.new_traveler(f"l2a-m{index}@example.com"), days=2)

        payload = self.matches(self.sender, "sender")

        self.assertEqual(len(payload["groups"]), 3)
        newest = payload["groups"][0]
        self.assertEqual(len(newest["results"]), 3)
        self.assertTrue(newest["more_available"])

    def test_role_is_required(self):
        response = client_for(self.sender).get(reverse(MATCHES))
        self.assertEqual(response.status_code, 400)
