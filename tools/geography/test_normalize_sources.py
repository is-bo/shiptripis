from __future__ import annotations

import argparse
import csv
import json
import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest import mock


MODULE_PATH = Path(__file__).with_name("normalize_sources.py")
SPEC = importlib.util.spec_from_file_location("normalize_sources", MODULE_PATH)
assert SPEC is not None and SPEC.loader is not None
normalizer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(normalizer)


class _Page:
    def __init__(self, text: str):
        self.text = text

    def extract_text(self) -> str:
        return self.text


class _Reader:
    def __init__(self, pages: list[_Page]):
        self.pages = pages


class OfficialPdfParserTests(unittest.TestCase):
    def test_all_joradp_amendment_articles_are_extracted(self):
        blocks = []
        for article, wilaya_code in normalizer.JORADP_ARTICLE_WILAYAS.items():
            printed_article = "52. Bis 10" if article == "52 bis 10" else article
            blocks.append(
                f"« Art. {printed_article}. — Les une (1) communes suivantes "
                f"constituent une wilaya :\n1. Commune {wilaya_code}. »."
            )
        reader = _Reader([_Page("\n".join(blocks))])

        with mock.patch.object(normalizer, "_pdf_reader", return_value=reader):
            assignments = normalizer._parse_joradp_assignments(Path("law.pdf"))

        self.assertEqual(
            set(assignments), set(normalizer.JORADP_ARTICLE_WILAYAS.values())
        )
        self.assertEqual(assignments[59], ["Commune 59"])
        self.assertEqual(assignments[69], ["Commune 69"])

    def test_ons_parser_requires_and_preserves_all_1541_unique_codes(self):
        rows = []
        for index in range(1541):
            wilaya = index // 99 + 1
            commune = index % 99 + 1
            rows.append(f"COMMUNE {index:04d} {wilaya:02d} {commune:02d} Arabic-name")
        reader = _Reader([_Page("")] * 3 + [_Page("\n".join(rows))])

        with mock.patch.object(normalizer, "_pdf_reader", return_value=reader):
            communes = normalizer._parse_ons_communes(Path("ons.pdf"))

        self.assertEqual(len(communes), 1541)
        self.assertEqual(communes["0101"]["name"], "COMMUNE 0000")


class AirportPolicyTests(unittest.TestCase):
    def test_only_scheduled_non_closed_airports_are_selected(self):
        fieldnames = [
            "id",
            "ident",
            "type",
            "name",
            "latitude_deg",
            "longitude_deg",
            "iso_country",
            "iso_region",
            "municipality",
            "scheduled_service",
            "gps_code",
            "iata_code",
            "icao_code",
        ]
        rows = [
            {
                "id": "1",
                "type": "medium_airport",
                "name": "Scheduled",
                "latitude_deg": "1",
                "longitude_deg": "2",
                "iso_country": "FR",
                "iso_region": "FR-IDF",
                "scheduled_service": "yes",
            },
            {
                "id": "2",
                "type": "large_airport",
                "name": "Unscheduled",
                "latitude_deg": "1",
                "longitude_deg": "2",
                "iso_country": "FR",
                "iso_region": "FR-IDF",
                "scheduled_service": "no",
            },
            {
                "id": "3",
                "type": "closed",
                "name": "Closed",
                "latitude_deg": "1",
                "longitude_deg": "2",
                "iso_country": "FR",
                "iso_region": "FR-IDF",
                "scheduled_service": "yes",
            },
        ]
        manifest = {"places": []}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "airports.csv"
            with path.open("w", encoding="utf-8", newline="") as handle:
                writer = csv.DictWriter(handle, fieldnames=fieldnames)
                writer.writeheader()
                writer.writerows(rows)
            normalizer.parse_airports(path, manifest)

        self.assertEqual([place["source_id"] for place in manifest["places"]], ["1"])

    def test_reviewed_served_locality_alias_is_projected_without_name_parsing(self):
        manifest = {
            "places": [
                {
                    "source": "commune",
                    "source_id": "1601",
                    "place_type": "locality",
                    "name": "Alger Centre",
                }
            ],
            "alternate_names": [],
            "airport_mappings": [
                {
                    "source": "reviewed-map",
                    "source_id": "alg-served",
                    "source_version": "2026",
                    "locality_source": "commune",
                    "locality_source_id": "1601",
                    "relationship_type": "served",
                    "served_locality_aliases": [
                        {
                            "name": "Algiers",
                            "language": "en",
                            "review_basis": "reviewed test",
                        }
                    ],
                }
            ],
        }

        normalizer.add_reviewed_served_locality_aliases(manifest)

        self.assertEqual(manifest["alternate_names"][0]["name"], "Algiers")
        self.assertEqual(manifest["alternate_names"][0]["place_source_id"], "1601")


