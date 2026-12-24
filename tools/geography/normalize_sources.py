"""Build a normalized Phase 8B manifest from official geography downloads.

The script deliberately keeps network access explicit (``--download``) and
uses a fixed allow-list of authoritative hosts. Django imports the resulting
JSON with ``manage.py import_geography``; no bulk data is embedded in a
migration.  The Algeria coordinate/name JSON is supplemental only: its
identity and hierarchy are accepted after reconciliation with JORADP Law
26-06 (F2026025.pdf), and the generated manifest records that provenance.
"""

from __future__ import annotations

import argparse
import csv
import gzip
import hashlib
import json
import math
import re
import unicodedata
import urllib.request
from urllib.parse import urlparse
import zipfile
from datetime import date
from decimal import Decimal
from pathlib import Path
from typing import Any, Iterable
from xml.etree import ElementTree as ET


YEAR = "2026"
EXPECTED_SELECTABLE_AIRPORTS = {
    "DZ": 31,
    "FR": 49,
    "ES": 42,
    "DE": 39,
    # The GeoNames countries; see add_geonames_countries.
    "GB": 42,
    "PT": 18,
    "TR": 51,
    "AE": 7,
    "CN": 255,
    "QA": 1,
    "SA": 24,
    "CA": 144,
    "US": 498,
    "MA": 17,
    "TN": 7,
    "BE": 5,
    "NL": 5,
    "IT": 42,
    "CH": 5,
}
DOWNLOADS = {
    "algeria_official": "https://www.joradp.dz/FTP/jo-francais/2026/F2026025.pdf",
    "algeria_ons": "https://www.ons.dz/IMG/pdf/code_geo_2021.pdf",
    "france": "https://www.insee.fr/fr/statistiques/fichier/8740222/cog_ensemble_2026_csv.zip",
    "spain": "https://www.ine.es/daco/daco42/codmun/26codmun.xlsx",
    "germany": "https://www.destatis.de/DE/Themen/Laender-Regionen/Regionales/Gemeindeverzeichnis/Administrativ/Archiv/GVAuszugQ/AuszugGV2QAktuell.xlsx?__blob=publicationFile&v=13",
    "airports": "https://ourairports.com/data/airports.csv",
    "algeria_wilayas": "https://raw.githubusercontent.com/riadh2002/algeria-69-wilayas-1541-communes/main/data/wilayas.json",
    "algeria_communes": "https://raw.githubusercontent.com/riadh2002/algeria-69-wilayas-1541-communes/main/data/communes.json",
}
#: Official coordinate sources, keyed by the same official codes the identity
#: sources use (INSEE commune code, INE province+municipality code). They add
#: coordinates only: a code they publish that the identity source does not is
#: ignored, and an identity-source code they lack is a hard error.
COORDINATE_DOWNLOADS = {
    "france_coordinates": "https://geo.api.gouv.fr/communes?fields=code,nom,centre,mairie&format=json",
    "spain_coordinates": "https://gisco-services.ec.europa.eu/distribution/v2/lau/geojson/LAU_RG_01M_2024_4326.geojson",
}
COORDINATE_FILES = {
    "france_coordinates": "geo-api-gouv-communes.json",
    "spain_coordinates": "gisco-lau-2024.geojson",
}
#: Every locality in these countries must carry coordinates: distance pricing
#: and airport recommendations depend on them. The floor price for a leg
#: without them is a crash guard, never a product path.
LAUNCH_COUNTRIES = ("DZ", "FR", "ES", "DE")
ALLOWED_HOSTS = {
    "www.insee.fr",
    "www.ine.es",
    "www.destatis.de",
    "ourairports.com",
    "raw.githubusercontent.com",
    "www.joradp.dz",
    "www.ons.dz",
    "geo.api.gouv.fr",
    "gisco-services.ec.europa.eu",
}
XML_NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}

# Law 26-06 rewrites the commune membership of ten mother wilayas and adds
# eleven new wilayas. The importer extracts these article bodies from the
# official JORADP PDF; none of the legal commune lists is duplicated here.
JORADP_ARTICLE_WILAYAS = {
    "7": 3,
    "9": 5,
    "11": 7,
    "16": 12,
    "17": 13,
    "18": 14,
    "21": 17,
    "30": 26,
    "32": 28,
    "36": 32,
    "52 bis 10": 59,
    "52 bis 11": 60,
    "52 bis 12": 61,
    "52 bis 13": 62,
    "52 bis 14": 63,
    "52 bis 15": 64,
    "52 bis 16": 65,
    "52 bis 17": 66,
    "52 bis 18": 67,
    "52 bis 19": 68,
    "52 bis 20": 69,
}
NEW_WILAYA_MOTHER = {
    59: 3,
    60: 5,
    61: 7,
    62: 12,
    63: 13,
    64: 14,
    65: 17,
    66: 17,
    67: 26,
    68: 28,
    69: 32,
}

# The supplemental coordinate file still carries several pre-law or abbreviated
# labels. These are explicit reconciliations to the canonical names printed in
# JORADP Law 26-06, never inferred translations.
OFFICIAL_NAME_ALIASES = {
    "benacer ben chohra": "Benacer Benchohra",
    "ain mahdi": "Aïn Madhi",
    "tadjmout": "Tadjemout",
    "el kheneg": "Kheneg",
    "el haouaita": "El Haouita",
    "el madher": "Elmadher",
    "ngaous": "N’Gaous",
    "inoughissen": "Inoughissene",
    "ouled selam": "Ouled Sellem",
    "beni foudhala el hakania": "Béni Fedhala El Hakania",
    "tkout": "T’Kout",
    "zanat el beida": "Zana El Beïda",
    "mchouneche": "M’Chounèche",
    "m ziraa": "Meziraa",
    "el hadjab": "El Hadjeb",
    "khanguet sidinadji": "Khangat Sidi Nadji",
    "bir el mokadem": "Bir Mokkadem",
    "bir dheb": "Bir Dheheb",
    "gorriguer": "Gourrigueur",
    "el ma el biodh": "El Ma Labiod",
    "tlidjene": "Thlidjene",
    "el mazeraa": "El Mezeraa",
    "oued chouly": "Oued Lakhdar",
    "sebbaa chioukh": "Sebaa Chioukh",
    "terni beni hediel": "Tirni Béni Hediel",
    "marsa ben mhidi": "Marsa Ben M’Hidi",
    "souk el khemis": "Béni Khellad",
    "ain zarit": "Aïn Dzarit",
    "ouled djerad": "Djebilet Rosfa",
    "djillali ben amar": "Djileli Ben Amar",
    "oued lilli": "Oued Lili",
    "mechraa safa": "Mechraa Sfa",
    "moudjebara": "Moudjbara",
    "el guedid": "El Gueddid",
    "dar chouikh": "Dar Chioukh",
    "beni yacoub": "Ben Yaagoub",
    "el guelbelkebir": "El Guelb El Kebir",
    "mezerena": "Mezghenna",
    "tamesguida": "Tamezguida",
    "el azizia": "Al Azizia",
    "tlatet eddouair": "Eddouair",
    "sidi errabia": "Sidi Errabie",
    "bir ben laabed": "Bir Ben Abed",
    "khams djouamaa": "Khamsa Djoumaa",
    "msila": "M’Sila",
    "mtarfa": "M’Tarfa",
    "khettouti sed djir": "Khetouti Sed  El Djir",
    "bougtoub": "Bougtob",
    "sidi ameur": "Sidi Amar",
    "beidha": "El Beïdha",
    "metkaouak": "Abdelkader Azil",
    "m doukel": "M’Doukal",
    "djemorah": "Djemourah",
    "el ogla": "El Ogla El Melha",
    "zmalet el emir aek": "Zmalet El Emir Abdelkader",
    "serghine": "Serguine",
    "bouira lahdeb": "Bouira Lahdab",
    "ain oussera": "Aïn Ouessara",
    "feidh el botma": "Faïdh El Botma",
    "oum el djalil": "Oum El Djallil",
    "meftaha": "M’Fatha",
    "oued chair": "Mouhamed Boudiaf",
    "ouled atia": "Menaâ",
    "sidi mhamed": "Sidi M’Hamed",
    "ain el melh": "Aïn El Meleh",
    "oultene": "Oultem",
    "el mehara": "El Meharra",
}

# The coordinate supplement uses these spellings for nine communes that were
# already assigned codes 49-58 by the official 2021 ONS CGN. They are exact,
# reviewed reconciliations, used only to locate the corresponding ONS row.
ONS_NAME_ALIASES = {
    "tabalbala": "TABELBALA",
    "ech chaiba": "CHAIBA",
    "ouled khoudir": "OULED KHODEIR",
    "tinzaouatine": "TIN ZAOUATINE",
    "balidat ameur": "BLIDAT AMEUR",
    "mnaguer": "M'NAGUAR",
    "mrara": "M'RARA",
    "sidi khellil": "SIDI KHELIL",
    "el mghair": "EL MEGAIER",
    "hassi gara": "HASSI EL GARA",
}

#: The reviewed files that adjust the normalized catalogue after the upstream
#: sources are parsed. They live beside this tool, and their digests are
#: recorded in the manifest's ``sources`` list.
REVIEWED_CORRECTIONS_PATH = Path(__file__).with_name("catalogue_corrections_2026.json")
REVIEWED_PLACE_NAMES_PATH = Path(__file__).with_name("place_names_2026.json")
#: Reviewed French and Arabic names for the GeoNames countries, kept apart from
#: the launch countries' file so each stays readable on its own.
NEW_COUNTRY_NAMES_PATH = Path(__file__).with_name("new_country_names_2026.json")

#: The review file's alternate names carry this source, and its source ids
#: name the place and language directly (``<source>:<id>:<lang>`` for a
#: place, ``airport:<iata>:<lang>`` for an airport).
REVIEWED_NAME_SOURCE = "shiptrip-place-names-review"

SPAIN_AUTONOMOUS_COMMUNITIES = {
    "AN": ("01", "Andalucía"),
    "AR": ("02", "Aragón"),
    "AS": ("03", "Principado de Asturias"),
    "IB": ("04", "Illes Balears"),
    "CN": ("05", "Canarias"),
    "CB": ("06", "Cantabria"),
    "CL": ("07", "Castilla y León"),
    "CM": ("08", "Castilla-La Mancha"),
    "CT": ("09", "Cataluña"),
    "VC": ("10", "Comunitat Valenciana"),
    "EX": ("11", "Extremadura"),
    "GA": ("12", "Galicia"),
    "MD": ("13", "Comunidad de Madrid"),
    "MC": ("14", "Región de Murcia"),
    "NC": ("15", "Comunidad Foral de Navarra"),
    "PV": ("16", "País Vasco"),
    "RI": ("17", "La Rioja"),
    "CE": ("18", "Ceuta"),
    "ML": ("19", "Melilla"),
}
SPAIN_PROVINCE_COMMUNITY = {
    "01": "PV",
    "02": "CM",
    "03": "VC",
    "04": "AN",
    "05": "CL",
    "06": "EX",
    "07": "IB",
    "08": "CT",
    "09": "CL",
    "10": "EX",
    "11": "AN",
    "12": "VC",
    "13": "CM",
    "14": "AN",
    "15": "GA",
    "16": "PV",
    "17": "CT",
    "18": "AN",
    "19": "CM",
    "20": "PV",
    "21": "AN",
    "22": "AR",
    "23": "AN",
    "24": "CL",
    "25": "CT",
    "26": "RI",
    "27": "GA",
    "28": "MD",
    "29": "AN",
    "30": "MC",
    "31": "NC",
    "32": "GA",
    "33": "AS",
    "34": "CL",
    "35": "CN",
    "36": "GA",
    "37": "CL",
    "38": "CN",
    "39": "CB",
    "40": "CL",
    "41": "AN",
    "42": "CL",
    "43": "CT",
    "44": "AR",
    "45": "CM",
    "46": "VC",
    "47": "CL",
    "48": "PV",
    "49": "CL",
    "50": "AR",
    "51": "CE",
    "52": "ML",
}
FRANCE_ISO_REGION_TO_INSEE = {
    "ARA": "84",
    "BFC": "27",
    "BRE": "53",
    "CVL": "24",
    "COR": "94",
    "GES": "44",
    "HDF": "32",
    "IDF": "11",
    "NOR": "28",
    "NAQ": "75",
    "OCC": "76",
    "PDL": "52",
    "PAC": "93",
}
GERMANY_ISO_STATE_TO_DESTATIS = {
    "SH": "01",
    "HH": "02",
    "NI": "03",
    "HB": "04",
    "NW": "05",
    "HE": "06",
    "RP": "07",
    "BW": "08",
    "BY": "09",
    "SL": "10",
    "BE": "11",
    "BR": "12",
    "MV": "13",
    "SN": "14",
    "ST": "15",
    "TH": "16",
}


def _name_key(value: str) -> str:
    text = unicodedata.normalize("NFKD", value).casefold()
    text = "".join(char for char in text if unicodedata.category(char) != "Mn")
    text = re.sub(r"[^a-z0-9]+", " ", text)
    return " ".join(text.split())


