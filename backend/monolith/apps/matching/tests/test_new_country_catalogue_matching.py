"""The eleven catalogue countries added after launch, matched on the real data.

The catalogue now carries Great Britain, Portugal, Türkiye, the United Arab
Emirates, China, Qatar, Saudi Arabia, Canada, the United States, Morocco and
Tunisia beside the four launch countries. Matching treats them like any other
country: an airport matches through the town it serves, distances come from
catalogue coordinates, and a road leg is allowed only inside one declared road
network. This file proves that on the shipped rows, not on hand-made ones:
it imports the slice of the bundled catalogue that the routes below touch
(their towns, their airports with the shipped airport-to-town links, and
their parents) and matches parcels against journeys built on it.
"""

from __future__ import annotations

import gzip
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

from apps.locations.management.commands.import_geography import (
    BUNDLED_MANIFEST,
    read_manifest_bytes,
)
from apps.locations.models import Place
from apps.matching.discovery import evaluate_candidate, phase2_policy
from apps.matching.tests.test_v1_matching import _ensure_business_settings, _user
from apps.trips.tests.sea_world import DRIVE, FLIGHT, SeaWorld

#: GeoNames ids of the towns the routes use.
TOWNS = {
    "new_york": "5128581",
    "toronto": "6167865",
    "london": "2643743",
    "dubai": "292223",
    "doha": "290030",
    "riyadh": "108410",
    "istanbul": "745044",
    "lisbon": "2267057",
    "casablanca": "2553604",
    "tunis": "2464470",
}

#: The airports the routes use, by IATA code.
AIRPORTS = ("JFK", "YYZ", "LHR", "DXB", "DOH", "RUH", "IST", "LIS", "CMN", "TUN")


def _route_catalogue(towns=TOWNS, airports=AIRPORTS) -> bytes:
    """The towns and airports given, the shipped links between them, and parents."""

    manifest = json.loads(read_manifest_bytes(BUNDLED_MANIFEST))
    by_key = {(row["source"], row["source_id"]): row for row in manifest["places"]}
    keys = {("geonames", geonameid) for geonameid in towns.values()}
    keys |= {
        key
        for key, row in by_key.items()
        if row["place_type"] == "airport" and row.get("iata_code") in airports
    }
    mappings = [
        row
        for row in manifest["airport_mappings"]
        if (row["airport_source"], row["airport_source_id"]) in keys
    ]
    keys |= {(row["locality_source"], row["locality_source_id"]) for row in mappings}
    pending = list(keys)
    while pending:
        place = by_key[pending.pop()]
        if place.get("parent_source_id") in (None, ""):
            continue
        parent = (place.get("parent_source") or place["source"], str(place["parent_source_id"]))
        if parent not in keys:
            keys.add(parent)
            pending.append(parent)
    sliced = {
        "format_version": manifest["format_version"],
        "countries": manifest["countries"],
        "places": [row for key, row in by_key.items() if key in keys],
        "alternate_names": [
            row
            for row in manifest["alternate_names"]
            if (row["place_source"], row["place_source_id"]) in keys
        ],
        "airport_mappings": mappings,
    }
    return gzip.compress(json.dumps(sliced).encode("utf-8"))


