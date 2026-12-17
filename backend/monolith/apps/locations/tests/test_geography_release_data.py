"""The catalogue that ships inside the release, and the once-only import.

Phase 8B kept 56k rows of reviewed geography out of migrations, which was
right, and left them outside the release, which was not: the active V1 write
contract refuses a request or a journey without a canonical Place, so a
deployment that has code but no catalogue is a deployment nobody can create
anything on. Phase 8E ships the reviewed manifest in the image and applies it
once.

Two things are tested here. First, that the artefact in the release is the
reviewed dataset and not something regenerated from newer upstream sources —
the counts below are the reviewed ones, and a silent upstream refresh must fail
this file rather than reach a device. Second, that applying it is idempotent
and cheap enough to sit in a boot sequence.
"""

from __future__ import annotations

import gzip
import hashlib
import json
import pathlib
import tempfile
from copy import deepcopy
from io import StringIO
from urllib.parse import urlparse

from django.core.management import CommandError, call_command
from django.test import TestCase

from apps.locations.management.commands.import_geography import (
    BUNDLED_MANIFEST,
    read_manifest_bytes,
)
from apps.locations.models import GeographyCatalogueImport, Place
from apps.routing.geometry import GeoPoint, haversine_meters

#: SHA-256 of the reviewed manifest's *uncompressed* bytes. This is the release
#: data gate: regenerating the catalogue from newer upstream sources changes it,
#: and that has to be a deliberate reviewed change with this constant updated in
#: the same commit, not a quiet one that lands on a phone.
REVIEWED_MANIFEST_SHA256 = (
    "273115daa5171d4b24a228cc8923c3312516d11c587fe854d1ae794f0760bbe6"
)

#: The Phase 8B/8C reviewed coverage, per `docs/GEOGRAPHY_CATALOGUE.md`.
REVIEWED_COUNTS = {
    ("DZ", "admin_region"): 69,
    ("DZ", "locality"): 1541,
    ("DZ", "airport"): 31,
    ("FR", "admin_region"): 119,
    ("FR", "locality"): 34875,
    ("FR", "airport"): 49,
    ("ES", "admin_region"): 71,
    ("ES", "locality"): 8132,
    ("ES", "airport"): 42,
    ("DE", "admin_region"): 417,
    ("DE", "locality"): 10749,
    ("DE", "airport"): 39,
    # The GeoNames countries (localities: GeoNames cities1000; parents: ISO
    # 3166-2; airports: OurAirports, scheduled service, with a served town).
    ("GB", "admin_region"): 4,
    ("GB", "locality"): 4637,
    ("GB", "airport"): 42,
    ("PT", "admin_region"): 20,
    ("PT", "locality"): 962,
    ("PT", "airport"): 18,
    ("TR", "admin_region"): 81,
    ("TR", "locality"): 2650,
    ("TR", "airport"): 51,
    ("AE", "admin_region"): 7,
    ("AE", "locality"): 104,
    ("AE", "airport"): 7,
    ("CN", "admin_region"): 31,
    ("CN", "locality"): 4955,
    ("CN", "airport"): 255,
    ("QA", "admin_region"): 8,
    ("QA", "locality"): 42,
    ("QA", "airport"): 1,
    ("SA", "admin_region"): 13,
    ("SA", "locality"): 157,
    ("SA", "airport"): 24,
    ("CA", "admin_region"): 13,
    ("CA", "locality"): 2817,
    ("CA", "airport"): 144,
    ("US", "admin_region"): 51,
    ("US", "locality"): 17341,
    ("US", "airport"): 498,
    ("MA", "admin_region"): 12,
    ("MA", "locality"): 478,
    ("MA", "airport"): 17,
    ("TN", "admin_region"): 24,
    ("TN", "locality"): 285,
    ("TN", "airport"): 7,
    # Belgium, the Netherlands (European part), Italy and Switzerland.
    ("BE", "admin_region"): 3,
    ("BE", "locality"): 1735,
    ("BE", "airport"): 5,
    ("NL", "admin_region"): 12,
    ("NL", "locality"): 1524,
    ("NL", "airport"): 5,
    ("IT", "admin_region"): 20,
    ("IT", "locality"): 10051,
    ("IT", "airport"): 42,
    ("CH", "admin_region"): 26,
    ("CH", "locality"): 1425,
    ("CH", "airport"): 5,
}