#: Copied from `apps/locations/geography.py: normalize_search_name`, because
#: this tool runs without Django. It must stay identical: a reviewed name is
#: skipped when the server's search index would already carry it, so the two
#: normalizations cannot drift. (`_name_key` above is not that function — it
#: drops Arabic letters entirely and must never compare Arabic names.)
_SEARCH_PUNCTUATION = re.compile(
    r"['`´‘’‛“”–—−_-]+"
)
_SEARCH_WHITESPACE = re.compile(r"\s+")


def normalize_search_name(value: str) -> str:
    text = unicodedata.normalize("NFKD", str(value or "")).casefold()
    text = "".join(char for char in text if unicodedata.category(char) != "Mn")
    text = _SEARCH_PUNCTUATION.sub(" ", text)
    text = "".join(
        " " if unicodedata.category(char).startswith("P") else char for char in text
    )
    return _SEARCH_WHITESPACE.sub(" ", text).strip()


#: Arabic tatweel and invisible direction/zero-width marks the Algerian
#: supplement leaves inside names; none of them is part of the name.
_ARABIC_REMOVALS = str.maketrans(
    {
        "ـ": None,  # tatweel
        "‎": None,  # left-to-right mark
        "‏": None,  # right-to-left mark
        "؜": None,  # Arabic letter mark
        "​": None,  # zero-width space
        "ڨ": "ق",  # Qaf with three dots -> ق
    }
)


def clean_arabic_name(value: str) -> str:
    text = unicodedata.normalize("NFKC", str(value)).translate(_ARABIC_REMOVALS)
    return _SEARCH_WHITESPACE.sub(" ", text).strip()


def _pdf_reader(path: Path):
    try:
        from pypdf import PdfReader
    except ImportError as exc:  # pragma: no cover - operator environment guard
        raise RuntimeError(
            "PDF source parsing requires: pip install -r tools/geography/requirements.txt"
        ) from exc
    return PdfReader(path)


def _parse_joradp_assignments(path: Path) -> dict[int, list[str]]:
    """Extract all Law 26-06 mother/new-wilaya commune assignments."""

    text = "\n".join((page.extract_text() or "") for page in _pdf_reader(path).pages)
    assignments: dict[int, list[str]] = {}
    for article, wilaya_code in JORADP_ARTICLE_WILAYAS.items():
        if article.startswith("52 bis "):
            article_pattern = rf"52\s*\.?\s*[Bb]is\s+{article.rsplit(' ', 1)[1]}"
        else:
            article_pattern = re.escape(article)
        start_match = re.search(
            rf"«\s*Art\.\s*{article_pattern}\.\s*—\s*Les\s+.+?\((\d+)\)\s+communes\s+suivantes",
            text,
            flags=re.DOTALL,
        )
        if start_match is None:
            raise ValueError(f"JORADP Law 26-06 article {article} was not found")
        next_article = text.find("« Art.", start_match.end())
        block = text[start_match.end() : next_article if next_article >= 0 else None]
        names = [
            match.group(1).strip()
            for match in re.finditer(
                r"(?m)^\s*\d+\.\s+(.+?)(?:\s*;\s*$|\.\s*»\.\s*$)",
                block,
            )
        ]
        expected_count = int(start_match.group(1))
        if len(names) != expected_count:
            raise ValueError(
                f"JORADP article {article} contains {expected_count} communes, "
                f"but {len(names)} were extracted"
            )
        assignments[wilaya_code] = names
    return assignments


def _parse_ons_communes(path: Path) -> dict[str, dict[str, str]]:
    """Extract the 2021 official ONS CGN W/C identities from its PDF."""

    communes: dict[str, dict[str, str]] = {}
    for page in _pdf_reader(path).pages[3:]:
        for line in (page.extract_text() or "").splitlines():
            match = re.match(
                r"^\s*(.+?)\s+(\d{2})\s+(\d{2})(?:\s+.*)?$",
                line.strip(),
            )
            if match is None or "Commune" in match.group(1) or "Code" in match.group(1):
                continue
            official_id = f"{match.group(2)}{match.group(3)}"
            if official_id in communes:
                raise ValueError(f"Duplicate ONS CGN commune code {official_id}")
            communes[official_id] = {
                "name": match.group(1).strip(),
                "wilaya_code": match.group(2),
                "commune_code": match.group(3),
            }
    if len(communes) != 1541:
        raise ValueError(
            f"ONS CGN 2021 must contain 1541 commune codes; found {len(communes)}"
        )
    return communes


def _download(url: str, target: Path) -> None:
    host = urlparse(url).hostname
    if host not in ALLOWED_HOSTS:
        raise ValueError(f"Refusing non-allow-listed source host: {host}")
    request = urllib.request.Request(
        url, headers={"User-Agent": "ShipTrip-geography-import/1"}
    )
    with urllib.request.urlopen(request, timeout=300) as response:  # noqa: S310 - allow-list above
        target.write_bytes(response.read())


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _extract_zip(archive: zipfile.ZipFile, target: Path) -> None:
    """Extract a reviewed source archive without permitting path traversal."""

    target = target.resolve()
    members = archive.infolist()
    if sum(member.file_size for member in members) > 500_000_000:
        raise ValueError("Refusing geography archive larger than 500 MB unpacked")
    for member in members:
        destination = (target / member.filename).resolve()
        if destination != target and target not in destination.parents:
            raise ValueError(f"Refusing unsafe archive member: {member.filename}")
        archive.extract(member, target)


def _xlsx_shared_strings(archive: zipfile.ZipFile) -> list[str]:
    try:
        root = ET.fromstring(archive.read("xl/sharedStrings.xml"))
    except KeyError:
        return []
    return [
        "".join(node.text or "" for node in item.iter(f"{{{XML_NS['m']}}}t"))
        for item in root.findall("m:si", XML_NS)
    ]


def _xlsx_rows(
    archive: zipfile.ZipFile, filename: str, shared: list[str]
) -> Iterable[list[str]]:
    root = ET.fromstring(archive.read(filename))
    for row in root.findall(".//m:row", XML_NS):
        values: dict[int, str] = {}
        for cell in row.findall("m:c", XML_NS):
            ref = cell.attrib.get("r", "")
            match = re.match(r"([A-Z]+)", ref)
            if not match:
                continue
            column = 0
            for char in match.group(1):
                column = column * 26 + ord(char) - ord("A") + 1
            raw = cell.find("m:v", XML_NS)
            if raw is None:
                inline = cell.find("m:is", XML_NS)
                value = (
                    ""
                    if inline is None
                    else "".join(
                        node.text or "" for node in inline.iter(f"{{{XML_NS['m']}}}t")
                    )
                )
            elif cell.attrib.get("t") == "s":
                value = shared[int(raw.text)]
            else:
                value = raw.text or ""
            values[column] = value
        if values:
            yield [values.get(index, "") for index in range(1, max(values) + 1)]


def _country(
    code: str, name: str, source: str, source_id: str, version: str
) -> dict[str, Any]:
    return {
        "code": code,
        "name": name,
        "source": source,
        "source_id": source_id,
        "source_version": version,
        "active": True,
    }


def _place(
    *,
    source: str,
    source_id: str,
    version: str,
    country: str,
    place_type: str,
    name: str,
    parent_source_id: str | None = None,
    parent_source: str | None = None,
    admin_level: str = "",
    latitude: Any = None,
    longitude: Any = None,
    **extra: Any,
) -> dict[str, Any]:
    row: dict[str, Any] = {
        "source": source,
        "source_id": str(source_id),
        "source_version": version,
        "country_code": country,
        "place_type": place_type,
        "name": name,
        "admin_level": admin_level,
        "active": True,
    }
    if parent_source_id is not None:
        row["parent_source_id"] = str(parent_source_id)
        row["parent_source"] = parent_source or source
    if latitude not in (None, "") and longitude not in (None, ""):
        row["latitude"] = latitude
        row["longitude"] = longitude
    row.update(extra)
    return row


def parse_france(path: Path, manifest: dict[str, Any]) -> None:
    version = "INSEE-COG-2026"
    source_dir = path.with_suffix("")
    if not source_dir.exists():
        source_dir.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(path) as archive:
            _extract_zip(archive, source_dir)
    commune_file = source_dir / "v_commune_2026.csv"
    region_file = source_dir / "v_region_2026.csv"
    department_file = source_dir / "v_departement_2026.csv"
    countries = manifest["countries"]
    countries.append(_country("FR", "France", "insee-country", "FR", version))
    regions: dict[str, dict[str, Any]] = {}
    with region_file.open(encoding="utf-8", newline="") as handle:
        for row in csv.DictReader(handle):
            code = row["REG"]
            name = row.get("LIBELLE") or row.get("NCCENR") or row["NCC"]
            regions[code] = _place(
                source="insee-cog-region",
                source_id=code,
                version=version,
                country="FR",
                place_type="admin_region",
                name=name,
                admin_level="region",
            )
    manifest["places"].extend(regions.values())
    departments: dict[str, dict[str, Any]] = {}
    with department_file.open(encoding="utf-8", newline="") as handle:
        for row in csv.DictReader(handle):
            code = row["DEP"]
            name = row.get("LIBELLE") or row.get("NCCENR") or row["NCC"]
            departments[code] = _place(
                source="insee-cog-department",
                source_id=code,
                version=version,
                country="FR",
                place_type="admin_region",
                name=name,
                parent_source_id=row["REG"],
                parent_source="insee-cog-region",
                admin_level="department",
            )
    manifest["places"].extend(departments.values())
    with commune_file.open(encoding="utf-8", newline="") as handle:
        for row in csv.DictReader(handle):
            if row.get("TYPECOM") != "COM":
                continue
            name = row.get("LIBELLE") or row.get("NCCENR") or row["NCC"]
            manifest["places"].append(
                _place(
                    source="insee-cog-commune",
                    source_id=row["COM"],
                    version=version,
                    country="FR",
                    place_type="locality",
                    name=name,
                    parent_source_id=row["DEP"],
                    parent_source="insee-cog-department",
                    admin_level="commune",
                    metadata={"official_code": row["COM"], "region_code": row["REG"]},
                )
            )
            alternate = row.get("NCCENR") or row.get("NCC")
            if alternate and alternate != name:
                manifest["alternate_names"].append(
                    {
                        "place_source": "insee-cog-commune",
                        "place_source_id": row["COM"],
                        "name": alternate,
                        "language": "fr",
                        "source": "insee-cog-commune-alt",
                        "source_id": f"{row['COM']}:fr",
                        "source_version": version,
                    }
                )


def parse_spain(path: Path, manifest: dict[str, Any]) -> None:
    version = "INE-REL-2026-01-01"
    source = "ine-municipality"
    manifest["countries"].append(_country("ES", "Spain", "ine-country", "ES", version))
    for _, (community_code, community_name) in SPAIN_AUTONOMOUS_COMMUNITIES.items():
        manifest["places"].append(
            _place(
                source="ine-autonomous-community",
                source_id=community_code,
                version=version,
                country="ES",
                place_type="admin_region",
                name=community_name,
                admin_level="autonomous_community",
            )
        )
    with zipfile.ZipFile(path) as archive:
        shared = _xlsx_shared_strings(archive)
        sheets = sorted(
            (
                name
                for name in archive.namelist()
                if name.startswith("xl/worksheets/sheet") and name.endswith(".xml")
            ),
            key=lambda value: int(re.search(r"sheet(\d+)", value).group(1)),
        )
        seen_provinces: set[str] = set()
        for sheet in sheets:
            rows = list(_xlsx_rows(archive, sheet, shared))
            province_name = rows[1][0] if len(rows) > 1 and rows[1] else "Province"
            for row in rows[3:]:
                if len(row) < 4 or not row[0] or not row[1] or not row[3]:
                    continue
                province, municipality, check_digit, name = row[:4]
                if province not in seen_provinces:
                    community_iso = SPAIN_PROVINCE_COMMUNITY.get(province)
                    if community_iso is None:
                        raise ValueError(
                            f"INE province {province} has no autonomous-community parent"
                        )
                    manifest["places"].append(
                        _place(
                            source="ine-province",
                            source_id=province,
                            version=version,
                            country="ES",
                            place_type="admin_region",
                            name=province_name,
                            parent_source_id=SPAIN_AUTONOMOUS_COMMUNITIES[
                                community_iso
                            ][0],
                            parent_source="ine-autonomous-community",
                            admin_level="province",
                        )
                    )
                    seen_provinces.add(province)
                code = f"{province}{municipality}"
                manifest["places"].append(
                    _place(
                        source=source,
                        source_id=code,
                        version=version,
                        country="ES",
                        place_type="locality",
                        name=name,
                        parent_source_id=province,
                        parent_source="ine-province",
                        admin_level="municipality",
                        metadata={"official_code": code, "check_digit": check_digit},
                    )
                )


