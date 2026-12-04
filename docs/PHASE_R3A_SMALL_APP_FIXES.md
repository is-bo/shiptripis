# Round 3 phone findings: small app fixes

- **Date:** 2026-12-03.
- **Source:** Ismail's phone test of `2e70883` (round 3), plus his later notes on dark mode, the Transfer
  time chip and maps. Investigation guides: `audit/round3/` and `audit/places-and-theme.md` (Codex),
  each claim checked against the code by the lead.
- **Branch:** `claude/r3-small-app-fixes`, one pull request into `main`. App only; no server change.

## What changed

| Finding | Cause (checked in code) | Fix |
|---|---|---|
| Dark mode is back to light after a restart | The choice lived only in memory (`DeviceSettings.themeMode`); nothing stored it | Stored as `app.theme_mode` beside the language in `TokenStore` (queued writes, last choice wins, kept across sign-out). `main()` reads language and appearance before the first frame (`loadDeviceSettings`), so a dark screen never opens light. The lazy language read it replaces is removed. First install stays light (owner's choice). |
| "Transfer time" unreadable in dark mode | The pill paints `accentSoft` but writes with `onAccent`, dark ink in both themes (1.23:1 in dark) | The icon and label use `textPrimary` (about 11.8:1 in dark, 14.8:1 in light). |
| Home jumps up and down while scrolling | Home was a lazy `ListView`: a section scrolled out of view was disposed with its `autoDispose` read, then came back as a skeleton of another height and reloaded, so the page moved under the finger. A test reproduced it first (the matches read 4 times after three scrolls). | Both Homes are a `SingleChildScrollView` + `Column`: every section stays mounted while Home is open and is read once per visit; pull-to-refresh still re-reads each section once. |
| Remove exact map-pin picking, hide maps | One map screen, reached from the parcel form's optional meeting points | The meeting-point fields, the map screen, its route, the map settings, `flutter_map`, `latlong2`, the private-location client and 31 unused strings are removed. Prices and distances are unchanged: the server computes them from the chosen city or airport coordinates, never from a pin. The canonical city and airport picker is unchanged. |

## Tests

- New: `app_settings_test.dart` (first frame dark, every stored value including unreadable, rapid
  changes), `home_scroll_test.dart` (no re-read on scroll back, row stays put, refresh reads once),
  transfer-pill colours in both themes (`ui01_trip_details_test.dart`), no meeting point in the parcel
  form or its payload (`st_request_posting_test.dart`).
- Rewritten to the new rule, with the reason: `l2b_home_discovery_test` ("far below the fold is not read
  until near" became "read once and not again on scroll back"), `k5_request_budget_test` (cold-start
  budget 8 to 11: three sections now read up front and never again on scroll).
- Removed with the feature: `preferred_point_test.dart`.

## Not done here

The server's private-location API and the deal screen's display of an existing point stay: no app can
create a point any more, and removing server columns needs Ismail's cleanup approval.