class NewCountryRoutesOnTheRealCatalogue(SeaWorld, TestCase):
    @classmethod
    def setUpTestData(cls):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "routes.json.gz"
            path.write_bytes(_route_catalogue())
            call_command("import_geography", manifest=str(path), stdout=StringIO())

    def setUp(self):
        _ensure_business_settings()
        self.now = timezone.now()
        self.reviewer = _user("new-countries-reviewer@example.com")
        self.traveler = self.person("new-countries-traveler@example.com")
        self.sender = self.person("new-countries-sender@example.com")
        self.policy = phase2_policy()
        self.town = {
            slug: Place.objects.get(source="geonames", source_id=geonameid)
            for slug, geonameid in TOWNS.items()
        }
        self.airport = {
            code: Place.objects.get(place_type=Place.PlaceType.AIRPORT, iata_code=code)
            for code in AIRPORTS
        }

    def match(self, journey, origin, destination):
        legs = list(journey.legs.order_by("position"))
        parcel = self.request(
            self.sender,
            origin,
            destination,
            pickup_at=legs[0].depart_at,
            deliver_by=legs[-1].arrive_at + timedelta(days=1),
        )
        return evaluate_candidate(
            delivery_request=parcel, journey=journey, policy=self.policy
        ).compatibility

    def test_every_route_airport_serves_its_city(self):
        served = {
            "JFK": "new_york",
            "YYZ": "toronto",
            "LHR": "london",
            "DXB": "dubai",
            "DOH": "doha",
            "RUH": "riyadh",
            "IST": "istanbul",
            "LIS": "lisbon",
            "CMN": "casablanca",
            "TUN": "tunis",
        }
        for code, slug in served.items():
            with self.subTest(airport=code):
                airport = self.airport[code]
                assert airport.latitude is not None and airport.longitude is not None
                assert airport.resolve_matching_locality() == self.town[slug]
                assert airport.time_zone == self.town[slug].time_zone

    def test_a_flight_between_new_countries_matches_city_to_city(self):
        routes = (
            ("JFK", "LHR", "new_york", "london"),
            ("DXB", "DOH", "dubai", "doha"),
            ("IST", "CMN", "istanbul", "casablanca"),
            ("LIS", "TUN", "lisbon", "tunis"),
            ("RUH", "DXB", "riyadh", "dubai"),
        )
        for origin, destination, start, end in routes:
            with self.subTest(flight=f"{origin}->{destination}"):
                journey = self.make_journey(
                    self.traveler, [(FLIGHT, self.airport[origin], self.airport[destination])]
                )
                result = self.match(journey, self.town[start], self.town[end])
                assert result.compatible, result.rejection_codes
                assert result.matched_distance_meters > 0

    def test_a_flight_does_not_match_a_parcel_for_another_city(self):
        journey = self.make_journey(
            self.traveler, [(FLIGHT, self.airport["JFK"], self.airport["LHR"])]
        )
        result = self.match(journey, self.town["new_york"], self.town["dubai"])
        assert result.rejection_codes == ("delivery_stop_on_route",)

    def test_a_drive_then_a_flight_carries_toronto_to_london(self):
        journey = self.make_journey(
            self.traveler,
            [
                (DRIVE, self.town["toronto"], self.town["new_york"]),
                (DRIVE, self.town["new_york"], self.airport["JFK"]),
                (FLIGHT, self.airport["JFK"], self.airport["LHR"]),
            ],
            road_distance=790_000,
        )
        result = self.match(journey, self.town["toronto"], self.town["london"])
        assert result.compatible, result.rejection_codes

        only_the_drive = self.match(journey, self.town["toronto"], self.town["new_york"])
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

    def test_a_road_leg_is_refused_where_no_road_joins_the_countries(self):
        for origin, destination in (
            ("london", "lisbon"),
            ("casablanca", "tunis"),
            ("istanbul", "lisbon"),
            ("new_york", "london"),
            ("dubai", "tunis"),
        ):
            with self.subTest(drive=f"{origin}->{destination}"):
                response = self._post_drive(self.town[origin], self.town[destination])
                assert response.status_code == 400, response.data
                assert "FLIGHT" in json.dumps(response.data)

    def test_a_road_leg_is_accepted_inside_a_shared_road_network(self):
        for origin, destination in (
            ("toronto", "new_york"),
            ("riyadh", "dubai"),
            ("dubai", "doha"),
        ):
            with self.subTest(drive=f"{origin}->{destination}"):
                response = self._post_drive(self.town[origin], self.town[destination])
                assert response.status_code == 201, response.data