def parse_germany(path: Path, manifest: dict[str, Any]) -> None:
    version = "DESTATIS-GV-ISYS-2026-06-30"
    source = "destatis-municipality"
    manifest["countries"].append(
        _country("DE", "Germany", "destatis-country", "DE", version)
    )
    with zipfile.ZipFile(path) as archive:
        shared = _xlsx_shared_strings(archive)
        rows = list(_xlsx_rows(archive, "xl/worksheets/sheet2.xml", shared))
        states: set[str] = set()
        districts: set[str] = set()
        state_names: dict[str, str] = {}
        district_names: dict[str, str] = {}
        for row in rows:
            if len(row) < 8:
                continue
            if row[0] == "10" and row[2]:
                state_names[row[2]] = row[7]
            elif row[0] == "40" and row[2] and row[3] and row[4]:
                district_names[f"{row[2]}{row[3]}{row[4]}"] = row[7]
        for row in rows:
            if len(row) < 8 or row[0] != "60" or row[1] == "66":
                continue
            state, rb, district, association, municipality = (row + [""] * 7)[2:7]
            name = row[7]
            if not state or not district or not municipality:
                continue
            if state not in states:
                manifest["places"].append(
                    _place(
                        source="destatis-state",
                        source_id=state,
                        version=version,
                        country="DE",
                        place_type="admin_region",
                        name=state_names.get(state, f"Land {state}"),
                        admin_level="state",
                    )
                )
                states.add(state)
            district_id = f"{state}{rb}{district}"
            if district_id not in districts:
                manifest["places"].append(
                    _place(
                        source="destatis-district",
                        source_id=district_id,
                        version=version,
                        country="DE",
                        place_type="admin_region",
                        name=district_names.get(district_id, f"District {district_id}"),
                        parent_source_id=state,
                        parent_source="destatis-state",
                        admin_level="district",
                    )
                )
                districts.add(district_id)
            ags = f"{state}{rb}{district}{municipality}"
            longitude = row[14] if len(row) > 14 else None
            latitude = row[15] if len(row) > 15 else None
            manifest["places"].append(
                _place(
                    source=source,
                    source_id=ags,
                    version=version,
                    country="DE",
                    place_type="locality",
                    name=name,
                    parent_source_id=district_id,
                    parent_source="destatis-district",
                    admin_level="municipality",
                    latitude=latitude.replace(",", ".") if latitude else None,
                    longitude=longitude.replace(",", ".") if longitude else None,
                    metadata={
                        "ags": ags,
                        "association_code": association,
                        "text_indicator": row[1],
                    },
                )
            )


def parse_algeria(
    ons_path: Path,
    joradp_path: Path,
    wilayas_path: Path,
    communes_path: Path,
    manifest: dict[str, Any],
) -> None:
    supplement_hash = hashlib.sha256(
        wilayas_path.read_bytes() + communes_path.read_bytes()
    ).hexdigest()[:12]
    version = f"ONS-CGN-2021+JORADP-26-06-2026+SUP-{supplement_hash}"
    identity_source = "algeria-wilaya"
    commune_source = "algeria-commune"
    manifest["countries"].append(
        _country("DZ", "Algeria", "algeria-country", "DZ", version)
    )
    wilayas = json.loads(wilayas_path.read_text(encoding="utf-8"))
    communes = json.loads(communes_path.read_text(encoding="utf-8"))
    if len(wilayas) != 69 or len(communes) != 1541:
        raise ValueError(
            "Algeria source must contain exactly 69 wilayas and 1541 communes"
        )

    ons_communes = _parse_ons_communes(ons_path)
    official_assignments = _parse_joradp_assignments(joradp_path)
    official_by_wilaya: dict[int, dict[str, str]] = {}
    for code, names in official_assignments.items():
        official_by_wilaya[code] = {_name_key(name): name for name in names}
        for alias, canonical in OFFICIAL_NAME_ALIASES.items():
            if canonical in names:
                official_by_wilaya[code][alias] = canonical
        source_wilaya = next(
            (row for row in wilayas if int(row["code"]) == code),
            None,
        )
        if source_wilaya is None:
            raise ValueError(f"Supplemental source is missing affected wilaya {code}")
        source_wilaya["name"] = names[0]

    ons_by_wilaya_and_name: dict[tuple[int, str], tuple[str, str]] = {}
    ons_by_name: dict[str, list[tuple[str, str]]] = {}
    for official_id, official in ons_communes.items():
        key = (int(official["wilaya_code"]), _name_key(official["name"]))
        if key in ons_by_wilaya_and_name:
            raise ValueError(f"Duplicate ONS name within wilaya: {key}")
        ons_by_wilaya_and_name[key] = (official_id, official["name"])
        ons_by_name.setdefault(key[1], []).append((official_id, official["name"]))

    for row in wilayas:
        code = f"{int(row['code']):02d}"
        manifest["places"].append(
            _place(
                source=identity_source,
                source_id=code,
                version=version,
                country="DZ",
                place_type="admin_region",
                name=row["name"],
                admin_level="wilaya",
                latitude=row.get("latitude"),
                longitude=row.get("longitude"),
                metadata={
                    "official_code": code,
                    "identity_authority": (
                        "JORADP Law 26-06" if int(code) >= 59 else "ONS CGN 2021"
                    ),
                },
            )
        )
        if row.get("name_ar"):
            manifest["alternate_names"].append(
                {
                    "place_source": identity_source,
                    "place_source_id": code,
                    "name": row["name_ar"],
                    "language": "ar",
                    "source": "algeria-coordinate-supplement-ar",
                    "source_id": f"wilaya:{code}:ar",
                    "source_version": f"algeria-supplement-{supplement_hash}",
                }
            )

    consumed_ons_ids: set[str] = set()
    for row in communes:
        wilaya_number = int(row["wilaya_code"])
        supplement_name = row["name"]
        if wilaya_number in official_by_wilaya:
            canonical_name = official_by_wilaya[wilaya_number].get(
                _name_key(row["name"])
            )
            if canonical_name is None:
                raise ValueError(
                    f"Commune {row['name']!r} is not in JORADP Law 26-06 "
                    f"wilaya {wilaya_number:02d}"
                )
            row["name"] = canonical_name

        if 49 <= wilaya_number <= 58:
            lookup_name = ONS_NAME_ALIASES.get(
                _name_key(supplement_name), supplement_name
            )
            ons_match = ons_by_wilaya_and_name.get(
                (wilaya_number, _name_key(lookup_name))
            )
            if ons_match is None:
                raise ValueError(
                    f"Supplement commune {row['name']!r} cannot be reconciled "
                    f"to ONS CGN wilaya {wilaya_number:02d}"
                )
            official_id, ons_name = ons_match
            official = ons_communes[official_id]
        else:
            ons_wilaya = NEW_WILAYA_MOTHER.get(wilaya_number, wilaya_number)
            commune_number = int(str(row["post_code"])[-3:])
            official_id = f"{ons_wilaya:02d}{commune_number:02d}"
            official = ons_communes.get(official_id)
            if official is None:
                lookup_name = ONS_NAME_ALIASES.get(
                    _name_key(supplement_name), supplement_name
                )
                matches = ons_by_name.get(_name_key(lookup_name), [])
                if len(matches) != 1:
                    raise ValueError(
                        f"Supplement commune {supplement_name!r} cannot be "
                        f"reconciled to ONS CGN code {official_id}"
                    )
                official_id, ons_name = matches[0]
                official = ons_communes[official_id]
            else:
                ons_name = official["name"]
        if official_id in consumed_ons_ids:
            raise ValueError(f"ONS CGN commune code {official_id} was mapped twice")
        consumed_ons_ids.add(official_id)

        current_wilaya_number = (
            wilaya_number
            if wilaya_number in official_assignments
            else int(official["wilaya_code"])
        )
        wilaya = f"{current_wilaya_number:02d}"

        manifest["places"].append(
            _place(
                source=commune_source,
                source_id=official_id,
                version=version,
                country="DZ",
                place_type="locality",
                name=row["name"],
                parent_source_id=wilaya,
                parent_source=identity_source,
                admin_level="commune",
                latitude=row.get("latitude"),
                longitude=row.get("longitude"),
                metadata={
                    "official_cgn_2021_code": official_id,
                    "official_cgn_2021_name": ons_name,
                    "identity_authority": "ONS Code géographique national 2021",
                    "hierarchy_authority": "JORADP Law 26-06",
                    "supplement_id": row["id"],
                    "supplement_postal_code": row.get("post_code"),
                    "daira": row.get("daira"),
                },
            )
        )
        if row.get("name_ar"):
            manifest["alternate_names"].append(
                {
                    "place_source": commune_source,
                    "place_source_id": official_id,
                    "name": row["name_ar"],
                    "language": "ar",
                    "source": "algeria-coordinate-supplement-ar",
                    "source_id": f"commune:{official_id}:ar",
                    "source_version": f"algeria-supplement-{supplement_hash}",
                }
            )

    if consumed_ons_ids != set(ons_communes):
        missing = sorted(set(ons_communes) - consumed_ons_ids)
        raise ValueError(
            f"Algeria reconciliation did not consume every ONS CGN identity: {missing[:5]}"
        )

    for wilaya_number, official_names in official_assignments.items():
        imported = {
            row["name"]
            for row in manifest["places"]
            if row["source"] == commune_source
            and row.get("parent_source_id") == f"{wilaya_number:02d}"
        }
        expected = set(official_names)
        if imported != expected:
            raise ValueError(
                f"JORADP commune assignment mismatch for wilaya {wilaya_number}"
            )


def parse_airports(path: Path, manifest: dict[str, Any]) -> None:
    version = f"OurAirports-{date.today().isoformat()}-{_sha256(path)[:12]}"
    included = {"DZ", "FR", "ES", "DE"}
    excluded = {"closed", "heliport", "seaplane_base", "balloonport", "gliderport"}
    with path.open(encoding="utf-8", newline="") as handle:
        for row in csv.DictReader(handle):
            if row.get("iso_country") not in included or row.get("type") in excluded:
                continue
            airport_type = row.get("type") or ""
            scheduled = row.get("scheduled_service") == "yes"
            if airport_type not in {"large_airport", "medium_airport", "small_airport"}:
                continue
            # The source has no reliable civil/military or private/public
            # flag. Scheduled service is the conservative passenger-use gate;
            # it excludes unscheduled military and private fields regardless
            # of nominal size.
            if not scheduled:
                continue
            iso_region = row.get("iso_region") or ""
            region_code = iso_region.partition("-")[2]
            if row["iso_country"] == "DZ":
                parent_source = "algeria-wilaya"
                parent_source_id = region_code
            elif row["iso_country"] == "FR":
                parent_source = "insee-cog-region"
                parent_source_id = FRANCE_ISO_REGION_TO_INSEE.get(region_code)
            elif row["iso_country"] == "ES":
                parent_source = "ine-autonomous-community"
                community = SPAIN_AUTONOMOUS_COMMUNITIES.get(region_code)
                parent_source_id = community[0] if community else None
            else:
                parent_source = "destatis-state"
                parent_source_id = GERMANY_ISO_STATE_TO_DESTATIS.get(region_code)
            if not parent_source_id:
                raise ValueError(
                    f"Airport {row['id']} has no reviewed canonical admin "
                    f"crosswalk for {iso_region}"
                )
            ident = row["id"]
            iata = (row.get("iata_code") or "").upper()
            icao = (row.get("icao_code") or row.get("gps_code") or "").upper()
            manifest["places"].append(
                _place(
                    source="ourairports",
                    source_id=ident,
                    version=version,
                    country=row["iso_country"],
                    place_type="airport",
                    name=row["name"],
                    parent_source_id=parent_source_id,
                    parent_source=parent_source,
                    admin_level="airport",
                    latitude=row.get("latitude_deg"),
                    longitude=row.get("longitude_deg"),
                    iata_code=iata,
                    icao_code=icao,
                    airport_type=airport_type,
                    passenger_use=True,
                    legacy_city=row.get("municipality") or "",
                    metadata={
                        "scheduled_service": scheduled,
                        "iso_region": iso_region,
                        "municipality_hint": row.get("municipality") or "",
                        "mapping_policy": "explicit-maintained-mapping-required",
                    },
                )
            )


def load_airport_mappings(path: Path, manifest: dict[str, Any]) -> None:
    rows = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(rows, list) or any(not isinstance(row, dict) for row in rows):
        raise ValueError("Airport mapping file must contain a JSON list of objects")
    manifest["airport_mappings"].extend(rows)


