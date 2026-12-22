# Handoff: parcel picker mobile, 2026-12-19

Branch `codex/parcel-picker` into `codex/wassla-next`. Flutter only. Contract:
`docs/PHASE_PARCEL_PICKER.md`.

## State

- Catalogue model (`domain/parcel_catalogue.dart`), product editor and proof widget
  (`features/requests/product_editor.dart`, `product_proof.dart`), request create/detail/posting
  payment, checkout refusal, Browse category chips and offer product labels are implemented.
- Localized strings added to `app_en/fr/ar.arb` and generated localization files.
- `file_selector` added for PDF proofs (`pubspec.yaml` and lock).
- Contract notes: `proof_id` is sent only on the create body of any line with a proof prompt.
  A null category `default_weight_kg` uses the marketplace weight increment once. A documents-only
  parcel of direct Documents lines gets an automatic title. Trip category exclusions are root keys
  enforced on any product line. Stored envelope snapshots carry `total_weight_kg: null`, and
  `isEnvelope` is read from that null weight because actual lines always carry a weight.

## Before release

- Server dependency: #230 merged. Staff approvals, proof endpoint/refusal and weight rules must be
  approved and go live together with the app.
- The GitHub CI gate is recorded on the pull request.
- The item photo and proof are separate uploads. No staff category management or mobile prompts.
