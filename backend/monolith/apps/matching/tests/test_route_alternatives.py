"""Route alternatives: a trip that boards or leaves one city away.

The owner's rule: a trip that only partly fits a parcel — a different city in
the same country, or dates outside the sender's window — is shown and labelled,
ranked after direct fits. Nothing here is an offer: a traveler may signal
interest, and the sender updates their own parcel before proposing as usual.
Proposals, acceptance and quotes stay exact-only.
"""

from __future__ import annotations

import json
from datetime import timedelta
from unittest.mock import patch

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.locations.models import Country
from apps.matching.compatibility import suggested_parcel_update
from apps.matching.discovery import (
    _matching_journey_queryset,
    compatible_journeys_for_request,
    compatible_requests_for_journey,
    evaluate_candidate,
)
from apps.matching.tests.test_phase_j7b_route_matching import RouteMatchingFixture
from apps.parcels.models import DeliveryRequest
from apps.trips.models import JourneyLeg, JourneyStopDetail

FIND = "matches-find-travelers-v1"
INTEREST = "discovery-request-interest"
PUBLISH = "apps.discovery.interest.redis_bus.publish_after_commit"

DRIVE = JourneyLeg.Mode.DRIVE


class RouteAlternativeFixture(RouteMatchingFixture):
    """The J4 canonical world, plus the cities an alternative needs."""

    def setUp(self):
        super().setUp()
        self.countries["ES"] = Country.objects.create(
            code="ES",
            name="Spain",
            source="route-alternative-test",
            source_id="country-ES",
            source_version="route-alternative-test",
        )
        self.lyon = self._locality("FR", "Lyon", "45.7640", "4.8357")
        self.beauvais = self._locality("FR", "Beauvais", "49.4300", "2.0800")
        self.constantine = self._locality("DZ", "Constantine", "36.3650", "6.6147")
        self.oran = self._locality("DZ", "Oran", "35.6976", "-0.6337")
        self.madrid = self._locality("ES", "Madrid", "40.4168", "-3.7038")

    def window(self, pickup_at):
        return {
            "ready_start": pickup_at - timedelta(hours=12),
            "ready_end": pickup_at + timedelta(hours=2),
            "deadline": pickup_at + timedelta(days=2),
        }

    def trip(self, origin, destination, *, depart=None, hours=6, traveler=None):
        depart = depart or self.depart
        return self.journey_over(
            traveler or self.other,
            [
                (origin, DRIVE, depart, depart + timedelta(hours=hours)),
                destination,
            ],
        )

    def evaluated(self, delivery_request, journey, *, alternatives=True):
        loaded = _matching_journey_queryset(at=timezone.now()).get(pk=journey.pk)
        return evaluate_candidate(
            delivery_request=delivery_request,
            journey=loaded,
            policy=self.policy,
            alternatives=alternatives,
        )