# Source-context exceptions reviewed for commercial served-city semantics or
# municipality names that cannot be reconciled by a lossless catalogue-name
# prefix.  The key is the stable OurAirports row id; values are the stable
# catalogue source/id pair.  Keeping this table in source control makes every
# exception inspectable and repeatable rather than guessing from display text.
AIRPORT_LOCALITY_OVERRIDES: dict[str, tuple[str, str]] = {
    # Algeria (source municipality labels and accented spellings)
    "2056": ("algeria-commune", "1101"),  # Tamanghasset
    "2057": ("algeria-commune", "1801"),  # Jijel
    "2058": ("algeria-commune", "4502"),  # Mechria
    "2062": ("algeria-commune", "1201"),  # Tebessa
    "2070": ("algeria-commune", "1301"),  # Tlemcen
    "2071": ("algeria-commune", "3101"),  # Oran
    "2077": ("algeria-commune", "5801"),  # El Meniaa
    "2078": ("algeria-commune", "4701"),  # Ghardaia
    "2083": ("algeria-commune", "3901"),  # El Oued
    # Germany (airport municipality is not always the commercial city)
    "301881": ("destatis-municipality", "11000000"),  # Berlin
    "2210": ("destatis-municipality", "14612000"),  # Dresden
    "2211": ("destatis-municipality", "16051000"),  # Erfurt
    "2214": ("destatis-municipality", "02000000"),  # Hamburg
    "2213": ("destatis-municipality", "05515000"),  # Münster
    "2216": ("destatis-municipality", "05315000"),  # Köln
    "2217": ("destatis-municipality", "05111000"),  # Düsseldorf
    "2219": ("destatis-municipality", "09564000"),  # Nürnberg
    "2220": ("destatis-municipality", "14713000"),  # Leipzig
    "2221": ("destatis-municipality", "10041100"),  # Saarbrücken
    "2222": ("destatis-municipality", "08111000"),  # Stuttgart
    "2224": ("destatis-municipality", "03241001"),  # Hannover
    "2225": ("destatis-municipality", "04011000"),  # Bremen
    "2227": ("destatis-municipality", "07140082"),  # Lautzenhausen, not Frankfurt
    "2228": ("destatis-municipality", "08222000"),  # Mannheim
    "2236": ("destatis-municipality", "01003000"),  # Lübeck
    "2244": ("destatis-municipality", "05774032"),  # Paderborn
    "2247": ("destatis-municipality", "05913000"),  # Dortmund
    "2256": ("destatis-municipality", "08435016"),  # Friedrichshafen
    "2270": ("destatis-municipality", "08212000"),  # Karlsruhe
    "2285": ("destatis-municipality", "06611000"),  # Kassel
    "2288": ("destatis-municipality", "03402000"),  # Emden
    "28751": ("destatis-municipality", "03455021"),  # Wangerooge
    "28614": ("destatis-municipality", "03452013"),  # Juist
    "28668": ("destatis-municipality", "03452019"),  # Norden, not Norddeich
    "2291": ("destatis-municipality", "03457002"),  # Borkum
    "2292": ("destatis-municipality", "03452020"),  # Norderney
    "28588": ("destatis-municipality", "03455020"),  # Wangerland
    "2739": ("destatis-municipality", "13003000"),  # Rostock
    # Spain (island/airport and commercial city nomenclature)
    "3077": ("ine-municipality", "35017"),  # Puerto del Rosario
    "3078": ("ine-municipality", "38036"),  # San Sebastián de la Gomera
    "3079": ("ine-municipality", "38048"),  # Valverde
    "3080": ("ine-municipality", "38037"),  # Santa Cruz de la Palma
    "3081": ("ine-municipality", "35016"),  # Palmas de Gran Canaria, Las
    "3082": ("ine-municipality", "35004"),  # Arrecife
    "3083": ("ine-municipality", "38017"),  # Granadilla de Abona
    "3084": ("ine-municipality", "38023"),  # San Cristóbal de La Laguna
    "3997": ("ine-municipality", "03014"),  # Alacant/Alicante
    "3999": ("ine-municipality", "33044"),  # Oviedo
    "300859": ("ine-municipality", "12040"),  # Castellón de la Plana
    "4007": ("ine-municipality", "15030"),  # A Coruña
    "4011": ("ine-municipality", "18087"),  # Granada
    "4013": ("ine-municipality", "07026"),  # Eivissa
    "4018": ("ine-municipality", "24089"),  # León
    "4020": ("ine-municipality", "29067"),  # Málaga
    "4021": ("ine-municipality", "07032"),  # Maó
    "308134": ("ine-municipality", "30030"),  # Murcia
    "4035": ("ine-municipality", "07040"),  # Palma
    "4037": ("ine-municipality", "20069"),  # Donostia/San Sebastián
    "4025": ("ine-municipality", "31201"),  # Pamplona/Iruña
    "4039": ("ine-municipality", "25203"),  # Seu d'Urgell, La
    "4042": ("ine-municipality", "46250"),  # València
    "4045": ("ine-municipality", "01059"),  # Vitoria-Gasteiz
    "4049": ("ine-municipality", "41091"),  # Sevilla
    # France (commercial served city overrides and ambiguous names)
    "4060": ("insee-cog-commune", "33063"),  # Bordeaux
    "4064": ("insee-cog-commune", "17300"),  # La Rochelle
    "4065": ("insee-cog-commune", "86194"),  # Poitiers
    "4067": ("insee-cog-commune", "87085"),  # Limoges
    "4070": ("insee-cog-commune", "31555"),  # Toulouse
    "4071": ("insee-cog-commune", "64445"),  # Pau
    "4073": ("insee-cog-commune", "65440"),  # Tarbes
    "4082": ("insee-cog-commune", "81065"),  # Castres
    "4086": ("insee-cog-commune", "12202"),  # Rodez
    "28820": ("insee-cog-commune", "29155"),  # Quimper
    "4111": ("insee-cog-commune", "43157"),  # Le Puy-en-Velay
    "4120": ("insee-cog-commune", "57463"),  # Metz
    "4137": ("insee-cog-commune", "69123"),  # Lyon
    "4155": ("insee-cog-commune", "13055"),  # Marseille
    "4156": ("insee-cog-commune", "06088"),  # Nice
    "4158": ("insee-cog-commune", "66136"),  # Perpignan
    "4161": ("insee-cog-commune", "34172"),  # Montpellier
    "4163": ("insee-cog-commune", "84007"),  # Avignon
    "4169": ("insee-cog-commune", "60057"),  # Beauvais
    "4179": ("insee-cog-commune", "37261"),  # Tours
    "4202": ("insee-cog-commune", "59350"),  # Lille
    "4206": ("insee-cog-commune", "29019"),  # Brest
    "4218": ("insee-cog-commune", "35238"),  # Rennes
    "4221": ("insee-cog-commune", "44109"),  # Nantes
    "4226": ("insee-cog-commune", "68224"),  # Mulhouse
    "29001": ("insee-cog-commune", "19031"),  # Brive-la-Gaillarde
    "4241": ("insee-cog-commune", "83137"),  # Toulon
    "4242": ("insee-cog-commune", "30189"),  # Nîmes
}


def derive_airport_mappings(manifest: dict[str, Any]) -> None:
    """Complete one deterministic primary served mapping per active airport."""

    places = manifest["places"]
    localities = [row for row in places if row["place_type"] == "locality"]
    airports = [row for row in places if row["place_type"] == "airport"]
    by_key = {(row["source"], row["source_id"]): row for row in localities}
    covered = {
        (
            row.get("airport_source", row.get("source")),
            str(row.get("airport_source_id", "")),
        )
        for row in manifest["airport_mappings"]
        if row.get("relationship_type", "served") == "served" and row.get("is_primary")
    }
    for airport in airports:
        airport_key = (airport["source"], airport["source_id"])
        if airport_key in covered:
            continue
        override = AIRPORT_LOCALITY_OVERRIDES.get(airport["source_id"])
        metadata = airport.get("metadata", {})
        if metadata.get("served_locality_source_id"):
            # A GeoNames-country airport: its served town was decided, with
            # its basis, when the airport row was built.
            locality = by_key.get(
                (metadata["served_locality_source"], metadata["served_locality_source_id"])
            )
            if locality is None:
                raise ValueError(
                    f"Airport served town is missing: {airport['source_id']}"
                )
            method = metadata["served_basis"]
        elif override is not None:
            locality = by_key.get(override)
            if locality is None:
                raise ValueError(
                    f"Airport override points to missing locality: {airport['source_id']}"
                )
            method = "reviewed_source_context_override"
        else:
            hint = _name_key(
                str(airport.get("metadata", {}).get("municipality_hint") or "")
            )
            candidates = [
                row
                for row in localities
                if row["country_code"] == airport["country_code"]
                and (
                    _name_key(row["name"]) == hint
                    or _name_key(row["name"]).startswith(f"{hint} ")
                )
            ]
            if len(candidates) != 1:
                raise ValueError(
                    f"Airport {airport['source_id']} has no deterministic served locality; "
                    "add an explicit AIRPORT_LOCALITY_OVERRIDES entry."
                )
            locality = candidates[0]
            method = "reviewed_source_municipality_context"
        manifest["airport_mappings"].append(
            {
                "airport_source": airport["source"],
                "airport_source_id": airport["source_id"],
                "locality_source": locality["source"],
                "locality_source_id": locality["source_id"],
                "relationship_type": "served",
                "is_primary": True,
                "source": "shiptrip-airport-locality-review",
                "source_id": f"ourairports:{airport['source_id']}:served-derived",
                "source_version": YEAR,
                "metadata": {
                    "review_basis": method,
                    "municipality_hint": airport.get("metadata", {}).get(
                        "municipality_hint", ""
                    ),
                },
            }
        )


def add_reviewed_served_locality_aliases(manifest: dict[str, Any]) -> None:
    """Project explicitly reviewed mapping aliases onto canonical localities.

    This is deliberately opt-in data on a reviewed airport mapping.  Parsing an
    airport display name or blindly treating every municipality hint as a city
    alias would recreate the ambiguity the mapping catalogue exists to remove.
    """

    places = {
        (row["source"], str(row["source_id"])): row for row in manifest["places"]
    }
    existing_source_ids = {
        (row.get("source"), row.get("source_id"))
        for row in manifest["alternate_names"]
    }
    existing_aliases = {
        (
            row.get("place_source", row.get("source")),
            str(row.get("place_source_id", "")),
            str(row.get("language") or "und").casefold(),
            _name_key(str(row.get("name") or "")),
        )
        for row in manifest["alternate_names"]
    }
    for mapping in manifest["airport_mappings"]:
        aliases = mapping.get("served_locality_aliases", [])
        if not isinstance(aliases, list) or any(
            not isinstance(alias, dict) for alias in aliases
        ):
            raise ValueError("served_locality_aliases must be a list of objects")
        if aliases and mapping.get("relationship_type", "served") != "served":
            raise ValueError("Only served airport mappings may define locality aliases")
        locality_key = (
            mapping.get("locality_source", mapping.get("source")),
            str(mapping.get("locality_source_id", "")),
        )
        locality = places.get(locality_key)
        if aliases and (locality is None or locality["place_type"] != "locality"):
            raise ValueError("A served locality alias requires a valid locality mapping")
        for index, alias in enumerate(aliases):
            name = str(alias.get("name") or "").strip()
            language = str(alias.get("language") or "und").casefold().strip()
            if not name or not _name_key(name):
                raise ValueError("A served locality alias requires a searchable name")
            source = mapping.get("source", "shiptrip-airport-locality-review")
            source_id = f"{mapping.get('source_id', '')}:locality-alias:{index}"
            source_key = (source, source_id)
            if source_key in existing_source_ids:
                raise ValueError(f"Duplicate reviewed locality alias source {source_key}")
            alias_key = (*locality_key, language, _name_key(name))
            if alias_key in existing_aliases:
                raise ValueError(f"Duplicate reviewed locality alias {alias_key}")
            existing_source_ids.add(source_key)
            existing_aliases.add(alias_key)
            manifest["alternate_names"].append(
                {
                    "place_source": locality["source"],
                    "place_source_id": locality["source_id"],
                    "name": name,
                    "language": language,
                    "source": source,
                    "source_id": source_id,
                    "source_version": mapping.get("source_version", YEAR),
                    "metadata": {
                        "review_basis": str(alias.get("review_basis") or ""),
                        "airport_mapping_source_id": mapping.get("source_id", ""),
                    },
                }
            )


def _reviewed_row_key(row: dict[str, Any]) -> tuple[str, str]:
    return str(row["source"]), str(row["source_id"])


def _reviewed_place(
    place_by_key: dict[tuple[str, str], dict[str, Any]], row: dict[str, Any]
) -> dict[str, Any]:
    place = place_by_key.get(_reviewed_row_key(row))
    if place is None:
        raise ValueError(
            f"Reviewed data names an unknown place: "
            f"{row['source']}:{row['source_id']}"
        )
    return place


def _set_reviewed_arabic_name(
    alternate_by_source_id: dict[tuple[str, str], dict[str, Any]],
    *,
    commune_source_id: str,
    name: str,
    correction: dict[str, Any],
) -> None:
    key = (
        "algeria-coordinate-supplement-ar",
        f"commune:{commune_source_id}:ar",
    )
    alternate = alternate_by_source_id.get(key)
    if alternate is None:
        raise ValueError(
            f"Reviewed correction for {correction['source']}:"
            f"{correction['source_id']} has no Arabic alternate name to replace"
        )
    alternate["name"] = name


