# Before the console redesign · 20 December 2026

The [progress board](../WASSLA_L_SERIES_PROGRESS.md#board) records the work merged into
`codex/wassla-next` through `65140087`. This note supersedes the
[19 December checklist](PRE_REDESIGN_2026-12-19.md). At Ismail's request the server was
left untouched. No live checks, deployments, restarts, setting changes or app builds took
place. **Each of these actions requires separate approval from Ismail.**

## New changes

- #240 refreshes [place names](LOCALIZED_PLACE_REFRESH.md) on active screens when the app
  language changes, preserving typed queries.
- #241 keeps [staff recovery](STAFF_RECOVERY.md) inside the private console. A single-use
  code expires after 30 minutes. Successful resets revoke sessions and create an audit record.
  Sign-in still requires the authenticator. A lost authenticator needs Super Admin help.
- #242 adds an Arabic IBAN hint and accepts a [bank PDF](EUR_BANK_PDF.md) up to 8 MiB for
  manual euro payouts. Upload starts only on submission.
- #243 offers [route alerts](ROUTE_ALERT_OFFERS.md) after a trip or paid parcel goes public
  and on empty searches. Only confirmation saves an alert.
- #244 lets Finance or Super Admin [correct an unsent manual payout](UNSENT_MANUAL_PAYOUTS.md).
  Stop any instruction and confirm no money left the bank. Fresh two-step verification, a
  reason and an audit record are required. The traveler remains owed the amount. Stripe payouts,
  holds, disputes and the operator's own cases are excluded.
- #245 removes [five unused definitions](UNUSED_SERVER_CODE.md). Whole seconds in one test
  fixture prevent false matches on private weights. All privacy assertions remain. Keep financial
  history and fields with active readers or writers. Review and approve any deletion of demo
  data or branches separately.

## Checks

Mobile PRs #240, #242 and #243 passed 14 checks each. Backend PRs #241, #244 and #245 passed
15 checks each, Schema drift included. Focused Back, Add recipient and payment routing tests
passed. Physical Back, actual push receipt, the native PDF chooser and sign-in still need
a real device check.

## Release order

**The new app and the new server go out together.** The new server does not accept parcel
pricing or posting from app 1.0.5 (build 6). That build has no real users and is not supported.

The live server runs release `20269959` (#221, checked on 22 December 2026), so this release
also brings #222 to #225: the upgrade starts from #221, not from `main`. Start only after
Ismail's explicit approval.

1. Every check is green. Squash merge `codex/wassla-next` into `main` and note the full commit
   id. Before the branch is deleted, tag `20e2eb4d` so the picture and PDF links in
   `docs/mobile-ux` keep working.
2. Plan 10 to 15 minutes of downtime. The place import grows from 91,890 to 106,743 places and
   took 7 minutes in the audit.
3. In Stripe Connect, allow Belgium, the Netherlands, Italy and Switzerland, and check Portugal,
   the United Kingdom, the United States and Canada.
4. On the server, check out the commit and run `vps prepare-config`. Set `RELEASE_ID`, `APP_IMAGE`
   and `BACKUP_IMAGE`, add `BE`, `NL`, `IT` and `CH` to `STRIPE_CONNECT_ALLOWED_COUNTRIES`, then run
   `vps validate`.
5. Check `EMAIL_ENABLED`, `FRONTEND_BASE_URL`, `ADMIN_CIDRS`, the private proof bucket,
   `PAYOUT_PROFILES_ENABLED` with its keys, and `FINANCE_DASHBOARD_ENABLED`. The last one is off by
   default, and most of the new finance pages answer 404 without it.
6. Rehearse the migrations on a restored copy, then the old image against the new schema, and
   write the rollback down. The three required columns added to existing tables
   (`parcels` 0019 and 0021, `trips` 0018) have a database default, so the previous release can
   still create parcels and trips. `vps restore` only restores into a test database.
7. Run `vps build` once `infra/vps/requirements.lock` is final. Prepare the app with a new version
   name and the next unused Android version code, 7 or higher ([now](../../mobile/pubspec.yaml)
   `1.0.5+6`). Check the iOS Google prefix, Apple capability and matching token audiences before
   enabling [social sign-in](../WASSLA_SETUP_FOR_ISMAIL.md).
   [R3A](../PHASE_R3A_SMALL_APP_FIXES.md) removed the need for map tiles.
8. Run `vps deploy`. It applies `admin_helper` 0004, `admin_panel` 0013 and 0014, `boosts` 0004,
   `finance` 0047 and 0048, `parcels` 0019 to 0024 and `trips` 0018.
9. Check `/healthz`, `/readyz`, the worker, 19 countries and 106,743 places. Release the app at the
   same time.
10. Staff turn on approval for the Medicine category in the staff console. Open **Business
    settings**, then **Parcel catalogue**, and choose **Edit** on **Medicine**. The form asks for a
    two-step code first. Under **Approval before publishing**, switch **Requires staff approval**
    on, write the **Reason** and save. This is an existing setting that staff change at launch.
    Nothing is hard-coded. Any other category rule, proof included, stays off until Ismail
    approves it. Chargily stays off, manual euro payouts stay on.
11. Try staff recovery, a staff email, a push, a paid Boost, a parcel approval, a rejection with
    its full refund, and a Swiss test onboarding.

Real payments need a separate code change: `infra/vps/runtime.py` accepts test mode only.

## Later verification only

- Verify the Connect profile, test onboarding, live Stripe and Connect webhooks, provider
  mode and payout keyring.
- Rotate the three B2 keys with object-only access for payout evidence. Check backup and
  restore, database role separation, protected signing, uptime monitoring and timers.
  Review [W44a](../ROUND4_BUILD_PLAN.md) for removing test tools from the release image.
- Verify the sender and a monitored contact@wassla.eu mailbox. Review store accounts,
  disclosures, consent, privacy and terms.

The console redesign remains pending. Group settings with accessible labelled switches then.
