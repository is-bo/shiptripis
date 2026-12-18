# Parcel picker mobile (2026-12-19)

Branch `codex/parcel-picker` into `codex/wassla-next`. Flutter only. Builds on server #230
(`docs/PHASE_PARCEL_CATALOGUE.md`). Staff approvals, proof and weight rules must be live
server-side before release. No build, deploy or live config.

## Public categories

- `GET /api/parcels/categories[?delivery_place_id]` is public. A new destination reloads it.
- Browse requests shows root category chips and sends `?category=<root>`. Trips never send it.
- Grouping roots are not selectable. A vanished or non-selectable node is refused with the
  localized "no longer available" wording, never a raw key. Labels come from stored en/fr/ar.

## Products, quote and create

- Both `pricing-quote` and create send `products` (1..20). Parcel totals are never sent.
- A line carries `category`, optional `subcategory`, `quantity`, `total_weight_kg` and
  `total_value_eur_cents` — actual totals across every unit. One shared dimensions set serves the
  parcel. It is required when any line is electronics and omitted for documents-only.
- Trip category exclusions are root keys and are enforced on any product line.
- `weight_mode == 'envelope'`: no quantity or weight on the wire, value 0, at most one per parcel,
  priced at the category's `default_weight_kg`. A null `default_weight_kg` uses the marketplace
  weight increment once. Mixed parcels keep every line's typed values.
- Stored snapshots carry `total_weight_kg: null` and `quantity: 1` for an envelope and a weight
  for every actual line, so the app reads `isEnvelope` from the null weight.
- `proof_id` is sent only on the create body, for any line whose category has a proof prompt,
  envelope or actual, and never on the quote. Proof files are JPEG, PNG or PDF sniffed from bytes,
  up to 10 MiB, staged with `POST /api/parcels/proofs` (multipart `file`). The proof picker is
  marked "Visible to Wassla reviewers only".
- Posting still requires one item photo and a title. A documents-only parcel made of direct
  Documents lines gets an automatic title from its category.

## Warnings, refusals and states

- `warning_code` (`medicine`, `perfumes`) renders localized warnings. `requires_approval` shows
  the staff-review notice before and after payment.
- A catalogue or product refusal on quote/post re-fetches categories, drops staged proof ids on a
  proof refusal and asks the sender to reload/reselect.
- `pending_approval`: paid parcel awaiting staff review — shown as awaiting approval, no offers,
  no Boost, not published, cancellable. `rejected`: refund label (`Refund pending`, `Refunded`)
  follows the server payment order only. No amount on the rejected detail card.
- Checkout refusal `order_not_collectable` with `reason: proof_required` replaces the chooser with
  a sticky notice. The sender cancels the unpaid parcel and posts it again manually.
- Dark, EN/FR/AR, RTL, 360 px, keyboard and enlarged text are covered by the widget tests.

## Tests and QA

- `parcel_catalogue_test.dart`, `parcel_product_editor_test.dart`, `parcel_approval_test.dart`,
  plus updated posting, checkout, browse and quote tests. `picker_capture.dart` (not CI) renders
  real fonts at 360 px (en/fr/ar, light/dark, keyboard, 150 %) to `D:/Temp/wassla-picker/screens`.
- The GitHub CI gate is recorded on the pull request.
