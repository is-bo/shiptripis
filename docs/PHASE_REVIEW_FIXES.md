# Review fixes (2026-12-21)

Fixes for the independent review of `codex/wassla-next`, with Ismail's decisions of 2026-12-21.
No migration, new setting, deployment or live change.

## What changed

| Item | Rule now | Where |
| --- | --- | --- |
| Declared value | A counted product outside `documents` needs a value above zero. The server answers `min_value`; the form shows the same message. An envelope or a `documents` product may still be zero. | `apps/parcels/products.py`, `product_editor.dart` |
| Quantity | 1 to 999 on the server and in the app, in English, French and Arabic. | same files, `app_*.arb` |
| Category names on trips | A code such as `dry_food` is never shown. The trip page and the review step say they are loading, then show the names. If the names cannot load, they are left out and a retry is offered. The saved choices are still sent. | `CarryRefusalLine` in `journey_form_steps.dart`, `journey_route_draft.dart` |
| Staff forms | Category forms ask for the two-step code when they open. The payout page only asks when someone wants to cancel. If the code runs out while typing, the form comes back filled in after the new code. | `console_two_step.py`, `console_catalogue.py`, `console_manual_payout.py` |
| Product descriptions | A signed-in member who can open a parcel reads each product's description, before and after accepting. Guests, public cards and the delivery list never carry it. | `traveler_product_lines` in `apps/parcels/projection.py`, `product_lines.dart` |
| Product proof in a dispute | Staff who handle the dispute can open the parcel's proof while it is active. | `dispute_proof` in `console_requests.py`, `dispute_detail.html` |
| Branch images | The 834 images this branch added under `docs/mobile-ux/` and `docs/screenshots/` are removed. The documents link to them at commit `20e2eb4d`. | `docs/` |
| Release | The new app and the new server go out together, then staff turn on approval for Medicine. | [release handoff](handoff/FINAL_PRE_REDESIGN_2026-12-20.md) |

## Rules worth knowing

- **What is kept when a code runs out.** Only named form fields, in the server-side session: one
  form at a time, for the same person and page, given back once, ignored after an hour. A payout
  keeps the reason only. Its confirmation must be ticked again. Nothing is kept in the browser or
  in logs. A category edit keeps the version it was opened on, so it still cannot overwrite a
  colleague's newer change.
- **Who opens a proof in a dispute.** `view_disputes` plus `manage_disputes` or `resolve_disputes`:
  Operations, Trust & Safety, Finance and Super Admin. Support can read a dispute but not handle
  it, so it cannot open the proof. Never on their own case. The rule is checked again under lock
  after the file is read. Each opening writes `dispute.proof_viewed`. Deletion dates do not change.
- **What a traveler never receives.** The declared value, the tracking number on the request, and
  anything about a proof.

## Checks

The new and rewritten tests are listed in the pull request. The changed app screens were rendered
at 360 px in English, French and Arabic, light and dark. The dispute and payout pages were rendered
at 1280 and 390 px. No real phone or live server was used.

## Known limits

- A payout cancellation checks the code a second time under its locks. If the ten minutes end in
  that instant, the cancellation is refused and the reason must be typed again. Nothing is cancelled.
- A description is free text, like the handling notes travelers already read.
