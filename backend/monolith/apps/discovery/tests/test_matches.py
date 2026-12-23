"""The Matches tier counts what the existing engines show, never a second one."""

from __future__ import annotations

from dataclasses import replace
from datetime import timedelta
from unittest.mock import patch

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.matching.discovery import (
    compatible_requests_for_journey,
    evaluate_candidate,
    journey_evaluations,
    phase2_policy,
    request_evaluations,
)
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

    def assertCounts(self, group, total):
        self.assertEqual(
            (group["fits"], group["more_available"]), (min(total, 3), total > 3)
        )

    def travelers_for(self, request):
        response = client_for(self.sender).get(
            reverse("matches-find-travelers-v1"), {"parcel_id": request.pk}
        )
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    def requests_for(self, journey):
        response = client_for(self.traveler).get(
            reverse("matches-compatible-requests-v1"), {"journey_id": journey.pk}
        )
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    def test_a_senders_group_counts_what_find_travelers_shows(self):
        payload = self.matches(self.sender, "sender")

        self.assertEqual(payload["state"], "results")
        [group] = payload["groups"]
        self.assertEqual(group["request"]["id"], self.request.pk)
        self.assertEqual(group["request"]["pickup"]["label"], "Paris")
        # A count names nobody.
        self.assertEqual(set(group), {"request", "fits", "more_available"})
        engine = self.travelers_for(self.request)
        self.assertEqual(
            [row["journey_id"] for row in engine["results"]], [self.journey.pk]
        )
        self.assertCounts(group, engine["page"]["total"])

    def test_a_travelers_group_counts_the_compatible_requests(self):
        payload = self.matches(self.traveler, "traveler")

        [group] = payload["groups"]
        self.assertEqual(group["journey"]["id"], self.journey.pk)
        self.assertEqual(set(group), {"journey", "fits", "more_available"})
        self.assertEqual(self.requests_for(self.journey)["count"], 1)
        self.assertCounts(group, 1)

    def test_the_count_is_the_engines_however_the_scan_is_split(self):
        # A trip that boards elsewhere is scanned and fits nothing.
        self.drive_journey(self.new_traveler("l2a-away@example.com"), days=2)
        requests = [
            self.request,
            self._request(self.algiers, self.jijel, title="Second"),
        ]
        for total in range(5):
            if total:
                self.drive_journey(
                    self.new_traveler(f"l2a-n{total}@example.com"), days=2
                )
            for first in (1, 2, 10):
                with (
                    self.subTest(total=total, first=first),
                    patch("apps.discovery.matches.FIRST_LOOK", first),
                ):
                    groups = {
                        group["request"]["id"]: group
                        for group in self.matches(self.sender, "sender")["groups"]
                    }
                    for request in requests:
                        self.assertCounts(
                            groups[request.pk],
                            self.travelers_for(request)["page"]["total"],
                        )

    def test_a_split_scan_reads_everyone_once_in_the_same_order(self):
        # To the city, elsewhere in the country, and too late, newest first.
        for index, (origin, days) in enumerate(
            [(None, 2), (self.jijel, 2), (None, 40), (None, 3), (None, 2)]
        ):
            self.drive_journey(
                self.new_traveler(f"l2a-o{index}@example.com"),
                origin=origin,
                destination=self.algiers if origin else None,
                days=days,
            )
        request = self._request(self.algiers, self.jijel, title="Ordered")
        trip = self.drive_journey(self.traveler, days=2)
        for index in range(4):
            row = self._request(self.algiers, self.jijel, title=f"Row {index}")
            DeliveryRequest.objects.filter(pk=row.pk).update(
                sender=self.new_traveler(f"l2a-r{index}@example.com"),
                pickup_place=self.jijel if index % 2 else self.algiers,
            )
        policy, at = phase2_policy(), timezone.now()

        def trips(first):
            rows = journey_evaluations(
                delivery_request=request, policy=policy, at=at, first=first
            )
            return [row.journey.pk for row in rows]

        def requests(first):
            rows = request_evaluations(journey=trip, policy=policy, at=at, first=first)
            return [row.delivery_request.pk for row in rows]

        for read, found in ((trips, 7), (requests, 5)):
            whole = read(None)
            self.assertEqual(len(whole), found)
            for first in (1, 2, 3, 10):
                with self.subTest(read=read.__name__, first=first):
                    self.assertEqual(read(first), whole)

    def test_counting_stops_once_a_screen_has_its_number(self):
        for index in range(6):
            self.drive_journey(self.new_traveler(f"l2a-s{index}@example.com"), days=2)
        self._request(self.algiers, self.jijel, title="Popular")
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.CANCELLED
        )
        with patch(
            "apps.matching.discovery.evaluate_candidate", wraps=evaluate_candidate
        ) as judged:
            [group] = self.matches(self.sender, "sender")["groups"]
        self.assertCounts(group, 7)
        self.assertEqual(judged.call_count, 4)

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
        for request, fit, start_leg in (
            (self.request, "excellent", self.flight_leg),
            (transfer, "good", self.drive_leg),
        ):
            with self.subTest(fit=fit):
                engine = self.travelers_for(request)
                self.assertEqual(engine["page"]["total"], 1)
                [candidate] = engine["results"]
                self.assertEqual(candidate["route_fit"], fit)
                self.assertEqual(candidate["proposal"], {
                    "journey_id": self.journey.pk,
                    "start_leg_id": start_leg.pk,
                    "end_leg_id": self.drive_leg.pk,
                })
                self.assertCounts(sender_groups[request.pk], 1)

        twin = self._request(self.paris_twin, self.jijel, title="Different pickup city")
        late = self._request(self.algiers, self.jijel, title="Transfer deadline missed")
        late.deadline_at = self.flight_leg.depart_at
        # The trip leaves after this request's window and deadline, so the
        # date conflict and the pickup-city alternative stay behind both
        # direct fits.
        late.ready_window_start = late.deadline_at - timedelta(hours=2)
        late.ready_window_end = late.deadline_at - timedelta(hours=1)
        late.save(update_fields=["ready_window_start", "ready_window_end", "deadline_at"])
        engine = self.requests_for(self.journey)
        self.assertEqual(engine["count"], 4)
        direct = engine["results"][:2]
        date_conflict, alternative = engine["results"][2:]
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
        self.assertCounts(traveler_group, 4)

        candidates = compatible_requests_for_journey(
            journey=self.journey,
            policy=replace(phase2_policy(), candidate_scan_limit=2, result_limit=2),
        )
        self.assertCountEqual(
            [row.delivery_request.pk for row in candidates],
            [self.request.pk, transfer.pk],
        )

    def test_a_traveler_sees_a_past_pickup_parcel_flagged_as_passed(self):
        [before] = self.requests_for(self.journey)["results"]
        self.assertFalse(before["delivery_request"]["pickup_window_passed"])

        self.request.ready_window_start = self.now - timedelta(hours=3)
        self.request.ready_window_end = self.now - timedelta(hours=2)
        self.request.save(
            update_fields=["ready_window_start", "ready_window_end"]
        )

        [group] = self.matches(self.traveler, "traveler")["groups"]
        self.assertCounts(group, 1)
        [row] = self.requests_for(self.journey)["results"]
        self.assertEqual(row["delivery_request"]["id"], self.request.pk)
        self.assertTrue(row["delivery_request"]["pickup_window_passed"])

    def test_a_request_with_a_past_pickup_window_still_finds_a_future_route(self):
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            ready_window_start=self.now - timedelta(hours=3),
            ready_window_end=self.now - timedelta(hours=2),
        )
        payload = self.matches(self.sender, "sender")
        self.assertEqual(payload["state"], "results")
        self.assertCounts(payload["groups"][0], 1)
        [candidate] = self.travelers_for(self.request)["results"]
        self.assertEqual(candidate["journey_id"], self.journey.pk)
        self.assertIsNone(candidate["timing_fit"])
        self.assertEqual(candidate["differences"], ["pickup_within_ready_window"])
        self.assertIsNotNone(candidate["parcel_update"])

    def test_items_without_a_compatible_counterpart_answer_none(self):
        Journey.objects.filter(pk=self.journey.pk).update(status=Journey.Status.CANCELLED)

        payload = self.matches(self.sender, "sender")

        self.assertEqual(payload["state"], "none")
        self.assertCounts(payload["groups"][0], 0)

    def test_no_open_items_answers_no_active_items(self):
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.CANCELLED
        )
        self.assertEqual(
            self.matches(self.sender, "sender"), {"state": "no_active_items", "groups": []}
        )
        self.assertEqual(self.matches(self.other, "traveler")["state"], "no_active_items")

    def test_at_most_three_items_and_a_count_of_three_and_more(self):
        for index in range(4):
            self._request(self.algiers, self.jijel, title=f"Extra {index}")
        for index in range(4):
            self.drive_journey(self.new_traveler(f"l2a-m{index}@example.com"), days=2)

        payload = self.matches(self.sender, "sender")

        self.assertEqual(len(payload["groups"]), 3)
        self.assertEqual(payload["groups"][0]["fits"], 3)
        self.assertTrue(payload["groups"][0]["more_available"])

    def test_role_is_required(self):
        response = client_for(self.sender).get(reverse(MATCHES))
        self.assertEqual(response.status_code, 400)