class ReviewedPlaceDataTests(unittest.TestCase):
    """The two reviewed files, and the read/search projections they drive."""

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)

    def _write(self, name: str, payload) -> Path:
        path = self.root / name
        path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        return path

    def _manifest(self):
        return {
            "format_version": 1,
            "sources": [],
            "countries": [],
            "places": [
                {
                    "source": "algeria-wilaya",
                    "source_id": "12",
                    "country_code": "DZ",
                    "place_type": "admin_region",
                    "name": "Bouira",
                    "admin_level": "wilaya",
                },
                {
                    "source": "algeria-wilaya",
                    "source_id": "62",
                    "country_code": "DZ",
                    "place_type": "admin_region",
                    "name": "Bir El Ater",
                    "admin_level": "wilaya",
                },
                {
                    "source": "algeria-commune",
                    "source_id": "1213",
                    "country_code": "DZ",
                    "place_type": "locality",
                    "name": "El Ogla El Melha",
                    "parent_source": "algeria-wilaya",
                    "parent_source_id": "62",
                    "latitude": 35.1833322,
                    "longitude": 7.4579122,
                    "metadata": {
                        "supplement_id": 376,
                        "supplement_postal_code": "62013",
                    },
                },
                {
                    "source": "algeria-commune",
                    "source_id": "1215",
                    "country_code": "DZ",
                    "place_type": "locality",
                    "name": "El Ogla",
                    "parent_source": "algeria-wilaya",
                    "parent_source_id": "12",
                    "latitude": 35.1833322,
                    "longitude": 7.4579122,
                    "metadata": {
                        "supplement_id": 378,
                        "supplement_postal_code": "12015",
                    },
                },
                {
                    "source": "algeria-commune",
                    "source_id": "0323",
                    "country_code": "DZ",
                    "place_type": "locality",
                    "name": "El Haouita",
                    "parent_source": "algeria-wilaya",
                    "parent_source_id": "03",
                    "latitude": 37.0505755,
                    "longitude": 10.9904863,
                    "metadata": {},
                },
                {
                    "source": "insee-cog-commune",
                    "source_id": "75056",
                    "country_code": "FR",
                    "place_type": "locality",
                    "name": "Paris",
                    "parent_source": "insee-cog-region",
                    "parent_source_id": "11",
                    "metadata": {},
                },
                {
                    "source": "ourairports",
                    "source_id": "2050",
                    "country_code": "DZ",
                    "place_type": "airport",
                    "name": "Houari Boumediene Airport",
                    "parent_source": "algeria-wilaya",
                    "parent_source_id": "16",
                    "iata_code": "ALG",
                    "metadata": {},
                },
                {
                    "source": "ourairports",
                    "source_id": "9999",
                    "country_code": "FR",
                    "place_type": "airport",
                    "name": "Somewhere Airport",
                    "parent_source": "insee-cog-region",
                    "parent_source_id": "11",
                    "iata_code": "SOM",
                    "metadata": {},
                },
            ],
            "alternate_names": [
                {
                    "place_source": "algeria-commune",
                    "place_source_id": "1213",
                    "name": "العقلة",
                    "language": "ar",
                    "source": "algeria-coordinate-supplement-ar",
                    "source_id": "commune:1213:ar",
                    "source_version": "2026",
                },
                {
                    "place_source": "algeria-commune",
                    "place_source_id": "1215",
                    "name": "العقلة",
                    "language": "ar",
                    "source": "algeria-coordinate-supplement-ar",
                    "source_id": "commune:1215:ar",
                    "source_version": "2026",
                },
                {
                    "place_source": "algeria-commune",
                    "place_source_id": "0323",
                    "name": "الهوارية",
                    "language": "ar",
                    "source": "algeria-coordinate-supplement-ar",
                    "source_id": "commune:0323:ar",
                    "source_version": "2026",
                },
                {
                    "place_source": "insee-cog-commune",
                    "place_source_id": "75056",
                    "name": "Paree",
                    "language": "fr",
                    "source": "insee-cog-commune-alt",
                    "source_id": "75056:fr",
                    "source_version": "2026",
                },
                {
                    "place_source": "algeria-wilaya",
                    "place_source_id": "12",
                    "name": "البويرة القديمة",
                    "language": "ar",
                    "source": "algeria-coordinate-supplement-ar",
                    "source_id": "wilaya:12:ar",
                    "source_version": "2026",
                },
            ],
            "airport_mappings": [],
        }

    def _corrections(self):
        return {
            "commune_records": [
                {
                    "source": "algeria-commune",
                    "source_id": "1213",
                    "expect_name": "El Ogla El Melha",
                    "name": "El Ogla",
                    "parent_source_id": "12",
                    "ar": "العقلة",
                    "metadata": {
                        "supplement_id": 378,
                        "supplement_postal_code": "12015",
                    },
                },
                {
                    "source": "algeria-commune",
                    "source_id": "1215",
                    "expect_name": "El Ogla",
                    "name": "El Ogla El Melha",
                    "parent_source_id": "62",
                    "ar": "العقلة المالحة",
                    "latitude": 35.12194,
                    "longitude": 7.95111,
                    "metadata": {
                        "supplement_id": 376,
                        "supplement_postal_code": "62013",
                    },
                },
            ],
            "commune_points": [
                {
                    "source": "algeria-commune",
                    "source_id": "0323",
                    "expect_name": "El Haouita",
                    "latitude": 33.648333,
                    "longitude": 2.449722,
                    "ar": "الحويطة",
                }
            ],
            "airport_parents": [
                {
                    "iata": "ALG",
                    "parent_source": "algeria-wilaya",
                    "parent_source_id": "16",
                }
            ],
        }

    def _names(self):
        return {
            "places": [
                {
                    "source": "algeria-wilaya",
                    "source_id": "12",
                    "official": "Bouira",
                    "en": "Bouira Province",
                    "ar": "البويرة",
                    "review": "checked",
                },
                {
                    "source": "insee-cog-commune",
                    "source_id": "75056",
                    "official": "Paris",
                    "ar": "باريس",
                    "review": "checked",
                },
            ],
            "airports": [
                {
                    "iata": "ALG",
                    "fr": "Aéroport d'Alger – Houari-Boumédiène",
                    "ar": "مطار الجزائر هواري بومدين",
                }
            ],
        }

    def _apply(self, manifest, corrections=None, names=None):
        corrections_path = self._write(
            "corrections.json", corrections if corrections is not None else self._corrections()
        )
        names_path = self._write("names.json", names if names is not None else self._names())
        normalizer.apply_reviewed_place_data(manifest, corrections_path, names_path)
        return corrections_path, names_path

    def _place(self, manifest, source, source_id):
        return next(
            row
            for row in manifest["places"]
            if row["source"] == source and row["source_id"] == source_id
        )

    def _alternate(self, manifest, source_id):
        return next(
            row for row in manifest["alternate_names"] if row["source_id"] == source_id
        )

    def test_a_commune_record_correction_applies_every_field(self):
        manifest = self._manifest()

        self._apply(manifest)

        swapped = self._place(manifest, "algeria-commune", "1213")
        self.assertEqual(swapped["name"], "El Ogla")
        self.assertEqual(swapped["parent_source_id"], "12")
        self.assertEqual(swapped["metadata"]["supplement_id"], 378)
        self.assertEqual(swapped["metadata"]["supplement_postal_code"], "12015")
        self.assertEqual(
            self._alternate(manifest, "commune:1213:ar")["name"], "العقلة"
        )
        other = self._place(manifest, "algeria-commune", "1215")
        self.assertEqual(other["name"], "El Ogla El Melha")
        self.assertEqual(other["parent_source_id"], "62")
        self.assertEqual((other["latitude"], other["longitude"]), (35.12194, 7.95111))
        self.assertEqual(
            self._alternate(manifest, "commune:1215:ar")["name"],
            "العقلة المالحة",
        )

    def test_a_commune_point_correction_moves_the_town_and_its_arabic_name(self):
        manifest = self._manifest()

        self._apply(manifest)

        place = self._place(manifest, "algeria-commune", "0323")
        self.assertEqual(
            (place["latitude"], place["longitude"]), (33.648333, 2.449722)
        )
        self.assertEqual(
            self._alternate(manifest, "commune:0323:ar")["name"], "الحويطة"
        )

    def test_an_airport_parent_correction_reparents_by_iata(self):
        manifest = self._manifest()

        self._apply(manifest)

        airport = self._place(manifest, "ourairports", "2050")
        self.assertEqual(
            (airport["parent_source"], airport["parent_source_id"]),
            ("algeria-wilaya", "16"),
        )

    def test_a_row_pointed_at_the_wrong_record_is_refused(self):
        manifest = self._manifest()
        corrections = self._corrections()
        corrections["commune_records"][0]["expect_name"] = "Somewhere Else"

        with self.assertRaisesRegex(ValueError, "expects 'Somewhere Else'"):
            self._apply(manifest, corrections=corrections)

    def test_a_reviewed_name_for_the_wrong_record_is_refused(self):
        manifest = self._manifest()
        names = self._names()
        names["places"][0]["official"] = "Not Bouira"

        with self.assertRaisesRegex(ValueError, "expects 'Not Bouira'"):
            self._apply(manifest, names=names)

    def test_applying_twice_changes_nothing(self):
        manifest = self._manifest()
        self._apply(manifest)
        first = json.dumps(manifest, ensure_ascii=False, sort_keys=True)
        names_path = self.root / "names.json"
        corrections_path = self.root / "corrections.json"

        normalizer.apply_reviewed_place_data(manifest, corrections_path, names_path)

        self.assertEqual(json.dumps(manifest, ensure_ascii=False, sort_keys=True), first)

    def test_arabic_names_are_cleaned_of_marks_tatweel_and_qaf_variants(self):
        cases = (
            ("سطيف‎", "سطيف"),
            ("سطيف‏؜​", "سطيف"),
            ("النــعـامـة", "النعامة"),
            ("الڨبة", "القبة"),
            ("  عين   دفلة  ", "عين دفلة"),
        )
        for raw, expected in cases:
            with self.subTest(raw):
                self.assertEqual(normalizer.clean_arabic_name(raw), expected)

    def test_display_names_come_from_the_supplement_and_the_review_wins(self):
        manifest = self._manifest()
        self._apply(manifest)

        # DZ places take their Arabic name from the cleaned supplement row.
        self.assertEqual(
            self._place(manifest, "algeria-commune", "1213")["display_names"],
            {"ar": "العقلة"},
        )
        # A reviewed name is set on top of the supplement.
        wilaya = self._place(manifest, "algeria-wilaya", "12")
        self.assertEqual(
            wilaya["display_names"],
            {"ar": "البويرة", "en": "Bouira Province"},
        )
        # A reviewed non-DZ place carries only the languages it has.
        self.assertEqual(
            self._place(manifest, "insee-cog-commune", "75056")["display_names"],
            {"ar": "باريس"},
        )
        # Airports are matched by IATA.
        self.assertEqual(
            self._place(manifest, "ourairports", "2050")["display_names"],
            {"ar": "مطار الجزائر هواري بومدين", "fr": "Aéroport d'Alger – Houari-Boumédiène"},
        )
        # A place with no reviewed name and no supplement has no key.
        self.assertNotIn(
            "display_names", self._place(manifest, "ourairports", "9999")
        )

    def test_reviewed_names_become_alternates_once_and_are_skipped_when_equal(self):
        manifest = self._manifest()
        names = self._names()
        # A name equal to an existing alternate, and one equal to the official
        # name, are already findable: neither adds a row.
        names["places"][1]["fr"] = "Paree"
        names["places"][0]["fr"] = "Bouira"
        names["airports"][0]["en"] = "Houari Boumediene Airport"

        self._apply(manifest, names=names)

        added = [
            row
            for row in manifest["alternate_names"]
            if row["source"] == normalizer.REVIEWED_NAME_SOURCE
        ]
        self.assertEqual(
            {row["source_id"] for row in added},
            {
                "algeria-wilaya:12:en",
                "algeria-wilaya:12:ar",
                "insee-cog-commune:75056:ar",
                "airport:ALG:fr",
                "airport:ALG:ar",
            },
        )

        names_path = self.root / "names.json"
        corrections_path = self.root / "corrections.json"
        normalizer.apply_reviewed_place_data(manifest, corrections_path, names_path)
        self.assertEqual(
            len(
                [
                    row
                    for row in manifest["alternate_names"]
                    if row["source"] == normalizer.REVIEWED_NAME_SOURCE
                ]
            ),
            len(added),
        )

    def test_a_refreshed_name_equal_to_an_existing_alternate_drops_its_row(self):
        manifest = self._manifest()
        names = self._names()
        names["places"][1]["fr"] = "Paname"
        self._apply(manifest, names=names)
        self.assertIn(
            "insee-cog-commune:75056:fr",
            {row["source_id"] for row in manifest["alternate_names"]},
        )

        names["places"][1]["fr"] = "Paree"
        self._apply(manifest, names=names)

        paris_fr = [
            row["name"]
            for row in manifest["alternate_names"]
            if row["place_source_id"] == "75056" and row["language"] == "fr"
        ]
        self.assertEqual(paris_fr, ["Paree"])

    def test_two_languages_of_the_same_name_add_one_search_row(self):
        manifest = self._manifest()
        names = self._names()
        names["airports"][0]["en"] = "Algiers Airport"
        names["airports"][0]["fr"] = "Algiers Airport"

        self._apply(manifest, names=names)

        rows = [
            row
            for row in manifest["alternate_names"]
            if row["name"] == "Algiers Airport"
        ]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["language"], "en")

    def test_a_second_names_file_adds_its_places_and_its_digest(self):
        manifest = self._manifest()
        names = self._names()
        names["places"] = [row for row in names["places"] if row["source_id"] != "75056"]
        extra_path = self._write(
            "new_country_names.json",
            {
                "places": [
                    {
                        "source": "insee-cog-commune",
                        "source_id": "75056",
                        "official": "Paris",
                        "ar": "باريس",
                        "review": "checked",
                    }
                ],
                "airports": [],
            },
        )
        corrections_path = self._write("corrections.json", self._corrections())
        names_path = self._write("names.json", names)

        normalizer.apply_reviewed_place_data(
            manifest, corrections_path, names_path, (extra_path,)
        )

        paris = self._place(manifest, "insee-cog-commune", "75056")
        self.assertEqual(paris["display_names"], {"ar": "باريس"})
        self.assertEqual(
            self._alternate(manifest, "insee-cog-commune:75056:ar")["name"], "باريس"
        )
        self.assertIn(
            "new_country_names.json", {row.get("file") for row in manifest["sources"]}
        )

    def test_a_place_named_by_two_files_is_refused(self):
        extra_path = self._write(
            "new_country_names.json",
            {
                "places": [
                    {
                        "source": "insee-cog-commune",
                        "source_id": "75056",
                        "official": "Paris",
                        "ar": "باريس",
                        "review": "checked",
                    }
                ],
                "airports": [],
            },
        )
        corrections_path = self._write("corrections.json", self._corrections())
        names_path = self._write("names.json", self._names())

        with self.assertRaisesRegex(ValueError, "a second time"):
            normalizer.apply_reviewed_place_data(
                self._manifest(), corrections_path, names_path, (extra_path,)
            )

    def test_patch_mode_rederives_served_mappings_and_is_idempotent(self):
        manifest = {
            "format_version": 1,
            "generated_at": "2026-09-01",
            "sources": [],
            "countries": [],
            "places": [
                {
                    "source": "commune",
                    "source_id": "1",
                    "country_code": "FR",
                    "place_type": "locality",
                    "name": "Paris",
                    "metadata": {},
                },
                {
                    "source": "ourairports",
                    "source_id": "9999",
                    "country_code": "FR",
                    "place_type": "airport",
                    "name": "Somewhere Airport",
                    "iata_code": "SOM",
                    "metadata": {"municipality_hint": "Paris"},
                },
            ],
            "alternate_names": [],
            "airport_mappings": [
                {
                    "airport_source": "ourairports",
                    "airport_source_id": "9999",
                    "locality_source": "commune",
                    "locality_source_id": "1",
                    "relationship_type": "served",
                    "is_primary": True,
                    "source": "shiptrip-airport-locality-review",
                    "source_id": "ourairports:9999:served-derived",
                    "source_version": "2026",
                    "metadata": {"review_basis": "stale"},
                }
            ],
        }
        manifest_path = self.root / "tiny.json"
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        corrections_path = self._write(
            "corrections.json", {"commune_records": [], "commune_points": [], "airport_parents": []}
        )
        names_path = self._write("names.json", {"places": [], "airports": []})
        new_country_names_path = self._write(
            "new_country_names.json", {"places": [], "airports": []}
        )
        args = argparse.Namespace(patch_manifest=str(manifest_path))

        with (
            mock.patch.object(normalizer, "validate_manifest"),
            mock.patch.object(normalizer, "REVIEWED_CORRECTIONS_PATH", corrections_path),
            mock.patch.object(normalizer, "REVIEWED_PLACE_NAMES_PATH", names_path),
            mock.patch.object(
                normalizer, "NEW_COUNTRY_NAMES_PATH", new_country_names_path
            ),
        ):
            first = normalizer.patch_manifest(args)
            manifest_path.write_text(json.dumps(first), encoding="utf-8")
            second = normalizer.patch_manifest(args)

        mappings = first["airport_mappings"]
        self.assertEqual(len(mappings), 1)
        self.assertEqual(mappings[0]["source_id"], "ourairports:9999:served-derived")
        self.assertEqual(
            (mappings[0]["locality_source"], mappings[0]["locality_source_id"]),
            ("commune", "1"),
        )
        self.assertEqual(
            mappings[0]["metadata"]["review_basis"],
            "reviewed_source_municipality_context",
        )
        self.assertEqual(
            [row["file"] for row in first["sources"][-2:]],
            [names_path.name, new_country_names_path.name],
        )
        self.assertEqual(second, first)


