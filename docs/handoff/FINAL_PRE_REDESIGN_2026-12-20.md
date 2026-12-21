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

1. Prepare Django, the finance worker and the Go stream worker. Check migration history and
   apply pending migrations in dependency order. Since #225 the repository adds `admin_panel`
   0013–0014, `parcels` 0019–0024, `trips` 0018 and `finance` 0048. Verify the private proxy,
   transactional mail and worker readiness.
2. Prepare the new app. Verify the next unused Android version code in Play Console.
   [The app](../../mobile/pubspec.yaml) is `1.0.5+6`, so use 7 or higher. Check the iOS Google
   prefix, Apple capability and matching token audiences before enabling
   [social sign-in](../WASSLA_SETUP_FOR_ISMAIL.md).
   [R3A](../PHASE_R3A_SMALL_APP_FIXES.md) removed the need for map tiles.
3. Release the server and the new app together.
4. Once both are live, staff turn on approval for the Medicine category in the staff console.
   Open **Business settings**, then **Parcel catalogue**, and choose **Edit** on **Medicine**.
   The form asks for a two-step code first. Under **Approval before publishing**, switch
   **Requires staff approval** on, write the **Reason** and save. This is an existing setting that staff change at
   launch. Nothing is hard-coded. Any other category rule, proof included, stays off until
   Ismail approves it.
5. Simulate Boost checkout, paid parcel approval and rejection with a full refund. Keep
   Chargily DZD off at launch.

## Later verification only

- Verify the Connect profile, test onboarding, live Stripe and Connect webhooks, provider
  mode and payout keyring.
- Rotate the three B2 keys with object-only access for payout evidence. Check backup and
  restore, database role separation, protected signing, uptime monitoring and timers.
  Review [W44a](../ROUND4_BUILD_PLAN.md) for removing test tools from the release image.
- Verify the sender and a monitored contact@wassla.eu mailbox. Review store accounts,
  disclosures, consent, privacy and terms.

The console redesign remains pending. Group settings with accessible labelled switches then.