class RouteDifferenceTests(RouteAlternativeFixture, TestCase):
    def test_a_nearby_drop_off_names_the_trip_stop_and_the_update(self):
        journey, _ = self.trip(self.paris, self.constantine)
        request = self.request_between(self.paris, self.jijel, **self.window(self.depart))

        exact = self.verdict(request, journey)
        self.assertFalse(exact.compatible)
        self.assertEqual(exact.rejection_codes, ("delivery_stop_on_route",))
        self.assertIsNone(exact.route_difference)

        evaluation = self.evaluated(request, journey)
        compatibility = evaluation.compatibility
        self.assertFalse(compatibility.compatible)
        self.assertTrue(compatibility.discoverable)
        self.assertEqual(compatibility.rejection_codes, ("delivery_city_differs",))
        self.assertIsNone(compatibility.route_difference.pickup_place)
        self.assertEqual(
            compatibility.route_difference.delivery_place, self.constantine
        )
        self.assertGreater(
            compatibility.route_difference.delivery_distance_meters, 0
        )
        self.assertEqual(
            suggested_parcel_update(
                delivery_request=request,
                journey=evaluation.journey,
                compatibility=compatibility,
                at=self.now,
            ),
            {"delivery_place_id": self.constantine.pk},
        )

    def test_both_cities_differ_both_sides_are_named(self):
        journey, _ = self.trip(self.lyon, self.algiers)
        request = self.request_between(self.paris, self.jijel, **self.window(self.depart))

        compatibility = self.evaluated(request, journey).compatibility

        self.assertTrue(compatibility.discoverable)
        self.assertFalse(compatibility.compatible)
        self.assertEqual(
            compatibility.rejection_codes,
            ("pickup_city_differs", "delivery_city_differs"),
        )
        self.assertEqual(compatibility.route_difference.pickup_place, self.lyon)
        self.assertEqual(compatibility.route_difference.delivery_place, self.algiers)
        self.assertGreater(compatibility.route_difference.pickup_distance_meters, 0)
        self.assertGreater(compatibility.route_difference.delivery_distance_meters, 0)

    def test_an_exact_trip_is_unchanged_and_has_no_route_difference(self):
        journey, _ = self.trip(self.paris, self.jijel)
        request = self.request_between(self.paris, self.jijel, **self.window(self.depart))

        evaluation = self.evaluated(request, journey)

        self.assertTrue(evaluation.compatibility.compatible)
        self.assertEqual(evaluation.compatibility.rejection_codes, ())
        self.assertIsNone(evaluation.compatibility.route_difference)
        self.assertIsNone(evaluation.as_card_row()["route_difference"])

    def test_the_direction_rule_refuses_both_ends_of_a_reversed_trip(self):
        reverse_trip, _ = self.trip(self.algiers, self.paris)
        request = self.request_between(self.paris, self.jijel, **self.window(self.depart))
        self.assertFalse(
            self.evaluated(request, reverse_trip).compatibility.discoverable
        )

        domestic_trip, _ = self.trip(self.lyon, self.paris)
        domestic = self.request_between(
            self.paris, self.lyon, **self.window(self.depart)
        )
        self.assertFalse(
            self.evaluated(domestic, domestic_trip).compatibility.discoverable
        )

    def test_an_unrelated_country_pair_is_not_an_alternative(self):
        journey, _ = self.trip(self.algiers, self.madrid)
        request = self.request_between(self.paris, self.jijel, **self.window(self.depart))

        compatibility = self.evaluated(request, journey).compatibility

        self.assertFalse(compatibility.discoverable)
        self.assertIsNone(compatibility.route_difference)

    def test_a_multi_leg_trip_boards_at_the_intermediate_stop(self):
        journey, legs = self.journey_over(
            self.other,
            [
                (
                    self.lyon,
                    DRIVE,
                    self.depart - timedelta(hours=10),
                    self.depart - timedelta(hours=6),
                ),
                (
                    self.paris,
                    DRIVE,
                    self.depart,
                    self.depart + timedelta(hours=4),
                ),
                self.constantine,
            ],
        )
        request = self.request_between(self.paris, self.jijel, **self.window(self.depart))

        compatibility = self.evaluated(request, journey).compatibility

        self.assertTrue(compatibility.discoverable)
        self.assertFalse(compatibility.compatible)
        self.assertEqual([leg.pk for leg in compatibility.covered_legs], [legs[1].pk])
        self.assertIsNone(compatibility.route_difference.pickup_place)
        self.assertEqual(
            compatibility.route_difference.delivery_place, self.constantine
        )

    def test_a_covered_leg_without_capacity_refuses_the_alternative(self):
        journey, _ = self.trip(self.paris, self.constantine)
        request = self.request_between(
            self.paris, self.jijel, weight="9.00", **self.window(self.depart)
        )

        compatibility = self.evaluated(request, journey).compatibility

        self.assertFalse(compatibility.discoverable)
        self.assertIsNone(compatibility.route_difference)
        self.assertIn("delivery_stop_on_route", compatibility.rejection_codes)

    def test_an_alternative_can_also_carry_a_date_conflict(self):
        journey, _ = self.trip(self.paris, self.constantine)
        request = self.request_between(
            self.paris,
            self.jijel,
            ready_start=self.depart + timedelta(hours=1),
            ready_end=self.depart + timedelta(hours=3),
            deadline=self.depart + timedelta(days=2),
        )

        evaluation = self.evaluated(request, journey)
        compatibility = evaluation.compatibility

        self.assertTrue(compatibility.discoverable)
        self.assertEqual(
            compatibility.rejection_codes,
            ("delivery_city_differs", "pickup_within_ready_window"),
        )
        update = suggested_parcel_update(
            delivery_request=request,
            journey=evaluation.journey,
            compatibility=compatibility,
            at=self.now,
        )
        self.assertEqual(update["delivery_place_id"], self.constantine.pk)
        self.assertEqual(update["ready_window_end"], self.depart.isoformat())