class CoordinateSupplementTests(unittest.TestCase):
    def _manifest(self):
        return {
            "sources": [],
            "places": [
                {
                    "source": "insee-cog-commune",
                    "source_id": "75056",
                    "source_version": "INSEE-COG-2026",
                    "metadata": {"official_code": "75056"},
                },
                {
                    "source": "ine-municipality",
                    "source_id": "28079",
                    "source_version": "INE-REL-2026-01-01",
                    "metadata": {"official_code": "28079"},
                },
            ],
        }

    def _write(self, directory: Path, france: list, features: list) -> None:
        (directory / normalizer.COORDINATE_FILES["france_coordinates"]).write_text(
            json.dumps(france), encoding="utf-8"
        )
        (directory / normalizer.COORDINATE_FILES["spain_coordinates"]).write_text(
            json.dumps({"type": "FeatureCollection", "features": features}),
            encoding="utf-8",
        )

    def _square(self, west, south, size):
        return [
            [west, south],
            [west + size, south],
            [west + size, south + size],
            [west, south + size],
            [west, south],
        ]

    def test_points_join_by_official_code_and_record_provenance(self):
        manifest = self._manifest()
        with tempfile.TemporaryDirectory() as raw:
            directory = Path(raw)
            self._write(
                directory,
                [
                    {
                        "code": "75056",
                        "centre": {"type": "Point", "coordinates": [2.34, 48.86]},
                        "mairie": {"type": "Point", "coordinates": [2.3525, 48.8564]},
                    },
                    # Published by the API but not an identity: ignored.
                    {
                        "code": "97501",
                        "centre": {"type": "Point", "coordinates": [-56.2, 46.8]},
                    },
                ],
                [
                    {
                        "properties": {"GISCO_ID": "ES_28079", "CNTR_CODE": "ES"},
                        "geometry": {
                            "type": "Polygon",
                            "coordinates": [self._square(-3.8, 40.3, 0.2)],
                        },
                    }
                ],
            )
            normalizer.apply_coordinate_supplements(directory, manifest)

        paris, madrid = manifest["places"]
        self.assertEqual((paris["latitude"], paris["longitude"]), ("48.8564", "2.3525"))
        self.assertIn("+GEOAPI-", paris["source_version"])
        self.assertEqual(
            paris["metadata"]["coordinate_authority"], "geo.api.gouv.fr communes (mairie)"
        )
        self.assertEqual((madrid["latitude"], madrid["longitude"]), ("40.40000", "-3.70000"))
        self.assertIn("+GISCO-LAU-2024-", madrid["source_version"])
        self.assertEqual(
            [row["name"] for row in manifest["sources"]],
            ["geo.api.gouv.fr communes", "Eurostat GISCO LAU 2024"],
        )

    def test_a_city_the_coordinate_source_lacks_is_a_hard_error(self):
        with tempfile.TemporaryDirectory() as raw:
            directory = Path(raw)
            self._write(directory, [], [])
            with self.assertRaisesRegex(ValueError, "no point for INSEE commune 75056"):
                normalizer.apply_coordinate_supplements(directory, self._manifest())

    def test_a_point_outside_the_country_is_refused(self):
        with tempfile.TemporaryDirectory() as raw:
            directory = Path(raw)
            self._write(
                directory,
                [
                    {
                        "code": "75056",
                        # Axes swapped: lands in Somalia.
                        "mairie": {"type": "Point", "coordinates": [48.8564, 2.3525]},
                    }
                ],
                [],
            )
            with self.assertRaisesRegex(ValueError, "Implausible point"):
                normalizer.apply_coordinate_supplements(directory, self._manifest())

    def test_the_point_lies_on_the_largest_part_even_for_a_crescent(self):
        # A U shape: its centroid falls in the notch, outside the shape.
        u_shape = [
            [0, 0], [3, 0], [3, 3], [2, 3], [2, 1], [1, 1], [1, 3], [0, 3], [0, 0]
        ]
        islet = self._square(10, 10, 0.1)
        latitude, longitude = normalizer._representative_point(
            {"type": "MultiPolygon", "coordinates": [[islet], [u_shape]]}
        )
        self.assertTrue(normalizer._inside(longitude, latitude, [u_shape]))
        self.assertLess(longitude, 3)

    def test_plain_decimal_text_never_uses_exponents(self):
        self.assertEqual(normalizer._decimal_text(0.00001), "0.00001")
        self.assertEqual(normalizer._decimal_text(-1.5), "-1.5")
        with self.assertRaises(ValueError):
            normalizer._decimal_text("2.3")


