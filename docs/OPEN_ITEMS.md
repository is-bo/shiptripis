# Open items

What is still to do, still undecided or easy to get wrong, and written nowhere else. Checked against the code on
24 December 2026. Remove a line when it is done; do not add history here. The older plans, phase notes and handoffs
this file replaces are in git: `git show b27245ef:docs/<file>`.

Every server or build step below needs Ismail's explicit approval.

## After the release of 24 December 2026

The live server runs release `22974394` (#285), with app 1.0.6 (build 7). For the next one, follow the
[deployment runbook](DEPLOYMENT_RUNBOOK.md) and the [server instructions](../infra/vps/README.md). Build 8 is
taken by 1.0.7, so the Android build after it is 9 or higher.

1. In Stripe Connect, allow Belgium, the Netherlands, Italy and Switzerland and check Portugal, the United Kingdom,
   the United States and Canada. Then add the four new ones to `STRIPE_CONNECT_ALLOWED_COUNTRIES` on the server, restart
   the app and make one test onboarding per country, Switzerland with an account in francs. Releases before `22974394`
   refuse to start with these four, so take them out before going back to one.
2. Check with app 1.0.6 on a phone: a photo upload, the live chat for more than 5 minutes, a push, a paid Boost, a parcel
   approval and a refusal with its full refund. On the console: a staff password reset and a staff email.
3. Once testers have the new app, staff switch on **Requires staff approval** for Medicine: Business settings, Parcel
   catalogue, Edit. Chargily stays off and manual euro payouts stay on.
4. The minimum app version is 0. Publish the build first, wait until Google Play serves it to everyone, then set the
   number. Too high a number locks every member out. Builds 1 to 6 do not have this check.
5. From 31 December, check that hidden file versions older than 7 days are really gone from storage.

## The next release

`main` is ahead of the live server by #287, #288, #290 to #297 and #300 to #305. Server first, then the app
(1.0.7, build 8): it shows the notification texts the server writes. App 1.0.6 keeps working on the new server, except that a sender who has it cannot
confirm a different parcel at pickup or buy a Boost, and that its price pages show €0.00 or nothing on the lines for
Wassla's fee and the other side's amount, which the server no longer sends.

1. **Server.** Eight migrations: `accounts.0013`, `deals.0014`, `finance.0050`, `finance.0051`, `handover.0002`,
   `parcels.0026`, `problems.0003`, `trips.0020`. Each only adds, and the live release keeps working on them
   (`check_rolling_migrations` accepts all eight from the live schema). No new setting; if the server sets
   `STRIPE_API_VERSION`, it must be 2025-03-31 or later (remove it to get the pinned default).
2. **First use of the update without a stop.** Bring the `infra/vps` scripts and the image of the same commit, stop
   `wacla-monitor.timer`, run `vps deploy IMAGE SHA --maintenance`, check the site, start the timer again. This one time
   visitors see "Wassla is being updated" for a few minutes. Deploys after it need no flag and no stop. A rollback to
   `22974394` also needs `--maintenance`.
3. **App** 1.0.7 (build 8), Android; the iPhone build was never made. The "Back to Wassla" button of the payment
   page works only with this build.
4. **On a real phone, with two accounts:**
   - Home: swipe between several trips and parcels; it stays smooth.
   - Find travelers: the first card, the alerts switch, and the alert itself when a trip that fits goes live.
   - After a yes: "Chat with …" is the main button until a meeting time is set.
   - A new trip with "Go live automatically" on: approve the ticket on the console, the trip is posted and the phone
     says so. Then one with the switch off.
   - Codes: type, delete and paste a code for pickup, delivery and email.
   - Pickup: the camera for a different parcel, the sender's answer, the code after it; then a refusal with its photo,
     and "Refusal accepted" on the console with the money it moves.
   - Delivery: the recipient's email, the traveler's page before and after the code.
   - Payment: pay from the app and from a guest link, then "Back to Wassla".
   - Post a paid parcel, then let a matching trip go live: the alert opens that parcel.
   - Notifications: the text on a locked phone and in the bell, in French and Arabic too.
   - Account deletion: an account with nothing open, one with a delivery under way, and one that signs in with Apple and
     one with Google. The confirmation email.
   - "How Wassla works" when signed in.
5. **Prices in the payer's own currency** (`finance.0051`, no new setting). Never tried against Stripe yet, so try it while
   the server is in test mode:
   - In Stripe, check that the webhook endpoint's API version is 2025-03-31 or later. Before that, a payment in dirhams
     reads as the wrong amount and is held for review.
   - After the finance worker's first hour, `GET /api/payments/currencies` lists ten currencies.
   - For each of the ten countries: open a payment link in a browser whose clock is there (`?tz=Asia/Dubai`), and give the
     email `name+location_AE@example.com` with that country's code: Stripe then shows its card page as if the payer were
     there. Pay with a test card, then check the amount on the "paid" page and "Charged to the card" on the console.
   - Refund one of them in full and one in part, and dispute one with Stripe's test card for disputes: the console must show
     the euros of each.
   - Once with `?tz=Africa/Algiers` and `location_DZ`: euros only.
6. **On the console:** the Accounting page (how fast it opens, the summary), a deleted member who was paid, and their name
   shown to Finance with a reason.

For any deploy:
- The first deploy with the script that keeps the site up needs `--maintenance` ([server instructions](../infra/vps/README.md)):
  a stop for the backup, the migrations and the start.
- A changed place list takes about 17 minutes to import on the server (6 in a cloud session), with the site up.
- The monitor runs every minute: stop `wacla-monitor.timer` before a deploy with `--maintenance` and start it again
  afterwards, or an alert email goes out.
- The container memory caps add up to 7.5 GB of the server's 8, and 8.25 GB during the nightly backup. If the application
  comes near 3 GB, lower `WEB_CONCURRENCY` to 2.
- The outside uptime check on GitHub starts 3 to 21 hours apart, so a short outage can pass unseen.

## Before the public launch

- **Real payments need a code change.** `v1_guards` in `infra/vps/runtime.py` accepts test mode only. No real payment
  has been made yet, with Stripe or Chargily. There is one signing secret per Stripe webhook: settle the test payouts
  before replacing it.
- Rotate the Backblaze keys. The payout evidence key must only read and write files of its bucket; rehearse one
  evidence upload with it.
- Remove the demo data. Give the application a database role that does not own the schema. Set recovery targets, and
  keep test tools out of the production image.
- After `bootstrap_super_admin`, remove `SHIPTRIP_SUPER_ADMIN_PASSWORD` from the environment.
- Legal: operator details on the Terms and Privacy pages, the privacy page in French and Arabic, the Algerian data
  protection declaration, the EU platform tax report question (DAC7: ask an accountant, Stripe does not take the duty
  over), and the rules for China and the Gulf. Payment records are kept ten years (published on the site); erasing
  records older than ten years is needed from 2036.
- Google Play's Data safety form must mention the optional profile photo.
- Replace "Coming soon" on the home page with the store links.
- Never tried on a real device: the iPhone code (reminder buttons included), the Android reminder buttons, Google
  Play's update screen, app return after a long pause, photo memory on a low-end phone, a guest payment in Android
  Chrome, and the home page in Safari and Firefox.
- French and Arabic texts of the home page have not been read by a native speaker.
- The mailbox contact@wassla.eu must be read by someone.
- GitHub stops the scheduled uptime check after 60 days without activity in the repository; switch it on again.

## Waiting for Ismail

- May staff open a dispute? Must different people check, approve and send a payout once the team is larger?
- Sea legs are built and off. The legal position and the crossings were not checked.
- Should a drive into Switzerland show a customs warning?
- Stripe usually lets a platform hold money for 90 days. Decide whether staff need an alert before that.
- Tables and columns the product no longer needs, dropped only with his approval (some are still read, so remove the
  readers first): `JourneyLeg.capacity_volume_l`, `accepts_pickup` and `accepts_dropoff` on a stop, `Journey.price_per_kg_eur_cents` and `min_price_eur_cents`, `JourneyPriceChange`,
  `BoostPurchase`, `Offer.parent_offer` with the counter-offer statuses, `DealArrivalReport` with
  `Deal.arrival_confirmed_at`, `ParcelRequest.kind`, the private locations API (`/api/locations`), and the empty apps
  `apps.payments`, `apps.wallet` and `apps.verification` (after every database has applied their `0002`).

## Known limits

**Money and staff**
- A payout under €1 is held for staff; nothing pays it later by itself.
- Staff cannot refuse a payout profile while the traveler has no approved ID.
- Opening a payout review writes an audit row each time.
- The boost page stops showing the refund of a Boost paid too late; the notification remains.
- Chargily has no idempotency header, so a retried checkout can open a second, unpaid session.
- `manage.py changepassword` does not end the person's sessions. Use the console's reset.
- The AI helper's `note.add` can write a note twice if the first answer is lost.
- `payment_required`, `payment_processing` and `payment_succeeded` emails exist but nothing sends them.

**App**
- Alerts are not sent again after a sender edits a parcel. An alert looks for its parcel in the eight newest pages
  and says "no longer open" beyond them.
- On a tablet, screens stretch to the full width.
- The `timezone` package knows the years up to 2037.

**Server**
- An event sent while a Go service reconnects to Redis reaches the phone at its next refresh, not live.
- An email is retried for about 20 minutes, then waits for staff.
- In the stress test, answers slow down at around 1,000 people tapping in the same minute; nothing fails. The next step
  is more processor cores.
- No route or distance provider is configured for production.

## Decisions

- Arabic uses the Algerian month names, Western digits and a 24-hour clock, everywhere.
- The staff console is in English only.
- A hold placed by staff for manual, treasury or compliance reasons is released only by the person who placed it.
- Wassla pays Stripe's conversion and cross-border fees; the traveler's earnings stay fixed in euros.
- A traveler paid in euros may accept, and the sender may pay, before the Stripe setup is finished.
- Reviews show the author's role, never the name. Moderation does not notify members.
- Finance exports contain names and record ids, never an email, phone, address or bank detail.
- A member who may open a parcel sees its products, never the declared value or the proof.
- Wassla never emails a payment link for a sender: that would let anyone use it to write to strangers.
- Notifications name the person (first name), the parcel and the cities, also on a locked screen. Never message words,
  codes, addresses, amounts or tracking numbers; the title of a medicine or a parcel that needs approval stays in the app.
- Manual payouts are sent one by one, with no "next" button and no batch.
- Some `shiptrip` and `wacla` names stay: the Go module, the database role, the systemd units and the provider
  descriptions that are part of payment fingerprints.

## Traps for developers

**Running the checks**
- Use `python -m ruff` with the pinned version; a newer one reports about 1,400 false errors.
- Local pytest needs CI's `DRF_*_THROTTLE_RATE=10000/min` variables, or about 30 tests answer 429.
- Schema drift without a schema change: check that `pg_dump` is version 16.
- When the slowest Django shard passes 15 minutes, refresh `config/test_durations.json` with
  `python config/test_shards.py merge DIR` and a green run's reports.
- Every CI job failing within seconds without a log is a runner fault. Do not push an empty commit.

**Tests**
- A new staff route also goes in `STAFF_API_ROUTES` (`test_l14_two_step.py`); a new console page in the helper's
  `tasks.py`, and its POST in `actions.py`; a new person tab in `TABS` (`test_phase_j64_person_profile.py`).
- Sign staff in with `two_step_helpers.staff_login`, never `force_authenticate`.
- `serialized_rollback=True` does not work here; seed again in `setUp`.
- Flutter's test font is one em wide per letter, so a long text can overflow only in tests.

**Server code**
- A new column needs `null=True` or a `db_default`, and a backfill must leave valid the rows the previous release still
  writes until the switch: it serves on the new schema during a deploy.
- `select_for_update()` with `select_related()` locks the joined rows too: add `of=("self",)`.
- A database `CHECK` passes on NULL; "both or neither" needs an explicit test.
- `eur_bank_present` means a bank account in the payout currency, whichever it is.
- `consistent_read()` needs PostgreSQL.
- Backblaze closes the connection on `If-None-Match: *`.
- Stripe accepts a change to an account's product description only before its first onboarding link, and answers 200
  afterwards without saving it.
- Changing the shape of the `email:send` payload breaks the retries under way: let the stream empty first.
- Never remove a Redis stream consumer that still has pending entries.
- `.dockerignore` leaves out `docs/`; a file the server reads lives in `backend/monolith/`.
- Before putting a CDN or another proxy in front of Caddy, set its trusted proxies: the limits per address read
  `X-Forwarded-For`.

**App code**
- Never limit Dio's connections: it counts the wait for a free one as a failure, so a payment behind slow reads is
  refused.
- Never set the `wght` axis on a font: it breaks the phone's Bold Text setting.
- Trip reminders stay visible pushes: many Android phones never run a data-only one.
