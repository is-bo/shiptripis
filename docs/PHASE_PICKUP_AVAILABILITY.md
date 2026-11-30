# Pickup availability matching

## Handoff status — November 30, 2026

**Work in progress.** This checkpoint preserves the investigation, server and mobile changes, and regression tests. It branches from Wassla main at `a36a0e42ba063c1a48cf48b84c24beceeb33327d`. The initial workspace checkout was an older ShipTrip revision that lacked the current interest and discovery flows. Use this branch to resume.

The owner's follow-up is a product requirement: even when pickup or delivery dates conflict, show the trip or parcel, identify the conflict and let the parties discuss or change the timing. Keep the other eligibility checks and require workable terms before committing a delivery. The mobile scenarios below describe the intended acceptance criteria. Final mobile and integration verification are still pending.

## What changed

The engine previously treated the boarding leg's departure as the parcel handover. Both database candidate searches also required overlap between travel and parcel readiness. Those three comparisons hid trips that could collect a parcel before departure.

A direct match needs a future instant shared by the sender's pickup window and the traveler's time at the pickup stop. The traveler can collect before the first leg leaves. At a transfer, the preceding arrival sets the earliest possible pickup. A declared stop handover window can narrow these times. Endpoints are inclusive and the server compares timezone-aware instants. The carrying leg's arrival is checked separately against the delivery deadline. Wassla currently requires that deadline on posted parcels.

When the route and other requirements fit, a pickup or delivery date conflict can still appear in both directions. Direct fits sort first. The warning identifies the conflicting time. A traveler can signal interest and either party can discuss adjustments through proposal and counterproposal notes. A note alone cannot commit the other party to a new pickup or deadline. Explicit alternative times belong to that offer and require agreement by the other party. The usual route, verification, capacity, item and transaction checks still apply.

## Where to resume

| Area | Relevant code and behavior to verify |
| --- | --- |
| Matching and discovery | `apps/matching/compatibility.py` is the shared verdict. `discovery.py` and `find_travelers.py` drive both candidate lists, counts, sort orders and pagination. `apps/discovery/` uses them for Matches, interest and trip-fit alerts. Check that alerts promising a fit are direct-only, and explicit public search by pickup availability still honors the selected date. |
| Offers and agreements | `apps/matching/offer_timing.py`, the serializers and V1 offer services add optional `timing` with `pickup_at` and `delivery_at` to proposals and counters. The server uses the existing immutable offer snapshot. Find Travelers and interest expose timing rejection codes. A note-only timing conflict can be discussed. An explicit time proposal must fit the selected boarding stop and scheduled arrival. The original parcel retains its posted dates. |
| Confirmation and funding | Acceptance rechecks under lock. The pending capacity hold ends by pickup. `apps/deals/`, `apps/finance/services.py` and `apps/trips/schedule_changes.py` recheck the agreement for checkout, late receipts, funding and journey retiming. Review the interactions with existing paid and pending deals, consent and the frozen arrival basis. |
| Phone | Find Travelers, Matches for you, journey detail, interest, proposal, counter and accept screens consume server timing. The parcel form clarifies pickup availability in English, French and Arabic. The proposal editor lets a party suggest dates and the other party review them. Main new widgets are `timing_coordination.dart` and `offer_timing_editor.dart`. |

Backend paths in the table are relative to `backend/monolith/`. The changes use existing datetime fields, offer snapshots and deal storage. There is no database migration.

## Verification recorded before this checkpoint

- On the saved tree, Ruff passed for the monolith, Django system checks reported no issues, `makemigrations --check --dry-run` reported no changes, and `git diff --check` passed.
- On an earlier iteration, PostgreSQL matching and discovery suites passed 534 tests. A deal, trip and finance run passed 2,129 tests with 40 failures; all 40 subsequently passed with the local test setting `EMAIL_ENABLED=false`. These runs preceded the final negotiation changes.
- Later focused PostgreSQL runs passed 33 tests for feasibility, acceptance, funding and retiming and two tests for funding with alternative terms. Subsequent edits refined schedule-change consent and payout timing. The final full backend and Flutter results were not captured before the work paused. Temporary logs and the temporary Flutter SDK may not survive a workspace restart.

## Remaining work before release

1. Review and finish the bilateral timing flow. Exercise note-only proposal and counter, explicit timing on both sides, rejection of stale or impossible timings, and acceptance of a valid counter without changing the public parcel. Exercise repeated pickup cities to verify the submitted boarding and drop-off leg IDs still select the intended visit when alternative dates change which visit fits. Verify private stop windows stay out of the public payloads.
2. Close out schedule and funding tests. Cover a still-feasible earlier arrival, an unconsented later arrival, and a later arrival accepted through the existing schedule-change consent. Verify pickup stays feasible and the accepted delivery basis is preserved for payout. Check dispute and admin evidence distinguishes original posted dates from agreed offer terms.
3. Regenerate the admin helper's `INSTRUCTIONS.txt` from the modified knowledge files using `manage.py build_helper_instructions`. Check the generated artifact and helper parity tests.
4. Run the final PostgreSQL matching, discovery, trip, deal, finance and notification suites, including query-count, concurrency and privacy tests. In the managed checkout use the existing virtual environment and local PostgreSQL service. The local test helper is `/workspace/.shiptrip-cloud/test-django.py`; use a freshly initialized, isolated test database with `EMAIL_ENABLED=false` for these suites. Use repository CI for the complete sharded run.
5. From `mobile/`, use the project-pinned Flutter 3.47.1. Run `flutter pub get`, `flutter gen-l10n`, the repository's Dart format check, `flutter analyze --fatal-infos`, and `flutter test`. Review the resulting localization diff. Verify the notes, warnings and agreed times are visible in both directions on a small screen, including Arabic. Run the phone scenarios below.
6. Review the full branch diff once the remaining checks pass. The checkpoint has not been deployed or signed off for release.

## Manual checks on mobile

Use two test accounts, a published journey with capacity and an open parcel in the same pickup and delivery cities. Use approved verification and tickets where required. Choose future dates so the whole exercise runs before pickup, and check the device timezone when entering the times.

1. Post a parcel available December 1 through December 3, with a deadline of December 7. Publish a journey departing December 5 and arriving December 6. Check Find Travelers, Matches for you on both accounts, and the parcels on the journey. The pair should appear without a timing warning. Send interest from the traveler and a proposal from the sender.
2. Use a December 3 departure during a December 1–5 pickup window. Then try a December 5 morning pickup window with a December 5 afternoon departure. Both should be direct fits.
3. Make the parcel available December 5–7 and use a trip departing December 3. Both sides should see a pickup warning. Send a proposal note, then counter with a feasible alternative pickup and the trip's arrival. Review the times on the other phone before accepting. Attempting to confirm unresolved timing must leave capacity available.
4. Use Lyon to Paris on December 1–2 and Paris to Algeria on December 4. For a Paris pickup available December 2–3 after the traveler reaches Paris, the Paris leg should be a direct fit. Move the availability entirely before arrival in Paris and check for a pickup warning.
5. Give a trip a valid pickup but an overnight arrival after the deadline. The warning should mention delivery. Repeat with the phones in different timezones and verify that the same instants yield the same result.
6. Try a parcel heavier than the carrying leg's available capacity. It should stay out of matching results even if both parties are willing to change dates.
