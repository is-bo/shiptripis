# Parcel catalogue and product declarations (2026-12-18)

Server-managed parcel categories replace the fixed item list. Senders declare 1 to 20 product
lines on quote and posting. The server validates, sums the lines once and freezes labels.

## Public catalogue

`GET /api/parcels/categories[?delivery_place_id]` is public (`AllowAny`, public read throttles)
and answers `{"categories": [{key, labels: {en, fr, ar}, icon, sort_order, warning_code, children}]}`.
`delivery_place_id` must name an active place, else 400 `invalid_delivery_place`. With a place,
rows filter by destination country: inactive roots and blocked countries are hidden, all-ineligible
roots drop, and a childless root is selectable. `warning_code` is `medicine`, `perfumes` or null.

## Product input (quote and posting share it)

`POST /api/parcels/pricing-quote` and `POST /api/parcels/delivery/v1` both take `products`: 1 to 20
lines with exactly `category` (root key, max 32), optional `subcategory` (max 32), `quantity`
(1..999), optional/null `total_weight_kg` (0.01..100.00, 2 dp) and `total_value_eur_cents`
(0..100000000; 0 is accepted only on an envelope line or under `documents`, any other line answers
`min_value`). Unknown line fields are refused. Line totals cover every unit, never parcel totals.

- A root with children needs an eligible child (grouping roots are not selectable directly). Bad
  keys answer `invalid_category` or `invalid_subcategory`. `requires_approval` rows are refused.
- The server sums weight and value once: weight ≤ 100 kg, value ≤ 1,000,000 EUR. Summary
  `category`/`item_type` is the first non-documents root, or `documents`. The snapshot keeps each
  line's keys and labels.
- Documents-only sends no line weights (`documents_have_no_weight`) and no dimensions
  (`documents_have_no_dimensions`), keeping the policy weight step. A mixed parcel needs every
  line's weight, documents included.
- Electronics requires all three dimensions (`dimensions_required`) even with another line. Sides
  are 0.01..500.00 cm, given together or all empty.

## Stored facts and payloads

- Posting needs `title` (max 160) and exactly one staged item photo (`item_photo_media_id` from
  `POST /api/parcels/media`) in the same commit. `products` cannot change after posting.
- Owner payloads keep `products`, `tracking_number` and `declared_value_eur_cents`. Non-owner
  payloads omit `tracking_number` and `declared_value_eur_cents`.
- Changed by the owner on 2026-12-21: anyone who may open the parcel while signed in reads
  `products` as `category`, `category_labels`, `subcategory`, `subcategory_labels`, `description`,
  `quantity` and `total_weight_kg` (request detail, proposal and its list row, deal detail), never
  declared value or proof. Guests, public cards and the deal list get none of it.
- Public cards expose `category` and `category_keys` (ordered unique root keys, or the summary
  category for snapshot-less rows). Discovery `?category=` filters by either.
- Compatibility compares `refused_categories` with `category_keys`: any refused root refuses the
  parcel, so a mixed parcel is not judged by its summary category alone.
- Idempotency: retrying `idempotency_key` returns 200 with the original pricing and frozen labels
  even if the category is disabled or relabelled. Changed lines conflict with 409 `idempotency_key_reused`.
  Locking re-checks the catalogue under `FOR UPDATE` after the replay check.
- `get_category_display()` reads stored labels with zero queries, falling back to the raw key.

## Staff management: pending

No console endpoint or UI manages `ParcelCategory` yet, so rows change only by migration or DB.
`requires_approval` defaults to `False` (refused on posting), `blocked_destination_countries` to `[]`, nothing toggles them.

## Migrations and checks

- `parcels/0019_deliveryrequest_products_and_more` adds `DeliveryRequest.products`, removes static
  choices and widens `item_type` to 32, and creates `parcels_category`.
- `parcels/0020_seed_parcel_categories` seeds 19 rows (7 roots, 12 children) with en/fr/ar labels,
  and regenerated `backend/contracts/sql/schema.sql` carries `parcels_category`.
- Targeted PostgreSQL runs passed 149 and 146 tests. Ruff clean.
