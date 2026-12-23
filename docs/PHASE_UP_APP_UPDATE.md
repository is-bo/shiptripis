# Phase UP: new version message and forced update

Asked by Ismail on 2026-12-23. Android only: there is no iPhone app in a store yet. No migration, no
deployment, no app build.

## What a member sees

- **Offer.** When Google Play has a newer version for this phone, Home shows a sheet once for that version:
  "Update" or "Not now". Never over another screen. Nothing to set on the server.
- **Forced update.** When the installed build is lower than the number staff set, the app shows only "Update
  Wassla to continue". Asked at launch and each time the app comes back to the screen.
- **Update** opens Google Play's own full-screen update, which restarts the app. When Play cannot show it (the
  app was installed from a file, no update yet), the store page opens instead.

## How it is built

- **The number**: `minimum_android_build` in the marketplace policy (0 to 100,000, default 0: nobody is
  stopped). Console: Business settings, Marketplace, "App updates". Reason, version and audit row as for every
  setting.
- **`GET /api/app/version`** (`apps/core/app_version.py`): public, returns `{"minimum_android_build": n}` only.
- **App** (`mobile/lib/app/app_update.dart`, `features/update/app_update_screens.dart`). `UpdateGate` stands in
  place of the router, so no link, sheet or notification shows a screen over it. Only a clear answer stops the
  app: no network, a server error, an older server or an unreadable build leaves it open. Once stopped, a failed
  read keeps it stopped.
- New package `in_app_update` 5.0.0, the wrapper of Google Play's own update library.
- `AppSheet`'s title padding now follows the reading direction; in Arabic it was 8 px from the edge.

This is a way to move people off a version that no longer works, not a security control: the server still checks
every request itself.

## Using it

1. Publish the new build and wait until Google Play serves it to everyone.
2. Set the number to the oldest build that still works. Too high a number locks every member out; lowering it
   opens the app again the next time it comes to the screen.

Builds 1 to 6 (up to 1.0.5) do not have this check and cannot be stopped by it.

## Existing tests that changed, and why

| Test | Change |
| --- | --- |
| `test_marketplace_policy` | the form posts the new field and the saved section contains it |
| `test_l12a_offer_deadlines` | the form posts the new field |
| App: `egs_guest_mode` | the exact list of public addresses a guest may read gains the version read |
| App: `k5_request_budget` | cold start 12 to 13 and return 7 to 8 requests: the one version read |
| App: `handover_isolation` | the list of what the phone may store gains one key: the newest version already offered, a number |
| App: `support/fake_api` | answers the version read, with "nobody is stopped" |

## Not checked

A real phone with a build from Google Play: Play's update screen only appears once two builds with this code are
published.
