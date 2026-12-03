# S2: "What's inside?", sizes and the price explanation (N-03, N-04)

Second-round test findings of 2026-12-02, group S2. Review: "Second-round test findings: review"
(N-03 and N-04 sections, decisions 1 to 3). Built by DeepSeek workers at max effort, planned,
reviewed and integrated by the lead (Opus). Builds on the S/T-series posting work (#90). Nothing is
deployed by this change. No schema change: `parcels.0015` only renames a choice label and
`core.0011` adds a business-settings revision, so `schema.sql` is unchanged.

The review found that size pricing already existed (pricing weight = the larger of the real weight
and length × width × height ÷ divisor, rounded up to 0.5 kg) and that capacity already counted the
real weight only. The work was to make size asked where it matters, move the divisor, put it on the
console, and show the sender and the traveler why a parcel costs what it costs.

## N-03: the description is optional

- **Server:** `description` is optional for every category (`DeliveryV1CreateSerializer`,
  `DeliveryRequest.clean`). The title stays required (max 160): it is the "What's inside?" line. The
  five safety declarations and the prohibited-items rule are unchanged.
- **App:** the posting form asks "What's inside?" ("For example: 2 jeans and a jacket") and no longer
  has a description field; it does not send one. The optional note is the existing handling-notes
  field, now "Anything the traveler should know?". The sender's request detail shows it as "Note".

## N-04: size, packaging and pricing

### When the size is asked (server rule, one helper)

`parcels.serializers.validate_category_facts` is the one rule, used by the create call and the draft
quote (`POST /api/parcels/pricing-quote`), which used to repeat it:

| Category | Weight | Size |
| --- | --- | --- |
| Documents | refused | refused (unchanged) |
| Box (`small_box`, label renamed from "Small box") | required | required: `dimensions_required` |
| Electronics | required | required: `dimensions_required` |
| Clothing | required | optional (asked when "It's packed in a box" is ticked) |
| Something else (`other`) | required | optional (asked when "It's packed in a box" is ticked) |

A partial set (one or two sides) is still refused. The server cannot see packaging, so for clothing
and other it accepts both answers; the tick is how the app asks.

### How the size is asked (app)

A three-way choice: **Small** (about a shoebox, 30 × 20 × 15 cm), **Medium** (about
40 × 30 × 20 cm) and **Exact size** (the three fields). A preset writes its three sides into the
ordinary fields, so the quote and the create call carry plain centimetres. Box and Electronics always
show it; Clothing and Something else show "It's packed in a box" and ask for a size only when it is
ticked (an unticked parcel sends no size, even if numbers were typed earlier). A kept draft restores
the choice from its numbers.

### The divisor: 6,000, on the console

- New settings revision `core.0011` (`v1-s2-size-pricing-1`): `pricing.volumetric_divisor` 5,000 →
  6,000 (review decision 1). It binds future quotes only; earlier revisions are untouched.
- The console's pricing form has a "Volumetric divisor (cm³ per kg)" field (1,000 to 10,000). Saving
  creates a new audited revision like every other pricing field.
- Example: a 2 kg box of 40 × 30 × 25 cm counts as 5 kg (30,000 ÷ 6,000), so Wassla's weight part and
  a traveler's per-kg price both use 5 kg.

### Capacity is never reduced by the size

Unchanged and now tested: a trip leg's kilos are checked and reserved with the parcel's **real**
weight. A 2 kg box that prices as 5 kg fits a leg with 3 kg free, and its `DealLegAllocation` reserves
2 kg (`test_a_bulky_parcel_reserves_only_its_real_weight`).

### The price explanation

- The posting quote and the per-request pricing now carry `actual_weight_kg`,
  `volumetric_weight_kg` and `chargeable_weight_kg` (the sender's own figures).
- When the size decides the price, the posting price step says "Counts as 5 kg because of its size
  (actual weight 2 kg)" and "Larger parcels take more luggage space." One rule in the app decides when
  (`pricedBySize`, server figures only); the two unused copies of it were merged.
- The offer screen, seen by both people of a proposal, now shows what is inside, the weight and the
  size ("2 kg · 40 × 30 × 25 cm"), the fragile flag, the sender's note, and the same explanation when
  the offer was priced by size. The proposal's `parcel` block carries `title`, `fragile`,
  `handling_notes`, `length_cm`, `width_cm` and `height_cm`; it is shown only to the sender and the
  traveler of that proposal, never on a public card (addendum 4.2 is unchanged).

## Staff helper

`admin_helper/skill/knowledge` (pricing, settings, deliveries, app walkthrough) says the divisor is
6,000 and on the console, which categories need a size, and that the description is optional;
`INSTRUCTIONS.txt` was rebuilt.

## Judgment calls (the review's recommendation was followed; Ismail was not asked)

- **The note is the existing handling-notes field**, not the description: it was already optional and
  labelled "Anything the traveler should know". The `description` column and its optional API field
  stay (dropping a column needs an approved cleanup); the app no longer writes it.
- **No stored "packed in a box" flag.** The server cannot verify packaging, so storing the tick would
  enforce nothing more; a size sent for clothing is the same fact.
- **The traveler sees the size on the offer, not on public cards.** The review said the traveler sees
  the size before accepting; that was not yet true, so the proposal payload now carries it.

## Not done here

- "Biggest parcel I accept" on trips (review decision 5) belongs to the trip work (T2).
- The Find Travelers offer sheet does not repeat the size explanation; the posting step and the offer
  screen show it.
- Checking that a traveler can clearly refuse a parcel that does not match its declaration at pickup
  (the review flagged it as unchecked).

## Checks

Backend: parcels, core, admin console, admin helper, finance deposit, discovery and matching suites run
locally on `test_pg`; full suite on CI. App: `flutter analyze --fatal-infos`, `dart format`, and the
posting, offers, localisation, layout and RTL test files; full suite on CI. Screenshots of the parcel
step and the offer header in English and Arabic at 360 px are on the pull request.