def apply_reviewed_place_data(
    manifest: dict[str, Any],
    corrections_path: Path,
    names_path: Path,
    extra_names_paths: tuple[Path, ...] = (),
) -> None:
    """Apply the two reviewed files and project searchable display names.

    ``catalogue_corrections_2026.json`` fixes identity-adjacent catalogue errors
    (a swapped commune pair, town points hundreds of kilometres off, airports
    under the wrong wilaya). Each row names its record by stable source
    identity and states the name it must carry, so a row can never land on the
    wrong record; a row whose record already carries the corrected values is a
    no-op, which makes a second application change nothing.

    ``place_names_2026.json`` carries reviewed English, French and Arabic
    names. They become ``display_names`` on the place (the read-time
    projection) and source-backed alternate names (the search index). Nothing
    here invents a translation: a row is present only where a reviewer checked
    the name. ``extra_names_paths`` are further files in the same format
    (``new_country_names_2026.json``); a place or airport may be named by one
    file only.
    """

    corrections = json.loads(Path(corrections_path).read_text(encoding="utf-8"))
    reviewed = json.loads(Path(names_path).read_text(encoding="utf-8"))
    for extra_path in extra_names_paths:
        extra = json.loads(Path(extra_path).read_text(encoding="utf-8"))
        named = {_reviewed_row_key(row) for row in reviewed.get("places", [])}
        named_airports = {row["iata"].upper() for row in reviewed.get("airports", [])}
        for row in extra.get("places", []):
            if _reviewed_row_key(row) in named:
                raise ValueError(
                    f"{Path(extra_path).name} names {row['source']}:{row['source_id']} "
                    "a second time"
                )
        for row in extra.get("airports", []):
            if row["iata"].upper() in named_airports:
                raise ValueError(
                    f"{Path(extra_path).name} names airport {row['iata']} a second time"
                )
        reviewed = {
            "places": [*reviewed.get("places", []), *extra.get("places", [])],
            "airports": [*reviewed.get("airports", []), *extra.get("airports", [])],
        }
    places = manifest["places"]
    place_by_key = {(row["source"], str(row["source_id"])): row for row in places}
    alternate_by_source_id = {
        (row.get("source"), row.get("source_id")): row
        for row in manifest["alternate_names"]
    }

    for row in corrections.get("commune_records", []):
        place = _reviewed_place(place_by_key, row)
        corrected_name = row.get("name", place["name"])
        if place["name"] not in {row["expect_name"], corrected_name}:
            raise ValueError(
                f"Reviewed correction for {row['source']}:{row['source_id']} "
                f"expects {row['expect_name']!r}, found {place['name']!r}"
            )
        place["name"] = corrected_name
        if "parent_source_id" in row:
            place["parent_source"] = row.get(
                "parent_source", place.get("parent_source")
            )
            place["parent_source_id"] = str(row["parent_source_id"])
        for key in ("latitude", "longitude"):
            if key in row:
                place[key] = row[key]
        if isinstance(row.get("metadata"), dict):
            place.setdefault("metadata", {}).update(row["metadata"])
        if row.get("ar"):
            _set_reviewed_arabic_name(
                alternate_by_source_id,
                commune_source_id=str(row["source_id"]),
                name=row["ar"],
                correction=row,
            )

    for row in corrections.get("commune_points", []):
        place = _reviewed_place(place_by_key, row)
        if place["name"] != row["expect_name"]:
            raise ValueError(
                f"Reviewed point correction for {row['source']}:{row['source_id']} "
                f"expects {row['expect_name']!r}, found {place['name']!r}"
            )
        place["latitude"] = row["latitude"]
        place["longitude"] = row["longitude"]
        if row.get("ar"):
            _set_reviewed_arabic_name(
                alternate_by_source_id,
                commune_source_id=str(row["source_id"]),
                name=row["ar"],
                correction=row,
            )

    airports_by_iata: dict[str, list[dict[str, Any]]] = {}
    for place in places:
        if place["place_type"] == "airport" and place.get("iata_code"):
            airports_by_iata.setdefault(place["iata_code"], []).append(place)
    for row in corrections.get("airport_parents", []):
        matches = airports_by_iata.get(row["iata"], [])
        if len(matches) != 1:
            raise ValueError(
                f"Reviewed airport correction for {row['iata']} found "
                f"{len(matches)} airports"
            )
        matches[0]["parent_source"] = row["parent_source"]
        matches[0]["parent_source_id"] = str(row["parent_source_id"])

    for row in manifest["alternate_names"]:
        if str(row.get("language") or "").casefold() == "ar":
            cleaned = clean_arabic_name(row["name"])
            if not cleaned:
                raise ValueError(
                    f"Arabic alternate name {row['source']}:{row['source_id']} "
                    "is empty after cleaning"
                )
            row["name"] = cleaned

    reviewed_places = {_reviewed_row_key(row): row for row in reviewed.get("places", [])}
    reviewed_airports = {
        row["iata"].upper(): row for row in reviewed.get("airports", [])
    }
    for key, row in reviewed_places.items():
        place = place_by_key.get(key)
        if place is None:
            raise ValueError(f"Reviewed name names an unknown place: {key[0]}:{key[1]}")
        if place["name"] != row["official"]:
            raise ValueError(
                f"Reviewed name for {key[0]}:{key[1]} expects "
                f"{row['official']!r}, found {place['name']!r}"
            )
    for iata in reviewed_airports:
        if len(airports_by_iata.get(iata, [])) != 1:
            raise ValueError(
                f"Reviewed name for airport {iata} does not match exactly one airport"
            )

    arabic_alternates: dict[tuple[str, str], str] = {}
    for row in manifest["alternate_names"]:
        if str(row.get("language") or "").casefold() == "ar":
            arabic_alternates.setdefault(
                (row.get("place_source"), str(row.get("place_source_id"))),
                row["name"],
            )

    def display_names(place: dict[str, Any], row: dict[str, Any] | None) -> dict:
        names: dict[str, str] = {}
        if place["country_code"] == "DZ" and place["place_type"] in {
            "admin_region",
            "locality",
        }:
            arabic = arabic_alternates.get(
                (place["source"], str(place["source_id"]))
            )
            if arabic:
                names["ar"] = arabic
        for language in ("ar", "fr", "en"):
            value = str((row or {}).get(language) or "").strip()
            if value:
                names[language] = value
        return names

    for place in places:
        row = (
            reviewed_airports.get(place["iata_code"].upper())
            if place["place_type"] == "airport" and place.get("iata_code")
            else reviewed_places.get((place["source"], str(place["source_id"])))
        )
        names = display_names(place, row)
        if names:
            place["display_names"] = names
        else:
            place.pop("display_names", None)

    existing_names: dict[tuple[str, str], set[str]] = {}
    for row in manifest["alternate_names"]:
        key = (row.get("place_source"), str(row.get("place_source_id")))
        existing_names.setdefault(key, set()).add(normalize_search_name(row["name"]))
    for key, place in place_by_key.items():
        existing_names.setdefault(key, set()).add(normalize_search_name(place["name"]))

    def add_reviewed_name(
        place: dict[str, Any],
        language: str,
        name: str,
        source_id: str,
    ) -> None:
        key = (place["source"], str(place["source_id"]))
        in_use = existing_names.setdefault(key, set())
        normalized = normalize_search_name(name)
        existing_row = alternate_by_source_id.get((REVIEWED_NAME_SOURCE, source_id))
        if existing_row is not None:
            if (
                normalized in in_use
                and normalize_search_name(existing_row["name"]) != normalized
            ):
                # A refreshed review now equals a name the place already has:
                # that row already finds it, and a second would collide.
                manifest["alternate_names"].remove(existing_row)
                del alternate_by_source_id[(REVIEWED_NAME_SOURCE, source_id)]
                return
            # Re-running on the file's own output, or a refreshed review: keep
            # one row per reviewed name and refresh its text.
            existing_row["place_source"] = place["source"]
            existing_row["place_source_id"] = place["source_id"]
            existing_row["language"] = language
            existing_row["name"] = name
            in_use.add(normalized)
            return
        if normalized in in_use:
            return
        row = {
            "place_source": place["source"],
            "place_source_id": place["source_id"],
            "name": name,
            "language": language,
            "source": REVIEWED_NAME_SOURCE,
            "source_id": source_id,
            "source_version": YEAR,
        }
        manifest["alternate_names"].append(row)
        alternate_by_source_id[(REVIEWED_NAME_SOURCE, source_id)] = row
        in_use.add(normalized)

    for row in reviewed.get("places", []):
        place = _reviewed_place(place_by_key, row)
        for language in ("en", "fr", "ar"):
            name = str(row.get(language) or "").strip()
            if name:
                add_reviewed_name(
                    place,
                    language,
                    name,
                    f"{row['source']}:{row['source_id']}:{language}",
                )
    for iata, row in reviewed_airports.items():
        airport = airports_by_iata[iata][0]
        for language in ("en", "fr", "ar"):
            name = str(row.get(language) or "").strip()
            if name:
                add_reviewed_name(
                    airport, language, name, f"airport:{iata}:{language}"
                )

    entries = [
        {
            "name": "ShipTrip reviewed catalogue corrections",
            "file": Path(corrections_path).name,
            "role": "reviewed corrections to the normalized catalogue",
            "sha256": _sha256(Path(corrections_path)),
        },
        {
            "name": "ShipTrip reviewed place names",
            "file": Path(names_path).name,
            "role": "reviewed English, French and Arabic display names",
            "sha256": _sha256(Path(names_path)),
        },
        *(
            {
                "name": "ShipTrip reviewed place names (GeoNames countries)",
                "file": Path(extra_path).name,
                "role": "reviewed French and Arabic display names",
                "sha256": _sha256(Path(extra_path)),
            }
            for extra_path in extra_names_paths
        ),
    ]
    reviewed_files = {entry["file"] for entry in entries}
    manifest["sources"] = [
        row
        for row in manifest.get("sources", [])
        if row.get("file") not in reviewed_files
    ] + entries


# --- Official coordinate supplements -----------------------------------------
#
# France: Etalab's geo.api.gouv.fr (DINUM, Licence Ouverte), built from IGN
# Admin Express and keyed by INSEE code. The town hall point (``mairie``) is
# used because it sits where people live; the polygon centre is the fallback
# when a commune has no town hall point. Spain: Eurostat GISCO LAU 2024, keyed
# by ``ES_<INE code>``. GISCO publishes boundaries only, so the point is the
# area centroid of the municipality's largest part, moved onto the part
# along a horizontal line when the centroid falls outside it (a crescent).


def _decimal_text(value: Any) -> str:
    """Render a JSON number as plain decimal text (never ``1e-05``)."""

    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"Coordinate is not a number: {value!r}")
    return format(Decimal(repr(value)), "f")


def _point(geometry: Any) -> tuple[float, float]:
    if (
        not isinstance(geometry, dict)
        or geometry.get("type") != "Point"
        or not isinstance(geometry.get("coordinates"), list)
        or len(geometry["coordinates"]) != 2
    ):
        raise ValueError(f"Not a GeoJSON point: {geometry!r}")
    longitude, latitude = geometry["coordinates"]
    return latitude, longitude


def _ring_area_centroid(ring: list[list[float]]) -> tuple[float, float, float]:
    """Signed shoelace area and centroid (x, y) of one closed ring."""

    area = cx = cy = 0.0
    for (x0, y0), (x1, y1) in zip(ring, ring[1:] + ring[:1]):
        cross = x0 * y1 - x1 * y0
        area += cross
        cx += (x0 + x1) * cross
        cy += (y0 + y1) * cross
    area /= 2.0
    if area == 0:
        return 0.0, ring[0][0], ring[0][1]
    return area, cx / (6.0 * area), cy / (6.0 * area)


def _inside(x: float, y: float, rings: list[list[list[float]]]) -> bool:
    inside = False
    for ring in rings:
        for (x0, y0), (x1, y1) in zip(ring, ring[1:] + ring[:1]):
            if (y0 > y) != (y1 > y) and x < x0 + (y - y0) * (x1 - x0) / (y1 - y0):
                inside = not inside
    return inside


def _representative_point(geometry: dict[str, Any]) -> tuple[float, float]:
    """Return (latitude, longitude) inside the geometry's largest part."""

    kind = geometry.get("type")
    if kind == "Polygon":
        polygons = [geometry["coordinates"]]
    elif kind == "MultiPolygon":
        polygons = geometry["coordinates"]
    else:
        raise ValueError(f"Unsupported boundary geometry: {kind!r}")
    best: tuple[float, float, float, list] | None = None
    for polygon in polygons:
        rings = [[point[:2] for point in ring] for ring in polygon]
        outer_area, ox, oy = _ring_area_centroid(rings[0])
        area = abs(outer_area)
        sx, sy = ox * area, oy * area
        for hole in rings[1:]:
            hole_area, hx, hy = _ring_area_centroid(hole)
            area -= abs(hole_area)
            sx -= hx * abs(hole_area)
            sy -= hy * abs(hole_area)
        if area <= 0:
            continue
        if best is None or area > best[0]:
            best = (area, sx / area, sy / area, rings)
    if best is None:
        raise ValueError("Boundary has no positive-area part")
    _, x, y, rings = best
    if not _inside(x, y, rings):
        crossings = sorted(
            x0 + (y - y0) * (x1 - x0) / (y1 - y0)
            for ring in rings
            for (x0, y0), (x1, y1) in zip(ring, ring[1:] + ring[:1])
            if (y0 > y) != (y1 > y)
        )
        spans = list(zip(crossings[::2], crossings[1::2]))
        if not spans:
            raise ValueError("Boundary centroid line misses the boundary")
        start, end = max(spans, key=lambda span: span[1] - span[0])
        x = (start + end) / 2.0
    return y, x