#: Every city in these countries must carry coordinates.
CATALOGUE_COUNTRIES = {
    "DZ", "FR", "ES", "DE",
    "GB", "PT", "TR", "AE", "CN", "QA", "SA", "CA", "US", "MA", "TN",
    "BE", "NL", "IT", "CH",
}

#: Official coordinate supplements and the only host each may come from.
COORDINATE_SOURCES = {
    "geo.api.gouv.fr communes": "geo.api.gouv.fr",
    "Eurostat GISCO LAU 2024": "gisco-services.ec.europa.eu",
}


class BundledManifestTests(TestCase):
    """Does the release carry the reviewed catalogue, unchanged?"""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.raw = read_manifest_bytes(BUNDLED_MANIFEST)
        cls.manifest = json.loads(cls.raw)

    def test_the_artefact_ships_and_is_the_reviewed_dataset(self):
        assert BUNDLED_MANIFEST.exists(), BUNDLED_MANIFEST
        assert BUNDLED_MANIFEST.suffix == ".gz"
        assert hashlib.sha256(self.raw).hexdigest() == REVIEWED_MANIFEST_SHA256

    def test_the_reviewed_coverage_is_exactly_what_the_catalogue_documents(self):
        counted: dict[tuple[str, str], int] = {}
        for place in self.manifest["places"]:
            key = (place["country_code"], place["place_type"])
            counted[key] = counted.get(key, 0) + 1

        assert counted == REVIEWED_COUNTS
        assert len(self.manifest["places"]) == 106_743
        assert len(self.manifest["alternate_names"]) == 7_507
        assert {row["code"] for row in self.manifest["countries"]} == (
            CATALOGUE_COUNTRIES
        )

    def test_every_selectable_airport_has_one_primary_served_locality(self):
        airports = {
            (place["source"], place["source_id"])
            for place in self.manifest["places"]
            if place["place_type"] == "airport" and place.get("active", True)
        }
        served = [
            row
            for row in self.manifest["airport_mappings"]
            if row["relationship_type"] == "served" and row.get("is_primary")
        ]
        served_airports = {
            (row["airport_source"], row["airport_source_id"]) for row in served
        }

        assert len(airports) == 1_282
        assert len(served) == 1_282, "an airport with two primary served rows is ambiguous"
        assert served_airports == airports

    def test_new_country_hubs_serve_their_commercial_city(self):
        # Matching is by the served town: a parcel for New York City meets a
        # trip into JFK only if JFK serves New York City, not Jamaica, Queens.
        expected = {
            "LHR": "2643743", "LGW": "2643743",  # London
            "LIS": "2267057", "OPO": "2735943",  # Lisbon, Porto
            "IST": "745044", "SAW": "745044",  # Istanbul
            "DXB": "292223", "DOH": "290030",  # Dubai, Doha
            "RUH": "108410", "JED": "105343",  # Riyadh, Jeddah
            "PEK": "1816670", "PKX": "1816670",  # Beijing
            "YYZ": "6167865", "YUL": "6077243",  # Toronto, Montreal
            "JFK": "5128581", "LGA": "5128581",  # New York City
            "IAD": "4140963", "DFW": "4684888",  # Washington, Dallas
            "CMN": "2553604", "TUN": "2464470",  # Casablanca, Tunis
            "BRU": "2800866", "CRL": "2800481",  # Brussels, Charleroi
            "AMS": "2759794", "RTM": "2747891",  # Amsterdam, Rotterdam
            "FCO": "3169070", "CIA": "3169070",  # Rome
            "MXP": "3173435", "LIN": "3173435",  # Milan
            "BGY": "3182164", "NAP": "3172394",  # Bergamo, Naples
            "ZRH": "2657896", "GVA": "2660646",  # Zurich, Geneva
        }
        airports = {
            place["iata_code"]: (place["source"], place["source_id"])
            for place in self.manifest["places"]
            if place["place_type"] == "airport" and place.get("iata_code") in expected
        }
        served = {
            (row["airport_source"], row["airport_source_id"]): (
                row["locality_source"],
                row["locality_source_id"],
            )
            for row in self.manifest["airport_mappings"]
            if row["relationship_type"] == "served" and row.get("is_primary")
        }
        for iata, town in expected.items():
            with self.subTest(iata=iata):
                assert served[airports[iata]] == ("geonames", town)

    def test_new_countries_read_in_arabic_and_french(self):
        # new_country_names_2026.json: every region is named in Arabic, and the
        # towns and airports people travel through read in the reader's
        # language. A place without a checked name keeps its official spelling.
        places = {
            (place["source"], str(place["source_id"])): place
            for place in self.manifest["places"]
        }
        airports = {
            place["iata_code"]: place
            for place in self.manifest["places"]
            if place["place_type"] == "airport" and place.get("iata_code")
        }
        expected = {
            ("iso-3166-2", "GB-WLS"): ("Wales", "ويلز", "Pays de Galles"),
            ("iso-3166-2", "MA-03"): ("Fès-Meknès", "فاس مكناس", None),
            ("iso-3166-2", "SA-02"): ("Makkah", "مكة المكرمة", "La Mecque"),
            ("geonames", "2643743"): ("London", "لندن", "Londres"),
            ("geonames", "2548885"): ("Fes", "فاس", "Fès"),
            ("geonames", "292223"): ("Dubai", "دبي", "Dubaï"),
            ("geonames", "2464470"): ("Tunis", "تونس", None),
            ("geonames", "745044"): ("Istanbul", "إسطنبول", None),
            ("geonames", "1796236"): ("Shanghai", "شانغهاي", None),
            ("iso-3166-2", "BE-WAL"): ("Walloon Region", "والونيا", "Région wallonne"),
            ("iso-3166-2", "IT-82"): ("Sicily", "صقلية", "Sicile"),
            ("geonames", "2800866"): ("Brussels", "بروكسل", "Bruxelles"),
            ("geonames", "2803138"): ("Antwerp", "أنتويرب", "Anvers"),
            ("geonames", "2759794"): ("Amsterdam", "أمستردام", None),
            ("geonames", "2747373"): ("The Hague", "لاهاي", "La Haye"),
            ("geonames", "3173435"): ("Milan", "ميلانو", None),
            ("geonames", "3176219"): ("Genoa", "جنوة", "Gênes"),
            ("geonames", "2660646"): ("Geneva", "جنيف", "Genève"),
            ("geonames", "2661604"): ("Basel", "بازل", "Bâle"),
        }
        for key, (official, arabic, french) in expected.items():
            with self.subTest(place=key):
                place = places[key]
                assert place["name"] == official
                assert place["display_names"].get("ar") == arabic
                assert place["display_names"].get("fr") == french
        assert airports["DXB"]["display_names"] == {
            "ar": "مطار دبي الدولي",
            "fr": "Aéroport international de Dubaï",
        }
        assert airports["LHR"]["display_names"]["ar"] == "مطار هيثرو"
        assert airports["FCO"]["display_names"] == {
            "ar": "مطار روما فيوميتشينو",
            "fr": "Aéroport de Rome-Fiumicino",
        }
        # A town whose GeoNames name is not its English one reads in English too.
        assert places[("geonames", "2797656")]["display_names"]["en"] == "Ghent"

        new_regions = [
            place
            for place in self.manifest["places"]
            if place["place_type"] == "admin_region"
            and place["country_code"] not in {"DZ", "FR", "ES", "DE"}
        ]
        assert len(new_regions) == 325
        assert all(place["display_names"].get("ar") for place in new_regions)
        assert all("[" not in place["name"] for place in new_regions)

    def test_every_catalogue_city_has_coordinates(self):
        # Road pricing and airport suggestions measure between city points. A
        # city without one prices at the distance floor, which is a crash
        # guard and must never be how a launch-country route is priced.
        missing = [
            f"{place['country_code']} {place['source_id']} {place['name']}"
            for place in self.manifest["places"]
            if place["place_type"] == "locality"
            and place["country_code"] in CATALOGUE_COUNTRIES
            and (
                place.get("latitude") in (None, "")
                or place.get("longitude") in (None, "")
            )
        ]

        assert missing == [], f"{len(missing)} cities lack coordinates: {missing[:10]}"

    def test_french_and_spanish_coordinates_record_their_official_source(self):
        sources = {row["name"]: row for row in self.manifest["sources"]}
        for name, host in COORDINATE_SOURCES.items():
            assert name in sources, name
            assert urlparse(sources[name]["url"]).hostname == host
            assert len(sources[name]["sha256"]) == 64
        expected = {
            "insee-cog-commune": ("+GEOAPI-", "geo.api.gouv.fr communes"),
            "ine-municipality": ("+GISCO-LAU-2024-", "Eurostat GISCO LAU 2024"),
        }
        for place in self.manifest["places"]:
            if place["source"] not in expected:
                continue
            version_mark, authority = expected[place["source"]]
            assert version_mark in place["source_version"], place["source_id"]
            assert place["metadata"]["coordinate_authority"].startswith(authority)

    def test_city_points_give_real_distances(self):
        def point(source, code):
            place = next(
                row
                for row in self.manifest["places"]
                if row["source"] == source and row["source_id"] == code
            )
            return GeoPoint(float(place["latitude"]), float(place["longitude"]))

        # Great circles between city points, against known values (km): a
        # swapped axis or a join on the wrong code is off by hundreds.
        for origin, destination, kilometres in (
            (("insee-cog-commune", "75056"), ("insee-cog-commune", "13055"), 661),
            (("insee-cog-commune", "59350"), ("insee-cog-commune", "69123"), 558),
            (("ine-municipality", "28079"), ("ine-municipality", "08019"), 505),
            (("ine-municipality", "41091"), ("ine-municipality", "46250"), 538),
            (("insee-cog-commune", "13055"), ("algeria-commune", "1601"), 760),
            # GeoNames cities: London-Lisbon, New York-Toronto, Dubai-Doha,
            # Istanbul-Casablanca, Shanghai-Riyadh, Tunis-Algiers.
            (("geonames", "2643743"), ("geonames", "2267057"), 1585),
            (("geonames", "5128581"), ("geonames", "6167865"), 551),
            (("geonames", "292223"), ("geonames", "290030"), 379),
            (("geonames", "745044"), ("geonames", "2553604"), 3312),
            (("geonames", "1796236"), ("geonames", "108410"), 7240),
            (("geonames", "2464470"), ("algeria-commune", "1601"), 637),
            # Brussels-Amsterdam, Rome-Milan, Zurich-Geneva, Brussels-Paris,
            # Rome-Tunis.
            (("geonames", "2800866"), ("geonames", "2759794"), 173),
            (("geonames", "3169070"), ("geonames", "3173435"), 477),
            (("geonames", "2657896"), ("geonames", "2660646"), 224),
            (("geonames", "2800866"), ("insee-cog-commune", "75056"), 264),
            (("geonames", "3169070"), ("geonames", "2464470"), 600),
        ):
            measured = haversine_meters(point(*origin), point(*destination)) / 1000
            assert abs(measured - kilometres) < 15, (origin, destination, measured)

    def test_a_plain_manifest_reads_identically_to_the_packed_one(self):
        written = BUNDLED_MANIFEST.parent / "roundtrip-test.json"
        written.write_bytes(self.raw)
        try:
            assert read_manifest_bytes(written) == self.raw
        finally:
            written.unlink()


