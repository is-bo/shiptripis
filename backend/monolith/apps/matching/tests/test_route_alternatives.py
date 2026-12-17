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
FLIGHT = JourneyLeg.Mode.FLIGHT

COUNTRY_NAMES = {"DZ": "Algeria", "FR": "France", "ES": "Spain", "DE": "Germany"}

#: Real launch-country cities, with the coordinates the catalogue ships.
CITY_COORDINATES = {
    ("DZ", "Algiers"): ("36.7538", "3.0588"),
    ("DZ", "Oran"): ("35.6976", "-0.6337"),
    ("DZ", "Constantine"): ("36.3650", "6.6147"),
    ("DZ", "Annaba"): ("36.9000", "7.7667"),
    ("DZ", "Tamanrasset"): ("22.7850", "5.5228"),
    ("FR", "Paris"): ("48.8566", "2.3522"),
    ("FR", "Lyon"): ("45.7640", "4.8357"),
    ("FR", "Marseille"): ("43.2965", "5.3698"),
    ("FR", "Perpignan"): ("42.6887", "2.8948"),
    ("FR", "Lille"): ("50.6292", "3.0573"),
    ("FR", "Strasbourg"): ("48.5734", "7.7521"),
    ("FR", "Grenoble"): ("45.1885", "5.7245"),
    ("ES", "Madrid"): ("40.4168", "-3.7038"),
    ("ES", "Barcelona"): ("41.3874", "2.1686"),
    ("ES", "Seville"): ("37.3891", "-5.9845"),
    ("ES", "Bilbao"): ("43.2630", "-2.9350"),
    ("ES", "San Sebastian"): ("43.3183", "-1.9812"),
    ("ES", "Malaga"): ("36.7213", "-4.4213"),
    ("ES", "Girona"): ("41.9794", "2.8214"),
    ("DE", "Berlin"): ("52.5200", "13.4050"),
    ("DE", "Munich"): ("48.1351", "11.5820"),
    ("DE", "Saarbrucken"): ("49.2402", "6.9969"),
    ("DE", "Frankfurt"): ("50.1109", "8.6821"),
    ("DE", "Nuremberg"): ("49.4521", "11.0767"),
}

#: The IATA code an airport place carries for each flight endpoint city.
AIRPORT_CODES = {
    "Algiers": "ALG",
    "Oran": "ORN",
    "Annaba": "AAE",
    "Paris": "CDG",
    "Perpignan": "PGF",
    "Malaga": "AGP",
    "Frankfurt": "FRA",
    "Madrid": "MAD",
    "Munich": "MUC",
}

#: One ordered launch-country pair, as the owner's phone test found it: a
#: parcel from A1 in country A to B1 in B, and a trip from A2 in A to B2 in B.
#: B2 is the stop nearest A1 where the geography allows it -- the case the
#: old distance rule refused (the drop-off nearer the parcel's origin than its
#: destination). Between Algeria and Europe only a FLIGHT crosses.
COUNTRY_CASES = (
    ("DZ", "FR", "Algiers", "Lille", "Algiers", "Perpignan"),
    ("DZ", "ES", "Algiers", "Bilbao", "Oran", "Malaga"),
    ("DZ", "DE", "Algiers", "Berlin", "Oran", "Frankfurt"),
    ("FR", "DZ", "Marseille", "Tamanrasset", "Paris", "Annaba"),
    ("FR", "ES", "Marseille", "Seville", "Paris", "San Sebastian"),
    ("FR", "DE", "Paris", "Berlin", "Paris", "Saarbrucken"),
    ("ES", "DZ", "Barcelona", "Tamanrasset", "Madrid", "Oran"),
    ("ES", "FR", "Barcelona", "Paris", "Madrid", "Perpignan"),
    ("ES", "DE", "Madrid", "Berlin", "Barcelona", "Munich"),
    ("DE", "FR", "Berlin", "Paris", "Munich", "Strasbourg"),
    ("DE", "ES", "Berlin", "Madrid", "Munich", "Bilbao"),
    ("DE", "DZ", "Berlin", "Tamanrasset", "Munich", "Annaba"),
)

