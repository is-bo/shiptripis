# ShipTrip authoritative geography catalogue

Phases 8B–8C keep bulk geography out of Django migrations while making the
catalogue authoritative for active V1 creation and matching. The controlled
pipeline is:

1. Install the isolated source-tool dependency with `python -m pip install -r tools/geography/requirements.txt`.
2. Run `python tools/geography/normalize_sources.py --download --source-dir <dir> --output <manifest.json>` from a reviewed environment. `--download` can only fetch the fixed official/maintained hosts in the script; operators may instead place the downloaded files in `<dir>` and omit it.
3. Review the generated manifest and any airport locality mapping additions.
4. Run `python backend/monolith/manage.py import_geography --manifest <manifest.json> --deactivate-missing` with the deployment's Django settings.

The raw upstream sources are not in the repository and a full rebuild would pull
unreviewed upstream changes. The release manifest is therefore refreshed from
the shipped one with `--patch-manifest <shipped.json.gz> --output <new.json.gz>
--gzip`: it drops the derived served mappings, applies the two reviewed files
below and the served-city overrides of `new_countries_2026.json`, derives the
served mappings again, records the files' SHA-256 in `sources`, and runs the
same validation. Running it on its own output changes nothing.

The importer is transactional and idempotent. `(source, source_id)` is the
natural identity; renames update the existing row and preserve its internal
primary key. Records absent from an explicitly refreshed source are retained
but can be marked inactive. The import command never guesses an airport's
served city from a display name. Airports carry their physical source context
and explicit `airport_mappings` rows provide the commercial locality used by
Phase 8C matching.

## Source policy

- Algeria uses the official **ONS Code géographique national 2021** for all
  1,541 stable W/C commune identities, then applies **JORADP Law 26-06
  (Journal Officiel 2026, F2026025)** for the current 69-wilaya hierarchy.
  The normalizer parses the official PDF lists for all ten affected mother
  wilayas and all eleven new wilayas, reconciles every ONS identity exactly
  once, and rejects any membership/count mismatch. The current JSON is used
  only for coordinates, Arabic names, daïra hints and explicitly reviewed
  spelling reconciliation; its five-digit `post_code` is retained as
  supplemental metadata and is not represented as an official CGN code.
- France uses the official **INSEE COG 2026** CSV bundle, importing every
  `TYPECOM=COM` commune plus region and department parents and preserving the
  official commune code.
- Spain uses the official **INE municipality register as of 1 January 2026**,
  importing all 8,132 municipalities, 52 provinces and 19 autonomous-community
  parents. The five digit province+municipality code and check digit are
  preserved.
- Germany uses the official **Destatis GV-ISys extract for 30 June 2026**,
  importing 10,749 politically independent/statistically equivalent
  municipalities, 16 states and 401 district parents. Uninhabited
  municipality-free `Textkennzeichen=66` rows are excluded; the two inhabited
  `Textkennzeichen=65` rows are retained. The eight-digit AGS is preserved.
- Coordinates for France and Spain come from two official supplements, joined
  by official code and never by name. France: Etalab's **geo.api.gouv.fr**
  communes endpoint (built from IGN Admin Express), keyed by INSEE code; the
  town hall point (`mairie`) is used, the commune centre only when a commune
  has none. Spain: Eurostat **GISCO LAU 2024** boundaries, keyed by
  `ES_<INE code>`; GISCO publishes boundaries only, so the point is the area
  centroid of the municipality's largest part (moved onto the part when the
  centroid falls outside it). A catalogue city missing from its supplement, a
  repeated code, or a point outside a plausibility box is a hard error. Each
  supplement's SHA-256 is recorded in `sources`, its digest prefix is
  appended to the row's `source_version` (`+GEOAPI-…`, `+GISCO-LAU-2024-…`),
  and `metadata.coordinate_authority` names the source and basis. The
  normalizer refuses a manifest in which any DZ, FR, ES or DE locality lacks
  coordinates.
