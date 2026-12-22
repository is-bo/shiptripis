# Handoff: parcel catalogue, 2026-12-18

Branch `codex/parcel-catalogue`, PR #230 into `codex/wassla-next`. Astra review, DeepSeek Flash
max implementation. Contract: `docs/PHASE_PARCEL_CATALOGUE.md`.

## For the next mobile lead

- The app still uses its old item list. Category keys are stable; staff approval management will
  only add fields to the catalogue API (additive).
- Read `GET /api/parcels/categories[?delivery_place_id]` after the delivery place is chosen. Send
  `products` (1..20 lines) to `pricing-quote` and `delivery/v1`, never parcel totals. Documents-only
  sends no line weights and no dimensions.
- Show warnings for `warning_code`. Dimensions are required for an `electronics` line. A mixed parcel
  needs every line's weight, documents included.
- Posting still needs one staged item photo and a title. Discovery cards carry `category_keys`, and
  `?category=<root>` filters discovery requests.
- Non-owner parcel detail omits `tracking_number` and `declared_value_eur_cents`. Changed by the
  owner on 2026-12-21: its `products`, the proposal and the deal detail give the allowlisted line
  (category, labels, description, quantity, weight), never a value or a proof.
- Open: staff category management and approval are not built. `requires_approval` is refused on
  posting and currently always off.
