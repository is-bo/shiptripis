# NC2: Belgium, the Netherlands, Italy and Switzerland (2026-12-17)

The owner asked to add Belgium, the Netherlands, Italy and Switzerland, the European countries with
large Moroccan and Algerian communities that the catalogue did not have yet, in a new pull request on
the same model as NC (`PHASE_NC_NEW_COUNTRIES_CATALOGUE.md`). Prepared by Claude (Opus) in Claude Duet.
Nothing is deployed, built or imported by this change.

## What changed

- **Catalogue.** `geography_manifest_2026.json.gz` gains the four countries: 106,743 places in 19
  countries and 1,282 airports, every airport with one primary served town. The fifteen earlier
  countries' rows are unchanged in content and order. Per country (regions/towns/airports):
  BE 3/1,735/5, NL 12/1,524/5, IT 20/10,051/42, CH 26/1,425/5. Parents are the ISO 3166-2 first level
  (Belgium's three regions, the twelve Dutch provinces, the twenty Italian regions, the twenty-six
  cantons). The Netherlands is the European part only: Aruba, Curaçao, Sint Maarten and the Caribbean
  Netherlands are not included. No scheduled airport was left out.
- **Served towns.** Reviewed overrides in `tools/geography/new_countries_2026.json` make BRU serve
  Brussels (not Zaventem), MXP and LIN serve Milan, BGY Bergamo, TRN Turin, VBS Brescia, TRS Trieste,
  VRN Verona, AOI Ancona, CRV Crotone and LUG Lugano. Charleroi airport (CRL) serves Charleroi, as
  Frankfurt-Hahn serves Lautzenhausen: a parcel for Brussels does not match a flight into Charleroi.
  OurAirports files Belgian airports under the ten provinces; they are aliased to their regions.
- **Names.** `tools/geography/new_country_names_2026.json` gains 321 place rows and 56 airport rows:
  every region in Arabic (French where it differs), 229 towns in Arabic, 96 French exonyms (Anvers,
  Gênes, Bâle, La Haye), eight English names where GeoNames uses the local one (Ghent, Bruges,
  Lucerne, St. Gallen, Sion, Ypres, Syracuse, Zurich), and all 56 airports with an IATA code in French
  and Arabic. The dr5hn dataset could not be fetched, so the town names were written by hand and
  checked against GeoNames' Arabic alternate names. `docs/PLACE_NAMES_ARABIC_REVIEW.md` lists the ones
  a native reader should check.
- **Clocks and roads.** `time_zones.py`: Europe/Brussels, Europe/Amsterdam, Europe/Rome, Europe/Zurich.
  `transport_rules.py` and its Dart mirror put all four in `eu-continental-west` with France, Spain,
  Germany and Portugal, so Amsterdam to Brussels or Milan to Zurich can be driven, and Rome to Tunis or
  Amsterdam to London cannot.
- **In the app.** The place picker's `_launchCountries` and the `Launch countries` invariant now cover
  nineteen countries, as main already offers every catalogue country. The app names the four in
  English, French and Arabic.
- **Payouts.** Owner's rule (17 Dec 2026): euro countries are paid by Stripe as usual; the UK, the
  US and Canada by Stripe with conversion; the UAE and countries without Stripe by manual transfer.
  Belgium, the Netherlands and Italy join `CONNECT_PAYOUT_CURRENCY` in euros. Switzerland joins it in
  Swiss francs (`"CH": "chf"`), the same way as Canada: transfers leave in euros, Stripe converts them
  on arrival, and the bank payout pays the francs that arrived. Stripe allows a platform in the EEA
  to pay connected accounts in Switzerland (cross-border payouts). Migration
  `finance/0047_stripe_swiss_francs` lets `fin_disbursement_rail` and the execution guard accept CHF;
  the schema contract is regenerated.
- **Tests.** The release-data test pins the new digest, counts, distances, hub served towns and names.
  `apps/matching/tests/test_be_nl_it_ch_catalogue_matching.py` matches CMN to BRU, AMS to CMN, TUN to
  FCO, MXP to BRU, GVA to LHR and CMN to CRL, an Amsterdam to Casablanca trip by road then air, and the
  road rules. Finance tests cover the new Stripe ceiling, the four countries' payout currencies and a
  Swiss payout of the francs that arrived.

## Open questions for the owner

1. **Charleroi and Bergamo:** CRL serves Charleroi and BGY serves Bergamo. Say if either should count
   as Brussels or Milan for matching.
2. **Switzerland is outside the EU customs union:** road legs into it are allowed like the rest of the
   network; say if parcels across that border need a warning.
3. **Local spellings:** search matches the official, English, French and Arabic names. Italian and
   Dutch forms that differ (Milano, Napoli, Antwerpen) are not searchable yet.
4. **Arabic names:** checked by hand, not by a native reader (see the review list).

## Deploy steps (owner's OK needed; not done here)

1. Add BE, NL, IT and CH to `STRIPE_CONNECT_ALLOWED_COUNTRIES` on the server, and to the countries
   where connected accounts can be onboarded in the Stripe dashboard (test, then live). Run one test
   onboarding for Switzerland with a franc bank account before switching it on in live.
2. Run migrations (`finance/0047` changes a check constraint and a trigger function).
3. The first `import_geography --skip-if-current` imports about 15,000 more places in the locked
   maintenance step.
4. An app build is needed for the picker, names and road rules to reach phones.