class StopPresenceTests(RouteAlternativeFixture, TestCase):
    """The traveler's time at the boarding stop decides fit and the suggestion."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])

    def api(self):
        from apps.matching.tests.test_phase_j7b_route_matching import client_for

        return client_for(self.sender)

    def rows(self, request) -> list[dict]:
        response = self.api().get(reverse(FIND), {"parcel_id": request.pk})
        self.assertEqual(response.status_code, 200, response.data)
        return response.data["results"]

    def test_a_stop_window_that_has_passed_is_a_route_time_failure(self):
        journey, _ = self.trip(self.paris, self.jijel)
        JourneyStopDetail.objects.create(
            journey=journey,
            position=0,
            window_start=self.now - timedelta(hours=3),
            window_end=self.now - timedelta(hours=1),
        )
        request = self.request_between(
            self.paris, self.jijel, **self.window(self.depart)
        )

        verdict = self.verdict(request, journey)
        self.assertFalse(verdict.discoverable)
        self.assertIn("route_time_order_feasible", verdict.rejection_codes)
        self.assertNotIn(
            journey.pk, [row["journey_id"] for row in self.rows(request)]
        )

    def test_a_future_stop_window_is_the_suggested_pickup_window(self):
        journey, _ = self.trip(self.paris, self.jijel)
        stop_start = self.depart - timedelta(hours=2)
        JourneyStopDetail.objects.create(
            journey=journey,
            position=0,
            window_start=stop_start,
            window_end=self.depart,
        )
        request = self.request_between(
            self.paris,
            self.jijel,
            ready_start=self.depart - timedelta(hours=12),
            ready_end=self.depart - timedelta(hours=8),
            deadline=self.depart + timedelta(hours=16),
        )

        row = next(
            row for row in self.rows(request) if row["journey_id"] == journey.pk
        )
        self.assertEqual(row["differences"], ["pickup_within_ready_window"])
        self.assertEqual(
            row["parcel_update"],
            {
                "ready_window_start": stop_start.replace(microsecond=0).isoformat(),
                "ready_window_end": self.depart.isoformat(),
            },
        )

        response = self.api().patch(
            reverse("parcels-detail", args=[request.pk]),
            row["parcel_update"],
            format="json",
        )
        self.assertEqual(response.status_code, 200, response.data)

        updated = next(
            row for row in self.rows(request) if row["journey_id"] == journey.pk
        )
        self.assertEqual(updated["differences"], [])
        self.assertEqual(updated["proposal"]["journey_id"], journey.pk)


class OrderingTests(RouteAlternativeFixture, TestCase):
    def test_the_request_scan_orders_fits_dates_then_nearer_stops(self):
        date_conflict, _ = self.trip(
            self.paris, self.jijel, depart=self.depart + timedelta(days=3)
        )
        near, _ = self.trip(self.paris, self.constantine)
        far, _ = self.trip(
            self.paris, self.oran, depart=self.depart - timedelta(hours=1)
        )

        rows = compatible_journeys_for_request(
            delivery_request=self.request, policy=self.policy
        )

        self.assertEqual(
            [row.journey.pk for row in rows],
            [self.journey.pk, date_conflict.pk, near.pk, far.pk],
        )

    def test_the_journey_scan_orders_fits_dates_then_nearer_stops(self):
        late = self._request(self.paris, self.jijel, title="Deadline missed")
        late.deadline_at = self.depart + timedelta(hours=8)
        late.save(update_fields=["deadline_at"])
        near = self._request(self.beauvais, self.jijel, title="Near pickup")
        far = self._request(self.lyon, self.jijel, title="Far pickup")

        rows = compatible_requests_for_journey(
            journey=self.journey, policy=self.policy
        )

        self.assertEqual(
            [row.delivery_request.pk for row in rows],
            [self.request.pk, late.pk, near.pk, far.pk],
        )


class FindTravelersRowTests(RouteAlternativeFixture, TestCase):
    def test_an_alternative_row_is_labelled_and_cannot_propose(self):
        journey, _ = self.trip(self.paris, self.constantine)

        payload = self.client_get({"parcel_id": self.request.pk})

        self.assertEqual(payload["page"]["total"], 2)
        self.assertEqual(payload["page"]["direct_total"], 1)
        row = next(
            candidate
            for candidate in payload["results"]
            if candidate["journey_id"] == journey.pk
        )
        self.assertEqual(row["differences"], ["delivery_city_differs"])
        self.assertIsNone(row["route_difference"]["pickup"])
        self.assertEqual(
            row["route_difference"]["delivery"]["place"]["name"], "Constantine"
        )
        self.assertEqual(
            row["route_difference"]["delivery"]["place"]["country_code"], "DZ"
        )
        self.assertGreater(row["route_difference"]["delivery"]["distance_km"], 0)
        self.assertEqual(
            row["parcel_update"], {"delivery_place_id": self.constantine.pk}
        )
        self.assertIsNone(row["proposal"])
        actions = {action["code"]: action for action in row["actions"]}
        self.assertEqual(
            actions["propose_offer"],
            {
                "code": "propose_offer",
                "available": False,
                "reason": "parcel_update_required",
            },
        )
        self.assertEqual(
            actions["update_parcel"],
            {"code": "update_parcel", "available": True, "reason": None},
        )

        # The exact private handover data never rides on an alternative row.
        blob = json.dumps(row)
        for forbidden in (
            "pickup_location",
            "delivery_location",
            "latitude",
            "longitude",
            "street",
            "address",
        ):
            self.assertNotIn(forbidden, blob, forbidden)

    def test_a_direct_row_still_carries_its_proposal_and_no_update(self):
        journey, _ = self.trip(self.paris, self.jijel)

        payload = self.client_get({"parcel_id": self.request.pk})

        self.assertEqual(payload["page"]["direct_total"], 2)
        row = next(
            candidate
            for candidate in payload["results"]
            if candidate["journey_id"] == journey.pk
        )
        self.assertEqual(row["differences"], [])
        self.assertIsNone(row["route_difference"])
        self.assertIsNone(row["parcel_update"])
        self.assertEqual(row["proposal"]["journey_id"], journey.pk)
        actions = {action["code"]: action["available"] for action in row["actions"]}
        self.assertEqual(actions, {
            "view_journey": True,
            "propose_offer": True,
            "view_offer": False,
            "update_parcel": False,
        })

    def client_get(self, query) -> dict:
        response = self.client_for_authenticated().get(reverse(FIND), query)
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    def client_for_authenticated(self):
        from apps.matching.tests.test_phase_j7b_route_matching import client_for

        return client_for(self.sender)


class InterestSignalTests(RouteAlternativeFixture, TestCase):
    def signal(self, request_id, journey_id):
        with patch(PUBLISH) as publish:
            response = self.client_for_authenticated().post(
                reverse(INTEREST, args=[request_id]),
                {"journey_id": journey_id},
                format="json",
            )
        return response, publish

    def client_for_authenticated(self, user=None):
        from apps.matching.tests.test_phase_j7b_route_matching import client_for

        return client_for(user or self.traveler)

    def test_an_alternative_trip_can_signal_and_names_the_city(self):
        journey, _ = self.trip(self.paris, self.constantine, traveler=self.traveler)

        response, publish = self.signal(self.request.pk, journey.pk)

        self.assertEqual(response.status_code, 201, response.data)
        self.assertEqual(response.data["differences"], ["delivery_city_differs"])
        publish.assert_called_once()

    def test_a_request_targeted_at_this_traveler_can_be_answered(self):
        targeted = self._request(self.paris, self.jijel, title="Targeted")
        DeliveryRequest.objects.filter(pk=targeted.pk).update(
            target_traveler=self.traveler
        )

        response, publish = self.signal(targeted.pk, self.journey.pk)

        self.assertEqual(response.status_code, 201, response.data)
        self.assertEqual(response.data["differences"], [])
        publish.assert_called_once()

    def test_a_wrong_direction_trip_still_gets_incompatible_candidate(self):
        journey, _ = self.trip(self.lyon, self.paris, traveler=self.traveler)
        request = self._request(self.paris, self.lyon, title="Paris to Lyon")

        response, publish = self.signal(request.pk, journey.pk)

        self.assertEqual(response.status_code, 409, response.data)
        self.assertEqual(response.data["code"], "incompatible_candidate")
        self.assertEqual(response.data["rejection_codes"], ["pickup_before_delivery"])
        publish.assert_not_called()
