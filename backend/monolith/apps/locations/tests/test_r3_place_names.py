"""R3F: reviewed place names in the three app languages.

The catalogue now carries a reviewed name per language beside the official
one. The rule under test: a member-facing read projection answers in the
request's language, a blank reviewed column falls back to the official name,
and nothing persisted or staff-facing ever localizes.
"""

from __future__ import annotations

import json
import tempfile
from decimal import Decimal
from io import StringIO
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from django.core.management import CommandError, call_command
from django.http import HttpResponse
from django.test import RequestFactory, TestCase
from django.urls import reverse
from django.utils import translation
from rest_framework.test import APIClient, APITestCase

from apps.accounts.models import User
from apps.admin_panel.console_discovery import _city as staff_city
from apps.core.middleware import RequestLanguageMiddleware
from apps.deals.route import _place_summary as deal_place_summary
from apps.locations.city_names import card_place, city_name
from apps.locations.geography_serializers import GeographyPlaceSerializer
from apps.locations.geography_views import _port_card
from apps.locations.models import AirportLocalityMapping, Country, Place
from apps.matching.compatibility import _public_place_summary
from apps.matching.discovery import _place_summary as discovery_place_summary
from apps.matching.serializers import _MatchParcelMini
from apps.parcels.serializers import ParcelRequestSerializer
from apps.routing.geometry import GeoPoint
from apps.routing.providers import GeocodeResult
from apps.trips.serializers import JourneyLegSerializer, JourneySerializer


COUNTRIES = (
    ("DZ", "Algeria"),
    ("FR", "France"),
    ("ES", "Spain"),
    ("DE", "Germany"),
)


class PlaceNamesFixture:
    """Catalogue rows shaped like the reviewed manifest, shared by the cases."""

    @classmethod
    def setUpTestData(cls):
        cls.countries = {
            code: Country.objects.create(
                code=code,
                name=name,
                source="r3f-test",
                source_id=f"country-{code}",
                source_version="r3f",
            )
            for code, name in COUNTRIES
        }
        cls._serial = 0

        def place(
            country,
            name,
            *,
            parent=None,
            kind=Place.PlaceType.LOCALITY,
            tier="",
            **extra,
        ):
            cls._serial += 1
            return Place.objects.create(
                country=cls.countries[country],
                place_type=kind,
                source="r3f-test",
                source_id=f"{country}-{cls._serial}",
                source_version="r3f",
                name=name,
                parent=parent,
                admin_level=tier,
                **extra,
            )

        cls.alger = place(
            "DZ",
            "Alger",
            kind=Place.PlaceType.ADMIN_REGION,
            tier="wilaya",
            name_ar="الجزائر",
            name_en="Algiers",
        )
        cls.centre = place(
            "DZ",
            "Alger Centre",
            parent=cls.alger,
            tier="commune",
            name_ar="الجزائر الوسطى",
        )
        cls.alg = place(
            "DZ",
            "Houari Boumediene Airport",
            parent=cls.alger,
            kind=Place.PlaceType.AIRPORT,
            iata_code="ALG",
            passenger_use=True,
            latitude=Decimal("36.691014"),
            longitude=Decimal("3.215408"),
            name_ar="مطار الجزائر هواري بومدين",
            name_fr="Aéroport d'Alger – Houari-Boumédiène",
        )
        AirportLocalityMapping.objects.create(
            airport=cls.alg,
            locality=cls.centre,
            relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
            is_primary=True,
            source="r3f-test",
            source_id="alg-served",
            source_version="r3f",
        )
        cls.munich = place(
            "DE",
            "München, Landeshauptstadt",
            name_en="Munich",
            name_fr="Munich",
            name_ar="ميونخ",
        )
        cls.berlin = place("DE", "Berlin, Stadt", name_ar="برلين")
        cls.dresden = place("DE", "Dresden, Stadt")
        cls.paris = place("FR", "Paris", name_ar="باريس")
        cls.coruna = place(
            "ES",
            "Coruña, A",
            name_en="A Coruña",
            name_ar="لا كورونيا",
        )
        cls.las_palmas = place("ES", "Palmas de Gran Canaria, Las")
        cls.vigo = place("ES", "Vigo")

    def assertProjection(self, summary, *, name, parent_name=None, locality=None):
        self.assertEqual(summary["name"], name)
        if parent_name is not None:
            self.assertEqual(summary["parent_name"], parent_name)
        if locality is not None:
            self.assertEqual(summary["matching_locality_name"], locality)


