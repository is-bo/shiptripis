"""Belgium, the Netherlands, Italy and Switzerland, matched on the real data.

The same proof as test_new_country_catalogue_matching for the four countries
added on 17 Dec 2026: an airport matches through the town it serves, a flight
between them and the Maghreb matches city to city, and a road leg is allowed
inside the continental European road network but never across the sea. The
routes run on the slice of the bundled catalogue they touch.
"""

from __future__ import annotations

import json
import tempfile
from datetime import timedelta
from io import StringIO
from pathlib import Path

from django.core.management import call_command
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.locations.models import Place
from apps.matching.discovery import evaluate_candidate, phase2_policy
from apps.matching.tests.test_new_country_catalogue_matching import _route_catalogue
from apps.matching.tests.test_v1_matching import _ensure_business_settings, _user
from apps.trips.tests.sea_world import DRIVE, FLIGHT, SeaWorld

#: GeoNames ids of the towns the routes use.
TOWNS = {
    "brussels": "2800866",
    "charleroi": "2800481",
    "amsterdam": "2759794",
    "rome": "3169070",
    "milan": "3173435",
    "bergamo": "3182164",
    "zurich": "2657896",
    "geneva": "2660646",
    "london": "2643743",
    "casablanca": "2553604",
    "tunis": "2464470",
}

#: The airports the routes use, by IATA code, with the town each serves.
SERVED = {
    "BRU": "brussels",
    "CRL": "brussels",
    "AMS": "amsterdam",
    "FCO": "rome",
    "MXP": "milan",
    "BGY": "milan",
    "ZRH": "zurich",
    "GVA": "geneva",
    "LHR": "london",
    "CMN": "casablanca",
    "TUN": "tunis",
}