- Airports use the maintained **OurAirports** CSV. The conservative V1 policy
  includes only large/medium/small airport records explicitly marked
  `scheduled_service=yes`. Closed fields, heliports, seaplane/balloon/glider
  sites, military/private records without scheduled service and unsupported
  types are excluded. The observed extract yields DZ 31, FR 49, ES 42 and DE
  39 (161 total).

Every airport has a reviewed canonical administrative parent: Algerian wilaya,
French region, Spanish autonomous community or German state. OurAirports
municipality text remains metadata and never becomes a locality identity.
`airport_locality_mappings_2026.json` contains seven separately inspectable
high-impact served-city policies (ALG, CDG, ORY, BCN, MAD, FRA and MUC) and
four distinct physical-locality relationships. Of the other 154 selectable
airports, 91 use the maintained stable-ID source-context override table for
commercial semantics or ambiguous municipality nomenclature (R3F moved 25 of
them from the host village to the city travellers name, and made HHN serve
Lautzenhausen rather than Frankfurt), and 63 resolve uniquely from source
municipality context. An ambiguous or missing resolution
is a hard normalizer error, not an airport display-name guess. The output gate
also requires the exact country counts (DZ 31, FR 49, ES 42, DE 39) and one
primary `served` mapping for every airport.

For the four launch countries, the verified manifest contains 56,134 places, 4,362 source-backed or explicitly
reviewed alternate names and 165 airport/locality relationships: 161 primary
served mappings plus
four physical-context mappings. Thus all 161 active/selectable airports have a
deterministic matching locality. CDG and ORY resolve to Paris; ALG resolves to
the canonical Alger Centre commune under the reviewed commercial Algiers
policy. The checked mapping is imported as data and can be revised without
changing airport identity.

Reviewed mapping rows may define `served_locality_aliases` when the mapping's
source evidence establishes a commercial-city name that the locality source
does not carry. The normalizer projects these as ordinary alternate-name rows
with mapping provenance. ALG currently contributes the OurAirports/reviewed
English `Algiers` alias to Alger Centre. This field is opt-in: airport display
names and raw municipality hints are never parsed into aliases automatically.

## The GeoNames countries (2026-12-15)

Eleven more countries are in the catalogue so that the database is ready
before they launch: Great Britain (the whole United Kingdom, `GB`), Portugal,
Türkiye, the United Arab Emirates, China (mainland; Hong Kong, Macao and
Taiwan are not included), Qatar, Saudi Arabia, Canada, the United States,
Morocco and Tunisia. They are offered in the app alongside the four original
launch countries (`_launchCountries` in the place picker and the
`Launch countries` invariant cover all fifteen).

Their source policy is different from the launch countries', and it is the
first thing to review:

- **Towns** are the GeoNames **cities1000** populated places (every place of
  1,000 or more people), keyed by `geonameid` (`source = geonames`). The
  official national registers were not reachable from the environment that
  built this release, so GeoNames is the one source for all eleven. Metro
  districts that GeoNames lists as their own places (Brooklyn, Kadıköy,
  Westminster) are their own towns, as French arrondissements are not.
- **Parents** are the ISO 3166-2 first-level subdivisions (iso-codes 26.2.16,
  `source = iso-3166-2`), with a reviewed GeoNames admin1 crosswalk in
  `new_countries_2026.json`. A GeoNames town in an admin1 the file does not
  map is a hard error. GeoNames' Western Sahara rows are not imported; the
  Moroccan regions keep the towns GeoNames files under them.
- **Airports** follow the same OurAirports rule as before (large, medium or
  small, `scheduled_service=yes`). Each airport serves one town, chosen in
  this order: a reviewed override in `new_countries_2026.json`; a town named
  by the OurAirports municipality within 60 km (the nearest town of that
  exact name, or the largest town that lists it as an alternate name); the
  largest town within 25 km. An airport with none of these is left out
  (`--left-out-report` lists them), because an airport without a served
  town can never match. 1,064 airports are in, 295 are left out, mostly
  remote strips in Alaska and northern Canada.
- **Clocks.** Single-zone countries get their zone from
  `backend/monolith/apps/locations/time_zones.py` (China is on Beijing time
  everywhere). The United States and Canada carry the GeoNames zone on each
  town, corrected to the zone1970.tab name, and each airport carries its
  nearest town's zone; the app accepts only the reviewed zones for each.