class DisplayNameTests(PlaceNamesFixture, TestCase):
    def test_the_active_language_selects_the_name_and_blank_falls_back(self):
        cases = (
            ("ar", self.munich, "ميونخ"),
            ("fr", self.munich, "Munich"),
            ("en", self.munich, "Munich"),
            ("ar", self.vigo, "Vigo"),
            ("en", self.vigo, "Vigo"),
        )
        for language, place, expected in cases:
            with self.subTest(language=language, place=place.name):
                with translation.override(language):
                    fresh = Place.objects.get(pk=place.pk)
                    self.assertEqual(fresh.display_name, expected)

    def test_display_label_names_the_place_and_its_parent_in_the_language(self):
        with translation.override("ar"):
            fresh = Place.objects.select_related("parent").get(pk=self.centre.pk)
            self.assertEqual(fresh.display_label, "الجزائر الوسطى · الجزائر")
            self.assertEqual(fresh.official_label, "Alger Centre · Alger")

    def test_the_member_api_localizes_for_every_accept_language(self):
        client = APIClient()
        cases = (
            ("ar", "ميونخ"),
            ("fr", "Munich"),
            ("en", "Munich"),
            ("ar-DZ,ar;q=0.9", "ميونخ"),
            # An unsupported language falls back to English, then the
            # reviewed English name, then the official name.
            ("de-DE", "Munich"),
            (None, "Munich"),
        )
        for header, expected in cases:
            with self.subTest(header=header):
                extra = {"HTTP_ACCEPT_LANGUAGE": header} if header else {}
                response = client.get(
                    reverse("geography-places"),
                    {"q": "Munchen", "place_type": "locality"},
                    **extra,
                )
                self.assertEqual(response.status_code, 200)
                row = next(
                    row
                    for row in response.data["results"]
                    if row["id"] == self.munich.pk
                )
                self.assertEqual(row["name"], expected)
                self.assertEqual(row["display_label"], expected)

    def test_a_localized_answer_varies_on_the_language_and_staff_ones_do_not(self):
        # The sea catalogue is publicly cached: a cache must not serve one
        # language's names to another.
        member = APIClient().get(
            reverse("geography-sea-crossings"), HTTP_ACCEPT_LANGUAGE="ar"
        )
        self.assertIn("Accept-Language", member.headers.get("Vary", ""))
        staff = APIClient().get("/api/admin/", HTTP_ACCEPT_LANGUAGE="ar")
        self.assertNotIn("Accept-Language", staff.headers.get("Vary", ""))

    def test_an_unsupported_language_falls_back_to_the_official_name(self):
        response = APIClient().get(
            reverse("geography-places"),
            {"q": "Vigo", "place_type": "locality"},
            HTTP_ACCEPT_LANGUAGE="de-DE",
        )
        row = next(
            row for row in response.data["results"] if row["id"] == self.vigo.pk
        )
        self.assertEqual(row["name"], "Vigo")

    def test_the_search_payload_localizes_names_parents_and_localities(self):
        response = APIClient().get(
            reverse("geography-places"),
            {"q": "Alger Centre", "place_type": "locality"},
            HTTP_ACCEPT_LANGUAGE="ar-DZ,ar;q=0.9",
        )
        row = next(
            row
            for row in response.data["results"]
            if row["id"] == self.centre.pk
        )
        self.assertEqual(row["name"], "الجزائر الوسطى")
        self.assertEqual(row["parent_name"], "الجزائر")
        self.assertEqual(row["display_label"], "الجزائر الوسطى · الجزائر")

    def test_the_airport_payload_localizes_its_served_locality(self):
        response = APIClient().get(
            reverse("geography-places"),
            {"q": "Houari", "place_type": "airport"},
            HTTP_ACCEPT_LANGUAGE="ar",
        )
        row = next(
            row for row in response.data["results"] if row["id"] == self.alg.pk
        )
        self.assertEqual(row["name"], "مطار الجزائر هواري بومدين")
        self.assertEqual(row["parent_name"], "الجزائر")
        self.assertEqual(row["served_locality"]["name"], "الجزائر الوسطى")
        self.assertEqual(row["served_locality"]["parent_name"], "الجزائر")
        self.assertEqual(row["matching_locality"]["name"], "الجزائر الوسطى")

    def test_the_search_context_localizes_the_served_city(self):
        self.alg._search_rank = 4
        serializer = GeographyPlaceSerializer(
            self.alg,
            context={
                "search_metadata": {
                    self.alg.pk: {
                        "relation": "serves_place",
                        "context": self.centre,
                        "distance_km": None,
                    }
                }
            },
        )
        with translation.override("ar"):
            data = serializer.data
        self.assertEqual(data["search_context"]["name"], "الجزائر الوسطى")
        self.assertEqual(
            data["search_context"]["display_label"],
            "الجزائر الوسطى · الجزائر",
        )

    def test_de_and_es_cards_use_the_reviewed_name_and_else_the_cleanup(self):
        with translation.override("ar"):
            fresh = Place.objects.select_related("parent").get(pk=self.munich.pk)
            self.assertEqual(city_name(fresh), "ميونخ")
            self.assertEqual(card_place(fresh)["name"], "ميونخ")
            bare = Place.objects.select_related("parent").get(pk=self.berlin.pk)
            self.assertEqual(city_name(bare), "برلين")
            cleaned = Place.objects.select_related("parent").get(pk=self.dresden.pk)
            self.assertEqual(city_name(cleaned), "Dresden")
        with translation.override("fr"):
            fresh = Place.objects.select_related("parent").get(pk=self.munich.pk)
            self.assertEqual(city_name(fresh), "Munich")
        with translation.override("ar"):
            fresh = Place.objects.select_related("parent").get(pk=self.coruna.pk)
            self.assertEqual(city_name(fresh), "لا كورونيا")
            cleaned = Place.objects.select_related("parent").get(
                pk=self.las_palmas.pk
            )
            self.assertEqual(city_name(cleaned), "Las Palmas de Gran Canaria")
            with translation.override("en"):
                fresh = Place.objects.select_related("parent").get(pk=self.coruna.pk)
                self.assertEqual(city_name(fresh), "A Coruña")

    def test_the_dz_card_names_the_wilaya_in_arabic(self):
        with translation.override("ar"):
            fresh = Place.objects.select_related("parent").get(pk=self.centre.pk)
            self.assertEqual(city_name(fresh), "الجزائر")
            self.assertEqual(card_place(fresh)["name"], "الجزائر")
            self.assertEqual(card_place(fresh)["display_label"], "الجزائر")
            airport = Place.objects.select_related("parent").get(pk=self.alg.pk)
            self.assertEqual(card_place(airport)["name"], "الجزائر")

    def test_every_member_projection_localizes(self):
        from apps.locations.models import Place as PlaceModel

        with translation.override("ar"):
            centre = PlaceModel.objects.select_related("parent").get(pk=self.centre.pk)
            paris = PlaceModel.objects.get(pk=self.paris.pk)
            self.assertProjection(
                deal_place_summary(centre),
                name="الجزائر الوسطى",
                parent_name="الجزائر",
            )
            self.assertProjection(
                discovery_place_summary(centre),
                name="الجزائر الوسطى",
            )
            self.assertProjection(
                _public_place_summary(centre),
                name="الجزائر الوسطى",
            )
            self.assertProjection(
                ParcelRequestSerializer._place_summary(centre),
                name="الجزائر الوسطى",
                parent_name="الجزائر",
                locality="الجزائر الوسطى",
            )
            self.assertProjection(
                JourneyLegSerializer._place_summary(centre),
                name="الجزائر الوسطى",
                parent_name="الجزائر",
                locality="الجزائر الوسطى",
            )
            self.assertProjection(
                JourneySerializer._place_summary(centre),
                name="الجزائر الوسطى",
                parent_name="الجزائر",
                locality="الجزائر الوسطى",
            )
            self.assertEqual(_port_card(paris)["name"], "باريس")
            mini = _MatchParcelMini()
            delivery = SimpleNamespace(
                pickup_location_id=None,
                delivery_location_id=None,
                pickup_place_id=centre.pk,
                delivery_place_id=paris.pk,
                pickup_place=centre,
                delivery_place=paris,
            )
            parcel = SimpleNamespace(deliveryrequest=delivery)
            self.assertEqual(mini.get_origin(parcel)["name"], "الجزائر الوسطى")
            self.assertEqual(mini.get_destination(parcel)["name"], "باريس")

    def test_the_staff_console_keeps_the_official_name(self):
        with translation.override("ar"):
            fresh = Place.objects.select_related("parent").get(pk=self.munich.pk)
            self.assertEqual(staff_city(fresh), "München, Landeshauptstadt")

    def test_the_staff_api_path_is_not_localized(self):
        factory = RequestFactory()
        seen: list[str] = []

        def view(request):
            seen.append(translation.get_language())
            return HttpResponse("ok")

        middleware = RequestLanguageMiddleware(view)
        with translation.override("en"):
            middleware(
                factory.get("/api/admin/requests", HTTP_ACCEPT_LANGUAGE="ar")
            )
            middleware(
                factory.get("/admin/dashboard", HTTP_ACCEPT_LANGUAGE="ar")
            )
            middleware(
                factory.get("/api/parcels", HTTP_ACCEPT_LANGUAGE="ar")
            )
        self.assertEqual(seen, ["en", "en", "ar"])


