# Phase R3H: trip reminders that never reached the traveler

Round 3 follow-up, 2026-12-04. Lead: Claude Opus (cloud). Code: DeepSeek V4.1 Flash (Max), reviewed by
the lead. Ismail reported that the trip reminders ("Have you set off?", "Have you boarded?") did not
seem to work.

## What the live server showed (read-only, 2026-12-04)

- Today's test trip: the parcel was paid at 15:49 UTC, the drive's "Have you set off?" was due at
  16:25, the job ran at 16:25 with "notified", the inbox row was created and Firebase accepted the
  push for the traveler's only active phone. "Have you arrived?" at 17:00 went the same way. Neither
  appeared on the phone (the app was closed for the second), while the ticket, offer and payment
  pushes to the same phone appeared. The reminder was the only data-only push: the phone never ran the
  app's background handler that draws it.
- At 17:00 the traveler got "Have you arrived?" twice in the same second: the publish-time arrival
  job and a second chain the departure report had added.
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

## Phone fix: the reminder is always a visible notification

Android shows a push that carries a notification block by itself; a data-only push needs the app to
wake up in the background, which many phones refuse for an app swiped away or without "autostart".

- The reminder is now an ordinary visible push on Android too, under a tag per notification
  (`wassla.reminder.<notification id>`, stream field `android_tag`, data `notification_tag`), high
  priority. Go sets the tag on the Android notification and keeps the iPhone category.
- When the app's background handler runs, it draws the reminder with its three buttons under the same
  tag and id 0, which is the identity Firebase gave the plain one, so it replaces it in place without a
  second sound. The answer line replaces it the same way.
- When the handler cannot run, the plain reminder stays; a tap opens the question in the app, as every
  other push does. Replaces the data-only rule of R3G.

## One arrival question, not two

The departure report no longer adds a second arrival chain (`after_report`, an L5A carry-over). Since
R3 the publish-time arrival job asks whenever the arrival is due, whatever was reported first, so the
extra chain only duplicated it. The `after_report` payload field, key suffix and handler check are
removed with it.

## Tests

- `apps/trips/tests/test_l5a_progress.py` `FundedReminderTests`: a question that already stopped at
  "no_funded_parcel" is asked once the parcel is paid; the publish-time and funded jobs together ask
  once and schedule one repeat; a second paid parcel on the leg adds nothing; the funded jobs keep the
  publish-time payload.
- `test_r3_reminder_answer.py`: the reminder entries carry `android_tag` and data `notification_tag`
  (`wassla.reminder.<id>`); other channels and unknown steps carry neither. Go
  `fcm_firebase_test.go`: a tagged reminder has the notification block, the tag, high priority and
  the category; an untagged push is unchanged; `android_tag` decodes. App
  `test/r3_reminder_answer_test.dart`: a reminder without its tag is not drawn.
- Rewritten because the rule changed: `test_the_arrival_question_is_re_armed_by_the_departure_report`
  became `test_the_departure_report_adds_no_second_arrival_question`; the R3G data-only tests became
  the tagged-push tests above.
- Rewritten because the rule changed: `test_it_does_nothing_when_reminders_are_off` asserted that no
  reminder job exists at all; funding in its setup now records the `:funded` jobs, so it asserts that
  the switched-off handler adds none.

## Not in this package

- Not yet tested on a phone: needs a deploy (server and Go sender) and a new Android build. Until the
  new app is installed, phones show the plain reminder only.
- In the foreground Android shows no push banner (as for every push); Home shows the question.

- A report taken back within its 10 minutes brings the question back on Home but sends no new push.