class BeNlItChRoutesOnTheRealCatalogue(SeaWorld, TestCase):
    @classmethod
    def setUpTestData(cls):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "routes.json.gz"
            path.write_bytes(_route_catalogue(TOWNS, tuple(SERVED)))
            call_command("import_geography", manifest=str(path), stdout=StringIO())

    def setUp(self):
        _ensure_business_settings()
        self.now = timezone.now()
        self.reviewer = _user("be-nl-it-ch-reviewer@example.com")
        self.traveler = self.person("be-nl-it-ch-traveler@example.com")
        self.sender = self.person("be-nl-it-ch-sender@example.com")
        self.policy = phase2_policy()
        self.town = {
            slug: Place.objects.get(source="geonames", source_id=geonameid)
            for slug, geonameid in TOWNS.items()
        }
        self.airport = {
            code: Place.objects.get(place_type=Place.PlaceType.AIRPORT, iata_code=code)
            for code in SERVED
        }

    def match(self, journey, origin, destination, *, alternatives=False):
        legs = list(journey.legs.order_by("position"))
        parcel = self.request(
            self.sender,
            origin,
            destination,
            pickup_at=legs[0].depart_at,
            deliver_by=legs[-1].arrive_at + timedelta(days=1),
        )
        return evaluate_candidate(
            delivery_request=parcel,
            journey=journey,
            policy=self.policy,
            alternatives=alternatives,
        ).compatibility

    def test_every_route_airport_serves_its_city(self):
        for code, slug in SERVED.items():
            with self.subTest(airport=code):
                airport = self.airport[code]
                assert airport.latitude is not None and airport.longitude is not None
                assert airport.resolve_matching_locality() == self.town[slug]
                assert airport.time_zone == self.town[slug].time_zone

    def test_the_four_countries_keep_their_own_time_zones(self):
        expected = {
            "brussels": "Europe/Brussels",
            "amsterdam": "Europe/Amsterdam",
            "rome": "Europe/Rome",
            "zurich": "Europe/Zurich",
        }
        for slug, zone in expected.items():
            with self.subTest(town=slug):
                assert self.town[slug].time_zone == zone

    def test_a_flight_matches_city_to_city(self):
        routes = (
            ("CMN", "BRU", "casablanca", "brussels"),
            ("AMS", "CMN", "amsterdam", "casablanca"),
            ("TUN", "FCO", "tunis", "rome"),
            ("MXP", "BRU", "milan", "brussels"),
            ("GVA", "LHR", "geneva", "london"),
            ("CMN", "CRL", "casablanca", "brussels"),
            ("BGY", "CMN", "milan", "casablanca"),
        )
        for origin, destination, start, end in routes:
            with self.subTest(flight=f"{origin}->{destination}"):
                journey = self.make_journey(
                    self.traveler, [(FLIGHT, self.airport[origin], self.airport[destination])]
                )
                result = self.match(journey, self.town[start], self.town[end])
                assert result.compatible, result.rejection_codes
                assert result.matched_distance_meters > 0

    def test_the_town_beside_a_low_cost_airport_is_partial_until_the_trip_drives_there(self):
        for start, code, town in (("CMN", "CRL", "charleroi"), ("TUN", "BGY", "bergamo")):
            with self.subTest(airport=code):
                flight = (FLIGHT, self.airport[start], self.airport[code])
                journey = self.make_journey(self.traveler, [flight])
                origin = self.town[SERVED[start]]
                result = self.match(journey, origin, self.town[town])
                assert result.rejection_codes == ("delivery_stop_on_route",)
                partial = self.match(journey, origin, self.town[town], alternatives=True)
                assert not partial.compatible
                assert partial.delivery_position is not None

                journey = self.make_journey(
                    self.traveler,
                    [flight, (DRIVE, self.airport[code], self.town[town])],
                    road_distance=10_000,
                )
                result = self.match(journey, origin, self.town[town])
                assert result.compatible, result.rejection_codes

    def test_a_drive_then_a_flight_carries_amsterdam_to_casablanca(self):
        journey = self.make_journey(
            self.traveler,
            [
                (DRIVE, self.town["amsterdam"], self.town["brussels"]),
                (DRIVE, self.town["brussels"], self.airport["BRU"]),
                (FLIGHT, self.airport["BRU"], self.airport["CMN"]),
            ],
            road_distance=200_000,
        )
        result = self.match(journey, self.town["amsterdam"], self.town["casablanca"])
        assert result.compatible, result.rejection_codes

        only_the_drive = self.match(journey, self.town["amsterdam"], self.town["brussels"])
        assert only_the_drive.compatible, only_the_drive.rejection_codes

    def _post_drive(self, origin, destination):
        client = APIClient()
        client.force_authenticate(user=self.traveler)
        depart = self.now + timedelta(days=4)
        return client.post(
            reverse("journeys-list-create"),
            {
                "start_place_id": origin.pk,
                "destination_place_id": destination.pk,
                "notes": "",
                "legs": [
                    {
                        "position": 0,
                        "mode": DRIVE,
                        "origin_place_id": origin.pk,
                        "destination_place_id": destination.pk,
                        "depart_at": depart.isoformat(),
                        "arrive_at": (depart + timedelta(hours=9)).isoformat(),
                        "capacity_kg": "10.00",
                    }
                ],
            },
            format="json",
        )

    def test_a_road_leg_is_accepted_inside_continental_europe(self):
        for origin, destination in (
            ("brussels", "amsterdam"),
            ("rome", "milan"),
            ("milan", "zurich"),
            ("geneva", "brussels"),
        ):
            with self.subTest(drive=f"{origin}->{destination}"):
                response = self._post_drive(self.town[origin], self.town[destination])
                assert response.status_code == 201, response.data

    def test_a_road_leg_is_refused_across_the_sea(self):
        for origin, destination in (
            ("rome", "tunis"),
            ("amsterdam", "london"),
            ("brussels", "casablanca"),
        ):
            with self.subTest(drive=f"{origin}->{destination}"):
                response = self._post_drive(self.town[origin], self.town[destination])
                assert response.status_code == 400, response.data
                assert "FLIGHT" in json.dumps(response.data)
