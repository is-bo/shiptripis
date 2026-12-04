# R3F: place names in English, French and Arabic, and the reviewed place-data corrections

Round 3 finding of 2026-12-04, two changes the owner approved together. First,
the catalogue held one official name per place ("Alger", "Bejaia", "München",
"Coruña, A") and the app showed it in every language: an Arabic reader saw
Latin letters for Algerian towns whose Arabic name the catalogue already had,
and an English reader saw "Alger". Second, a review proved some catalogue rows
wrong: a swapped Algerian commune pair, town points hundreds of kilometres off,
four Algerian airports under the wrong wilaya, and airports that "served" their
small host commune instead of the city travellers name.

The reviewed inputs are `tools/geography/place_names_2026.json` (206 places and
135 airports with checked English, French and Arabic names) and
`tools/geography/catalogue_corrections_2026.json` (the corrected rows). Neither
is editable by the tool; a row names its record by stable source identity, so a
correction can never land on the wrong place.

## Decisions

- **Algiers** stays matched as it is today — the commune "Alger Centre", served
  by ALG — and is shown as "Algiers" in English.
- **A European town without a checked Arabic name** shows its official spelling
  in Arabic and goes on [the review list](PLACE_NAMES_ARABIC_REVIEW.md) for a
  native speaker.
- **An airport serves the city travellers name**, not the host village.
- **Persisted text never localizes.** Only read-time projections use the
  reader's language; stored payloads, snapshots, event rows and audit rows keep
  the official name.

## Generator (`tools/geography/normalize_sources.py`)

- **Served cities.** `AIRPORT_LOCALITY_OVERRIDES` now points the 25 reviewed
  airports at the city they serve: GJL→Jijel, TLM→Tlemcen, ORN→Oran,
  GHA→Ghardaia, ELU→El Oued, LIL→Lille, RNS→Rennes, ETZ→Metz,
  LPY→Le Puy-en-Velay, BSL→Mulhouse, FMO→Münster, LEJ→Leipzig, PAD→Paderborn,
  FKB→Karlsruhe, KSF→Kassel, RLG→Rostock, HHN→Lautzenhausen,
  NOD→Norden, OVD→Oviedo, LCG→A Coruña, LEN→León, EAS→Donostia/San
  Sebastián, ACE→Arrecife, FUE→Puerto del Rosario and GMZ→San Sebastián de la
  Gomera. HHN no longer matches Frankfurt parcels; NOD no longer resolves to
  the Schleswig-Holstein Norddeich.
- **One function, `apply_reviewed_place_data`.** It applies the corrections
  (rename, re-parent, point, Arabic name and metadata overrides; airport
  parents by IATA), cleans every Arabic alternate name (NFKC, tatweel, the
  invisible U+200E/U+200F/U+061C/U+200B marks, ڨ→ق, whitespace), sets
  `display_names` on place rows, and adds each reviewed name as a source-backed
  alternate name so search finds "Munich", "ميونخ" and "Algiers". A reviewed
  name equal to an existing alternate or the official name under the server's
  `normalize_search_name` adds nothing, and a refreshed one drops its own row (that function is copied into the tool,
  named as the original, because the tool runs without Django).
- **`--patch-manifest`.** The raw upstream sources are not in the repository, so
  the release manifest is regenerated from the shipped one: drop the derived
  served mappings, apply the reviewed data, derive the served mappings again
  (now reading the reviewed overrides), record both reviewed files' SHA-256 in
  `sources`, and validate. Running it on its own output is byte-identical.

The regenerated manifest holds 56,134 places (unchanged), 4,362 alternate names
(+528 reviewed names, with Arabic cleaning) and 165 relationships: 161 primary
served mappings plus four physical mappings. Of the 154 derived served
mappings, 91 come from the reviewed override table and 63 resolve uniquely from
source municipality context. `display_names` is present on 1,927 places: all
1,610 Algerian communes and wilayas (Arabic from the supplement), 182 reviewed
European places and 135 reviewed airports.

## Server (`backend/monolith`)

- `Place.name_ar`, `name_fr` and `name_en` (migration `locations.0009`), always
  assigned by the importer from the row's `display_names`, so a name that
  disappears from the catalogue is cleared rather than kept stale. A malformed
  `display_names` refuses the import.
- `Place.display_name` is the one accessor: the column for the active language
  (first two letters) when non-blank, else the official name.
  `Place.display_label` uses it for the place and its parent;
  `Place.official_label` is the stable staff label, and `__str__` returns it.
- A small middleware activates `translation.get_language_from_request` for
  member API requests (paths under `/api/`, excluding `/api/admin/...`). The
  staff API, the staff console and the technical admin keep the default
  language and official names. Every localized answer carries
  `Vary: Accept-Language`, so a cache (the sea catalogue is public for five
  minutes) never serves one language's names to another reader.
- Every member-facing read projection of a place name uses `display_name`:
  city cards (`city_names.py`: Algeria names the wilaya in the reader's
  language; Germany and Spain use the reviewed name when set, else today's
  cleanup; France any other country the reviewed name, else the official one),
  the geography search payload, sea-crossing port cards, the funded route
  summary, matching discovery and compatibility summaries, match parcel
  endpoints, parcel and trip place summaries, the trip progress view and the
  Home questions (`apps/trips/progress.py`) and the schedule change views
  (`apps/trips/schedule_changes.py`).
- Staff surfaces (`apps/admin_panel`) use `official_label`.

## App (`mobile`)

- Every API request carries `Accept-Language` with the locale `MaterialApp`
  resolves (`effectiveLocaleProvider`), read at send time, so a language switch
  applies to the next request. The provider now reads the engine's
  `PlatformDispatcher` rather than `WidgetsBinding`, so repositories can ask
  before the first frame exists (and unit tests without a binding).
- `placeTierWilaya` in English is `"{name} Province"`; French and Arabic keep
  their phrasing.

## Persisted text that deliberately keeps the official name

- `apps/locations/management/commands/import_geography.py` writes the legacy
  `Airport.name` / `Airport.city` from `place.name`.
- `apps/locations/serializers.py` builds the stored `Location.public_label`
  from `canonical_place.name`.
- Stored route snapshots (`apps/deals/arrival.py`) hold place ids only; the
  funded route resolves labels at read time and therefore localizes.
- The trip reminder's notification carries ids and the mode only, no place
  name, so nothing stored depends on the reader's language.

## Tests

- Generator: `tools/geography/test_normalize_sources.py` (each correction kind,
  wrong-record refusal, applying twice, Arabic cleaning, display names, search
  alternates and dedupe, patch mode end to end and idempotent).
- Server: `apps/locations/tests/test_r3_place_names.py` (each read projection
  under ar/fr/en, `ar-DZ,ar;q=0.9`, unsupported language and no header; blank
  column fallback; the DZ Arabic wilaya card; staff console official name;
  staff API path not localized; a stored payload written during an Arabic
  request; the importer's column write and clear). The release-data test runs
  against the regenerated manifest (new SHA-256
  `7738c2adc8db639125c46583824cf439da8192c4fe19b0f6cfb804f5948a54fb`).
  `apps/locations/tests/test_airport_recommendations.py` asserted the old rule
  (official name with no language header) and now expects the reviewed English
  "Algiers". The route-matching canonical-route test passes unchanged.
- App: `test/r3_place_names_test.dart` (the header follows the language switch;
  the English tier label).

## Not in this change

- The Arabic review list is filled by a native speaker; until then those places
  show their official spelling in Arabic.