class BundledImportTests(TestCase):
    """Applying a manifest: once, transactionally, cheap on every boot after.

    The mechanics run against a small synthetic manifest on purpose. Importing
    the real 56k-row catalogue takes about two and a half minutes against
    PostgreSQL, and four of those in the test suite would buy nothing the two
    rows below do not already prove. The real catalogue is applied once as a
    deployment rehearsal and gated here by content, not by re-importing it.
    """

    manifest_body = {
        "format_version": 1,
        "countries": [
            {
                "code": "DZ",
                "name": "Algeria",
                "source": "release-country",
                "source_id": "DZ",
                "source_version": "release-test",
            }
        ],
        "places": [
            {
                "source": "release-region",
                "source_id": "DZ-18",
                "source_version": "release-test",
                "country_code": "DZ",
                "place_type": "admin_region",
                "name": "Jijel",
                "admin_level": "wilaya",
            }
        ],
        "alternate_names": [],
        "airport_mappings": [],
    }

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = pathlib.Path(self.directory.name) / "manifest.json.gz"
        self.raw = json.dumps(self.manifest_body).encode("utf-8")
        self.path.write_bytes(gzip.compress(self.raw))
        self.digest = hashlib.sha256(self.raw).hexdigest()

    def _run(self, *args) -> dict:
        out = StringIO()
        call_command(
            "import_geography", "--manifest", str(self.path), *args, stdout=out
        )
        return json.loads(out.getvalue())

    def test_a_gzipped_manifest_imports_and_records_its_content_digest(self):
        result = self._run("--skip-if-current")

        assert result["places"] == 1
        assert result["content_sha256"] == self.digest
        assert Place.objects.get(source_id="DZ-18").name == "Jijel"
        marker = GeographyCatalogueImport.objects.get()
        assert marker.content_sha256 == self.digest
        assert marker.counts["places"] == 1

    def test_a_second_boot_is_a_no_op_that_touches_no_row(self):
        self._run("--skip-if-current")
        before = list(Place.objects.order_by("id").values_list("id", "updated_at"))

        result = self._run("--skip-if-current")

        assert result == {"skipped": True, "content_sha256": self.digest}
        assert list(Place.objects.order_by("id").values_list("id", "updated_at")) == (
            before
        )
        assert GeographyCatalogueImport.objects.count() == 1

    def test_a_changed_manifest_is_applied_rather_than_skipped(self):
        self._run("--skip-if-current")
        revised = deepcopy(self.manifest_body)
        revised["places"][0]["name"] = "Jijel (renamed)"
        raw = json.dumps(revised).encode("utf-8")
        self.path.write_bytes(gzip.compress(raw))

        result = self._run("--skip-if-current")

        # A different reviewed catalogue is a different digest, so the guard
        # lets it through; identity is preserved across the rename.
        assert result["content_sha256"] == hashlib.sha256(raw).hexdigest()
        assert Place.objects.get(source_id="DZ-18").name == "Jijel (renamed)"
        assert GeographyCatalogueImport.objects.count() == 2

    def test_without_the_flag_the_same_manifest_still_reruns(self):
        self._run("--skip-if-current")

        # Rerunnable by design: an operator re-applying the same manifest is a
        # supported repair, not a refused one.
        assert self._run()["places"] == 1
        assert GeographyCatalogueImport.objects.count() == 1

    def test_a_refused_manifest_leaves_no_marker_behind(self):
        self.path.write_bytes(gzip.compress(json.dumps({"format_version": 2}).encode()))

        with self.assertRaises(CommandError):
            self._run("--skip-if-current")

        # A marker that outlived a failed import would make the next boot skip
        # a catalogue that is not there.
        assert not GeographyCatalogueImport.objects.exists()
        assert not Place.objects.exists()

    def test_the_command_defaults_to_the_catalogue_shipped_in_the_release(self):
        # No `--manifest`: a deployment must not have to know a path, or be
        # able to point the boot sequence at the wrong file.
        assert BUNDLED_MANIFEST.exists()
        assert BUNDLED_MANIFEST.name == "geography_manifest_2026.json.gz"
