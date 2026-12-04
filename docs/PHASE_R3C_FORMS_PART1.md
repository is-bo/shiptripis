# Phase R3C: forms part 1, one capacity, quick pickup times, each step opens at its top

Round 3 phone findings, 2026-12-03. Lead: Claude Opus. Code: DeepSeek V4.1 Flash (Max), reviewed by
the lead. Part 2 (the step-by-step trip screens) is a separate package on branch
`claude/r3-step-forms`.

## What changed

- **Capacity entered once.** `JourneyRouteDraft` holds one shared capacity (kg) and an optional
  parcel limit that are sent on every leg. Separate per-leg values only when `perLegCapacity` is on;
  turning it on pre-fills empty legs from the shared values. Editing a trip whose legs all carry the
  same capacity opens in shared mode; unequal legs open in per-leg mode and are saved back unchanged.
  The server is unchanged: it already counts a parcel on every leg it covers (see
  `apps/matching/tests/test_shared_capacity_contract.py`, PR #109). Until part 2 lands, the current
  trip page asks the shared capacity once, on the first leg.
- **Quick pickup times.** A stop's handover window stays optional. `RouteStopDraft.windowHours`
  (1 or 2) means "N hours before I leave" (clamped to the arrival at an intermediate stop) or "N hours
  after I arrive" at the last stop, computed from the leg times so a moved departure moves the
  window. `setStopWindowHours`, `setStopWindowCustom` and `clearStopWindow` replace `setStopOptions`.
  A stored window equal to a quick choice comes back as that choice on edit.
- **Validation per step.** `JourneyFormStep` and `stepIsValid` split the old `isValid` by step;
  `isValid` is every step.
- **Parcel form.** The body is one non-lazy scroll view: a successful Next or Back opens the new step
  at its top and closes the keyboard; a refused Next scrolls to the first missing field, which now
  always has a layout to scroll to.

## Tests

`r3_journey_form_model_test.dart` (28 cases: shared and per-leg capacity, validation table, edit
seeding and round trip, quick windows at first, intermediate and last stops, custom and clear, every
step), and a "step opens at its top" group in `phase8fb_request_form_test.dart` (English and Arabic;
the refused-Next scroll fails on the old code). Local: analyze clean; 484 tests in the trip, parcel,
sea, matching-route and layout files passed.
