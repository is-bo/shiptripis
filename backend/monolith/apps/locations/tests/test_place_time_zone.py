"""The clock each catalogue place keeps.

Journey times are shown and entered in the clock of each place, and the server
decides the zone from the catalogue's own country and coordinates. These are
pure unit tests: the table, the fallback, and the shipped catalogue itself —
the zones must load in the IANA database the app bundles, and no launch-country
place may be left without a clock or pushed onto another territory's.
"""

from __future__ import annotations

import json
from decimal import Decimal
from zoneinfo import ZoneInfo

from django.test import SimpleTestCase

from apps.locations.management.commands.import_geography import (
    BUNDLED_MANIFEST,
    read_manifest_bytes,
)
from apps.locations.time_zones import _COUNTRY_ZONES, _OVERSEAS_BOXES, time_zone_for

#: The launch countries' mainland-and-islands boxes, (lat_min, lat_max,
#: lon_min, lon_max). A Europe/* or Africa/Algiers answer has to land inside
#: one of these; an overseas answer is exempt because it names the island.
MAINLAND_BOXES = {
    "DZ": (18, 37.2, -8.8, 12),
    "FR": (41, 51.2, -5.3, 9.7),
    "ES": (35, 43.9, -9.4, 4.4),
    "DE": (47, 55.1, 5.8, 15.1),
}

#: (country, latitude, longitude, zone), one real place per rule.
PLACE_CASES = (
    ("DZ", 36.7538, 3.0588, "Africa/Algiers"),  # Algiers
    ("DZ", 35.6971, -0.6308, "Africa/Algiers"),  # Oran
    ("DZ", 22.7850, 5.5228, "Africa/Algiers"),  # Tamanrasset
    ("FR", 48.8566, 2.3522, "Europe/Paris"),  # Paris
    ("FR", 43.2965, 5.3698, "Europe/Paris"),  # Marseille
    ("FR", 41.9192, 8.7386, "Europe/Paris"),  # Ajaccio
    ("FR", 48.5734, 7.7521, "Europe/Paris"),  # Strasbourg
    ("FR", 48.3904, -4.4861, "Europe/Paris"),  # Brest
    ("ES", 40.4168, -3.7038, "Europe/Madrid"),  # Madrid
    ("ES", 41.3874, 2.1686, "Europe/Madrid"),  # Barcelona
    ("ES", 39.5696, 2.6502, "Europe/Madrid"),  # Palma
    ("ES", 43.3623, -8.4115, "Europe/Madrid"),  # A Coruña
    ("ES", 28.1235, -15.4363, "Atlantic/Canary"),  # Las Palmas
    ("ES", 28.4636, -16.2518, "Atlantic/Canary"),  # Santa Cruz de Tenerife
    ("DE", 52.5200, 13.4050, "Europe/Berlin"),  # Berlin
    ("DE", 48.1351, 11.5820, "Europe/Berlin"),  # Munich
    ("FR", 16.2412, -61.5340, "America/Puerto_Rico"),  # Pointe-à-Pitre
    ("FR", 14.6161, -61.0588, "America/Martinique"),  # Fort-de-France
    ("FR", 4.9227, -52.3135, "America/Cayenne"),  # Cayenne
    ("FR", -20.8823, 55.4504, "Asia/Dubai"),  # Saint-Denis, Réunion
    ("FR", -12.7806, 45.2278, "Africa/Nairobi"),  # Mamoudzou, Mayotte
)


class PlaceTimeZoneTests(SimpleTestCase):
    def test_each_place_keeps_its_own_clock(self):
        for country, latitude, longitude, expected in PLACE_CASES:
            with self.subTest(country=country, latitude=latitude, longitude=longitude):
                assert time_zone_for(country, latitude, longitude) == expected

    def test_decimal_coordinates_read_the_same_as_float(self):
        # The model's columns are Decimals; the table compares floats.
        zone = time_zone_for("FR", Decimal("48.856614"), Decimal("2.352222"))
        assert zone == "Europe/Paris"

    def test_a_place_without_coordinates_takes_its_country_default(self):
        for country, expected in (
            ("DZ", "Africa/Algiers"),
            ("FR", "Europe/Paris"),
            ("ES", "Europe/Madrid"),
            ("DE", "Europe/Berlin"),
        ):
            with self.subTest(country=country):
                assert time_zone_for(country, None, None) == expected

    def test_an_unknown_country_has_no_zone(self):
        assert time_zone_for("US", 40.7128, -74.0060) is None
        assert time_zone_for("US", None, None) is None

    def test_every_zone_name_loads_in_the_bundled_database(self):
        zones = {zone for _, zone, *_ in _OVERSEAS_BOXES} | set(_COUNTRY_ZONES.values())
        for zone in zones:
            with self.subTest(zone=zone):
                assert ZoneInfo(zone).key == zone


class ShippedCatalogueTimeZoneTests(SimpleTestCase):
    """The catalogue the release ships, not a fixture."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.places = json.loads(read_manifest_bytes(BUNDLED_MANIFEST))["places"]

    def test_every_launch_country_place_has_the_right_clock(self):
        for place in self.places:
            country = place["country_code"]
            if place["place_type"] not in {"locality", "airport"}:
                continue
            if country not in MAINLAND_BOXES:
                continue
            with self.subTest(source_id=place["source_id"], name=place["name"]):
                latitude = place.get("latitude")
                longitude = place.get("longitude")
                zone = time_zone_for(country, latitude, longitude)
                assert zone is not None
                if zone == "Africa/Algiers" or zone.startswith("Europe/"):
                    lat_min, lat_max, lon_min, lon_max = MAINLAND_BOXES[country]
                    assert latitude is not None and longitude is not None
                    assert lat_min <= float(latitude) <= lat_max
                    assert lon_min <= float(longitude) <= lon_max