def _within(latitude: float, longitude: float, box: tuple[float, float, float, float]) -> bool:
    south, west, north, east = box
    return south <= latitude <= north and west <= longitude <= east


#: Generous plausibility boxes. A point outside its box is a source or join
#: error, and the normalizer refuses it rather than ship it.
METROPOLITAN_FRANCE_BOX = (41.0, -5.5, 51.5, 10.0)
SPAIN_BOX = (27.4, -18.4, 44.0, 4.6)


def apply_france_coordinates(path: Path, manifest: dict[str, Any]) -> str:
    """Give every INSEE commune its geo.api.gouv.fr point. Returns the digest."""

    digest = _sha256(path)
    rows = json.loads(path.read_text(encoding="utf-8"))
    by_code: dict[str, dict[str, Any]] = {}
    for row in rows:
        code = str(row.get("code", ""))
        if code in by_code:
            raise ValueError(f"geo.api.gouv.fr repeats commune {code}")
        by_code[code] = row
    version_suffix = f"+GEOAPI-{digest[:12]}"
    for place in manifest["places"]:
        if place["source"] != "insee-cog-commune":
            continue
        row = by_code.get(place["source_id"])
        if row is None:
            raise ValueError(
                f"geo.api.gouv.fr has no point for INSEE commune {place['source_id']}"
            )
        basis = "mairie" if row.get("mairie") else "centre"
        latitude, longitude = _point(row[basis])
        if not place["source_id"].startswith("97") and not _within(
            latitude, longitude, METROPOLITAN_FRANCE_BOX
        ):
            raise ValueError(f"Implausible point for INSEE commune {place['source_id']}")
        place["latitude"] = _decimal_text(latitude)
        place["longitude"] = _decimal_text(longitude)
        place["source_version"] = place["source_version"].split("+GEOAPI-")[0] + version_suffix
        place.setdefault("metadata", {})["coordinate_authority"] = (
            f"geo.api.gouv.fr communes ({basis})"
        )
    return digest


def apply_spain_coordinates(path: Path, manifest: dict[str, Any]) -> str:
    """Give every INE municipality a point inside its GISCO LAU boundary."""

    digest = _sha256(path)
    collection = json.loads(path.read_text(encoding="utf-8"))
    boundaries: dict[str, dict[str, Any]] = {}
    for feature in collection.get("features", []):
        properties = feature.get("properties") or {}
        gisco_id = str(properties.get("GISCO_ID", ""))
        if properties.get("CNTR_CODE") != "ES" or not gisco_id.startswith("ES_"):
            continue
        code = gisco_id[3:]
        if code in boundaries:
            raise ValueError(f"GISCO LAU repeats municipality {code}")
        boundaries[code] = feature["geometry"]
    version_suffix = f"+GISCO-LAU-2024-{digest[:12]}"
    for place in manifest["places"]:
        if place["source"] != "ine-municipality":
            continue
        geometry = boundaries.get(place["source_id"])
        if geometry is None:
            raise ValueError(
                f"GISCO LAU 2024 has no boundary for INE municipality {place['source_id']}"
            )
        latitude, longitude = _representative_point(geometry)
        if not _within(latitude, longitude, SPAIN_BOX):
            raise ValueError(f"Implausible point for INE municipality {place['source_id']}")
        place["latitude"] = f"{latitude:.5f}"
        place["longitude"] = f"{longitude:.5f}"
        place["source_version"] = (
            place["source_version"].split("+GISCO-LAU-")[0] + version_suffix
        )
        place.setdefault("metadata", {})["coordinate_authority"] = (
            "Eurostat GISCO LAU 2024 (boundary centroid)"
        )
    return digest


def _coordinate_sources(france_digest: str, spain_digest: str) -> list[dict[str, Any]]:
    return [
        {
            "name": "geo.api.gouv.fr communes",
            "url": COORDINATE_DOWNLOADS["france_coordinates"],
            "role": "France commune coordinates by INSEE code (town hall point)",
            "sha256": france_digest,
        },
        {
            "name": "Eurostat GISCO LAU 2024",
            "url": COORDINATE_DOWNLOADS["spain_coordinates"],
            "role": "Spain municipality coordinates by INE code (boundary centroid)",
            "sha256": spain_digest,
        },
    ]


def apply_coordinate_supplements(source_dir: Path, manifest: dict[str, Any]) -> None:
    france = apply_france_coordinates(
        source_dir / COORDINATE_FILES["france_coordinates"], manifest
    )
    spain = apply_spain_coordinates(
        source_dir / COORDINATE_FILES["spain_coordinates"], manifest
    )
    names = {"geo.api.gouv.fr communes", "Eurostat GISCO LAU 2024"}
    manifest["sources"] = [
        row for row in manifest["sources"] if row.get("name") not in names
    ] + _coordinate_sources(france, spain)


def download_coordinate_sources(source_dir: Path) -> None:
    for key, url in COORDINATE_DOWNLOADS.items():
        _download(url, source_dir / COORDINATE_FILES[key])


# --- Countries built from GeoNames (2026) -----------------------------------
#
# These countries have no allow-listed official register in this tool. Their
# localities are GeoNames populated places (the cities1000 extract: every place
# of 1,000 people or more, plus seats of administration), their parents are
# ISO 3166-2 top-level subdivisions, and their airports follow the same
# OurAirports rule as the launch countries. Every judgement the build makes is
# in the reviewed file ``new_countries_2026.json``, so the result is repeatable.

GEONAMES_COUNTRIES = (
    "GB", "PT", "TR", "AE", "CN", "QA", "SA", "CA", "US", "MA", "TN", "BE", "NL", "IT", "CH",
)
CATALOGUE_COUNTRIES = LAUNCH_COUNTRIES + GEONAMES_COUNTRIES
NEW_COUNTRIES_PATH = Path(__file__).with_name("new_countries_2026.json")
GEONAMES_SOURCE = "geonames"
ISO_SUBDIVISION_SOURCE = "iso-3166-2"
ISO_COUNTRY_SOURCE = "iso-3166-1"
#: Countries whose places carry their own reviewed clock (metadata time_zone).
SOURCE_TIME_ZONE_COUNTRIES = ("US", "CA")
#: A municipality label names a town within this distance of the airport.
AIRPORT_NAME_MATCH_KM = 60.0
#: Without a name match, the largest catalogue town within this distance.
AIRPORT_NEAREST_TOWN_KM = 25.0
#: Expected (admin_region, locality, airport) counts; a source refresh that
#: moves any of them must be reviewed, exactly like the official registers.
EXPECTED_GEONAMES_COUNTS = {
    "GB": {"admin_region": 4, "locality": 4637},
    "PT": {"admin_region": 20, "locality": 962},
    "TR": {"admin_region": 81, "locality": 2650},
    "AE": {"admin_region": 7, "locality": 104},
    "CN": {"admin_region": 31, "locality": 4955},
    "QA": {"admin_region": 8, "locality": 42},
    "SA": {"admin_region": 13, "locality": 157},
    "CA": {"admin_region": 13, "locality": 2817},
    "US": {"admin_region": 51, "locality": 17341},
    "MA": {"admin_region": 12, "locality": 478},
    "TN": {"admin_region": 24, "locality": 285},
    "BE": {"admin_region": 3, "locality": 1735},
    "NL": {"admin_region": 12, "locality": 1524},
    "IT": {"admin_region": 20, "locality": 10051},
    "CH": {"admin_region": 26, "locality": 1425},
}
_GEONAMES_TSV_COLUMNS = (
    "geonameid", "name", "asciiname", "alternatenames", "latitude", "longitude",
    "feature_class", "feature_code", "countrycode", "cc2", "admin1code",
    "admin2code", "admin3code", "admin4code", "population", "elevation", "dem",
    "timezone", "modification_date",
)


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    rad = math.radians
    a = (
        math.sin(rad(lat2 - lat1) / 2) ** 2
        + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(rad(lon2 - lon1) / 2) ** 2
    )
    return 6371.0088 * 2 * math.asin(math.sqrt(a))


def _match_key(value: str) -> str:
    # Turkish dotless i does not decompose under NFKD.
    return _name_key(value.replace("ı", "i").replace("İ", "I"))


def load_geonames_cities(path: Path) -> list[dict[str, Any]]:
    """GeoNames cities rows, from the official dump or geonamescache's JSON."""

    if path.suffix == ".json":
        rows = list(json.loads(path.read_text(encoding="utf-8")).values())
    else:
        text = path.read_text(encoding="utf-8")
        rows = []
        for line in text.splitlines():
            if not line.strip():
                continue
            values = dict(zip(_GEONAMES_TSV_COLUMNS, line.split("\t")))
            values["alternatenames"] = [
                name for name in values["alternatenames"].split(",") if name
            ]
            rows.append(values)
    cities = []
    for row in rows:
        cities.append(
            {
                "geonameid": str(row["geonameid"]),
                "name": str(row["name"]).strip(),
                "latitude": float(row["latitude"]),
                "longitude": float(row["longitude"]),
                "countrycode": str(row["countrycode"]),
                "admin1code": str(row.get("admin1code") or ""),
                "population": int(row.get("population") or 0),
                "timezone": str(row.get("timezone") or ""),
                "alternatenames": [str(name) for name in row.get("alternatenames") or []],
            }
        )
    return cities


def _drop_countries(manifest: dict[str, Any], countries: Iterable[str]) -> None:
    """Remove every row of ``countries`` so a rebuild replaces them whole."""

    codes = set(countries)
    dropped = {
        (row["source"], str(row["source_id"]))
        for row in manifest["places"]
        if row["country_code"] in codes
    }
    manifest["countries"] = [
        row for row in manifest["countries"] if row["code"] not in codes
    ]
    manifest["places"] = [
        row for row in manifest["places"] if row["country_code"] not in codes
    ]
    manifest["alternate_names"] = [
        row
        for row in manifest["alternate_names"]
        if (row.get("place_source", row.get("source")), str(row.get("place_source_id", "")))
        not in dropped
    ]
    manifest["airport_mappings"] = [
        row
        for row in manifest["airport_mappings"]
        if (row.get("airport_source"), str(row.get("airport_source_id", ""))) not in dropped
    ]


