# Phase A2: report and block on public profiles, trips and parcel requests

Google Play closed testing, Phase A2 (scope: `docs/WASSLA_FINAL_DEVELOPMENT_SCOPE.md`, PR #128),
2026-12-08. Lead: Claude Opus 5.5 (cloud). Code: lead (server) and DeepSeek V4.1 Flash Max (app),
reviewed by the lead.

## Why

Google Play's user-generated content policy asks that members can report objectionable content and
block other members wherever that content is shown, and that the operator can act on a report.
Before this phase, report and block existed only inside a chat; trips, parcel requests and public
profiles in discovery had neither, discovery did not filter blocks, and staff could hide a profile or
pause a journey but not a parcel request.

## Server

- `ListingReport` (`discovery.0003`): reporter, target kind (profile, trip, request) and the target
  member, reason (spam, harassment, scam, inappropriate, prohibited, fake, other), optional note (500),
  status open, dismissed or actioned, and the deciding staff member, time and reason. One report
  per reporter and target, ever.
- `POST /api/discovery/reports`: 201 new, 200 repeat (answers the first report, never anyone else's);
  400 `own_content`; 404 `not_found` for a target the reporter cannot see (hidden, paused, unknown);
  401 for guests.
- `POST /api/discovery/blocks`: blocks the listing's owner with the chat's existing block (204,
  idempotent). Every discovery feed (trips, requests, people), the public profile and its reviews now
  leave out members blocked either way; guests still see everything. Blocking never touches a deal or
  a payment already made (tested).
- Staff can hide a parcel request (`parcels.0016`: `hidden_at`, `hidden_by`, `hidden_reason`):
  a hidden request leaves listings and matching (compatibility check `request_not_hidden`) until shown
  again. Hide and show need `manage_requests`, a reason, write `AdminAuditLog`, and staff never act on
  their own request.
- Console: a "Reported listings" queue and detail page (`review_safety`) grouping open reports by
  target, linking to the profile, journey or request page, with Dismiss and Mark actioned (reason
  required, one audit row for all the target's open reports; never on a report about the staff
  member's own listing). A new request detail page carries the
  hide and show actions. The Work list counts targets with open reports (one query).
- The admin helper lists the new pages and treats the two new member POST routes as never callable.

## App

- One three-dot menu (Report, Block) on another member's person page, the trip preview sheet, the
  Find Travelers trip sheet and the parcel request preview shown to travelers; never on the viewer's
  own profile, trip or request. A guest is asked for an account first.
- Report uses the chat's report sheet, now shared (`features/common/report_sheet.dart`, the chat's
  private copy is removed), with two extra reasons ("Prohibited or dangerous item", "Fake or
  misleading"), an optional note and "Also block this member".
- Block asks first ("Deliveries already paid continue. You can unblock in Profile > Blocked
  people."), then closes the detail and re-reads every feed, match list and person page that could
  show that member. `own_content`, `not_found` and `profile_not_found` have designed sentences.
- Two shared fixes found by the Arabic large-text test: the "verified" pill on the traveler panel
  wraps instead of overflowing, and confirmation dialogs scroll at large text.
- Known limit: the menu hides on your own trip or request only once your own lists are read; until
  then it can show, and the server refuses with the designed `own_content` sentence.

## Tests

- `apps/discovery/tests/test_a2_listing_reports.py` (26): reports per kind and repeats; own content,
  hidden or unknown targets, guests, unknown reasons and mismatched identifiers refused; blocks from
  each kind, idempotent, own and unknown refused; no report echoes another member's; a block hides the
  two members from each other in every feed and on the profile but not from guests; hiding a request
  takes it out of listings and matching until shown; capability, own-case and reason rules for staff on
  both pages, and staff never decide reports about their own listing; queue, detail and Work list; a report and a block leave the deal and payments untouched.
- App `test/a2_report_block_test.dart` (11): menu on someone else's profile, trip and request and not
  on your own; report bodies per kind; block confirms, calls and refreshes; guests sign in first;
  refusals show the designed copy; Arabic at a small phone. Whole app suite 2461 passed.
- `test_guest_access.py` updated for the new routes; K7 query budget `admin.overview` 22 to 23.

## Screens (360 px)

| Screen | English | Arabic |
| --- | --- | --- |
| Trip details with the menu | [en](screenshots/play-a/a2-1-trip-details-en.png) | [ar](screenshots/play-a/a2-1-trip-details-ar.png) |
| Report or block | [en](screenshots/play-a/a2-2-menu-en.png) | [ar](screenshots/play-a/a2-2-menu-ar.png) |
| Report sheet | [en](screenshots/play-a/a2-3-report-sheet-en.png) | [ar](screenshots/play-a/a2-3-report-sheet-ar.png) |
| Block confirmation | [en](screenshots/play-a/a2-4-block-confirm-en.png) | [ar](screenshots/play-a/a2-4-block-confirm-ar.png) |
| Person page with the menu | [en](screenshots/play-a/a2-5-person-page-en.png) | [ar](screenshots/play-a/a2-5-person-page-ar.png) |
