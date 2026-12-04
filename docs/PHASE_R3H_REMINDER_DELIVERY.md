# Phase R3H: trip reminders that never reached the traveler

Round 3 follow-up, 2026-12-04. Lead: Claude Opus (cloud). Code: DeepSeek V4.1 Flash (Max), reviewed by
the lead. Ismail reported that the trip reminders ("Have you set off?", "Have you boarded?") did not
seem to work.

## What the live server showed (read-only, 2026-12-04)

- Today's test trip: the parcel was paid at 15:49 UTC, the drive's "Have you set off?" was due at
  16:25, the job ran at 16:25 with "notified", the inbox row was created and Firebase accepted the
  push for the traveler's only active phone. So on that trip the server did its part and the push was
  lost on the phone.
- 12 of the 28 reminder jobs of the last three days stopped at "no_funded_parcel".

## Server fix: a parcel paid after the question's moment is asked about

A leg's questions are jobs recorded when the trip is published. A job that ran before any parcel on the
leg was paid stopped at "no_funded_parcel", and nothing ever asked again: a parcel paid after that
moment (for a flight, 20 minutes before departure) got no reminder at all, only the Home card.

- Funding a deal now records the "departed" and "arrived" jobs of each leg it was funded on
  (`progress.schedule_funded_leg_reminders`, called from `deals.services.fund_deal`).
- These jobs carry exactly the publish-time payload and differ only in their job key (`...:funded`),
  so the push they send has the same event identity as the publish-time one: a question already asked
  is never asked twice, and the repeats merge with the original chain. The handler re-reads every gate
  as before.

## Tests

- `apps/trips/tests/test_l5a_progress.py` `FundedReminderTests`: a question that already stopped at
  "no_funded_parcel" is asked once the parcel is paid; the publish-time and funded jobs together ask
  once and schedule one repeat; a second paid parcel on the leg adds nothing; the funded jobs keep the
  publish-time payload.
- Rewritten because the rule changed: `test_it_does_nothing_when_reminders_are_off` asserted that no
  reminder job exists at all; funding in its setup now records the `:funded` jobs, so it asserts that
  the switched-off handler adds none.

## Not in this package

- A report taken back within its 10 minutes brings the question back on Home but sends no new push.