def add_geonames_countries(
    manifest: dict[str, Any],
    cities_path: Path,
    airports_path: Path,
    reviewed_path: Path = NEW_COUNTRIES_PATH,
) -> list[dict[str, Any]]:
    """Add (or rebuild) the GeoNames countries; returns the airports left out.

    An airport is left out only when no catalogue town can be its served city:
    no town its municipality label names within ``AIRPORT_NAME_MATCH_KM`` and
    no town at all within ``AIRPORT_NEAREST_TOWN_KM``. Matching works on an
    airport's served town, so an airport without one could never match.
    """

    reviewed = json.loads(reviewed_path.read_text(encoding="utf-8"))
    spec = reviewed["countries"]
    if set(spec) != set(GEONAMES_COUNTRIES):
        raise ValueError("The reviewed file must cover exactly GEONAMES_COUNTRIES")
    region_aliases = reviewed["ourairports_region_aliases"]
    zone_countries = set(reviewed["source_time_zone_countries"])
    zone_corrections = {
        code: rows
        for code, rows in reviewed["time_zone_corrections"].items()
        if not code.startswith("_")
    }
    overrides = {
        key: value[0]
        for key, value in reviewed["airport_served_overrides"].items()
        if not key.startswith("_")
    }
    _drop_countries(manifest, GEONAMES_COUNTRIES)

    cities_digest = _sha256(cities_path)
    airports_digest = _sha256(airports_path)
    reviewed_digest = _sha256(reviewed_path)
    iso_version = f"iso-codes-{reviewed['iso_codes_version']}"
    geonames_version = f"GeoNames-cities1000-{cities_digest[:12]}"
    airports_version = f"OurAirports-{airports_digest[:12]}"

    def zone_for(city: dict[str, Any]) -> str | None:
        code = city["countrycode"]
        if code not in zone_countries:
            return None
        zone = city["timezone"]
        return zone_corrections.get(code, {}).get(zone, zone)

    for code in GEONAMES_COUNTRIES:
        manifest["countries"].append(
            _country(code, spec[code]["name"], ISO_COUNTRY_SOURCE, code, iso_version)
        )
        for suffix, parent in sorted(spec[code]["parents"].items()):
            manifest["places"].append(
                _place(
                    source=ISO_SUBDIVISION_SOURCE,
                    source_id=f"{code}-{suffix}",
                    version=iso_version,
                    country=code,
                    place_type="admin_region",
                    name=parent["name"],
                    admin_level=parent["type"].casefold(),
                    metadata={
                        "iso_name": parent["iso_name"],
                        "identity_authority": "ISO 3166-2",
                    },
                )
            )

    towns: dict[str, list[dict[str, Any]]] = {code: [] for code in GEONAMES_COUNTRIES}
    for city in sorted(load_geonames_cities(cities_path), key=lambda row: int(row["geonameid"])):
        code = city["countrycode"]
        if code not in spec:
            continue
        admin1 = city["admin1code"]
        if admin1 in spec[code]["excluded_geonames_admin1"]:
            continue
        suffix = spec[code]["geonames_admin1"].get(admin1)
        if suffix is None:
            raise ValueError(
                f"GeoNames place {city['geonameid']} has an unreviewed admin1 {code}.{admin1}"
            )
        metadata: dict[str, Any] = {
            "identity_authority": "GeoNames cities1000",
            "geonames_admin1": admin1,
            "population": city["population"],
        }
        zone = zone_for(city)
        if zone is not None:
            metadata["time_zone"] = zone
        row = _place(
            source=GEONAMES_SOURCE,
            source_id=city["geonameid"],
            version=geonames_version,
            country=code,
            place_type="locality",
            name=city["name"],
            parent_source=ISO_SUBDIVISION_SOURCE,
            parent_source_id=f"{code}-{suffix}",
            admin_level="populated_place",
            latitude=city["latitude"],
            longitude=city["longitude"],
            metadata=metadata,
        )
        manifest["places"].append(row)
        towns[code].append({**city, "zone": zone})

    names: dict[tuple[str, str], list[dict[str, Any]]] = {}
    for code, rows in towns.items():
        for town in rows:
            for name in {town["name"], *town["alternatenames"]}:
                key = _match_key(name)
                if key:
                    names.setdefault((code, key), []).append(town)
    by_id = {town["geonameid"]: town for rows in towns.values() for town in rows}

    def largest(candidates: list[dict[str, Any]]) -> dict[str, Any]:
        return max(candidates, key=lambda town: (town["population"], -int(town["geonameid"])))

    left_out: list[dict[str, Any]] = []
    with airports_path.open(encoding="utf-8", newline="") as handle:
        for row in csv.DictReader(handle):
            code = row.get("iso_country")
            if code not in spec or row.get("scheduled_service") != "yes":
                continue
            airport_type = row.get("type") or ""
            if airport_type not in {"large_airport", "medium_airport", "small_airport"}:
                continue
            iso_region = region_aliases.get(row.get("iso_region") or "", row.get("iso_region") or "")
            suffix = iso_region.partition("-")[2]
            if suffix not in spec[code]["parents"]:
                raise ValueError(
                    f"Airport {row['id']} has no reviewed canonical admin crosswalk for {iso_region}"
                )
            latitude = float(row["latitude_deg"])
            longitude = float(row["longitude_deg"])
            hint = row.get("municipality") or ""
            town = None
            if row["id"] in overrides:
                town = by_id.get(overrides[row["id"]])
                if town is None or town["countrycode"] != code:
                    raise ValueError(f"Airport override points to missing town: {row['id']}")
                basis = "reviewed_source_context_override"
            else:
                parts = [hint, *re.split(r"[,/()]| - ", hint)]
                for part in parts:
                    key = _match_key(part)
                    candidates = [
                        candidate
                        for candidate in names.get((code, key), [])
                        if key
                        and _haversine_km(latitude, longitude, candidate["latitude"], candidate["longitude"])
                        <= AIRPORT_NAME_MATCH_KM
                    ]
                    if candidates:
                        # A town of that very name is the nearest one (many
                        # towns share a name); a town that only lists it
                        # among its alternate names is the largest one
                        # ("New York" is New York City, not a district).
                        named = [
                            candidate
                            for candidate in candidates
                            if _match_key(candidate["name"]) == key
                        ]
                        town = (
                            min(
                                named,
                                key=lambda candidate: (
                                    _haversine_km(
                                        latitude,
                                        longitude,
                                        candidate["latitude"],
                                        candidate["longitude"],
                                    ),
                                    int(candidate["geonameid"]),
                                ),
                            )
                            if named
                            else largest(candidates)
                        )
                        basis = "geonames_municipality_name"
                        break
                if town is None:
                    nearby = [
                        candidate
                        for candidate in towns[code]
                        if _haversine_km(latitude, longitude, candidate["latitude"], candidate["longitude"])
                        <= AIRPORT_NEAREST_TOWN_KM
                    ]
                    if nearby:
                        town = largest(nearby)
                        basis = "geonames_largest_town_nearby"
            if town is None:
                left_out.append(
                    {
                        "id": row["id"],
                        "ident": row.get("ident") or "",
                        "iata_code": row.get("iata_code") or "",
                        "name": row.get("name") or "",
                        "country_code": code,
                        "airport_type": airport_type,
                        "municipality": hint,
                    }
                )
                continue
            iata = (row.get("iata_code") or "").upper()
            icao = (row.get("icao_code") or row.get("gps_code") or "").upper()
            if not (len(icao) == 4 and icao.isascii() and icao.isalnum()):
                icao = ""
            metadata = {
                "scheduled_service": True,
                "iso_region": row.get("iso_region") or "",
                "municipality_hint": hint,
                "mapping_policy": "explicit-maintained-mapping-required",
                "served_locality_source": GEONAMES_SOURCE,
                "served_locality_source_id": town["geonameid"],
                "served_basis": basis,
                "served_distance_km": round(
                    _haversine_km(latitude, longitude, town["latitude"], town["longitude"]), 1
                ),
            }
            if code in zone_countries:
                nearest = min(
                    towns[code],
                    key=lambda candidate: _haversine_km(
                        latitude, longitude, candidate["latitude"], candidate["longitude"]
                    ),
                )
                metadata["time_zone"] = nearest["zone"]
            manifest["places"].append(
                _place(
                    source="ourairports",
                    source_id=row["id"],
                    version=airports_version,
                    country=code,
                    place_type="airport",
                    name=row["name"],
                    parent_source_id=f"{code}-{suffix}",
                    parent_source=ISO_SUBDIVISION_SOURCE,
                    admin_level="airport",
                    latitude=row["latitude_deg"],
                    longitude=row["longitude_deg"],
                    iata_code=iata,
                    icao_code=icao,
                    airport_type=airport_type,
                    passenger_use=True,
                    legacy_city=hint,
                    metadata=metadata,
                )
            )

    new_sources = [
        {
            "name": "GeoNames cities1000",
            "url": "https://download.geonames.org/export/dump/cities1000.zip",
            "role": "localities of the GeoNames countries (populated places, coordinates, clocks)",
            "sha256": cities_digest,
            "file": cities_path.name,
        },
        {
            "name": "OurAirports (GeoNames countries)",
            "url": "https://github.com/davidmegginson/ourairports-data/blob/main/airports.csv",
            "role": "airports of the GeoNames countries",
            "sha256": airports_digest,
        },
        {
            "name": "ShipTrip reviewed new-country inputs",
            "file": reviewed_path.name,
            "role": "ISO 3166-2 parents, GeoNames admin1 crosswalk, clocks and served-city overrides",
            "sha256": reviewed_digest,
        },
    ]
    new_names = {source["name"] for source in new_sources}
    manifest["sources"] = [
        source for source in manifest.get("sources", []) if source.get("name") not in new_names
    ] + new_sources
    return left_out


def validate_manifest(manifest: dict[str, Any]) -> None:
    """Fail closed on the launch-country and identity invariants."""

    places = manifest["places"]
    keys = [(row["source"], row["source_id"]) for row in places]
    if len(keys) != len(set(keys)):
        raise ValueError("Duplicate place source identity in generated manifest")
    by_country_type: dict[tuple[str, str], int] = {}
    for row in places:
        key = (row["country_code"], row["place_type"])
        by_country_type[key] = by_country_type.get(key, 0) + 1
    if by_country_type.get(("DZ", "admin_region")) != 69:
        raise ValueError("Algeria must contain all 69 current wilayas")
    if by_country_type.get(("DZ", "locality")) != 1541:
        raise ValueError("Algeria must contain all 1541 current communes")
    wilaya_codes = {
        row["source_id"] for row in places if row["source"] == "algeria-wilaya"
    }
    if not {f"{code:02d}" for code in range(59, 70)}.issubset(wilaya_codes):
        raise ValueError("The eleven 2026 Algerian wilayas (59-69) are missing")
    place_keys = set(keys)
    place_by_key = {(row["source"], row["source_id"]): row for row in places}
    for row in places:
        parent_id = row.get("parent_source_id")
        if parent_id is not None:
            parent_key = (row.get("parent_source", row["source"]), str(parent_id))
            if parent_key not in place_keys:
                raise ValueError(
                    f"Missing parent for {row['source']}:{row['source_id']}"
                )
            if place_by_key[parent_key]["country_code"] != row["country_code"]:
                raise ValueError(
                    f"Cross-country parent for {row['source']}:{row['source_id']}"
                )
        if row["country_code"] == "DZ" and row["place_type"] == "locality":
            if row.get("parent_source") != "algeria-wilaya":
                raise ValueError(
                    f"Algerian commune has an invalid wilaya parent source: {row['source_id']}"
                )
    if by_country_type.get(("FR", "locality")) != 34875:
        raise ValueError("INSEE COG 2026 commune coverage changed unexpectedly")
    if by_country_type.get(("FR", "admin_region")) != 119:
        raise ValueError("INSEE COG 2026 parent coverage changed unexpectedly")
    if by_country_type.get(("ES", "locality")) != 8132:
        raise ValueError("INE 2026 municipality coverage changed unexpectedly")
    if by_country_type.get(("ES", "admin_region")) != 71:
        raise ValueError("INE 2026 autonomous/province coverage changed unexpectedly")
    if by_country_type.get(("DE", "locality")) != 10749:
        raise ValueError("Destatis 2026 municipality coverage changed unexpectedly")
    if by_country_type.get(("DE", "admin_region")) != 417:
        raise ValueError("Destatis 2026 parent coverage changed unexpectedly")
    uncoordinated = [
        f"{row['source']}:{row['source_id']}"
        for row in places
        if row["place_type"] == "locality"
        and row["country_code"] in CATALOGUE_COUNTRIES
        and (row.get("latitude") in (None, "") or row.get("longitude") in (None, ""))
    ]
    if uncoordinated:
        raise ValueError(
            f"{len(uncoordinated)} catalogue localities lack coordinates, "
            f"e.g. {uncoordinated[:5]!r}"
        )
    airports = [row for row in places if row["place_type"] == "airport"]
    if not airports:
        raise ValueError("No airports were generated")
    airport_counts = {
        code: sum(1 for row in airports if row["country_code"] == code)
        for code in EXPECTED_SELECTABLE_AIRPORTS
    }
    if airport_counts != EXPECTED_SELECTABLE_AIRPORTS:
        raise ValueError(
            "Scheduled-service airport coverage changed unexpectedly: "
            f"{airport_counts!r}"
        )
    for row in airports:
        if row.get("latitude") in (None, "") or row.get("longitude") in (None, ""):
            raise ValueError(f"Airport lacks coordinates: {row['source_id']}")
        if row["country_code"] not in CATALOGUE_COUNTRIES:
            raise ValueError(
                f"Airport has an unsupported country: {row['country_code']}"
            )
        if row.get("airport_type") not in {
            "large_airport",
            "medium_airport",
            "small_airport",
        }:
            raise ValueError(
                f"Airport filtering leaked an unsupported type: {row['source_id']}"
            )
        if row.get("passenger_use") is not True:
            raise ValueError(f"Airport is not marked passenger-use: {row['source_id']}")
        if row.get("metadata", {}).get("scheduled_service") is not True:
            raise ValueError(f"Airport is not scheduled-service: {row['source_id']}")
        parent_key = (row.get("parent_source"), str(row.get("parent_source_id", "")))
        parent = place_by_key.get(parent_key)
        if parent is None or parent["place_type"] != "admin_region":
            raise ValueError(
                f"Airport lacks canonical admin context: {row['source_id']}"
            )
    iata_codes = [row["iata_code"] for row in airports if row.get("iata_code")]
    if len(iata_codes) != len(set(iata_codes)):
        raise ValueError("Two selectable airports share an IATA code")
    country_codes = {row["code"] for row in manifest["countries"]}
    if country_codes != set(CATALOGUE_COUNTRIES):
        raise ValueError(f"Unexpected catalogue countries: {sorted(country_codes)!r}")
    for code, place_type, expected in (
        (code, place_type, expected)
        for code, counts in EXPECTED_GEONAMES_COUNTS.items()
        for place_type, expected in counts.items()
    ):
        if by_country_type.get((code, place_type)) != expected:
            raise ValueError(
                f"GeoNames-country coverage changed unexpectedly: {code} {place_type} "
                f"{by_country_type.get((code, place_type))} != {expected}"
            )
    for row in places:
        if row["country_code"] not in SOURCE_TIME_ZONE_COUNTRIES:
            continue
        if row["place_type"] in {"locality", "airport"} and not row.get(
            "metadata", {}
        ).get("time_zone"):
            raise ValueError(
                f"Place lacks its reviewed clock: {row['source']}:{row['source_id']}"
            )
    alternate_keys = [
        (row.get("source"), row.get("source_id")) for row in manifest["alternate_names"]
    ]
    if len(alternate_keys) != len(set(alternate_keys)):
        raise ValueError("Duplicate alternate-name source identity")
    for row in manifest["alternate_names"]:
        place_key = (
            row.get("place_source", row.get("source")),
            str(row.get("place_source_id", "")),
        )
        if place_key not in place_keys:
            raise ValueError(f"Alternate name references unknown place {place_key}")
    mapping_keys = [
        (row.get("source"), row.get("source_id"))
        for row in manifest["airport_mappings"]
    ]
    if len(mapping_keys) != len(set(mapping_keys)):
        raise ValueError("Duplicate airport mapping source identity")
    airport_keys = {(row["source"], row["source_id"]) for row in airports}
    for row in manifest["airport_mappings"]:
        airport_key = (
            row.get("airport_source", row.get("source")),
            str(row.get("airport_source_id", "")),
        )
        if airport_key not in airport_keys:
            raise ValueError(
                f"Airport mapping references unknown airport {airport_key}"
            )
        locality_key = (
            row.get("locality_source", row.get("source")),
            str(row.get("locality_source_id", "")),
        )
        locality = place_by_key.get(locality_key)
        if locality is None or locality["place_type"] != "locality":
            raise ValueError(
                f"Airport mapping references invalid locality {locality_key}"
            )
        if locality["country_code"] != place_by_key[airport_key]["country_code"]:
            raise ValueError(f"Airport mapping crosses countries: {airport_key}")
        if row.get("relationship_type", "served") not in {"served", "physical"}:
            raise ValueError(
                f"Airport mapping has invalid relationship type: "
                f"{row.get('relationship_type')!r}"
            )
    served_primary_counts: dict[tuple[str, str], int] = {}
    for row in manifest["airport_mappings"]:
        if (
            row.get("relationship_type", "served") == "served"
            and row.get("is_primary")
            and row.get("active", True)
        ):
            key = (
                row.get("airport_source", row.get("source")),
                str(row.get("airport_source_id", "")),
            )
            served_primary_counts[key] = served_primary_counts.get(key, 0) + 1
    duplicate_primary = {
        key: count for key, count in served_primary_counts.items() if count != 1
    }
    if duplicate_primary:
        raise ValueError(
            "Every active/selectable airport requires exactly one primary "
            f"served locality; invalid {duplicate_primary!r}."
        )
    served_primary = set(served_primary_counts)
    missing_served = airport_keys - served_primary
    if missing_served:
        raise ValueError(
            "Every active/selectable airport requires one primary served locality; "
            f"missing {len(missing_served)} mappings."
        )