def _geonames_city(geonameid, name, latitude, longitude, country, admin1, population, zone, alternates=()):
    return {
        "geonameid": geonameid,
        "name": name,
        "latitude": latitude,
        "longitude": longitude,
        "countrycode": country,
        "admin1code": admin1,
        "population": population,
        "timezone": zone,
        "alternatenames": list(alternates),
    }


class GeoNamesCountryTests(unittest.TestCase):
    """The GeoNames countries: towns, airports and the town each airport serves."""

    CITIES = [
        _geonames_city("1", "Springfield", 39.80, -89.64, "US", "IL", 114000, "America/Chicago"),
        _geonames_city("2", "Springfield", 37.21, -93.29, "US", "MO", 169000, "America/Chicago"),
        _geonames_city("3", "New York City", 40.71, -74.01, "US", "NY", 8800000, "America/New_York", ["New York"]),
        _geonames_city("4", "Brooklyn", 40.65, -73.95, "US", "NY", 2600000, "America/New_York", ["New York"]),
        _geonames_city("5", "Smallville", 41.00, -95.00, "US", "IA", 3000, "America/Chicago"),
        _geonames_city("6", "Windsor", 42.30, -83.02, "CA", "08", 230000, "America/Detroit"),
        _geonames_city("7", "Ignored", 0.0, 0.0, "BR", "27", 5000, "America/Sao_Paulo"),
    ]
    AIRPORT_FIELDS = [
        "id", "ident", "type", "name", "latitude_deg", "longitude_deg", "iso_country",
        "iso_region", "municipality", "scheduled_service", "icao_code", "iata_code", "gps_code",
    ]
    AIRPORTS = [
        # Named "Springfield": the nearer of two towns of that name.
        ["10", "KSGF", "medium_airport", "Springfield-Branson", "37.24", "-93.39", "US", "US-MO", "Springfield", "yes", "KSGF", "SGF", "KSGF"],
        # "New York" is only an alternate name: the largest town that lists it.
        ["11", "KJFK", "large_airport", "Kennedy", "40.64", "-73.78", "US", "US-NY", "New York", "yes", "KJFK", "JFK", "KJFK"],
        # No town of that name: the largest town within reach.
        ["12", "KXXX", "small_airport", "Field Strip", "41.05", "-95.05", "US", "US-IA", "Nowhere", "yes", "", "XXX", "KXXX"],
        # Nothing within reach: left out.
        ["13", "PAZZ", "small_airport", "Bush Strip", "65.00", "-150.00", "US", "US-AK", "Wilderness", "yes", "", "ZZZ", "PAZZ"],
        # Reviewed override wins over the name.
        ["14", "KOVR", "medium_airport", "Override Field", "40.66", "-73.90", "US", "US-NY", "New York", "yes", "KOVR", "OVR", "KOVR"],
        # Unscheduled: not a catalogue airport.
        ["15", "KNOS", "medium_airport", "No Service", "40.70", "-74.00", "US", "US-NY", "New York", "no", "", "", "KNOS"],
        ["16", "CYQG", "medium_airport", "Windsor", "42.28", "-82.96", "CA", "CA-ON", "Windsor", "yes", "CYQG", "YQG", "CYQG"],
    ]

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        root = Path(self.directory.name)
        self.cities = root / "cities1000.json"
        self.cities.write_text(
            json.dumps({row["geonameid"]: row for row in self.CITIES}), encoding="utf-8"
        )
        self.airports = root / "airports.csv"
        with self.airports.open("w", encoding="utf-8", newline="") as handle:
            writer = csv.writer(handle)
            writer.writerow(self.AIRPORT_FIELDS)
            writer.writerows(self.AIRPORTS)
        reviewed = json.loads(normalizer.NEW_COUNTRIES_PATH.read_text(encoding="utf-8"))
        reviewed["airport_served_overrides"] = {"14": ["4", "test override"]}
        self.reviewed = root / "new_countries.json"
        self.reviewed.write_text(json.dumps(reviewed), encoding="utf-8")

    def tearDown(self):
        self.directory.cleanup()

    def build(self, manifest=None):
        manifest = manifest or {
            "countries": [],
            "places": [],
            "alternate_names": [],
            "airport_mappings": [],
            "sources": [],
        }
        left_out = normalizer.add_geonames_countries(
            manifest, self.cities, self.airports, self.reviewed
        )
        return manifest, left_out

    def airport(self, manifest, iata):
        return next(row for row in manifest["places"] if row.get("iata_code") == iata)

    def test_every_geonames_country_and_its_iso_parents_are_added(self):
        manifest, _ = self.build()
        codes = {row["code"] for row in manifest["countries"]}
        self.assertEqual(codes, set(normalizer.GEONAMES_COUNTRIES))
        towns = [row for row in manifest["places"] if row["place_type"] == "locality"]
        self.assertEqual(sorted(row["source_id"] for row in towns), ["1", "2", "3", "4", "5", "6"])
        new_york = next(row for row in towns if row["source_id"] == "3")
        self.assertEqual(new_york["parent_source"], "iso-3166-2")
        self.assertEqual(new_york["parent_source_id"], "US-NY")
        parents = {(row["source"], row["source_id"]) for row in manifest["places"]}
        self.assertIn(("iso-3166-2", "US-NY"), parents)

    def test_each_airport_serves_the_reviewed_town(self):
        manifest, left_out = self.build()
        expected = {
            "SGF": ("2", "geonames_municipality_name"),
            "JFK": ("3", "geonames_municipality_name"),
            "XXX": ("5", "geonames_largest_town_nearby"),
            "OVR": ("4", "reviewed_source_context_override"),
            "YQG": ("6", "geonames_municipality_name"),
        }
        for iata, (town, basis) in expected.items():
            with self.subTest(airport=iata):
                metadata = self.airport(manifest, iata)["metadata"]
                self.assertEqual(metadata["served_locality_source_id"], town)
                self.assertEqual(metadata["served_basis"], basis)
        self.assertEqual([row["iata_code"] for row in left_out], ["ZZZ"])
        self.assertFalse(any(row.get("name") == "No Service" for row in manifest["places"]))

    def test_served_towns_become_primary_served_mappings(self):
        manifest, _ = self.build()
        normalizer.derive_airport_mappings(manifest)
        jfk = self.airport(manifest, "JFK")
        mappings = [
            row
            for row in manifest["airport_mappings"]
            if row["airport_source_id"] == jfk["source_id"]
        ]
        self.assertEqual(len(mappings), 1)
        self.assertEqual(mappings[0]["locality_source"], "geonames")
        self.assertEqual(mappings[0]["locality_source_id"], "3")
        self.assertEqual(mappings[0]["relationship_type"], "served")
        self.assertTrue(mappings[0]["is_primary"])

    def test_a_changed_override_reaches_a_built_manifest(self):
        def place(source, pk, lat, lon, **metadata):
            return {
                "source": source, "source_id": pk, "latitude": lat, "longitude": lon,
                "metadata": metadata,
            }

        old = {"served_locality_source_id": "1", "served_basis": "geonames_municipality_name"}
        manifest = {
            "places": [
                place("geonames", "1", "50.41", "4.44"),
                place("geonames", "2", "50.85", "4.35"),
                place("ourairports", "10", "50.46", "4.46", **old),
                place("ourairports", "11", "50.46", "4.46", **old),
            ],
            "sources": [{"name": "reviewed", "file": "reviewed.json", "sha256": "old"}],
        }
        with tempfile.TemporaryDirectory() as directory:
            reviewed = Path(directory) / "reviewed.json"
            reviewed.write_text(json.dumps(
                {"airport_served_overrides": {"_about": "why", "10": ["2", "ten -> two"]}}
            ))
            normalizer.apply_served_overrides(manifest, reviewed)
            digest = normalizer._sha256(reviewed)
        changed, untouched = (row["metadata"] for row in manifest["places"][2:])
        self.assertEqual(changed, {
            "served_locality_source_id": "2",
            "served_basis": "reviewed_source_context_override",
            "served_distance_km": 44.1,
        })
        self.assertEqual(untouched, old)
        self.assertEqual(manifest["sources"][0]["sha256"], digest)

    def test_a_multi_zone_country_keeps_the_canonical_clock(self):
        manifest, _ = self.build()
        windsor = next(row for row in manifest["places"] if row["source_id"] == "6")
        self.assertEqual(windsor["metadata"]["time_zone"], "America/Toronto")
        self.assertEqual(self.airport(manifest, "YQG")["metadata"]["time_zone"], "America/Toronto")
        self.assertEqual(self.airport(manifest, "JFK")["metadata"]["time_zone"], "America/New_York")

    def test_an_unreviewed_admin_area_is_a_hard_error(self):
        self.CITIES = [*self.CITIES, _geonames_city("8", "Odd", 1.0, 1.0, "US", "ZZ", 2000, "America/Chicago")]
        self.cities.write_text(
            json.dumps({row["geonameid"]: row for row in self.CITIES}), encoding="utf-8"
        )
        with self.assertRaisesRegex(ValueError, "unreviewed admin1 US.ZZ"):
            self.build()

    def test_building_twice_changes_nothing(self):
        first, _ = self.build()
        second, _ = self.build(json.loads(json.dumps(first)))
        self.assertEqual(first, second)


if __name__ == "__main__":
    unittest.main()