class PersistedTextTests(PlaceNamesFixture, APITestCase):
    @classmethod
    def setUpTestData(cls):
        super().setUpTestData()
        cls.user = User.objects.create_user(
            username="r3f@example.com",
            email="r3f@example.com",
            password="Sup3rStrongPass!",
            full_name="R3F User",
        )

    def test_a_payload_written_in_an_arabic_request_keeps_the_official_name(self):
        provider = SimpleNamespace(
            name="existing_map_provider",
            reverse_geocode=lambda point: GeocodeResult(
                point=GeoPoint(48.8761, 2.3599),
                normalized_label="12 rue Exemple, 75010 Paris, France",
                provider_place_id="verified-paris-point",
                precision="rooftop",
                metadata={"address": {"country_code": "FR", "city": "Paris"}},
            ),
        )
        client = APIClient()
        client.force_authenticate(user=self.user)
        with patch(
            "apps.locations.serializers.get_route_provider", return_value=provider
        ):
            response = client.post(
                reverse("locations-list-create"),
                {
                    "kind": "exact_address",
                    "normalized_label": "12 rue Exemple, 75010 Paris, France",
                    "private_label": "12 rue Exemple, 75010 Paris, France",
                    "city": "Paris",
                    "region": "Île-de-France",
                    "country_code": "FR",
                    "latitude": "48.876100",
                    "longitude": "2.359900",
                    "canonical_place": self.paris.pk,
                    "precision": "rooftop",
                },
                format="json",
                HTTP_ACCEPT_LANGUAGE="ar",
            )
        self.assertEqual(response.status_code, 201, response.data)
        from apps.locations.models import Location

        location = Location.objects.get(pk=response.data["id"])
        self.assertEqual(location.public_label, "Paris, FR")
        self.assertEqual(location.canonical_place.name, "Paris")