#: Per launch country: the parcel route A -> B, and a same-direction trip to a
#: city C on B's side, which is a partial match; B -> A is the reversal the
#: domestic rule must keep refusing.
DOMESTIC_CASES = (
    ("DZ", "Algiers", "Constantine", "Annaba"),
    ("FR", "Paris", "Lyon", "Grenoble"),
    ("ES", "Madrid", "Barcelona", "Girona"),
    ("DE", "Berlin", "Munich", "Nuremberg"),
)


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
        self.barcelona = self._locality("ES", "Barcelona", "41.3874", "2.1686")
        self.seville = self._locality("ES", "Seville", "37.3891", "-5.9845")
        self.svq = self._airport("ES", "Seville Airport", "SVQ", self.seville)
        # Places are unique by (source, source_id): create each city once.
        self._cities = {
            ("DZ", "Algiers"): self.algiers,
            ("DZ", "Oran"): self.oran,
            ("DZ", "Constantine"): self.constantine,
            ("FR", "Paris"): self.paris,
            ("FR", "Lyon"): self.lyon,
            ("ES", "Madrid"): self.madrid,
            ("ES", "Barcelona"): self.barcelona,
            ("ES", "Seville"): self.seville,
        }
        self._airports = {"ALG": self.alg, "CDG": self.cdg, "SVQ": self.svq}

    def city(self, country_code, name):
        """A real-coordinate catalogue city, created once per test."""

        key = (country_code, name)
        if key not in self._cities:
            if country_code not in self.countries:
                self.countries[country_code] = Country.objects.create(
                    code=country_code,
                    name=COUNTRY_NAMES[country_code],
                    source="route-alternative-test",
                    source_id=f"country-{country_code}",
                    source_version="route-alternative-test",
                )
            latitude, longitude = CITY_COORDINATES[key]
            self._cities[key] = self._locality(
                country_code, name, latitude, longitude
            )
        return self._cities[key]

    def airport(self, country_code, name):
        """The airport serving `name`, mapped to its city, once per test."""

        iata = AIRPORT_CODES[name]
        if iata not in self._airports:
            self._airports[iata] = self._airport(
                country_code, f"{name} Airport", iata, self.city(country_code, name)
            )
        return self._airports[iata]

    def window(self, pickup_at):
        return {
            "ready_start": pickup_at - timedelta(hours=12),
            "ready_end": pickup_at + timedelta(hours=2),
            "deadline": pickup_at + timedelta(days=2),
        }

    def trip(
        self, origin, destination, *, depart=None, hours=6, traveler=None, mode=DRIVE
    ):
        depart = depart or self.depart
        return self.journey_over(
            traveler or self.other,
            [
                (origin, mode, depart, depart + timedelta(hours=hours)),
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


class CrossCountryAlternativeTests(RouteAlternativeFixture, TestCase):
    """A trip that boards and leaves in the parcel's two countries is a partial
    match whoever is nearer what.

    The owner's phone test: a parcel Algiers -> Barcelona and a trip
    Algiers -> Seville showed nothing at all, because the Seville stop is
    nearer Algiers than Barcelona and the domestic direction rule refused it.
    Between two countries the stops' own countries already say which way the
    trip goes.
    """

    def owner_pair(self):
        journey, _ = self.trip(self.alg, self.svq, mode=FLIGHT)
        request = self.request_between(
            self.algiers, self.barcelona, **self.window(self.depart)
        )
        return request, journey

    def client_for_authenticated(self):
        from apps.matching.tests.test_phase_j7b_route_matching import client_for

        return client_for(self.sender)

    def test_the_owner_scenario_is_a_partial_match_and_the_route_cannot_change(self):
        request, journey = self.owner_pair()

        compatibility = self.evaluated(request, journey).compatibility
        self.assertFalse(compatibility.compatible)
        self.assertTrue(compatibility.discoverable)
        self.assertIn("delivery_city_differs", compatibility.rejection_codes)
        self.assertIsNone(compatibility.route_difference.pickup_place)
        self.assertEqual(compatibility.route_difference.delivery_place, self.seville)
        self.assertGreater(compatibility.route_difference.delivery_distance_meters, 0)

        response = self.client_for_authenticated().get(
            reverse(FIND), {"parcel_id": request.pk}
        )
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["page"]["direct_total"], 0)
        row = next(
            candidate
            for candidate in response.data["results"]
            if candidate["journey_id"] == journey.pk
        )
        self.assertEqual(row["differences"], ["delivery_city_differs"])
        self.assertEqual(
            row["route_difference"]["delivery"]["place"]["name"], "Seville"
        )
        self.assertGreater(row["route_difference"]["delivery"]["distance_km"], 0)
        self.assertEqual(row["parcel_update"], {"delivery_place_id": self.seville.pk})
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
        self.assertTrue(actions["update_parcel"]["available"])

        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        refused = self.client_for_authenticated().patch(
            reverse("parcels-detail", args=(request.pk,)),
            {"delivery_place_id": self.seville.pk},
            format="json",
        )
        self.assertEqual(refused.status_code, 400, refused.data)
        request.refresh_from_db()
        self.assertFalse(self.verdict(request, journey).compatible)

    def test_the_traveler_sees_the_same_parcel_as_a_partial_match(self):
        request, journey = self.owner_pair()

        rows = compatible_requests_for_journey(journey=journey, policy=self.policy)

        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual(row.delivery_request.pk, request.pk)
        self.assertFalse(row.compatibility.compatible)
        self.assertTrue(row.compatibility.discoverable)
        self.assertEqual(row.compatibility.rejection_codes, ("delivery_city_differs",))
        self.assertEqual(row.compatibility.route_difference.delivery_place, self.seville)

    def test_every_ordered_country_pair_finds_a_partial_match(self):
        for country_a, country_b, a1, b1, a2, b2 in COUNTRY_CASES:
            with self.subTest(country_pair=f"{country_a}->{country_b}"):
                if "DZ" in (country_a, country_b):
                    # No road crosses the Mediterranean (transport_rules).
                    origin = self.airport(country_a, a2)
                    destination = self.airport(country_b, b2)
                    mode = FLIGHT
                else:
                    origin = self.city(country_a, a2)
                    destination = self.city(country_b, b2)
                    mode = DRIVE
                journey, _ = self.trip(origin, destination, mode=mode)
                request = self.request_between(
                    self.city(country_a, a1),
                    self.city(country_b, b1),
                    **self.window(self.depart),
                )

                compatibility = self.evaluated(request, journey).compatibility

                self.assertFalse(compatibility.compatible)
                self.assertTrue(
                    compatibility.discoverable,
                    (country_a, country_b, compatibility.rejection_codes),
                )


class DomesticDirectionTests(RouteAlternativeFixture, TestCase):
    """Inside one country the opposite-end distance rule stays: a reversed
    trip must never be offered, and a same-direction one still is."""

    def test_the_domestic_direction_rule_still_refuses_a_reversed_trip(self):
        for country, a, b, c in DOMESTIC_CASES:
            with self.subTest(country=country):
                parcel = self.request_between(
                    self.city(country, a),
                    self.city(country, b),
                    **self.window(self.depart),
                )
                reversed_trip, _ = self.trip(
                    self.city(country, b), self.city(country, a)
                )
                compatibility = self.evaluated(parcel, reversed_trip).compatibility
                self.assertFalse(compatibility.discoverable)
                self.assertIsNone(compatibility.route_difference)

                nearby_trip, _ = self.trip(
                    self.city(country, a), self.city(country, c)
                )
                compatibility = self.evaluated(parcel, nearby_trip).compatibility
                self.assertFalse(compatibility.compatible)
                self.assertTrue(compatibility.discoverable)
                self.assertEqual(
                    compatibility.rejection_codes, ("delivery_city_differs",)
                )
                self.assertEqual(
                    compatibility.route_difference.delivery_place,
                    self.city(country, c),
                )
