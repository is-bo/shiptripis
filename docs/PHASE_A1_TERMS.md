# Phase A1: Terms of Service and the 18+ declaration, recorded

Google Play closed testing, Phase A1 (scope: `docs/WASSLA_FINAL_DEVELOPMENT_SCOPE.md`, PR #128),
2026-12-08. Lead: Claude Opus 5.5 (cloud). Code: lead (server) and DeepSeek V4.1 Flash Max (app),
reviewed by the lead.

## Why

Nothing recorded that a member, or a guest who pays, had accepted the Terms or declared they are 18 or
older. Sign-up showed a passive line. Google Play and the cahier des charges need an accepted,
dated record per version. Ismail chose one box: "I am 18 or older and I accept the Terms of Service".

The legal texts at https://wassla.eu/terms and /privacy are drafts: the operator details are empty
until Ismail fills them (his instruction, 2026-12-08). Changing `terms.CURRENT_VERSION` asks everyone
again.

## Server

- `User.terms_version` and an append-only `TermsAcceptance` (`accounts.0010`): a member or a guest
  link, the version, the language, `adult_declared` (always true, checked by the database) and the
  time. A guest link records once per version.
- `apps/accounts/terms.py` owns the rule: `CURRENT_VERSION = "2026-12-08"`, `has_accepted`,
  `accept_for_member` (a conditional update, so a repeat records nothing) and `accept_for_guest`.
- Sign-up requires `accept_terms: true`; Google and Apple sign-in take it optionally and record it in
  the same transaction. Claiming an unconfirmed account by social sign-in clears an acceptance the
  claimant did not give.
- `POST /api/me/terms` records it; `/api/me` and every sign-in answer carry `terms_accepted`.
- `TermsAcceptedToWrite` answers 403 `terms_required` on starting something new: posting a parcel,
  creating or publishing a trip, proposing, countering, raising or accepting an offer, "I can carry
  this", a review, paying, a profile photo. Reading, cancelling, taking down, chat, deleting the
  account and finishing a delivery already under way stay open.
- Guest payment (app and web page) requires the box; the acceptance is recorded for the link before
  checkout starts. The payment amounts and flow are unchanged.
- The recipient's delivery-code email links the privacy notice, in English, French and Arabic.

## App

- Sign-up has one required box ("I am 18 or older and I accept the Terms of service and the Privacy
  policy", both links open the published pages); the form refuses to send until it is ticked. The
  Google and Apple buttons on sign-up send the acceptance only when the box is ticked; sign-in sends
  nothing. The passive notice is removed.
- `/auth/terms` ("One last step"): the same box, Accept (disabled until ticked, busy and error
  states) and Sign out; Back does not skip it. The router's one redirect holds a member whose account
  has `terms_accepted: false` there from anywhere except email confirmation, the name step and the
  guest payment link, and carries a safe `next`.
- A 403 `terms_required` from any call re-reads the account once, centrally in the API client, so a
  new Terms version opens the screen without per-screen code.
- The guest payment screen has the same box; Pay stays disabled until it is ticked.

## Tests

- `apps/accounts/tests/test_a1_terms.py` (15): sign-up needs the box and records the current version in
  the person's language; social sign-in with and without the box; an unproven acceptance does not bind
  the owner who claims the account; every gated action is refused until accepted while reading and
  taking down stay open; accepting opens the gate and a repeat records nothing; a new version asks
  again; app and web guest checkout need the box and record the payer once; the delivery-code email
  links the privacy notice in each language.
- App `test/a1_terms_test.dart` (14): sign-up refuses until ticked and sends the flag; social sign-up
  sends it only when ticked and sign-in never; the redirect holds an account without the Terms and
  not one with them, nor the guest payment link; accepting, a refused acceptance, signing out and Back;
  320 px at 1.6x text in Arabic; a `terms_required` answer opens the screen. Guest pay requires the
  box. Whole app suite 2465 passed.
- `apps/discovery/tests/test_guest_access.py`: "I can carry this" now also carries the Terms gate.
- Every existing sign-up and guest checkout test sends the box. A conftest fixture gives test members
  an accepted version (opt out with `@pytest.mark.terms_unaccepted`), as real members will have.

## Screens (360 px)

| Screen | English | Arabic |
| --- | --- | --- |
| Terms screen | [en](screenshots/play-a/a1-1-terms-screen-en.png) | [ar](screenshots/play-a/a1-1-terms-screen-ar.png) |
| Terms screen, box ticked | [en](screenshots/play-a/a1-2-terms-screen-ticked-en.png) | [ar](screenshots/play-a/a1-2-terms-screen-ticked-ar.png) |
| Sign-up with the box | [en](screenshots/play-a/a1-3-sign-up-box-required-en.png) | [ar](screenshots/play-a/a1-3-sign-up-box-required-ar.png) |
| Guest payment with the box | [en](screenshots/play-a/a1-4-guest-pay-box-en.png) | [ar](screenshots/play-a/a1-4-guest-pay-box-ar.png) |