def build(args: argparse.Namespace) -> dict[str, Any]:
    source_dir = Path(args.source_dir)
    source_dir.mkdir(parents=True, exist_ok=True)
    if args.download:
        for key, url in DOWNLOADS.items():
            target = source_dir / Path(urlparse(url).path).name
            if key == "algeria_official":
                target = source_dir / "F2026025.pdf"
            elif key == "algeria_ons":
                target = source_dir / "ons-code-2021.pdf"
            elif key == "algeria_wilayas":
                target = source_dir / "wilayas.json"
            elif key == "algeria_communes":
                target = source_dir / "communes.json"
            elif key == "france":
                target = source_dir / "france.zip"
            elif key == "germany":
                target = source_dir / "germany.xlsx"
            elif key == "airports":
                target = source_dir / "airports.csv"
            _download(url, target)
        france_dir = source_dir / "france"
        france_dir.mkdir(exist_ok=True)
        with zipfile.ZipFile(source_dir / "france.zip") as archive:
            _extract_zip(archive, france_dir)
        download_coordinate_sources(source_dir)
    manifest: dict[str, Any] = {
        "format_version": 1,
        "generated_at": date.today().isoformat(),
        "countries": [],
        "places": [],
        "alternate_names": [],
        "airport_mappings": [],
        "sources": [
            {
                "name": "JORADP Law 26-06",
                "url": DOWNLOADS["algeria_official"],
                "role": "Algeria current hierarchy authority",
                "sha256": _sha256(source_dir / "F2026025.pdf"),
            },
            {
                "name": "ONS CGN 2021",
                "url": DOWNLOADS["algeria_ons"],
                "role": "Algeria official baseline commune codes",
                "sha256": _sha256(source_dir / "ons-code-2021.pdf"),
            },
            {
                "name": "Algeria wilaya coordinate/name supplement",
                "url": DOWNLOADS["algeria_wilayas"],
                "role": "coordinates and Arabic names",
                "sha256": _sha256(source_dir / "wilayas.json"),
            },
            {
                "name": "Algeria commune coordinate/name supplement",
                "url": DOWNLOADS["algeria_communes"],
                "role": "coordinates, Arabic names and reconciliation hints",
                "sha256": _sha256(source_dir / "communes.json"),
            },
            {
                "name": "INSEE COG 2026",
                "url": DOWNLOADS["france"],
                "role": "France official codes",
                "sha256": _sha256(source_dir / "france.zip"),
            },
            {
                "name": "INE municipal register 2026",
                "url": DOWNLOADS["spain"],
                "role": "Spain official codes",
                "sha256": _sha256(source_dir / "26codmun.xlsx"),
            },
            {
                "name": "Destatis GV-ISys",
                "url": DOWNLOADS["germany"],
                "role": "Germany official AGS",
                "sha256": _sha256(source_dir / "germany.xlsx"),
            },
            {
                "name": "OurAirports",
                "url": DOWNLOADS["airports"],
                "role": "airport supplement",
                "sha256": _sha256(source_dir / "airports.csv"),
            },
        ],
    }
    parse_algeria(
        source_dir / "ons-code-2021.pdf",
        source_dir / "F2026025.pdf",
        source_dir / "wilayas.json",
        source_dir / "communes.json",
        manifest,
    )
    parse_france(source_dir / "france.zip", manifest)
    parse_spain(source_dir / "26codmun.xlsx", manifest)
    parse_germany(source_dir / "germany.xlsx", manifest)
    apply_coordinate_supplements(source_dir, manifest)
    parse_airports(source_dir / "airports.csv", manifest)
    # The GeoNames countries come from files outside the official allow-list,
    # which this tool does not download; pass them explicitly.
    if not (getattr(args, "geonames_cities", None) and getattr(args, "ourairports", None)):
        raise SystemExit("A full build needs --geonames-cities and --ourairports")
    add_geonames_countries(
        manifest, Path(args.geonames_cities), Path(args.ourairports)
    )
    if args.airport_mappings:
        mapping_path = Path(args.airport_mappings)
        load_airport_mappings(mapping_path, manifest)
        manifest["sources"].append(
            {
                "name": "ShipTrip reviewed airport/locality mappings",
                "file": mapping_path.name,
                "role": "explicit served and physical locality relationships",
                "sha256": _sha256(mapping_path),
            }
        )
    derive_airport_mappings(manifest)
    add_reviewed_served_locality_aliases(manifest)
    apply_reviewed_place_data(
        manifest,
        REVIEWED_CORRECTIONS_PATH,
        REVIEWED_PLACE_NAMES_PATH,
        (NEW_COUNTRY_NAMES_PATH,),
    )
    validate_manifest(manifest)
    return manifest


def supplement_coordinates(args: argparse.Namespace) -> dict[str, Any]:
    """Re-run only the coordinate step on a reviewed manifest.

    The identity sources are pinned by digest in the reviewed manifest, and
    regenerating them would quietly pull newer upstream codes and airports.
    This path changes coordinates, their provenance and ``generated_at`` only,
    then runs the same validation as a full build.
    """

    source_dir = Path(args.source_dir)
    source_dir.mkdir(parents=True, exist_ok=True)
    if args.download:
        download_coordinate_sources(source_dir)
    path = Path(args.supplement_coordinates)
    raw = path.read_bytes()
    if raw[:2] == bytes((0x1F, 0x8B)):
        raw = gzip.decompress(raw)
    manifest = json.loads(raw.decode("utf-8"))
    apply_coordinate_supplements(source_dir, manifest)
    manifest["generated_at"] = date.today().isoformat()
    validate_manifest(manifest)
    return manifest


def apply_served_overrides(manifest: dict[str, Any], reviewed_path: Path) -> None:
    """Give GeoNames-country airports the served city the reviewed file names.

    Those airports keep their served town on their own row, decided when the
    country was added, so a later override would otherwise need the raw sources.
    """

    overrides = json.loads(reviewed_path.read_text(encoding="utf-8"))[
        "airport_served_overrides"
    ]
    towns = {
        row["source_id"]: row
        for row in manifest["places"]
        if row["source"] == GEONAMES_SOURCE
    }
    for airport in manifest["places"]:
        metadata = airport.get("metadata", {})
        if airport["source_id"] not in overrides or "served_locality_source_id" not in metadata:
            continue
        town = towns[overrides[airport["source_id"]][0]]
        metadata["served_locality_source_id"] = town["source_id"]
        metadata["served_basis"] = "reviewed_source_context_override"
        metadata["served_distance_km"] = round(
            _haversine_km(
                *(float(row[axis]) for row in (airport, town) for axis in ("latitude", "longitude"))
            ),
            1,
        )
    for source in manifest["sources"]:
        if source.get("file") == reviewed_path.name:
            source["sha256"] = _sha256(reviewed_path)


def patch_manifest(args: argparse.Namespace) -> dict[str, Any]:
    """Apply the reviewed files to an already-normalized manifest.

    The raw upstream sources are not in the repository, and a full rebuild
    would pull unreviewed upstream changes. This path changes only what the two
    reviewed files change: it drops the derived served mappings and derives
    them again so the reviewed overrides take effect, then records the reviewed
    files' digests. Running it on its own output changes nothing.
    """

    path = Path(args.patch_manifest)
    raw = path.read_bytes()
    if raw[:2] == bytes((0x1F, 0x8B)):
        raw = gzip.decompress(raw)
    manifest = json.loads(raw.decode("utf-8"))
    manifest["airport_mappings"] = [
        row
        for row in manifest["airport_mappings"]
        if not str(row.get("source_id", "")).endswith(":served-derived")
    ]
    if getattr(args, "add_countries", False):
        if not (args.geonames_cities and args.ourairports):
            raise SystemExit("--add-countries needs --geonames-cities and --ourairports")
        left_out = add_geonames_countries(
            manifest, Path(args.geonames_cities), Path(args.ourairports)
        )
        if args.left_out_report:
            Path(args.left_out_report).write_text(
                json.dumps(left_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
            )
    apply_reviewed_place_data(
        manifest,
        REVIEWED_CORRECTIONS_PATH,
        REVIEWED_PLACE_NAMES_PATH,
        (NEW_COUNTRY_NAMES_PATH,),
    )
    apply_served_overrides(manifest, NEW_COUNTRIES_PATH)
    derive_airport_mappings(manifest)
    manifest["generated_at"] = date.today().isoformat()
    validate_manifest(manifest)
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-dir", default=".geography-sources")
    parser.add_argument("--output", default="geography-manifest-2026.json")
    parser.add_argument(
        "--airport-mappings",
        default=str(Path(__file__).with_name("airport_locality_mappings_2026.json")),
        help="Optional reviewed JSON list of explicit airport/locality mapping rows",
    )
    parser.add_argument(
        "--download",
        action="store_true",
        help="Download the fixed allow-listed sources first",
    )
    parser.add_argument(
        "--supplement-coordinates",
        metavar="MANIFEST",
        help=(
            "Apply only the official coordinate supplements to an already "
            "reviewed manifest (plain or .gz), leaving every identity, name "
            "and mapping as reviewed. With --download, fetches only the "
            "coordinate sources."
        ),
    )
    parser.add_argument(
        "--gzip",
        action="store_true",
        help="Write the output gzipped with mtime 0, as the release bundles it",
    )
    parser.add_argument(
        "--patch-manifest",
        metavar="MANIFEST",
        help=(
            "Apply the two reviewed files (and the reviewed served-city "
            "overrides) to an already-normalized manifest (plain or .gz), "
            "leaving every other identity, name and mapping as reviewed."
        ),
    )
    parser.add_argument(
        "--add-countries",
        action="store_true",
        help=(
            "With --patch-manifest: add (or rebuild) the GeoNames countries "
            "from --geonames-cities and --ourairports and new_countries_2026.json"
        ),
    )
    parser.add_argument(
        "--geonames-cities",
        metavar="PATH",
        help="GeoNames cities1000.txt (official dump) or geonamescache's cities1000.json",
    )
    parser.add_argument("--ourairports", metavar="PATH", help="OurAirports airports.csv")
    parser.add_argument(
        "--left-out-report",
        metavar="PATH",
        help="Write the airports left out (no catalogue town to serve) as JSON",
    )
    args = parser.parse_args()
    if args.patch_manifest:
        manifest = patch_manifest(args)
    elif args.supplement_coordinates:
        manifest = supplement_coordinates(args)
    else:
        manifest = build(args)
    output = Path(args.output)
    payload = json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8")
    if args.gzip:
        with output.open("wb") as handle:
            with gzip.GzipFile(
                filename="", mode="wb", fileobj=handle, compresslevel=9, mtime=0
            ) as packed:
                packed.write(payload)
    else:
        output.write_bytes(payload)
    counts = {
        "countries": len(manifest["countries"]),
        "places": len(manifest["places"]),
        "alternate_names": len(manifest["alternate_names"]),
        "airport_mappings": len(manifest["airport_mappings"]),
    }
    print(json.dumps(counts, sort_keys=True))


if __name__ == "__main__":
    main()