class ImporterDisplayNameTests(TestCase):
    def _manifest(self, display_names):
        row = {
            "source": "test-region",
            "source_id": "DZ-16",
            "country_code": "DZ",
            "place_type": "admin_region",
            "name": "Alger",
            "admin_level": "wilaya",
        }
        if display_names is not None:
            row["display_names"] = display_names
        return {
            "format_version": 1,
            "source_version": "r3f-test",
            "countries": [
                {
                    "code": "DZ",
                    "name": "Algeria",
                    "source": "test-country",
                    "source_id": "DZ",
                }
            ],
            "places": [row],
            "alternate_names": [],
            "airport_mappings": [],
        }

    def _run(self, manifest) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "manifest.json"
            path.write_text(json.dumps(manifest, ensure_ascii=False), encoding="utf-8")
            call_command("import_geography", manifest=str(path), stdout=StringIO())

    def test_the_importer_stores_display_names_and_clears_a_removed_one(self):
        self._run(
            self._manifest({"ar": "الجزائر", "en": "Algiers", "fr": "Alger"})
        )
        place = Place.objects.get(source="test-region", source_id="DZ-16")
        self.assertEqual(
            (place.name_ar, place.name_fr, place.name_en),
            ("الجزائر", "Alger", "Algiers"),
        )

        self._run(self._manifest({"ar": "الجزائر"}))
        place.refresh_from_db()
        self.assertEqual(
            (place.name_ar, place.name_fr, place.name_en),
            ("الجزائر", "", ""),
        )

        self._run(self._manifest(None))
        place.refresh_from_db()
        self.assertEqual((place.name_ar, place.name_fr, place.name_en), ("", "", ""))

    def test_a_malformed_display_names_is_refused(self):
        with self.assertRaisesRegex(CommandError, "display_names must be an object"):
            self._run(self._manifest(["الجزائر"]))
