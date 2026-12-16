# NC: eleven more countries in the geography catalogue (2026-12-15)

The owner asked for the database to be ready for Great Britain, Portugal, Türkiye, the United Arab
Emirates, China, Qatar, Saudi Arabia, Canada, the United States, Morocco and Tunisia, with towns and
airports, each airport linked to the town it serves like the rest of the app, and matching working on
them. Prepared by Claude (Opus) in Claude Duet. Nothing is deployed or imported by this change, and the
new countries are **not offered in the app yet**: the place picker's `_launchCountries` and the
`Launch countries` invariant are the owner's to change.

## What changed

- **Catalogue.** `geography_manifest_2026.json.gz` gains the eleven countries (91,890 places in 15
  countries, 1,225 airports, every airport with one primary served town). The launch countries' rows
  are unchanged byte for byte. Source policy, the served-town rule and the rebuild command are in
  `tools/geography/README.md`; the reviewed inputs are `tools/geography/new_countries_2026.json`.
- **Clocks.** `apps/locations/time_zones.py` knows the nine single-zone countries (with the Azores and
  Madeira boxes for Portugal). The United States and Canada take the zone stored on each place,
  checked against the country's reviewed zones; `Place.time_zone` passes it through.
- **Road networks.** `apps/trips/transport_rules.py` and its mirror
  `mobile/lib/domain/transport_rules.dart`: Portugal joins `eu-continental-west`, Tunisia joins
  `dz-maghreb`, the United States and Canada share `north-america`, and Saudi Arabia, Qatar and the
  UAE share `gulf-arabia`. Great Britain, Türkiye, Morocco and China stay undeclared, so a road leg
  across their border is refused and must be a flight (Morocco's land border with Algeria is closed;
  the Channel Tunnel is a rail shuttle).
- **Tests.** The release-data test pins the new digest, the per-country counts, sample distances and
  the hub airports' served cities. `apps/matching/tests/test_new_country_catalogue_matching.py`
  imports the shipped rows for ten cities and their airports and matches flights (JFK to LHR, DXB to
  DOH, IST to CMN, LIS to TUN, RUH to DXB), a Toronto to London trip by road then air, and checks the
  road refusals. The geography tool tests cover the served-town rule.

## Open questions for the owner

1. **"England" is prepared as the whole United Kingdom** (one country, `GB`, four nations as regions).
2. **Launch:** which cities first, and when to switch each country on in the app.
3. **Money:** Stripe Connect payouts reach FR, DE and ES only (`CONNECT_COUNTRY_CEILING`). Currencies,
   fees and payouts for the new countries are untouched and need a decision.
4. **Legal and payment constraints** to check before a launch in China and the Gulf (ID checks,
   payment rails, customs and courier rules).
5. **Road networks:** confirm the groups above, and whether any route (Morocco to Spain by ferry,
   Great Britain by the Channel) should be offered.
6. **Arabic and French names:** all 264 regions, 1,580 towns and 281 airports now read in Arabic,
   and 50 regions, 68 towns and 375 airports in French (`tools/geography/new_country_names_2026.json`,
   described in `tools/geography/README.md`). They were checked by hand against their official
   spelling, not by a native Arabic reader; a native review is still advised. Smaller towns keep their
   official spelling. The app names the eleven countries in English, French and Arabic.
7. **Left-out airports:** 295 scheduled airports with no town of 1,000 people within reach are not in
   the catalogue; GeoNames cities500 could bring some back.

## Deploying it later

The first `import_geography --skip-if-current` after this lands imports about 36,000 more places in
one transaction, so it takes longer than the 2.5 minutes the launch catalogue took. It runs in the
deploy's locked maintenance step, as before.