They are added to the shipped manifest in patch mode, which keeps the launch
countries byte for byte:

```text
python3 -I tools/geography/normalize_sources.py \
  --patch-manifest backend/monolith/apps/locations/data/geography_manifest_2026.json.gz \
  --add-countries --geonames-cities <cities1000.txt or geonamescache cities1000.json> \
  --ourairports <airports.csv> --left-out-report <left_out.json> \
  --gzip --output <new manifest.json.gz>
```

Running it again on its output changes nothing. The release was built from
geonamescache 3.0.2's `cities1000.json` and OurAirports at commit `b7e947c`;
both digests are in the manifest's `sources`.

## Reviewed names and corrections (R3F, 2026-12-04)

Two reviewed files sit beside this tool and are applied by
`apply_reviewed_place_data`, both at the end of a full build and by
`--patch-manifest`:

- `catalogue_corrections_2026.json` fixes a swapped Algerian commune pair, town
  points hundreds of kilometres off, four Algerian airport wilayas and the
  Arabic names that travelled with them. A row states the name its record must
  carry (`expect_name`) or already carries (the corrected value), so a row can
  never land on the wrong record; applying the file twice changes nothing.
- `place_names_2026.json` holds checked English, French and Arabic names for 206
  places and 135 airports. A language key exists only where a reader of that
  language expects a different name from the official one. The names become
  `display_names` on the place (the server's read-time projection) and
  language-tagged alternate names for search, so "Munich", "ميونخ" and
  "Algiers" find the same record. A reviewed name equal to an existing
  alternate or the official name under the server's search normalization adds
  nothing.

Arabic alternate names are cleaned of tatweel and the invisible direction marks
the Algerian supplement carries. A European place with no checked Arabic name
shows its official spelling and is listed in
`docs/PLACE_NAMES_ARABIC_REVIEW.md` for a native speaker.

## Names for the new countries (2026-12-15)

`new_country_names_2026.json` gives Arabic and French display names to the
eleven new countries' places, in the same format as `place_names_2026.json`.
Both files are applied together; a place or airport named by both is refused.
Every row carries `review: "checked"`, and its `about` text says how it was
made:

- All 264 regions have an Arabic name; 50 have a French one. They start from
  CLDR `subdivisions` (all marked provisional there) and were read through by
  hand. Morocco's twelve regions are named by hand, since CLDR still lists the
  2009 regions.
- 1,580 towns have an Arabic name and 68 a French exonym (Londres, Fès,
  Dubaï). An Arabic name is taken where the dr5hn countries-states-cities
  dataset (v5.2.0, ODbL) and a GeoNames Arabic alternate agree, but only for
  towns in Arabic-speaking countries, towns of 50,000 or more and towns served
  by an airport, and each was read against its official spelling. Big towns
  without such agreement were named by hand.
- 375 airports have a French name and 281 an Arabic one: 42 hubs by hand, and
  the rest composed from their served town
  when the airport's name is exactly "<town> International/Regional/Municipal
  Airport" ("Aéroport international de Dubaï", "مطار دبي الدولي").

Everything else keeps its official spelling, as the R3F rule says: the
catalogue never invents a translation. The digests of the CLDR, dr5hn and
GeoNames files used are in the names file's `sources`. Because dr5hn is under
ODbL, names that came from it carry its attribution and share-alike terms.

The runtime rule is intentionally small: a locality matches itself and an
airport matches its single active primary served locality. Preferred exact
`Location` coordinates are operational details only and never participate in
that identity comparison. Nearby/radius compatibility is not implemented.

Phase 8F-F2 reuses those imported `served` rows for search recommendations. A
city query returns its direct canonical locality first and may add up to three
airports whose active mapping serves it. If a matched locality has no served
airport row but does have reviewed coordinates, the API may recommend an active
selectable airport within 100 km; it computes Haversine distance against the
bounded airport subset for the selected country. This fallback is not written
back to the catalogue and never participates in matching. F2 adds only the
reviewed ALG `Algiers` locality alias described above; airport identities,
associations and matching mappings are unchanged.

## Belgium, the Netherlands, Italy and Switzerland (2026-12-17)

Four more GeoNames countries, built by the same patch command and rules:

- **Parents:** Belgium's three regions (BRU, VLG, WAL; OurAirports' ten provinces are aliased to
  them), the twelve Dutch provinces (GeoNames admin1 codes crosswalked), Italy's twenty regions
  (crosswalked from GeoNames' 01 to 20) and the twenty-six cantons. The Netherlands' Caribbean parts
  (AW, CW, SX, BQ) are not included.
- **Airports:** 57 in, none left out. Overrides make BRU and CRL serve Brussels, MXP, LIN and
  BGY Milan, TRN Turin, VBS Brescia, TRS Trieste, VRN Verona, AOI Ancona, CRV Crotone and LUG Lugano.
  An airport serves one city: a parcel for the town of Charleroi or Bergamo is a partial match for a
  flight there, or a full one when the trip adds the drive into the town.
- **Names:** every region in Arabic from CLDR (prefixes removed, a few corrected), 229 towns in
  Arabic and 96 French exonyms written by hand and checked against GeoNames' Arabic alternates
  (dr5hn could not be fetched), English names for eight towns GeoNames spells locally, and all 56
  airports with an IATA code.
- **Counts** (regions/towns/airports): BE 3/1,735/5, NL 12/1,524/5, IT 20/10,051/42, CH 26/1,425/5.

## What ships in the release

Downloads are still not committed as migrations, and the normalizer's raw
source files are still not committed at all. From Phase 8E the *reviewed
output* is: `backend/monolith/apps/locations/data/geography_manifest_2026.json.gz`
is the manifest above, gzipped deterministically (34.0 MB of JSON, 1.50 MB
packed, for the launch countries; 2.5 MB packed with the eleven GeoNames
countries), and it ships inside the container image.

That reverses the earlier "keep it entirely out of the release" position, for
one reason: the Phase 8C write contract refuses a DeliveryRequest or a Journey
that does not reference a canonical `Place`, so a deployment with code and no
catalogue is a deployment on which nobody can create anything. Keeping the data
outside the artefact made the catalogue a separate manual step that the release
identifier could not vouch for. Now one commit carries the code and the exact
reviewed data, and `apps/locations/tests/test_geography_release_data.py` pins
the manifest's content digest so an unreviewed upstream refresh fails the suite
instead of reaching a phone.

The deployment applies it once:

```text
python manage.py import_geography --skip-if-current
```

With no `--manifest`, the command reads the bundled artefact. `--skip-if-current`
compares the manifest's uncompressed-content SHA-256 against
`locations_geography_catalogue_import` and returns after one indexed read when
they match — which is every boot after the first, so the import is never
destructive or expensive on a repeat. On the VPS it is an explicit, locked
maintenance operation (`infra/vps/vps` runs `runtime.py maintenance
import_geography`), never part of container start. The import is one transaction: until it commits, the catalogue
reads as its previous state, never as a half-built one. Rehearsed on
PostgreSQL 16 at 145.7 s and a 280 MB peak for the first import, 2.9 s for the
skip.

To refresh only the coordinates of the reviewed manifest, without pulling
newer identity sources or airports:

```text
python tools/geography/normalize_sources.py --download --source-dir <dir> \
  --supplement-coordinates backend/monolith/apps/locations/data/geography_manifest_2026.json.gz \
  --gzip --output <new manifest.json.gz>
```

It changes coordinates, their provenance and `generated_at` only, and runs
the full validation. The November 2026 FR/ES coordinates were added this way.

To publish a revised catalogue: regenerate the manifest, gzip it with
`mtime=0` so the artefact is reproducible, replace the bundled file, update
`REVIEWED_MANIFEST_SHA256` in the release-data test in the same commit, and
deploy. The new digest is a new marker row, so the next boot applies it.

Store reviewed manifests/checksums
in the operator's release artefact store when licensing or reproducibility
requires retention. Source/version metadata is persisted on every catalogue
row and alternate name; the generated manifest records a SHA-256 for every
input file, and volatile supplements include their digest in `source_version`.
