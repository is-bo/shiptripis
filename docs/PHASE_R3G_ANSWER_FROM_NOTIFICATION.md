# Phase R3G: answering the trip reminder from the notification

Round 3, 2026-12-04. Lead: Claude Opus. Code: DeepSeek V4.1 Flash (Max) for the server and the app,
reviewed and finished by the lead. Ismail asked for it on 2026-12-03 ("the traveler can answer from the
notification without entering the app") and said to start once tracking merged, Android first, the
iPhone code ready for when the Apple developer account exists.

## What changed

- **Three buttons on the reminder.** The leg reminder ("Have you boarded?", "Have you set off?" ...)
  shows "Yes ..." (the mode's words), "I'm running late" and "Ask me later". "Yes" reports the step
  and "Ask me later" snoozes it without opening the app; the reminder is then replaced by one line
  that says what the server did: "Done. Your senders can see it.", "We'll ask you again at 14:30.",
  "Already answered. Open Wassla to see your trip." or, for any refusal, fault or lost network, "We
  couldn't send your answer. Tap to answer in Wassla." Nothing reads as sent unless the server
  reported or snoozed the step. "I'm running late" opens the journey straight on the delay sheet (the
  question, when a new time is no longer allowed).
- **A signed answer per phone.** The app's background code has no sign-in, so each reminder push
  carries a token the server signs (Django `signing`, the server's own key, salt
  `wassla.trips.reminder-answer.v1`, valid 48 hours) naming that notification and that phone. It is
  minted into the push only, never into the stored inbox row. `POST /api/journeys/reminder-answer`
  (no sign-in, guest rate limit) checks the signature, the notification's channel, that the phone is
  still an active device of the recipient with an open sign-in and an active account, then locks the
  journey and answers through the same `report_progress` and `snooze_question` the app uses, so the
  senders on the leg get exactly the same update.
- **Single use, audited.** `JourneyLegReminderAnswer` (migration `trips 0017`) records each answered
  notification: member, phone, leg, step, answer and result. Its unique notification id is the single
  use: a replay, the other phone's copy, or an answer after the step was reported in the app (or
  superseded by a later report) answers `already_answered` and changes nothing. A refusal from the
  progress rules (too early, journey cancelled) writes no row, so the same button works once the step
  is allowed. Signing out of a phone closes its answers (`reminder_answer_closed`).
- **Android draws the reminder itself.** The reminder goes to Android as a data-only message (high
  priority, no notification block) so the app's background handler can draw it with its buttons, on
  the existing "Deliveries" channel. Taps and "I'm running late" reach the same open path as every
  push. Every other push is unchanged. The push data now also carries `leg_id` and `progress_kind`, so
  a tap opens the right question.
- **iPhone (code ready, not testable yet).** The reminder keeps the alert the server sends and gains
  the same three buttons: the push names a notification category per mode and step
  (`wassla.reminder.<MODE>.<step>`), and the app registers the six categories with their words in the
  app's language, at start and on every language change (channel `wassla/reminder_actions`). "Yes"
  and "Ask me later" are answered by the app's native code without opening it (same endpoint, same
  token, the alert replaced by the outcome line); "I'm running late" opens the app, and Firebase
  reports the pressed button so it lands on the delay sheet. The app becomes the notification
  delegate before the plugins start, and every other tap still reaches Firebase. None of this can be
  compiled or run until the Apple developer account exists.
- **Only the steps with buttons go data-only.** A reminder for a mode or step the app does not draw
  stays an ordinary visible push, so Android can never receive a reminder it would not show.
- **Dependency.** `flutter_local_notifications` ^22.3.3 (23.x needs Android Gradle plugin 9 and
  compileSdk 37, which this app's build does not use yet), with core library desugaring and its action
  receiver in the manifest.

## Contract

- `POST /api/journeys/reminder-answer` `{"token", "answer": "yes" | "later"}` →
  `200 {"result": "reported" | "already_answered" | "snoozed", "journey_id", "leg_id", "kind",
  "snoozed_until"?}`; `400 reminder_answer_invalid`, `410 reminder_answer_expired`,
  `409 reminder_answer_closed`, or the progress refusal codes unchanged.
- Push stream entry for `journey.leg_reminder` with an inbox row: one entry per phone, data adds
  `answer_token`, `title`, `body`, `language`; payload flag `android_data_only`. Go `FCMPayload`
  gains `AndroidDataOnly`; `Send` then omits the notification block for Android and keeps an APNs
  alert for iPhone. The payload's `apns_category` (Go `APNSCategory`) becomes the alert's category.
- `schema.sql` regenerated (the new table).

## Tests

- Server: `apps/trips/tests/test_r3_reminder_answer.py` (21: yes reports with the senders' event and
  the audit row; no and garbage bearer header; later snoozes with the repeat chain; replay and replay
  after a retraction; two phones; tampered, expired and wrong-channel tokens; signed-out phone, ended
  sign-in, another member's phone, disabled account; already reported and superseded steps; refusals
  that burn no token; the response allowlists; one data-only entry per phone with its own token, other
  channels batched without a token, a reminder without an inbox row or for an unknown mode or step
  stays batched, the iPhone category). Go: `fcm_firebase_test.go` (data-only shape with the category,
  unchanged shape, the flag and category decoded).
- App: `test/r3_reminder_answer_test.dart` (parsing and refusals of incomplete pushes; the three
  buttons and their labels for each mode and step in English, French and Arabic, and which ones keep
  the reminder up; the request with no sign-in; every outcome's line and that a refusal, a fault or a
  dead network never reads as sent; where a tap and the late button open; the journey opening the
  delay sheet or the question; the iPhone configuration in English, French and Arabic, sent on
  iPhone only, a refused or missing channel swallowed; the iPhone's "late" button read from the
  push).

## Not tested here

- No phone run yet: the notification itself, its buttons and the background answer need an Android
  build on a phone with push switched on. Building waits for Ismail.
- The iPhone code (`ios/Runner/AppDelegate.swift`) has never been compiled: there is no Mac here. Its
  first build, once the Apple account exists, may need small fixes; the launch from a closed app is
  the part most worth checking on a real iPhone.
