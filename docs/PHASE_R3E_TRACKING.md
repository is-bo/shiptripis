# Phase R3E: tracking after pickup

Round 3 phone findings, 2026-12-04. Lead: Claude Opus. Code: DeepSeek V4.1 Flash (Max) for the
server and the screens, reviewed and finished by the lead. Ismail approved the design on 2026-12-03.

## What changed

- **One honest picture for both sides.** Every step of a carrying leg is published with three times
  the server owns: `scheduled_at` (the contract), `expected_at` (only when the traveler gave an
  estimate) and `confirmed_at` (only when the traveler reported it), and a `state`: `confirmed`,
  `pending`, or `not_reported` when a later step was confirmed first. An estimate is never shown as a
  confirmation. Nothing marks a parcel delivered: delivery stays the recipient's code.
- **Questions per mode.** Flight: boarded, landed. Drive: set off, arrived. Sea: at the port, left,
  arrived. A flight's boarding question comes 20 minutes before departure (policy
  `board_before_minutes`). One journey asks one question at a time, the latest one due.
- **One answer updates every sender on the leg.** A report or an estimate fans out to every funded
  deal riding that leg (deal event plus notification). A forgotten step never blocks the next one: a
  later report answers every earlier question, on the same leg or a later leg.
- **"I'm running late"** sends the traveler's own new time (`POST journeys/<j>/legs/<leg>/estimate`).
  Before departure both times shift by the same amount; after departure only the arrival. Refused
  when the leg is closed, the time is in the past, more than 48 hours after the planned time (the
  app offers "Change trip times" instead), or out of order. Senders read it as "Now expected …,
  traveler's estimate". It never changes the contract or a payment.
- **"Ask me later"** is a server snooze (`POST .../progress/snooze`, policy `snooze_minutes`, 30). The
  reminder push repeats at the snooze time; the local "Not yet" button is removed.
- **A push at each step.** The leg reminder push names the step in the mode's words. A reminder is
  marked answered when its step, or any later step of the same journey, is reported.
- **Screens.** The deal shows one card, "Where your parcel is": the route with each step's line on
  the city's clock, the stop the parcel is at highlighted, legs already travelled marked. The
  traveler reads the same card in their own words ("Confirmed by you", "Waiting for you to confirm",
  "Your estimate") and has "Update your trip". The journey's "Trip progress" section has the one
  question as its main button, "I'm running late" when the server allows it, and the delay sheet
  (three quick choices on the city's clock, or another date and time). Home shows the same question
  with the mode's icon and the city's time.
- **Removed:** the deal timeline's progress rows (the card replaces them), "Not yet" and its local
  dismissed list, the rule that a step waits for the previous one.

## Contract

- `JourneyLeg`: `expected_depart_at`, `expected_arrive_at`, `estimate_reported_at`,
  `depart_ask_after`, `arrive_ask_after` (migration `trips 0016`). `DealEvent.kind` gains
  `traveler_estimate` (migration `deals 0013`). `schema.sql` regenerated.
- Progress view: each leg carries `mode`, `origin_time_zone`, `destination_time_zone`,
  `expected_depart_at`, `expected_arrive_at`, `can_estimate_departure`, `can_estimate_arrival` and
  `events`; the view carries `current_question` and `server_time`. Pending questions carry `mode`,
  `expected_at` and `time_zone`.
- Deal: `tracking` (one entry per funded leg, in snapshot order, events only, no names or foreign
  ids), shown to the two parties after funding. Built by `apps/deals/tracking.py` from the same
  `leg_events` the progress view uses.

## Tests

- Server: `apps/trips/tests/test_r3_tracking.py` (estimate refusals and fan-out, idempotent repeat,
  owner only, snooze and its repeat chain, per-mode questions and push copy, supersession across
  legs, the deal projection's party and funding gates and privacy allowlist, the progress view's
  zones and events). Rewritten in `test_l5a_progress.py` because the rule changed: "reported in
  order" became "a later step can be reported without the earlier one"; "the second leg waits for
  the first arrival" became "it does not wait"; "not yet askable" and "the next question follows the
  answer" became "the latest due question is the one asked".
- App: `test/r3_tracking_test.dart` (36 cases: parsing, each step state with its words and tone, the
  traveler's own wording, the stop the parcel is at, the question and fallback, snooze, Home per
  mode on the city clock, inbox wording, the delay sheet's times and refusals, no overflow at
  360x800 with text scale 1.3 in English and Arabic). `test/l5b_progress_test.dart` assertions that
  read the removed timeline rows and "Not yet" now read the card and "Ask me later".
- Screenshots of the sender's and the traveler's deal, the journey section, the delay sheet and Home
  in English and Arabic at 360 px were reviewed by the lead before merge.

## Not in this package

Answering the question from the notification itself (buttons on the push) is the next step, after
this merges. It needs push switched on in production and a phone test.
