# Open items

What is still to do, still undecided or easy to get wrong, and written nowhere else. Checked against the code on
24 December 2026. Remove a line when it is done; do not add history here. The older plans, phase notes and handoffs
this file replaces are in git: `git show b27245ef:docs/<file>`.

Every server or build step below needs Ismail's explicit approval.

## The next release

The live server runs release `20269959` (#221). Follow the [deployment runbook](DEPLOYMENT_RUNBOOK.md) and the
[server instructions](../infra/vps/README.md); these points are particular to this release.

1. **The app and the server go out together.** The new server refuses parcel posting from app 1.0.5 (build 6), and
   Home's hints changed shape. The next Android build number is 7 or higher.
2. Plan 10 to 15 minutes of downtime: the place import grows from 91,890 to 106,743 places, about 7 minutes.
3. In Stripe Connect, allow Belgium, the Netherlands, Italy and Switzerland and check Portugal, the United Kingdom,
   the United States and Canada. Add the same countries to `STRIPE_CONNECT_ALLOWED_COUNTRIES`, then make one test
   onboarding per country, Switzerland with an account in francs.
4. Before `vps validate`, check `EMAIL_ENABLED`, `FCM_ENABLED`, `FRONTEND_BASE_URL`, `ADMIN_CIDRS`, the private proof
   bucket, `PAYOUT_PROFILES_ENABLED` with its keys, and `FINANCE_DASHBOARD_ENABLED`. The last one is off by default
   and most finance pages answer 404 without it.
5. Rehearse the migrations on a restored copy, then the old image against the new schema.
6. The `infra/vps/vps` script and the image go together: the hourly cleanup replaced a command the old script calls.
7. Reinstall `infra/vps/docker-firewall.sh` on the server and restart `wacla-docker-firewall.service`, or the limits
   per address (500 connections) do not apply.
8. Check that the storage rule deletes hidden versions after 7 days, that nightly backups run and that
   `BACKUP_KEEP_MONTHLY` is 3.
9. After the start, compare `vps monitor` and `docker stats` with the caps in `compose.yml`. They add up to 7.5 GB of
   the server's 8, and 8.25 GB during the nightly backup; the proxy may now use 1.5 GB. If the application comes near
   3 GB, lower `WEB_CONCURRENCY` to 2.
10. Check 19 countries, 106,743 places, a photo upload, the live chat, a staff password reset, a staff email, a push,
    a paid Boost, a parcel approval and a refusal with its full refund.
11. Once the new app is out, staff switch on **Requires staff approval** for Medicine: Business settings, Parcel
    catalogue, Edit. Chargily stays off and manual euro payouts stay on.
12. The minimum app version: publish the build first, wait until Google Play serves it to everyone, then set the
    number. Too high a number locks every member out. Builds 1 to 6 do not have this check.

## Before the public launch

- **Real payments need a code change.** `v1_guards` in `infra/vps/runtime.py` accepts test mode only. No real payment
  has been made yet, with Stripe or Chargily. There is one signing secret per Stripe webhook: settle the test payouts
  before replacing it.
- Rotate the Backblaze keys. The payout evidence key must only read and write files of its bucket; rehearse one
  evidence upload with it.
- Remove the demo data. Give the application a database role that does not own the schema. Set recovery targets, and
  keep test tools out of the production image.
- After `bootstrap_super_admin`, remove `SHIPTRIP_SUPER_ADMIN_PASSWORD` from the environment.
- Legal: operator details on the Terms and Privacy pages, the privacy page in French and Arabic, how long payment
  records, chats and ID files are kept, and the rules for China and the Gulf.
- Google Play's Data safety form must mention the optional profile photo.
- Replace "Coming soon" on the home page with the store links.
- Never tried on a real device: the iPhone code (reminder buttons included), the Android reminder buttons, Google
  Play's update screen, app return after a long pause, photo memory on a low-end phone, a guest payment in Android
  Chrome, and the home page in Safari and Firefox.
- French and Arabic texts of the home page have not been read by a native speaker.
- The mailbox contact@wassla.eu must be read by someone.
- GitHub stops the scheduled uptime check after 60 days without activity in the repository; switch it on again.

## Waiting for Ismail

- Staged account deletion: the [design](parked/STAGED_ACCOUNT_DELETION.md) waits for a legal answer on what must be
  kept. Today an account is deleted only when nothing is open on it.
- May staff open a dispute? Must different people check, approve and send a payout once the team is larger?
- Sea legs are built and off. The legal position and the crossings were not checked.
- Should Charleroi and Bergamo airports also count as Brussels and Milan? Should a drive into Switzerland show a
  customs warning?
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
- Rating tags show in English in every language.
- Alerts are not sent again after a sender edits a parcel. An alert looks for its parcel in the eight newest pages
  and says "no longer open" beyond them.
- A sender learns that their email must be confirmed only when they submit the form.
- The schedule screen lets a traveler edit a leg that has left; the server refuses it.
- On a tablet, screens stretch to the full width.
- The `timezone` package knows the years up to 2037.

**Server**
- Expired email and reset codes and expired staff sessions are not deleted.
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
- Alerts carry no city names, because they show on a locked screen.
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
