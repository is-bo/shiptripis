# Phase A3: a blocked account deletion leaves a request staff can see

Google Play closed testing, Phase A3 (scope: `docs/WASSLA_FINAL_DEVELOPMENT_SCOPE.md`, PR #128),
2026-12-08. Lead: Claude Opus 5.5 (cloud). Code: lead (server) and DeepSeek V4.1 Flash Max (app),
reviewed by the lead.

## Why

Google Play asks that a member can request deletion of their account from the app. Wassla already
deleted an account at once when nothing was open; when a delivery, dispute, payout or request was
still open it answered 409 with the blockers and kept nothing, so staff never learned the member had
asked.

## What changed

- `AccountDeletionRequest` (`accounts.0011`): reference `DEL-` + 8 characters, status open or
  completed, the blocker codes of the last attempt, created, updated and completed times. At most one
  open request per member (partial unique constraint).
- A blocked deletion (`deletion.delete_account`) creates the open request, or refreshes its blockers,
  under the member's row lock, and the 409 adds `request_reference` and `requested_at`. The refusal is
  raised after the transaction commits, so the request is kept. Two blocked attempts share one request;
  a deletion committing meanwhile wins (410).
- The deletion that finally succeeds marks the open request completed in the same transaction as the
  erasure.
- `GET /api/me/deletion` carries `request` (reference and time) while one is open.
- Staff console: the person page shows the open request with its blockers; People has a "Deletion
  requested" filter; the Work list counts open requests (permission `view_users`).
- App: the delete screen shows "Your deletion request is saved (reference …, date)" with a Copy
  reference action, above the list of what to finish first.

Staff do not complete a deletion for the member: the member deletes the account in the app once
nothing blocks it. Staff see the request and help close what is open.

## Tests

- `apps/accounts/tests/test_a3_deletion_request.py`: a blocked attempt keeps one request with a
  reference and a second attempt reuses it; a wrong password or a staff account keeps no request; the
  check shows the open request; clearing the blockers deletes the account and completes the request; a
  deletion without a request leaves no row; the old access token is refused afterwards; the Work list
  counts open requests for `view_users` and links the People filter, and hides the row without it; the
  person page shows the request.
- `test_l15_api.py`: the helper's Work list fixture lists the new row.
- K3 and K7 query budgets: `admin.overview` 23 to 24 for the new Work list row (A2 added the other one).
- App: `test/store_report_block_delete_test.dart`: an open request is shown with its reference and
  copy action when the screen opens; a deletion blocked by something new shows the saved request; the
  notice fits a 360 px phone in Arabic.
- `test/st_journey_timing_test.dart`: the arrival-picker test picked a fixed date that is now in the
  past; it uses a date 30 days ahead of the real clock (same fix in A1 and A2).

## Screens (360 px)

| Saved request on the delete screen | [en](screenshots/play-a/a3-deletion-request-en.png) | [ar](screenshots/play-a/a3-deletion-request-ar.png) |
| --- | --- | --- |

The reference is isolated left to right, so Arabic keeps `DEL-…` and the date in order.
