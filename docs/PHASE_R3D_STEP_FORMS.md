# Phase R3D: the trip form, one question at a time

Round 3 phone findings, 2026-12-03 and 2026-12-04. Lead: Claude Opus. Code: DeepSeek V4.1 Flash (Max),
reviewed by the lead. Builds on part 1 (`PHASE_R3C_FORMS_PART1.md`, PR #112).

## What changed

- **Six steps, one shared form.** `JourneyForm` (`journey_form.dart`) is the create and the edit
  screen: Route, Transport and times, What you carry, How much, Pickup times (optional), Review. A
  line names the step ("Step 2 of 6 · Transport and times"); when editing, the indicator jumps to
  any step because every step is already valid.
- **Route first.** From and To, then "Direct" or "With stops on the way" (add, move, remove stops).
  Going back to Direct asks before it removes the stops. Single airports are chosen for the traveler.
- **Next checks only the current step.** A refusal scrolls the first missing field into view above
  the pinned buttons, focuses it and announces it. A successful Next, Back or indicator tap opens
  the step at its top and closes the keyboard. Back keeps every answer; Android back walks the steps.
  A server refusal on save opens the step that owns the code (`journeyFailureStep`).
- **Pickup cards only where they mean something.** A stop gets a card only when an enabled carried
  route starts there (pickup) or ends there (drop-off), `journeyStopRoles`. Leaving the carry step
  and saving clear the window of a stop with no role, so a hidden stop never carries a time.
- **Removed:** the single trip page, its route section, the route editor file and the handover sheet.

## Tests

`r3_journey_steps_test.dart` (17 cases: order and step line, refused Next from the bottom of a long
step, Next opens at offset 0, Back and Android back keep values, Direct and stops, capacity once and
per leg on the wire, quick, removed and other pickup times on the wire, a stop with no role, edit with
unequal capacities, forward jump when editing, server refusal lands on its step, no overflow at
360x800 in English and Arabic with text scale 1.3). The journey screen tests that walked the old page
now walk the steps through `test/support/journey_form_walk.dart`; the handover sheet tests are
rewritten against the pickup step. Screenshots of every step in English and Arabic at 360 px were
reviewed by the lead before merge.
