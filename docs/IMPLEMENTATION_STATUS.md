# Waçla V1 Implementation Status

## Faster and lighter (2026-12-23)

The trip list, Find Travelers, the proposals, the notifications, the city search and the staff console read far less
from the database, the main reads no longer rebuild their SQL on every call, and the proxy compresses every answer
and has the memory for 5,000 connected phones. Lists show a small copy of a parcel's photo, kept on the phone. The
app is 3 MB lighter and changes its live connection without a gap. Prices, matches, statuses and rights are
unchanged. Two migrations: `trips` 0019 (one index) and `parcels` 0025 (`small_object_key`). App and server are
released together. No deployment. See the [phase record](PHASE_PF_PERFORMANCE.md).

## The new home page of the public site (2026-12-23)

`/`, `/en/`, `/fr/` and `/ar/` are the page Ismail approved: the price of a parcel for the visitor's own trip,
and the app playing that delivery step by step over its dotted Earth. On a phone the back button closes the city
chooser. The old globe and its code are gone; the legal and support pages are unchanged. Static files written by
`tools/web/home/build.py`. No migration. No deployment. See the [phase record](PHASE_WH_WEB_HOME.md).

## Hardening before the release (2026-12-23)

Tighter limits at the public proxy, on images and on realtime connections. A disputed payment funds no
delivery, a banned traveler's payouts wait for staff, and a city changed after paying has a price limit.
Inviting staff or opening a staff account asks for a fresh code; the technical account page no longer adds
or deletes accounts or sets passwords. A trip, a saved place and an exact address are shown to fewer
people. One migration, `admin_panel` 0016 (no database change). No deployment; the server's firewall script
must be installed again with the next one. See the [phase record](PHASE_SH_HARDENING.md).

## Account deletion, small version (2026-12-23)

A Super Admin can delete a member's account when they ask by email, with the same rules as in the app. A trip
that is over no longer blocks a deletion. Parcel photos that were never posted and tickets nobody reviewed are
deleted by the hourly pass. A parcel nobody paid for closes 30 days after its deadline. No migration. No
deployment; the server script and image go together. See the [phase record](PHASE_AG_ACCOUNT_DELETION_SMALL.md).

## New version message and forced update (2026-12-23)

The Android app offers a new version once when Google Play has one, and shows only "Update Wassla to
continue" when its build is lower than the number staff set in Business settings (`minimum_android_build`,
0 by default: nobody is stopped). New public read `GET /api/app/version`, one new package `in_app_update`.
No migration. No deployment or build. See the [phase record](PHASE_UP_APP_UPDATE.md).

## Six faults of the staff console (2026-12-23)

Trying a stopped email job again really sends its email. No settings form saves over a version it was not
opened on. A person's activity shows amounts only to staff with finance rights. "Mark payout paid" is gone:
the server always refused it. A posting payment whose parcel awaits approval offers no refund. The largest
Boost is €500 instead of €1,000,000. One migration, `core` 0014 (settings data only). No deployment. See the
[phase record](PHASE_AF_ADMIN_CONSOLE_FIXES.md).

## The staff console in its new design (2026-12-23)

Every page of the staff console follows the design Ismail approved: ivory and navy like the app, one menu
with what waits, one list and one form style, plain words, and a layout for phones. Addresses, rights,
two-step checks, reasons and audit records are unchanged. A refund is offered only when the server would
accept it. No migration. No deployment. See the [phase record](PHASE_AD_ADMIN_CONSOLE_DESIGN.md).

## Wassla Support chat and photos in chat, app (2026-12-23)

Wassla Support is the first row in Messages. Both chats take photos and keep messages written without
internet until it is back. Every "Contact support" button opens the chat with the delivery attached. Both
people are told when staff can read their chat during a dispute. One new package, `path_provider`. It needs
the server part below: the two are released together. No deployment or build. See the
[phase record](PHASE_SC_SUPPORT_CHAT.md).

## Wassla Support chat and photos in chat, server (2026-12-23)

Members write to Wassla Support from Messages and staff answer from the console, with an instant email
when somebody waits. Both chats take photos. During an open dispute staff can read the sender and
traveler's chat, and each opening is recorded. New right `answer_support`, new switch
`support_chat_enabled`. Money rules are unchanged. New migrations in `support`, `chat`, `admin_panel`
0015, `finance` 0049 and `notifications` 0011. No deployment. See the [phase record](PHASE_SC_SUPPORT_CHAT.md).

## Audit and design review fixes (2026-12-22)

Fixes from the audit of `codex/wassla-next` and the review of the new design. Payouts resume after a
hold or a refund, staff cannot pay out their own deliveries, a payout with never-approved bank details
moves to the corrected account once Finance approves it, a finished dispute cannot get a second,
different decision, and one PDF check serves proofs and bank documents. The server sends the data the
new screens lacked. Two small migrations (`admin_helper` 0004, `boosts` 0004) change choices only.
No deployment or build. See the [phase record](PHASE_AUDIT_FIXES.md).

## New look (2026-12-22)

The app's screens follow the design Ismail approved on 2026-12-22: ivory and navy, one plain next
step a page, one dotted Earth for a parcel on its way. Home leads to Find travelers and Find
parcels. The French and Arabic wording was corrected throughout. App only: no server change,
migration, deployment or build. What the server should add is listed in the
[phase record](PHASE_NEW_LOOK.md).

## Review fixes (2026-12-21)

Fixes from the independent review of `codex/wassla-next`. Products need a declared value above zero
(envelopes and documents excepted) and a quantity from 1 to 999. Trip screens never show category
codes. Staff keep what they typed when a new two-step code is needed. Signed-in travelers read each
product's description, which replaces the sender-and-staff-only rule of 2026-12-19. Staff handling
an active dispute can open the parcel's product proof. The branch's 834 images are removed. No
migration, deployment or live change. See the [phase record](PHASE_REVIEW_FIXES.md).

## Staff console redesign (2026-12-21)

PRs #247–#254 merged into `codex/wassla-next`. Staff now have a role-based Overview, direct
queue links, responsive case pages, authorized search and grouped settings. Private recovery,
two-step verification and manual payout safeguards remain in place. All 98 existing routes and
the new search resolved. The redesign adds no migration. Deployment and device verification
are still pending. See the [final handoff and release dependencies](handoff/ADMIN_CONSOLE_REDESIGN_COMPLETE.md)
and the [33 scenarios and screenshots](PHASE_ADMIN_CONSOLE_8_QUALITY.md).

## Staff recovery, payout corrections and mobile updates (2026-12-20)

PRs #240–#245 merged into `codex/wassla-next`. Staff can recover passwords through the private
console and still need their authenticator to sign in. Finance and Super Admin can correct an
unsent manual payout while preserving the amount owed. The app refreshes place names on language
changes, accepts a PDF for manual euro bank details and offers route alerts after publication
or an empty search. Cleanup removed five unused backend definitions. No deployment, live change
or app build was made. See the
[final pre-redesign handoff](handoff/FINAL_PRE_REDESIGN_2026-12-20.md).

## Product descriptions and trip product preferences (2026-12-19)

PRs #237 and #238 merged into `codex/wassla-next`. Senders can add an optional description per
counted parcel line, visible only to the sender and authorized staff reviewing a pending parcel. Quantity is
editable with a default of one, totals cover the whole line and the one-tap envelope flow is
unchanged. Travelers set category defaults and per-type exceptions on trip forms, and every
product is checked at matching and final acceptance. No deployment, live change or app build was
made. Existing release needs still apply. See the
[product descriptions handoff](handoff/PRODUCT_DESCRIPTIONS.md) and the
[trip preferences handoff](handoff/TRIP_PRODUCT_PREFERENCES.md).

## Parcel catalogue, paid Boosts and staff alerts (2026-12-19)

PRs #226–#235 merged into `codex/wassla-next`. Senders can declare several products, upload
private proof when required and pay for a Boost before it affects ranking. Flagged parcels stay
hidden after payment until staff approve them. Rejection starts a full refund, including fees.

Staff can edit catalogue rules and get email when new work arrives. Public password reset
excludes staff. The app also offers optional suggestions for usual routes, alerts and traveler
ID. Deployment and an app build are pending. See the [release handoff](handoff/PRE_REDESIGN_2026-12-19.md).

## Pay for a Boost or its increase in the app (2026-12-18)

The sender reviews the server's quote (the increase plus its fee) and pays before a Boost applies.
Only increases are possible, at the delta plus fee. Extending the deadline keeps the paid Boost
free, and an unmatched request refunds fees and Boost in full. No Boost charge at acceptance.
API confirmed with backend PR #228 and Flutter PR #227. See the [phase record](PHASE_BOOST_APP.md)
and [handoff](handoff/BOOST_APP_2026-12-18.md).

## Paid Boost before ranking (server, 2026-12-18)

The sender prepays each increase and its fee. Only confirmation changes the traveler reward,
the ranking and open offers. The posting payment and paid increases fund the deal together.
A deadline extension carries them forward for free. Unmatched refunds cover every payment
and fee. See [Paid Boost](PHASE_PAID_BOOST.md) and the companion app change in PR #227.

## Member password reset excludes staff (2026-12-18)

Staff addresses receive the same responses as unknown addresses. The app sends no reset email
and refuses codes issued before promotion, including the extra mailbox challenge. See the
[phase record](PHASE_MEMBER_PASSWORD_RESET.md).

## Belgium, the Netherlands, Italy and Switzerland (2026-12-17)

The catalogue and the app add Belgium, the Netherlands, Italy and Switzerland: 14,735 towns, 61
regions and 57 airports, each airport linked to the town it serves, with Arabic and French names, and
road legs in the continental European network. Belgium, the Netherlands and Italy are paid by Stripe
in euros; Switzerland by Stripe in Swiss francs, like Canada (migration `finance/0047`).
See the [phase record](PHASE_NC2_BE_NL_IT_CH_CATALOGUE.md).

## Partial city matches at the paid price; "posted" only after payment (2026-12-17)

A sender whose parcel matches a trip from or to another city of the same countries can move pickup or
delivery to that city at the price already paid (no extra charge, no refund); another country is
refused. The "Posted" popup no longer appears before the posting payment. See the
[phase record](PHASE_PM_PARTIAL_CITY_MATCHES.md).

## Mobile visual polish (2026-12-17)

The app looks less flat: Home's two main actions are solid sun and navy tiles, sending and carrying
each have their own colour, statuses are coloured badges, cards stand off the background, and only
one button per screen is solid ink. Layout and behaviour are unchanged. See the
[phase record](PHASE_UX_VISUAL_POLISH.md).

## Mobile UX redesign, phase 5: usability scenarios and device, language and accessibility sweep (2026-12-17)

The redesign's seventeen usability scenarios run as tests, and every redesigned screen is checked on
four phone shapes, three languages and three text sizes for overflow, reachability, right-to-left and
accessibility; the issues found were fixed. The mobile redesign is complete; the admin console
redesign is next. See the [phase record](PHASE_UX_REDESIGN.md) and the
[handoff](handoff/STAGE3_MOBILE_UX_TO_ADMIN_CONSOLE_2026-12-17.md).

## Mobile UX redesign, phase 4: messages, notifications, profile, discovery and problems (2026-12-17)

Messages and notifications name the parcel, the route and the other person. The profile is one hub
with trust, money and settings; earnings are split per currency with what is still expected. Finding
a traveler keeps the parcel on top and stays on the list after asking. A new trip walks through its
publication checklist. Every delivery screen has one "Having a problem?" sheet. See the
[phase record](PHASE_UX_REDESIGN.md).

## Mobile UX redesign, phase 3: fixed-price offers, payments and handovers (2026-12-17)

A traveler sees one request with what they earn and Accept or Decline; the sender sees what they paid
and can withdraw. Payment screens show paid and left from the server, and paying for a parcel ends on
"Your parcel is published". Pickup and delivery screens keep the parcel on top, explain each code
error and end on a clear success that leads back to the trip. See the
[phase record](PHASE_UX_REDESIGN.md).

## Mobile UX redesign, phase 2: trip dashboard, parcel workspace and delivery screen (2026-12-17)

A trip opens on a dashboard: what it is carrying and earning, then Deliveries, Offers and Trip
details. A parcel opens on its identity ("You're sending") and one status card with the one thing to
do next. A delivery opens on the parcel, the next step and the other person, with details folded
away and problems at the bottom. The deal detail now names the parcel and the other person like the
list rows, and links their public profile only while it is visible. See the
[phase record](PHASE_UX_REDESIGN.md).

## Mobile UX redesign, phase 1: navigation, Home, My parcels and My trips (2026-12-17)

Tabs are Home, My parcels, My trips and Messages; profile and notifications sit in every tab header
and the global sender/traveler switch is gone (each parcel, trip or delivery says which side the
member is on). Home shows two permanent actions (Send a parcel, I'm traveling), what needs the
member, what is in progress and Explore. My parcels holds one card per parcel from posting to
completion; My trips lists trips with their delivery counts. Deal and chat list rows now carry the
parcel name, the other person (first name) and an open-problem flag. See the
[phase record](PHASE_UX_REDESIGN.md).

## Fixed price: the sender pays in full before posting, no negotiation (2026-12-17)

The traveler's reward is the formula's suggested price for the parcel's route, weight, size and
dates, Wassla's fee on top; the sender pays the whole amount before the request is published and
the deal is funded from it at acceptance (only a Boost can remain to pay). No deposit, no chosen
reward, no counter-offers or raises, no traveler price; a decline closes that parcel and trip. A
traveler carries a paid parcel only if paid in its currency. Nobody by the deadline: the sender
extends it or gets a full refund, automatic after 7 days. Route and weight cannot change after
posting. See the [phase record](PHASE_FP_FIXED_PRICE.md) and spec addendum section 30.

## Manual euro payouts for travelers outside Stripe Connect countries (2026-12-16)

Travelers banking in AE, TR, CN, QA, SA, MA and TN can receive their EUR
earnings by manual international bank transfer paid by staff and recorded with
a receipt, with the payout switch `payments.payout.manual_eur_enabled`
(on unless staff switch it off, editable in Business settings with audit), a new
`/api/payouts/profiles/eur-manual` endpoint, console reveal/review support and
the new mobile bank-details screen. See the
[phase record](PHASE_ME_MANUAL_EURO_PAYOUTS.md).

## Stripe payouts in pounds and dollars for the UK, the US and Canada (2026-12-16)

See the [phase record](PHASE_LC_STRIPE_LOCAL_CURRENCY.md).

## Stripe payouts: Portugal joins France, Germany and Spain (2026-12-16)

- `CONNECT_COUNTRY_CEILING` is now FR, DE, ES, PT. Portugal banks in euros, so nothing else in the
  payout path changes. The deployment still lists its own countries in
  `STRIPE_CONNECT_ALLOWED_COUNTRIES`; PT must be added there (and in the Stripe dashboard's Connect
  countries) at the next deploy. The payout screen names countries with the shared
  `countryDisplayName` instead of its own four-country copy.

## Release payout holds from the Stripe payout page and keep stuck payouts visible (2026-12-16)

See the [phase record](PHASE_REVIEW_A9_HOLDS_AND_NO_SHOW_NOTE.md).

## Catalogue: eleven more countries, not yet offered in the app (2026-12-15)

- The geography catalogue now carries Great Britain, Portugal, Türkiye, the UAE, China, Qatar, Saudi
  Arabia, Canada, the United States, Morocco and Tunisia: towns from GeoNames, ISO regions, and
  1,064 airports each linked to the town it serves. Clocks and road networks cover them, and matching
  is tested on their real rows. Their regions, big towns and main airports read in Arabic and
  French, and the app names the eleven countries in all three languages. The app still offers only
  the four launch countries. See the
  [phase record](PHASE_NC_NEW_COUNTRIES_CATALOGUE.md).

## Merge the mobile design system with Bold Text intact (2026-12-15)

See the [phase record](PHASE_FINAL_TYPOGRAPHY_WEIGHTS.md).

## Apply the member no-show window to staff (2026-12-15)

See the [phase record](PHASE_FINAL_STAFF_NO_SHOW_WINDOW.md).

## Surface bank payouts Stripe created but we could not bind (2026-12-15)

See the [phase record](PHASE_FINAL_UNBOUND_BANK_PAYOUTS.md).

## Keep unknown payouts unknown after a credentials error (2026-12-15)

See the [phase record](PHASE_FINAL_UNKNOWN_PAYOUT_REPLAYS.md).

## Release closed chargeback holds for retention and audited staff clearance (2026-12-15)

See the [phase record](PHASE_FINAL_CLOSED_DISPUTE_HOLDS.md).

## Refresh a replacement payout account before the traveler confirms (2026-12-15)

See the [phase record](PHASE_FINAL_REPLACEMENT_REFRESH.md).

## Recover the agreed pickup of older deals at funding (2026-12-15)

See the [phase record](PHASE_FINAL_PICKUP_AT_FUNDING.md).

## Keep pending payout deadlines when the sweep runs (2026-12-14)

See the [phase record](PHASE_FINAL_PAYOUT_DEADLINES.md).

## Shared phone design system (2026-12-13)

[PR #190](https://github.com/is-bo/shiptripis/pull/190) targets `next-phase` and merges last. No style pins the variable fonts' weight axis: Flutter sets it from each style's weight, so the phone's Bold Text setting still makes text bold (tested). See the [phase record](PHASE_MOBILE_DESIGN.md).

## Offer the incoming route in an existing parcel form (2026-12-13)

See the [phase record](PHASE_FINAL_PARCEL_ROUTE.md).

## End chargeback protection after a loss (2026-12-13)

See the [phase record](PHASE_FINAL_CHARGEBACK_CLOSURE.md).

## Bound routine polling of confirmed bank settlements (2026-12-13)

See the [phase record](PHASE_FINAL_PAYOUT_SWEEP.md).

## Verify all 14 checks on the combined branch (2026-12-13)

See the [phase record](PHASE_FINAL_COMBINED_CI.md).

## Require a stable request ID for every staff refund (2026-12-13)

See the [phase record](PHASE_FINAL_REFUND_REQUESTS.md).

## Require fresh email proof after repeated failed sign-ins and resets (2026-12-13)

See the [phase record](PHASE_FINAL_EMAIL_CHALLENGE.md).

## Email staff when their work needs them (2026-12-13)

See the [phase record](PHASE_STAFF_WORK_EMAILS.md).

## Specify restricted account access and unresolved cases (2026-12-13)

See the [phase record](PHASE_REVIEW_DELETION_PLAN.md).

## Explain photo and retention rules in all three languages (2026-12-13)

See the [phase record](PHASE_REVIEW_RETENTION_COPY.md).

## Keep recipient email ownership private (2026-12-13)

See the [phase record](PHASE_REVIEW_RECIPIENT_PRIVACY.md).

## Protect evidence access during settings failures (2026-12-13)

See the [phase record](PHASE_REVIEW_STAFF_EVIDENCE.md).

## Lock a dispute before accepting uploaded evidence (2026-12-13)

See the [phase record](PHASE_REVIEW_DISPUTE_UPLOAD.md).

## Protect legitimate sign-ins and retire old staff sessions (2026-12-13)

See the [phase record](PHASE_REVIEW_ACCESS_AND_RETURNS.md).

## Verify Google identity again before deletion (2026-12-13)

See the [phase record](PHASE_REVIEW_GOOGLE_PROOF.md).

## Sweep every payout and secure bank retries (2026-12-13)

See the [phase record](PHASE_REVIEW_BANK_RETRY.md).

## Keep one parcel draft open (2026-12-13)

See the [phase record](PHASE_REVIEW_SINGLE_FORM.md).

## Freeze pickup at acceptance (2026-12-13)

See the [phase record](PHASE_REVIEW_PICKUP_TIME.md).

## Bound identity photo uploads and decoding (2026-12-13)

See the [phase record](PHASE_REVIEW_KYC_IMAGE_SIZE.md).

## Retain audited dinar payout details (2026-12-13)

See the [phase record](PHASE_REVIEW_DINAR_DETAILS.md).

## Keep held files from blocking cleanup (2026-12-13)

See the [phase record](PHASE_REVIEW_FAIR_PURGE.md).

## Manage preservation orders in the console (2026-12-13)

See the [phase record](PHASE_REVIEW_PRESERVATION_ORDERS.md).

## Keep card evidence through the chargeback window (2026-12-13)

See the [phase record](PHASE_REVIEW_CARD_WINDOW.md).

## Enforce the 90-day retention minimum (2026-12-13)

See the [phase record](PHASE_REVIEW_RETENTION_MINIMUM.md).

## Allow incident reports during and after disputes (2026-12-13)

See the [phase record](PHASE_REVIEW_INCIDENT_WINDOW.md).

## Keep payout confirmations valid through routine checks (2026-12-13)

See the [phase record](PHASE_REVIEW_PAYOUT_CONFIRMATION.md).

## Reopen bank checks and protect unsettled cases (2026-12-13)

See the [phase record](PHASE_REVIEW_BANK_WAKES.md).

## Apply the remaining deposit after a partial refund (2026-12-12)

See the [phase record](PHASE_REVIEW_PARTIAL_DEPOSIT.md).

## Staff refund identity and automatic returns (2026-12-12)

See the [phase record](PHASE_REVIEW_REFUND_IDENTITY.md).

## Plan staged account deletion with limited access for open cases (2026-12-12)

See the [phase record](PHASE_B1_STAGED_DELETION.md).

## Retention settings and automatic purge (2026-12-12)

See the [phase record](PHASE_B2_RETENTION.md).

## Refusal at pickup, incidents and parcel value claims without automatic money changes (2026-12-12)

See the [phase record](PHASE_B3_INCIDENTS.md).

## Replacement Stripe accounts and bank event ordering (2026-12-12)

See the [phase record](PHASE_R4O_PAYOUT_DESTINATION.md).

## Rescheduled pickup, ticket review and trip cancellation (2026-12-12)

See the [phase record](PHASE_R4N_SCHEDULE_SAFETY.md).

## Traveler confirmation after a Boost reduction (2026-12-12)

See the [phase record](PHASE_R4G_BOOST_CONFIRMATION.md).

## Parcel draft recovery and duplicate prevention (2026-12-12)

See the [phase record](PHASE_R4K_PARCEL_DRAFTS.md).

## Staff refunds and dinar refund totals (2026-12-12)

See the [phase record](PHASE_R4A_STAFF_REFUNDS.md).

## Back navigation from notifications (2026-12-12)

See the [phase record](PHASE_R4M_NOTIFICATION_BACK.md).

## Recipient email, route controls and payment messages (2026-12-12)

See the [phase record](PHASE_R4L_RECIPIENT_AND_TRIP_CHOICES.md).

## Payout delay and exchange rate safeguards (2026-12-12)

See the [phase record](PHASE_R4I_CONSOLE_GUARDS.md).

## Repository and workflow safeguards (2026-12-12)

See the [phase record](PHASE_R4J_REPOSITORY_HYGIENE.md).

## Counteroffers and deadlines (2026-12-12)

See the [phase record](PHASE_R4F_OFFER_DEADLINES.md).

## Uploads, connection recovery, checkout and inbox (2026-12-12)

See the [phase record](PHASE_R4H_MOBILE_RECOVERY.md).

## Recovery during service outages (2026-12-12)

See the [phase record](PHASE_R4E_SERVER_RESILIENCE.md).

## Parcel and evidence privacy (2026-12-12)

See the [phase record](PHASE_R4C_PARCEL_PRIVACY.md).

## Account verification and staff access (2026-12-12)

See the [phase record](PHASE_R4D_STAFF_ACCESS.md).

## Euro payment before Stripe payout setup (2026-12-11)

See the [phase record](PHASE_R4B_EURO_PAYOUT_SETUP.md).

## Fix: saving a journey failed after choosing another city's airport (2026-12-11)

- A traveller who named a city, then searched and chose an airport that serves another city (DLE
  for a city with no airport of its own), got "Reload this screen and try again" on save. The app
  sent the named city as the journey's endpoint and the airport on the leg; the server requires
  both to resolve to the same city and refused. The app now sends the airport as the journey's
  endpoint in that case, as a reopened journey already shows it. Server unchanged.

## Fix: a PNG chosen for the ID check was refused (2026-12-08)

- Android's photo picker (quality 92) re-saves a PNG without transparency as JPEG but keeps the
  `.png` name, and the app labels the part from the name. The KYC service compared the bytes with
  that label and answered 415 "invalid image content". It now takes the type from the bytes (JPEG
  or PNG only, still fully decoded) and stores the object under the true type.

## Fix: the ID check upload failed with "check your internet connection" (2026-12-08)

- Since the 2026-12-03 dependency upgrade (SimpleJWT 5.5.1) Django writes `user_id` in tokens as a
  string. The Go services read it as a number and refused every token: the ID check upload, and the
  chat and notification sockets. The KYC service answered 401 before reading the photos, which the
  phone saw as a dropped connection. Go now reads the string (`pkg/auth`), with a test on the exact
  payload Django issues.
- The app also renews an access token that expires within a minute before any upload (an upload
  is still never resent by itself after a 401; the member presses Retry, rule P3B).

## Google Play closed testing A1: Terms of Service and 18+ recorded (2026-12-08)

- Sign-up, social sign-up and guest payment carry one required box ("I am 18 or older and I accept
  the Terms"); the server records who accepted which version, when and in which language. Members
  who have not accepted the current version are held on a Terms screen, and the server refuses
  anything new until they accept. Legal texts stay drafts. See the
  [phase record](PHASE_A1_TERMS.md).
## Google Play closed testing A2: report and block on profiles, trips and requests (2026-12-08)

- Members can report or block from a person's page, a trip and a parcel request, not only from chat.
  A block takes both members out of each other's feeds and profile; guests still see everything.
  Staff decide reports in a "Reported listings" queue and can now hide a parcel request (with a
  reason and an audit row). See the [phase record](PHASE_A2_REPORT_BLOCK.md).

## Google Play closed testing A3: a blocked account deletion is kept for staff (2026-12-08)

- When something is still open, deleting the account now saves a deletion request with a reference
  (`DEL-…`) that the member sees and can copy in the app, and staff see on the person page, in a
  People filter and on the Work list. The member still finishes the deletion in the app once nothing
  blocks it; that deletion marks the request completed. See the
  [phase record](PHASE_A3_DELETION_REQUEST.md).

## Wassla round 3: trip reminders reach the traveler (2026-12-04)

- A parcel paid after its leg's question was due is now asked about: funding records the leg's
  reminder jobs again, with the same event identity, so nothing is asked twice.
- The reminder is an ordinary visible push on Android, so it shows even when the phone does not let
  the app run in the background; the app replaces it with the one that has the buttons when it can.
  The departure report no longer adds a second "Have you arrived?". See the
  [phase record](PHASE_R3H_REMINDER_DELIVERY.md).

## Wassla round 3: answering the trip reminder from the notification (2026-12-04)

- The trip reminder has three buttons. "Yes" and "Ask me later" answer without opening the app, and
  the reminder is replaced by what the server did; "I'm running late" opens the delay sheet. Each push
  carries a signed, single-use answer for that phone, checked and audited on the server, which
  answers through the same progress rules as the app.
- Android draws the reminder itself from a data-only push. The iPhone code is ready (the same buttons
  on the server's alert, answered natively) and untested until the Apple account exists. See the
  [phase record](PHASE_R3G_ANSWER_FROM_NOTIFICATION.md).

## Wassla round 3: place names in three languages and corrected place data (2026-12-04)

- The catalogue carries reviewed English, French and Arabic names beside the official one. The member
  API answers in the request's `Accept-Language`; cards, search, routes, parcels and trips show the
  reader's name, a blank reviewed name falls back to the official one, and the staff console keeps
  official names. Persisted payloads keep the official name.
- The app sends its shown language on every request; the English tier label is "Province".
- The reviewed correction file fixes the swapped El Ogla pair, 11 wrong town points, four Algerian
  airport wilayas, and 25 airports now serve the city travellers name. Arabic alternate names are
  cleaned. Places without a checked Arabic name are listed in `PLACE_NAMES_ARABIC_REVIEW.md`.
  See the [phase record](PHASE_R3F_PLACE_NAMES.md).

## Wassla round 3: tracking after pickup, the same picture for sender and traveler (2026-12-04)

- Each step of a carrying leg shows its scheduled time, the traveler's estimate (always labelled as an
  estimate) and its confirmed time, on the city's clock. One traveler answer updates every sender on
  the leg; questions follow the mode (boarded and landed, set off and arrived, port, left and arrived).
- "I'm running late" sends a new expected time, "Ask me later" is a server snooze, and a push reminds
  the traveler at each step. Nothing marks a parcel delivered. See the
  [phase record](PHASE_R3E_TRACKING.md).

## Wassla round 3: the trip form, one question at a time (2026-12-04)

- Creating or editing a trip is six steps: route, transport and times, what you carry, how much,
  optional pickup times, review. Next checks only the step on screen and scrolls to the first missing
  field; each step opens at its top; Back and Android back keep every answer.
- Pickup times are asked only at stops where a carried route starts or ends. The single trip page,
  its route section and the handover sheet are removed. See the
  [phase record](PHASE_R3D_STEP_FORMS.md).

## Wassla round 3: capacity typed once, quick pickup times, forms open at the top (2026-12-03)

- A trip's capacity is entered once and sent on every leg; separate values per leg only when the
  traveler says they differ. A stop's pickup time stays optional, with 1 h and 2 h quick choices
  relative to the traveler's own times.
- The parcel form opens every step at its top and scrolls a refused step to its first missing field.
  See the [phase record](PHASE_R3C_FORMS_PART1.md).

## Wassla round 3: a trip between the parcel's two countries is a partial match (2026-12-03)

- The extra distance comparisons in route alternatives now apply only to domestic parcels, so a trip
  Algiers to Seville is offered to an Algiers to Barcelona parcel as a partial match (all 12 country
  pairs tested). A new contract test proves a capacity typed once is never counted twice. See the
  [phase record](PHASE_R3B_COUNTRY_MATCHING.md).

## Wassla round 3: dark mode kept, readable Transfer time, steady Home, no map (2026-12-03)

- The appearance choice is stored on the phone and read with the language before the first frame.
- The Transfer time pill uses the primary text colour, readable in dark mode.
- Home keeps every section mounted, so scrolling back no longer reloads a section and moves the page.
- The map, the exact meeting-point picker, `flutter_map` and `latlong2` are removed from the app; prices
  and distances still come from the chosen city or airport. See the
  [phase record](PHASE_R3A_SMALL_APP_FIXES.md).

## Wassla bookings and integrity launch blockers B1 to B9 (2026-12-03)

- One rule (`funding_refusal`) decides, under the deal's locks, whether a payment can fund a deal: the
  deal still awaits payment, its trip is active, its reservation has not expired and its legs stay
  within weight, volume and slots. Funding, capture and checkout all ask it; a refused payment is
  unapplied and refunded through the existing path. The sweep finishes deals left on a cancelled trip.
- A deposit is created, opened and applied only while the parcel awaits it; the deposit-expiry refund
  waits while an unpaid deal holds the request.
- The finance worker and the KYC recorder recover from a database restart; the container health check
  reads the worker's heartbeat. `wacla-alert@` emails `ALERT_EMAIL_TO` through Sender.net, the monitor
  checks the certificate, an "Uptime" GitHub workflow watches `/readyz` once `UPTIME_URL` is set, and
  Sentry keeps only the request method. Both alerts are off until Ismail turns them on.
- Only the traveler's own wrong codes count toward the code lockout. A nearby airport is never chosen
  as the city's own. The technical admin cannot edit a trip's routes or biggest parcel. No schema
  change, nothing deployed. See the [phase record](PHASE_BOOKINGS_LAUNCH_BLOCKERS.md).

## Wassla security launch blockers S1 to S6 (2026-12-03)

- Staff powers only through the console: a staff account cannot sign in to the member app, its member
  tokens and refreshes are refused, becoming staff ends every member sign-in, and member routes treat
  staff like any member who is not a party. Legacy model grants and direct user permissions removed
  (migration `admin_panel.0011`).
- ID photos get new object names per upload; Django scopes the upload key to the account; Go deletes
  only its own objects, and only when Django's answer proves nothing refers to them.
- Django 5.2 LTS and patched libraries, image type checked from the first bytes, `pip-audit` and
  `govulncheck` in CI, Go builder image 1.26.11.
- ID photos, selfies, ticket photos and dispute media deleted 90 days after the decision (held during an
  open dispute, at once for a deleted account); `media_deleted_at` on three tables (`kyc.0003`,
  `trips.0015`, `disputes.0003`), `schema.sql` updated.
- Django's technical admin is for the super admin only; staff never decide a case about their own
  account. Nothing deployed. See the [phase record](PHASE_SEC_SECURITY_BLOCKERS.md).

## Wassla money launch blockers M1 to M7 and the refund policy (2026-12-03)

- Stripe refunds are read back by id and found again by metadata after a lost answer, never posted twice;
  every refund answer, from the worker or an event, goes through one mapping under the order and refund
  locks (`PaymentRefund.provider_status`, migration `finance.0040`).
- Late-cancellation and dispute awards reach `paid` on both rails through one release gate; a EUR payout
  funded before Stripe setup is released when the account turns ready.
- Refund policy: full refund except a late (24 hours or less) sender cancellation or a sender no-show,
  which pays the traveler 25 % of the base reward, at most EUR 15, with Wassla keeping its fee (settings
  revision `core.0012`). A two-currency dispute split refunds the deposit first, in its currency.
- Automatic EUR payouts: no bank payout past a failed or reversed transfer slice, an expired commitment
  becomes `unknown` and is recovered by bounded replay then a metadata lookup, and a failed provider read
  leaves the event retryable. `schema.sql` regenerated, nothing deployed. See the
  [phase record](PHASE_MONEY_LAUNCH_BLOCKERS.md).

## Wassla routes a trip carries, the city's airports and the biggest parcel (T2, 2026-12-03)

- A trip of three stops or more asks "Where can you carry parcels?": presets and one tick per pickup to
  drop-off pair, every pair on by default, at least one kept (`Journey.excluded_routes`,
  `journey_routes_invalid`). Matching refuses an excluded pair through `stop_services_allow_handover`
  and partial matches skip it. The per-stop pickup and drop-off switches are gone from the app.
- "Biggest parcel I accept" (Small, Medium, Any) on trips (`Journey.max_parcel_size`), checked by
  `item_accepted_by_traveler` (`size_accepted`). It replaces the per-leg litres field in the app.
- The airport picker opens on the chosen city's airports; a city with one airport gets it chosen at
  once. Migration `trips.0014`, `schema.sql` regenerated, nothing deployed. See the
  [phase record](PHASE_T2_ROUTES_AIRPORTS_AND_SIZE.md).

## Wassla "What's inside?", sizes and the price explanation (S2, 2026-12-02)

- Posting asks "What's inside?" (the title) and no description; the optional note is "Anything the
  traveler should know?". The server no longer requires a description for any category.
- A box or electronics must state its size (`dimensions_required`), chosen as Small (30 × 20 × 15),
  Medium (40 × 30 × 20) or an exact size; clothing and other only when "It's packed in a box" is
  ticked. One server rule serves the create call and the draft quote. "Small box" is now "Box".
- Volumetric divisor 6,000 (settings revision `core.0011`), editable on the console's pricing form.
  Capacity still counts the real weight only (now tested). The posting step and the offer screen say
  "Counts as 5 kg because of its size (actual weight 2 kg)"; the offer screen shows what is inside,
  the size, fragile and the note. No schema change, nothing deployed. See the
  [phase record](PHASE_S2_SIZES_AND_PRICING.md).

## Wassla offer price buttons and repeat offers (O2, 2026-12-02)

- Posting: the price buttons step €1 and repeat when held; the minimum, the recommended price and the
  competitive note stay on screen while only the totals refresh, without moving anything; one quote
  follows a pause and an older answer never replaces a newer price.
- One waiting offer per parcel and trip (`offer_already_pending`). The sender can raise it
  (`POST /api/offers/<id>/raise`, old offer `superseded`, one "Offer raised" notification). After a
  traveler's decline only a higher offer (`offer_not_higher`); two declines, or "No more offers for this
  parcel" ticked when declining, close that trip to the parcel (`traveler_declined`). Find Travelers rows
  carry a `negotiation` block and a `view_offer` action; the card says "Offer sent · €25" and the sheet
  "View offer". No database change, nothing deployed. See the
  [phase record](PHASE_O2_OFFER_PRICE_AND_REPEAT_OFFERS.md).

## Wassla profile photo on the Profile card, and push diagnosis (U2, 2026-12-02)

- The picture at the top of Profile is the photo control: a camera badge, and a tap opens a sheet with
  Take a photo, Choose from library, and, with a photo, View photo and Remove photo. The separate photo
  block is gone; its notices (removed by Wassla, a failed upload) show under the card only when needed.
  The photo controller and its rules are unchanged.
- Push did not arrive because sending is switched off on the server (`FCM_ENABLED=false`); the key,
  the app's Firebase settings and phone registrations are in place. No code change; Ismail switches it
  on with the final round-2 deploy. Nothing deployed. See the
  [phase record](PHASE_U2_PROFILE_PHOTO_AND_PUSH.md).

## Wassla payment recovery and unpaid parcels (P2, 2026-12-02)

- Chargily checkouts open again: the test API's `http` link is upgraded to `https` on the server, and
  the phone falls back to an in-app browser tab. A payer can "Start over" (`restart: true`), which
  closes the old checkout at its provider before opening a new one; the open checkout is one card,
  never an error on top of "already open", with "Copy payment link" after a failed open.
- An unpaid request reads "Not published yet" / "Deposit unpaid", with no Boost and no approached
  travelers; Boost is accepted only once the request is open, never at creation. No migration, nothing
  deployed. See the [phase record](PHASE_P2_PAYMENT_RECOVERY.md).

## Wassla profile photos in the app (P3B, 2026-12-02)

- Members add, change and remove a profile photo on Profile; photos show wherever a person appears by
  first name, chat included, for guests too. Staff removals show "removed by Wassla" with the reason.
- Finished on the session core of S1: P3B's own account-switch code is gone, and the tests are grouped
  by rule. A staff removal now changes the photo's `version`, and every member write on an existing photo
  carries the version it saw (`?version=`, 409 `profile_photo_changed`); no migration. One photo action
  runs at a time, and after any photo change the app reads the account again. Nothing deployed. See the
  [phase record](PHASE_P3B_PROFILE_PHOTOS_APP.md).

## Wassla parcel times on their cities' clocks (PT, 2026-12-02)

- A parcel's pickup window is entered and shown on the pickup city's clock and its deadline on the
  delivery city's, in the posting form, the request detail and every search card (trip cards' dates
  use the first stop's clock). Places sent with requests and cards now carry `time_zone`. See the
  [phase record](PHASE_PT_PARCEL_CITY_TIMES.md).
- A funded deal's route, handover windows and schedule-change times follow the same rule (PT-2).

## Wassla interface polish: trip details, filters and Home (UI-series, 2026-12-02)

- Trip details (listing and Find Travelers sheets) are a vertical itinerary: each stop's times on its
  own city's clock (new `time_zone` on public trip stops), transfer times, leg modes and lengths, the
  traveler shown once, capacity in its own panel and "Post a parcel for this route" pinned.
- Selected chips are white on navy everywhere: the corridor filter's route text and the app's
  `ChoiceChip` theme were fixed at their source.
- Home's horizontal rows run to the screen edges with the first card on the page margin; trips leaving
  soon are a carousel placed before the member's own section; empty sections no longer repeat the
  "Send a parcel" button. See the [phase record](PHASE_UI_SERIES_INTERFACE.md).

## Wassla parcel posting and trip creation (S/T-series, 2026-12-02)

- Documents need no weight, size or description: the server stores and prices them at the 0.5 kg
  weight step and refuses a weight or size sent with them; every screen shows "Documents" instead of
  a weight.
- Posting is faster: category first, the searched part of a trip pre-filled, trip-stop and recent-city
  chips, pickup and deadline chips, and unfinished input kept until it is posted.
- Trip legs get journey length and transfer chips, the arrival worked out as elapsed time, every time
  shown in its stop's own time zone (new `time_zone` on places), and a marked conflict with
  "Recalculate from the arrival". See the [phase record](PHASE_ST_SERIES_POSTING_AND_TRIPS.md).

## Wassla payments: switching method, deposits in another currency (P-series, 2026-12-02)

- A payer with a checkout open can pick another payment method ("Or pay another way"); this was why
  Chargily seemed to fail and testers deleted parcels. The Chargily server side was working.
- A posting deposit paid in a currency the traveler does not accept no longer blocks acceptance: it
  pays Wassla's fee, the traveler is paid in full on their own rail, and any unused part of a deposit
  is refunded in its own currency when the deal is funded (reason `deposit_unused`).
- A euro traveler without a Stripe account in production is refused with its own code,
  `payout_account_required`. Boosts are unchanged; Stripe Connect waits on Ismail's Stripe step. See
  the [phase record](PHASE_P_SERIES_PAYMENTS.md).

## Wassla offer acceptance and price negotiation (O-series, 2026-12-01)

- A traveler chooses a payout currency before proposing another price or being accepted
  (`payout_preference_required`); bank details can come later. The sender still proposes first.
- On the negotiation screen every payment or fit refusal is a notice that says who must act; the
  traveler gets a button to their payout methods. "Counter" is "Propose another price", and a price
  under the minimum is corrected in the sheet. The bare "Refresh" fallback is a sentence.
- Card deposits cannot reach a traveler until Stripe Connect is on, so O-01 is only partly fixed. See
  the [phase record](PHASE_O_SERIES_OFFERS.md) for the cases left to the payments series.

## Cancel a parcel reopened after an expired deal (2026-12-01)

- A sender can now cancel a parcel that went back to `open` after an unpaid deal expired. Only a live
  deal blocks the cancel. The deposit is refunded in full, once. See the
  [M4 phase record](PHASE_M4_MATCHING_FIXES.md), "Found outside this package".

## Wassla matching fixes (M4, 2026-12-01)

- A trip that leaves after the parcel's "ready until" time fits when the handover can happen before it
  leaves, inside the traveler's time at the pickup stop.
- Find Travelers, Matches and the traveler's lists show partial matches after direct fits: other dates,
  or another stop in the same country. The sender updates their own parcel in one tap
  (`PATCH /api/parcels/<id>`), then proposes as usual; money, codes and tracking are untouched.
- "I can carry this" works on partial matches, explains each refusal and shows its outcome on the card.
  See the [phase record](PHASE_M4_MATCHING_FIXES.md) for the causes, judgment calls and phone test.

## Wassla private payout evidence on Backblaze B2 (O4, 2026-11-29)

- Payout evidence uses its encrypted bytes to name the object. The storage writer
  permits a retry with identical bytes and refuses different bytes under that name.
- The server still authenticates the image against its evidence reference before an
  authorized staff read. The [phase record](PHASE_O4_B2_PAYOUT_EVIDENCE.md) gives
  the local test evidence and the remaining O4 rehearsal.

## Wassla payout screens and order payment (F2, 2026-11-29)

- Payout history loads more pages and retries a failed page inside the signed-in owner's session.
- Payout detail opens the matching setup. Methods shows current availability, and DZD cheque
  review is separate from choosing to accept future DZD payments.
- Checkout displays the order's payable rails and guest-link availability, and refreshes after
  a refusal. See the [phase record](PHASE_F2_PAYOUT_SCREENS.md) for the checks and screenshots.

## Wassla traveler payment currency (C1, 2026-11-29)

- Order checkout, posting deposit application and capture honor the traveler's current settlement
  preference. The payout keeps its funded currency and, for Chargily, the original DZD rate.
- Owner and guest checkout receive the available rails and server quotes for their order. Existing
  guest links retain their privacy, status and revocation.
- [The phase record](PHASE_C1_TRAVELER_CURRENCY.md) gives the F2 contract and verification evidence.


## Wassla checkout gate and payment screens (G1-C, 2026-11-29)

- One checkout gate decides the next tap and the state offered by the owner and guest screens.
  A held payment blocks further checkout and gives the payer a way to check its status.
- Each phone order or guest link has one Riverpod read. A checkout outcome refreshes that read.
  Out-of-order replies leave the newer state in place. A failed refresh keeps the last confirmed
  state and shows a retry message.
- The guest app reads the existing guest page's JSON presentation. Checkout authority and the
  earlier payment API keep their existing invalid-link behavior.
- See [the phase record](PHASE_G1C_CHECKOUT_GATE.md) for the test evidence and 360 px screenshots.

## Wassla — Catalogue places and the removal of old listing shapes (L2, 2026-11-28)

- Requests, journeys and legs require both catalogue places. Matches require a journey and both
  carrying legs. Parcels board and leave at matching catalogue stops.
- Four migrations remove the old trip and product-request tables, legacy links, request columns and
  schema versions. The PostgreSQL contract and staff helper instructions reflect the current model.
- All four differential tests passed on `dc682a5` before the temporary comparison was removed.
  The tracking, language and payout migration regressions passed on the same tree.
  See [the phase record](PHASE_L2_CATALOGUE_PLACES.md).

## Wassla: a token refresh survives a lost answer (S2, 2026-11-28)

- Follow-up of plan section 6. Server only; migration `accounts.0009` adds one column. Nothing
  deployed. Design and evidence: `docs/PHASE_S2_REFRESH_LOST_ANSWER.md`.
- Of one sign-in, two refresh tokens are accepted: the current one and the one it was rotated from
  (`SignInSession.previous_refresh_jti`). A phone whose refresh answer was lost repeats it with the
  older token and gets a fresh pair instead of being signed out; once it uses the new token, the
  older one is refused. A refresh locks the live sign-in row and reads the blacklist under it.
- A ban now ends every sign-in of the person (`set_account_ban` calls `end_all_sessions`): no
  refresh works afterwards and their push devices go off. Before, a banned member's refresh still
  answered 200.

## Wassla: the member boundary (S1-B, 2026-11-28)

- Loop-end plan 5.4, rule S-4, and R7. Phone only, nothing deployed. Same branch and pull request
  as S1-A.
- `MemberBoundary` above the app owns the provider container. When the sign-in it saw ends, it
  builds a new container and a new app subtree under a new key, and disposes the old container
  after that frame without telling it of the end: no route, dialog, sheet, draft, gesture, timer,
  socket or client of the old member survives. A guest who signs in keeps the tree. The core,
  push messaging and language and theme live outside it.
- The API client is one sign-in's: it gets a token only for its own `sid`, sends nothing and drops
  answers after that sign-in ended (`SessionEnded`), and closes with its container. Sockets take
  their token through it. The sign-in controls show the core's one busy state and the translated
  "could not be saved" error. After any end the app opens on Home. Detail and evidence:
  `docs/PHASE_S1B_MEMBER_BOUNDARY.md`.

## Wassla: the jobs that follow a checkout (G1-B, 2026-11-28)

- Rule G-E of the loop-end plan: the obligation to follow a checkout cannot be lost. Server only,
  no route, payload or app change. Migration `finance 0038` (the sweep's index). Nothing deployed.
- The job runner writes a run's end only while the claim is still its own: one helper,
  `jobs._complete_run`, filtered on the claim's `locked_at`, for every job kind. A run whose job
  was requeued and claimed again writes nothing, and a wake recorded during a run is kept whatever
  the run answers.
- The job loop's sweep arms a settle job for every outstanding attempt (a checkout that can still
  collect, or a held payment), after the capped retry delay when its tries ran out; the settle job
  reports done only once the attempt is accounted for. A close intent wakes its settle job in the
  same transaction, and only a new intent does. Detail and evidence:
  `docs/PHASE_G1B_CHECKOUT_FOLLOW_UP.md`.

## Wassla: held payments and finality (G1-A, 2026-11-27)

- Rule G-D of the loop-end plan, decision D2: every reported payment is accounted for before the
  order collects again. A payment whose amount or currency cannot be verified is held; while it is,
  the order opens and hands out no checkout (`payment_under_review`, 409, strings in English,
  French and Arabic) and no surface sends "payment failed". Migration `finance 0037`. Nothing
  deployed.
- A hold ends when a verified report applies or refunds it, when the settle read finds the checkout
  final with no payment, or when Finance closes it from the console as "No money was taken" or
  "Money returned" (with the provider's reference), audited as `payment.hold_closed`. A payment
  reported after that holds the order again (`paid_after_disposition`) and only "Money returned"
  ends it. `docs/ADMIN_OPERATIONS.md` says how Finance uses the two.
- `checkout_final_at` is written only with a terminal status, by `reconcile_attempt`, and a check
  constraint keeps it so; a close reports how the provider says the checkout ended. The three
  predicates live once in `finance/models.py`. Detail and evidence:
  `docs/PHASE_G1A_HELD_PAYMENTS.md`.

## Wassla: the other compatibility code removed (L4, 2026-11-28)

- Brief L4, decision D4. No migration, no switch, no app change. Nothing deployed. Detail:
  `docs/PHASE_L4_COMPATIBILITY_CLEANUP.md`.
- Removed: the Phase 4 staff group names, the disputes app's shadowed `GET /api/admin/disputes`
  view and its permission class, the chat history page-number form (a read without a cursor answers
  the latest window), and the bare `delivered:<event_id>` receipt read in the outbox sweep.
- Kept with corrected comments: the bare-array paging the app reads, the Go dispatcher's
  untargeted-publish branch and the email worker's missing-obligation guard. The KYC mTLS comments
  no longer call Django's side a TODO.

## Wassla: Finance can retire a Stripe payout account, and the readiness job checks its environment (F1b, 2026-11-28)

- Brief F1b. Server and console only, no migration, no switch. Nothing deployed. Design:
  `docs/PHASE_F1B_RETIRE_PAYOUT_ACCOUNT.md`.
- **Retire Stripe account** on a traveler's Payouts tab (`retry_payouts`, reason required, audit row
  `payout_account.retired`). Refused while a payout to the account is processing, sent or failed, and
  when already retired. The traveler's next onboarding opens a new account for the declared country.
- The payout-account refresh job makes no provider call for an account of another platform or mode
  (`account_other_environment`). Execution re-reads the destination after its Payout lock.

## Wassla: the phone's session record and core (S1-A, 2026-11-27)

- Loop-end plan 5.4, rules S-1, S-2, S-3, S-5 and S-6. Phone only, nothing deployed. S1-B continues
  on the same branch and pull request.
- One record in secure storage (`session.record`): the current sign-in (`sid`, account snapshot,
  tokens) or none, and the ended sign-ins the server has not confirmed. `SessionCore`, created in
  `main()`, is its one writer: one queue, one write per transition, storage before memory. The
  Android activity is `singleTask`.
- One sign-in attempt at a time, reserved before any await; no step from one member to another.
  One exit, `end(sid, reason)`, for a sign-out, a refused refresh token or a deleted account; a
  429, 403, 404, 5xx, timeout or no network ends nothing. A record unreadable in the background
  waits; unreadable in the foreground or unparseable, it is lost and the push token is deleted.
- Every ended sign-in is posted to `POST /api/auth/sign-out` with its own refresh token until the
  server answers 205 or 400 `sign_out_proof_invalid`. The account has one owner that reads
  `/api/me`; the newest read wins. Detail and evidence: `docs/PHASE_S1A_SESSION_CORE.md`.

## Wassla: notifications on first open, sign-in sessions and who a push belongs to (N1, 2026-11-27)

- Ismail's decision of 2026-11-26: the app asks for notification permission on its own, once, the
  first time it is opened on a usable screen, a guest included; Profile > Notifications recovers.
  Registering the phone waits for sign-in. Nothing deployed.
- Every sign-in is a `SignInSession` row named by the `sid` of all its tokens (migration
  `accounts.0008`); a refresh and a push registration need it live, under the account lock. A
  phone's registrations are numbered and ordered by the server (`PushInstallationBinding`, migration
  `notifications.0009`); a sign-out records nothing there and switches off only its own sign-in's
  devices.
- `POST /api/auth/sign-out` answers 205 for any proof this server signed (live, ended, expired,
  rotated, deleted account; a repeat writes nothing) and `400 sign_out_proof_invalid` otherwise. It
  has its own throttle scope, `sign_out` (`DRF_SIGN_OUT_THROTTLE_RATE`, `300/min`).
- One credential writer, `write_password`, ends every sign-in of an existing account; every save of
  a loaded user names its fields (a test-time guard in `conftest.py` and a scan enforce both). The
  technical admin saves only what its form changed, both its password forms go through the writer,
  and staff rights are read only there (D5).
- A queued push carries each device's sign-in; the Go worker checks user, device, token and sign-in
  against the row right before each send and retry. Detail and evidence:
  `docs/PHASE_N1_NOTIFICATION_FIRST_OPEN.md`.

## Wassla: onboarding serves one declaration, and payout setup reads eligibility on the locked row (F1 round 6, 2026-11-27)

- Brief F1 rules F-C, F-F and F-G, with the owner's decision D3. No migration, no switch. Nothing
  deployed. Design: `docs/PHASE_F1_PAYOUT_AVAILABILITY.md`.
- The session advisory lock held across Stripe is removed. While a Stripe account is being created, a
  change of the EUR country or of EUR on/off answers 409 `payout_setup_in_progress` (new, in English,
  French and Arabic in the app); the read offers only `resume_eur_setup`. A call whose rows changed
  runs once more, then answers `payout_preference_changed`.
- Past the 23-hour replay window the recovery lists every account created around the request (all
  pages); none found ends the creation and a fresh attempt follows. `stripe_account_unresolved` is gone.
- One eligibility function (`member_refusal`) on the locked User row, also at the hosted-link handoff.
  A payout GET computes each rail once inside one snapshot.

## Wassla: stored photos without metadata, names by audience (PV, 2026-11-27)

- Older privacy findings of `HANDOFF.md` 0.7. Server only, no migration, no app change. Nothing
  deployed.
- Parcel item photos and attachments, ticket proofs and dispute photos are stored as a new JPEG
  made from the pixels (`jpeg_without_metadata` in `apps/core/storage.py`, sharing the profile
  photo's re-encoder): upright, transparency flattened, longer side at most 2560 px, no EXIF, GPS,
  XMP, ICC or comment. An animated file is refused with each path's existing code. Dispute videos
  and payout evidence are unchanged (payout evidence reaches only audited Finance staff).
- Anyone but the member and staff now gets the first name only: `traveler_name` on journeys,
  `sender_name`/`traveler_name` on proposals, `counterparty_name` in chat, the blocked list and the
  recipient's email. "Own-card labels" closed with no case. Detail:
  `docs/PHASE_PV_IMAGE_METADATA_AND_NAMES.md`.

## Wassla: the old payments, wallet and handover-code tables are dropped (L1, 2026-11-27)

- Loop-end plan 7.1, decision D4. Server only, no route, payload or app change. Nothing deployed.
- One migration in each of `apps.payments`, `apps.wallet` and `apps.verification` drops their eight
  tables; the apps stay as empty shells so the migration runs on existing databases. Their view-only
  Django admin pages and `core/historical_admin.py` are gone. The chat rule loses its pre-Deal branch
  (only a `Trip` match could reach it, and nothing creates one), proven by a rule test over every Deal
  state that passed before and after. Chat tests now run on funded V1 deals. `schema.sql` loses only
  the eight tables and their objects. Detail: `docs/PHASE_L1_DEAD_APP_TABLES.md`.

## Wassla: stale repository files removed (H1, 2026-11-27)

- Files and documents only. No product code, no behaviour change, nothing deployed.
- Removed: `TASKS.md`, the progress report PDF and its script, the root `package.json` pair, the
  code-graph and editor-agent configuration, `docs/superpowers/` and two finished Astra prompts.
  `ARCHITECTURE.md` and `PRODUCT.md` were corrected in place, `README.md` replaced, three broken
  links fixed. Each file's evidence and the files kept: `docs/PHASE_H1_REPO_FILES.md`.

## Wassla: guest checkout without a browser-session dependency (G1, 2026-11-25)

- Phone test 2, finding 1.1: pressing "Pay" on a shared guest link answered "CSRF verification
  failed". The page's no-referrer policy makes Chromium submit with `Origin: null` and no Referer,
  which Django's CSRF check refuses. Plan `WASSLA_PHONE_TEST_2_PLAN.md`, package G1. Server, proxy
  configuration and the app's payment screens; migration `finance 0036`. Nothing deployed.
- `guest_payment_page` alone is exempt from Django's CSRF check and its form carries no CSRF token:
  the link token in the path is the authority, and the session is never read, so a signed-in member
  pays as a guest. Every guest page response, redirects and Django's own 500s included, sends
  `Referrer-Policy: no-referrer` and `Cache-Control: private, no-store`, from
  `GuestPagePrivacyMiddleware`, first in `MIDDLEWARE` and scoped to `/pay/guest/`. No CSRF or
  trusted-origin change anywhere else.
- `start_checkout` reads a guest link again under the order lock that revoking and replacing take
  (`_recheck_guest_link`), bound to its own order; a link stopped, expired, used or paired with another
  order since the page read it starts nothing (`guest_link_invalid`). One validity rule,
  `_guest_link_payable`, serves both reads.
- Second and third passes (Astra 6.2, eleven findings fixed). Neither Caddy proxy logs a request URI
  or Referer, in any encoding, and both send `no-referrer` and `private, no-store` on every error
  they answer themselves. The guest throttle keys by client address whether or not a session is
  signed in. An order has at most one checkout that can collect: an open checkout is replaced only
  after its provider (Stripe or Chargily expire) confirms it closed, never while a payment settles,
  and otherwise the caller gets the retryable `checkout_in_progress` (on the page, a translated "A
  payment is already under way"). Only the signed-in member who opened a checkout is handed it
  again; a guest never is, so the address a link holder sends tells them nothing. A checkout whose
  request died is recovered under its own key with identical parameters, one request at a time.
  With receipts off no surface keeps or sends an address.
- Fourth pass (Astra 6.2, three blockers and six should-fix findings fixed). The expiry job ends an
  attempt only once its provider confirms its checkout closed, and leaves a payment that is settling
  or being taken to its own outcome. The attempt carries its frozen create request
  (`checkout_request`), its claim (`opening_until`) and a recorded close (`close_requested_at`): a
  recovery repeats exactly the first request, an attempt is abandoned only by the claim that owns
  it, and a checkout being closed is never handed out. Neither the reconcile job nor staff repeat a
  create; order history carries no checkout URL, and the app's "Continue" asks the checkout endpoint.
  A lost create keeps its key; Stripe's "key in use" is retryable. The app shows "A payment is
  already under way" on the owner and guest screens. Amounts, provider idempotency and webhook-only
  settlement unchanged. Detail: `docs/PHASE_G1_GUEST_CHECKOUT_CSRF.md`.
- Fifth pass (Astra 6.2, two blockers and eight should-fix findings fixed). A provider event is bound
  to the attempt its checkout was opened for (the attempt id in the checkout's metadata, on Stripe,
  Chargily and the mock), never to an order's newest attempt, and is checked against the stored
  checkout under the lock. Cancelling an order, or closing it to collection, ends its attempts and
  has a new `checkout_close` job close each issued checkout at its provider; a settling payment is
  left to its outcome. Close work retries for about six days. With receipts off no stored event
  keeps the payer's address. The technical admin lists an explicit field set without the hosted URL
  or the frozen request. A recovery refused for credentials keeps the key; the claim is dated after
  the locks; an attempt ends no later than its provider's own checkout expiry; a completed, unpaid
  Stripe session is read with its payment intent; and the owner screen shows a settling payment
  without a Pay button. Migration `0036` also adds the new job kind.
- Sixth pass (Astra 6.2, three blockers and seven should-fix findings), fixed at their two causes. An
  event binds only to the attempt that stored the checkout or payment id it names; every metadata and
  reference fallback is removed. A checkout is live until its provider confirms it can take no
  payment (new `checkout_final_at`, set only on a provider's word), whatever its attempt's status.
  One routine settles a checkout (`settle_checkout`: read the provider, record any outcome, close if
  not wanted) for replacement, expiry, order closure and its settle job; that job completes only when
  the checkout is final, and the job loop re-arms one for any live checkout without it, old code's
  included. The fifth pass's `checkout_close` job kind is gone. A Stripe card decline ends nothing;
  Chargily states its 30-minute expiry, its string `livemode` reads as a boolean, and no hosted URL
  is stored. The server tells each screen what its next tap meets (`checkout_state`), and the app's
  payment section and guest screen follow it.
- Seventh pass (Astra 6.2, one blocker and seven should-fix findings in scope). The app has never been
  live, so the findings about rows, URLs and events left by code before G1 are declared not
  applicable and nothing is built for them. A success whose amount or currency cannot be accepted
  stays final for its checkout but is not accounted for (`UNVERIFIED_PAYMENT`): its settle job and the
  staff reconciliation read the provider until a verified answer applies it or staff resolve it, and
  whichever path records the refusal arms that job in the same transaction. A
  close asked for while the settle job runs is never deferred past. A confirmed collecting checkout
  is recorded as settling; Chargily's `processing` is settling and only its exact `livemode` literals
  are read. The guest-link guard counts any payable checkout, a guest tap that finds the link paid
  shows the paid page, and the owner's order names the rail Continue opens (`resume_provider`).

## Wassla: payout setup says what is open, and offers only what the server accepts (F1, 2026-11-26)

- Phone test 2 (plan 1.3): with payout profiles off, `GET /api/payouts/methods` was a bare 404 and the
  owner saw the payout pages as broken; with them on, the read offered actions the server refused.
  Server only, no migration, no switch, no new rail. Nothing deployed.
- One gate, `payout_mobile.setup_gate`, read from the checks that refuse each write, decides every
  action, choice and reason. The two member reads answer 200 with the stored setup and a new `setup`
  block (`available`, `unavailable_reason`, `preference_options`); each rail adds `selectable` and
  `unavailable_reason`. Writes refuse with stable codes: `payout_profiles_disabled` (409, was 404),
  `payout_traveler_required` (403, now on the Stripe routes too), `stripe_connect_no_countries` (409)
  beside the existing ones. History detail shows only its funded rail's usable setup actions. Funding,
  revisions, review and execution untouched. Detail and the F2 shapes:
  `docs/PHASE_F1_PAYOUT_AVAILABILITY.md`.
- Round 2 (Astra review of `317b55e`): funding and preference changes take one per-traveler method-set
  lock, so funding never reads half a change (a pre-existing race; two-connection PostgreSQL test).
  Every write meets the read's refusal order. A CCP number has at most ten digits and its RIP must be
  `00799999` plus that number; masks never show more than half of it. An account of another country or
  an unresolved creation is no longer offered as a new setup; a Stripe failure after binding keeps the
  account and the retry finishes it. The DZD read carries the common contract.
- Round 3 (Astra review of `f3f37a3`): onboarding binds only the method version it started on, so a
  preference committed while Stripe answers is never overwritten (409 `payout_preference_changed`; an
  account Stripe created meanwhile is kept, unbound). The read and onboarding share one account country
  decision. An ambiguous creation is recovered with its own key and country, per platform and mode, and a
  refused recovery search no longer opens a second Stripe account. Refresh locks the method before the
  account, as onboarding does. The read offers `resume_eur_setup` while Stripe still needs the traveler.
- Round 4 (Astra review of `ee1e477`): one root cause behind three blockers. Every onboarding call now
  serves one declaration, the method's current version and its country, and each Stripe account call is
  tied to it: a named country is only an assertion; a creation's identity includes its declaration, so a
  request is sent or replayed only for the declaration it was made for, while current and open, and is
  otherwise only looked for by its own operation; answers are written back conditionally; binding and
  the hosted link are checked under the method lock. The read decides from the configured platform and
  mode only, and `account_country` names only an account's own closed country. The unused
  `resume_account` path is removed.
- Round 5 (Astra review of `c559318`): a preference change could still commit between onboarding's
  account-creation intent and its POST. One per-traveler advisory lock now keeps an onboarding call and
  EUR preference changes from overlapping: onboarding holds it from reading the declaration to handing
  out the link, the preference write takes it before User, and nothing else takes it. Onboarding
  refuses a closed rail first, as the read does; a replayed creation is dated by its first request;
  refresh and dashboard refuse an account from another platform or mode before Stripe. Real-thread
  PostgreSQL tests for each overlap.

## Wassla: the bell names the ticket decision (N2, 2026-11-26)

- Phone test 2 (plan 1.5): the owner's flight ticket was approved but the bell row only read
  "Verification update". App only, no server, staff-decision or transport change. Nothing deployed.
- A `leg_proof.status_changed` row now reads "Flight ticket approved", "Flight ticket needs attention"
  or "We need a new flight ticket", and the ferry equivalents, from the payload's `mode`, `outcome` and
  stored `status` (the same wording as the phone push). "Ask for a new upload" is stored as rejected
  and is told apart by `outcome`. A drive, a missing field or an unknown value keeps the generic
  label. Tap still opens the journey. Six strings in English, French and Arabic. Detail:
  `docs/PHASE_N2_TICKET_DECISION_BELL.md`.

## Wassla: missing route stops get their own rejection reasons (M1, 2026-11-25)

- Phone test 2 (plan 1.6, 1.7): a Jijel → Paris request against an ALG → CDG flight was refused,
  rightly, as `pickup_before_delivery`, which the app showed as "The dates don't line up". Server
  only, no migration, no app change. Nothing deployed.
- `evaluate_compatibility` now answers each route outcome separately: `pickup_stop_on_route` (no stop
  in the pickup city), `delivery_stop_on_route` (none in the drop-off city), both when neither is on
  the route, `pickup_before_delivery` only when both cities are on the route but no pickup stop comes
  before a later drop-off stop, and nothing beyond the existing `canonical_geography_complete` when it
  fails (an uncatalogued request city, or a canonical/legacy mix, with no pin search). Staff
  `checks` say which end failed. Codes reach parties through the existing public projection. Anchor search,
  alternate-pair selection, every hard gate, covered legs and price inputs are unchanged, shown by a
  before/after recording of every evaluation in nine test apps. Helper knowledge updated. Detail and
  the M2 handoff: `docs/PHASE_M1_ROUTE_STOP_REASONS.md`.

## Wassla: chat photos, server side (P3C, 2026-11-24)

- Ismail's answer after P3A: photos should appear in chat, in the conversation list and the chat
  header. Fix plan P3C. Server only, the app is P3B. No migration, no Go or Dart change. Nothing
  deployed.
- `GET /api/chat/threads` rows carry `counterparty_photo: {url, version} | null`, which is
  `public_photo` of the other person (null for no photo, a removed photo, a banned, deactivated or
  deleted account). The two people's photo rows are joined, so the inbox query count stays flat.
  Message payloads and the `chat.message.new` event are unchanged: no signed URL enters Redis. A
  blocked or closed thread keeps the photo; the blocked-people list gets none. Spec 21.2 and the
  helper knowledge updated. Detail: `docs/PHASE_P3C_CHAT_PHOTOS.md`.

## Wassla: profile photos, server side (P3A, 2026-11-24)

- Ismail's phone test of 2026-11-24 ("Is there no option for profile pictures? Add it."), fix plan
  P3A, built to his answers of the same day: everyone sees a photo, guests included; no staff check
  before it shows; staff remove one afterwards with a reason the member is shown; optional. Reverses
  plan decision 5.1b (recorded there); spec section 21. Server only, the app is P3B. Nothing deployed.
- One rule, `apps/accounts/photos.py`. `PUT` / `DELETE /api/me/photo`; the server keeps a 512 px
  square JPEG with no metadata under a random key (`square_jpeg_without_metadata` in
  `apps/core/storage.py`), and publishes `photo: {url, version} | null` with a 30-minute signed URL on
  every card, the person page, alerts, Find Travelers, proposals and journeys (`avatar_url` removed). Console
  "Remove photo" behind the new `moderate_profile_photos` capability, audited; races decided by the
  photo's version. Stored images are deleted by one durable job, `profile_photo_object_delete`
  ("delete K once no row names it"). Additive migrations `accounts/0007`, `admin_panel/0010`,
  `finance/0035`. No switch and no "report this photo". Detail: `docs/PHASE_P3A_PROFILE_PHOTOS.md`.

## Wassla: cards show cities, detail pages the catalogue place (P2, 2026-11-24)

- Ismail's phone test of 2026-11-24 ("Alger Paris", not "Alger Centre Alger Paris Paris"); fix plan
  P2, owner decisions Q1 = the wilaya and "cards show cities; detail pages show the catalogue place;
  exact location after funding". Server only, no migration, no app change. Nothing deployed.
- One rule, `apps/locations/city_names.py` (`city_name`, `card_place`): Algeria the wilaya, Germany
  the name before the comma, Spain the article first, France the commune, an airport its served city.
  It names every place on cards and list rows (trip, request and profile cards, Find Travelers,
  alerts, Matches, compatible-request rows). Detail pages, staff, picker and owner views keep
  `display_label`. No matching result changes. Detail: `docs/PHASE_P2_PUBLIC_CITY_NAMES.md`.

## Arabic copy in Modern Standard Arabic (2026-11-24)

Updated the mobile app, iOS permission prompts, transactional email, push
notifications, payment pages and public site to use Modern Standard Arabic.
Guest and account prompts now use الفصحى, with shared terminology for offers,
handover codes, posting deposits and payout. The existing Arabic date, digit and
code display conventions apply. See [the Arabic copy phase record](PHASE_ARABIC_MSA.md)
for the vocabulary, test changes and 360 px screenshots.

## Wassla: the Android build log says whether Google sign-in is offered (2026-11-24)

- Ismail's phone test of 2026-11-24: no Google button. A `profile` build is never given the Google
  client id and is signed with a debug key that changes every run, so Google could not accept it
  anyway; the `release` build that carries the id needs signing secrets that do not exist yet.
- `tools/mobile_release_config.py` now prints a `Google sign-in:` line for every Android build type
  and for iOS, both workflows pass it the Google ids, the profile-step comment is corrected, and the
  runbook and setup guide give Ismail the steps to test Google on a release build. No app or server
  code changed. Nothing deployed. Detail: `docs/PHASE_P1_GOOGLE_SIGNIN_BUILD_STATE.md`.

## Wassla: space left shows real kilos (2026-11-24)

- Ismail's phone test, owner decision Q2. A trip card's remaining capacity was a band ("10-20 kg
  left"); it is now `free_weight_kg`, the smallest free weight on the legs still ahead in whole
  kilos rounded down. The card reads "14 kg left", the preview sheet "Space left: 14 kg", and under
  one kilo "Less than 1 kg left", in English, French and Modern Standard Arabic.
- The band constants, `capacity_band`, the app's `CapacityBand` and the four `tripCapacity*` keys are
  removed. Nothing deployed. Detail: `docs/PHASE_P4_SPACE_LEFT_KILOS.md`.

## Wassla: the VPS final health check waits for cold workers (2026-11-23)

- The live deploy and rollback of 2026-11-23 aborted after the site was healthy: each cold gunicorn
  worker takes about 2.1 s on its first `/readyz`, and the health probe allows 2 s, so the single
  check failed and left `deployment-pending.json`, which blocks every later deploy.
- `ready()` in `infra/vps/vps` now retries the health exec for up to 30 s (every 2 s), then fails as
  before. Host side only, no image rebuild. Nothing deployed. Detail:
  `docs/PHASE_VPS_READY_HEALTH_RETRY.md`.

## Wassla: the staff two-step QR code scans (2026-11-23)

- Ismail's first sign-in on the live server, 2026-11-23: the enrolment QR code could not be scanned.
  The SVG had no `viewBox`, so its 220px box cut off the right and bottom of a 285px drawing, two of
  the three corner squares with them; its quiet zone was 2 modules.
- `qr_svg()` now draws 4 px modules, a 4-module quiet zone and a matching `viewBox`; the stylesheet
  only shrinks it, whole. Key, address and verification unchanged. Nothing deployed. Detail:
  `docs/PHASE_STAFF_2FA_QR_FIX.md`.

## Wassla: the public site names wassla.eu (2026-11-23)

- Ismail's hosting of 2026-11-23. `web/robots.txt` and `web/sitemap.xml` named the placeholder host
  `shiptrip.example`; they now name `https://wassla.eu`, and the admin helper's notes and HANDOFF say
  so. Nothing deployed.

## Wassla: the VPS stack sized for a 4 vCPU, 8 GB server (2026-11-23)

- Ismail's request of 2026-11-23, for his netcup VPS (Ubuntu 24.04, 4 vCPU, 8 GB, 160 GB). Nothing
  deployed.
- Caps: app 3 GB and 3 CPUs (Docker refused 4.5 on 4 CPUs), postgres 2 GB, redis 1 GB; Postgres
  `shared_buffers` 512 MB, Redis `maxmemory` 512 MB, `WEB_CONCURRENCY=3`. Connection budgets
  unchanged. Detail: `docs/PHASE_VPS_SIZING.md`.

## Wassla: what the App Store and Google Play need from the code (2026-11-20)

- Ismail's request of 2026-11-20, from the store readiness report. Nothing deployed or published, no
  store or provider contacted, map provider unchanged.
- Account deletion in the app (`GET/POST /api/me/deletion`): waits for anything open, empties the
  account row, revokes the Apple token first; the web page `/delete-account` for Google Play.
- Chat report and block (App Store 1.2): report a received message, block or unblock, "Blocked people"
  in Profile, staff queue Trust > "Reported chat messages" (`moderate_chat`); a block stops proposals,
  counters, acceptance and "I can carry this" with `party_blocked`.
- iPhone: Google only with Sign in with Apple; push entitlement and background mode; privacy manifest;
  Info.plist strings in three languages. App id `eu.wassla.app` on both platforms.
- Smaller fixes: real version in Profile, iOS release workflow, Android backup rules and icons, and the
  retired paid boost code removed (its table stays for an approved cleanup).
- Migrations: accounts 0006, chat 0004, admin_panel 0009, finance 0033 and 0034. Detail:
  `docs/PHASE_STORE_READINESS.md`.

## Wassla: Sender.net email, guest browsing, Google and Apple sign-in (2026-11-19)

- Ismail's request of 2026-11-18, package EGS (`docs/WASSLA_EMAIL_GUEST_SOCIAL_PLAN.md`). Nothing deployed,
  no provider contacted, every switch off.
- Email: Sender.net's REST API on both transports (Django secret-bearing mail, Go stream mail); provider
  `sender_net` is the API, `smtp` stays for development; one address, contact@wassla.eu, is From,
  Reply-To and support. `EMAIL_TIMEOUT_SECONDS` replaces `EMAIL_SMTP_TIMEOUT_SECONDS`.
- Accounts: one social sign-in rule for Google and Apple, Sign in with Apple, disabled accounts refused,
  a name set once (`PATCH /api/me`).
- Guests: the app opens on Home without an account; an account-only action opens one account screen and
  then goes on; six discovery reads and the geography reads are public, on their own 300 a minute per IP.
- App: "Continue with Google / Apple" when configured, the name step, iOS and Android configuration.
- Copy reviewed in EN, FR and AR; `web/support.html` shows contact@wassla.eu; helper notes updated.
- What Ismail must do: `docs/WASSLA_SETUP_FOR_ISMAIL.md`. Detail: `docs/PHASE_EGS_EMAIL_GUEST_SOCIAL.md`.

## Wassla: Algerian month names and Western digits in Arabic (2026-11-17)

- Ismail's request: Arabic shows جانفي، فيفري ... أوت, never يناير or أغسطس, and 0-9, never ٠-٩.
- App: Flutter's date and time pickers and `MaterialLocalizations` now use the same `ar_DZ` formats as
  `LocaleFormats` (24-hour, Western digits, Algerian months); the boost history date goes through
  `LocaleFormats`; the Find travelers count no longer uses a `compact` format; Arabic writes "،"
  between a date and a time. One delegate list, `appLocalizationsDelegates`, for the app and the tests.
- Server: emails print the protection deadline and code expiry as a readable date in the email's
  language (`apps/core/locale_format.py`) instead of a raw timestamp.
- Website: one Arabic caption fixed; the static web check refuses Arabic-Indic digits and Mashriq months.
- No migration. Detail: `docs/PHASE_ARABIC_DATES_AND_DIGITS.md`.

## Wassla: L-series branch becomes main (2026-11-16)

- At Ismail's request the integration branch `feature/discovery-professional-delivery` became `main`.
  The old `main` (`03aac94`) is kept as the branch `main-old`; nothing was deleted or force-pushed.
- The old `main`'s one extra commit (Ismail's README revision) was merged in, keeping his README.
- `HANDOFF.md`, `CLAUDE.md` and `AGENTS.md` now name `main` as the working branch. No product code changed.

## Wassla L19 — Findings of final acceptance (2026-11-16)

- Backend only, no migration. Fixes L10's two low findings (release report section 14, plan 5.1g).
- Helper notes: the sentence about a staff-side way to open a dispute (removed in L18A) is gone; two
  console-only lines now say staff cannot open a dispute at all; `INSTRUCTIONS.txt` regenerated; a
  test keeps the notes and `apps/disputes/services.py` in step. Proof conversation rerun: correct.
- Payouts without payout profiles take their funding attempt's mode (`legacy_unknown` only with no
  capture), through `deal_funding_order` + `funding_attempt`, shared with the profile path. A deal
  funded in test and settled by hand is in `test` on the payout, the ledger, the dashboard and the
  exports.
- Django 3,270 to 3,274 tests. Detail: `docs/PHASE_L19_ACCEPTANCE_FINDINGS.md`.

## Wassla handoff to another account (2026-11-15)

- Docs only, at Ismail's request: the work continues on another account.
- `HANDOFF.md` rewritten: where the L-series stands (everything merged through L10; L19 paused),
  what is next (L19, a scan for unnecessary complexity and repeated logic, a repository cleanup,
  other changes), Ismail's decisions, the open items, where every document lives, and working notes.
- `CLAUDE.md` rewritten and `AGENTS.md` reduced to a pointer: one set of rules for every agent, no
  frontend and backend owner split, the current workflow, the hard rules, the quality bar and the
  invariants as they are after the L-series.
- Removed as contradicting today's rules: `.claude/MEMORY.md` and `.claude/memory/` (mid-2026).
- No code changed.

## Wassla L10 — Final acceptance of the L-series (2026-11-15)

- No product code changed. 22 acceptance tests in `backend/monolith/apps/core/tests/test_l10_*.py`
  (world in `l10_world.py`):
  - the same-day flight with an approved ticket, with the tracking number checked in every email;
  - the drive with two stops, and the sea leg with the switch on;
  - both proposal deadlines, the trip-fit alert leading to "I can carry this", a no-show recorded by
    staff, and a review hidden then removed;
  - staff two-step sign-in, the three exports reconciled with the dashboard, and both account claims;
  - the switch matrix.
- Suites on the final build:
  - Django 3,248 passed, then 3,270 with L10 (baseline 2,529);
  - Flutter 1,533 (baseline 1,083);
  - Go race tests ok.
- Invariant greps pass, all 27 new migrations are additive, the K-series budgets hold, and the eleven
  AI helper conversations behave as L17 recorded.
- The design review on a 320 px phone (FR, AR) and an 834 px tablet (EN, AR) found no overflow.
- The gallery has 324 images, at `/mnt/project-files/l-series-screens/gallery.html`.
- Two low findings went to the coordinator.

Report for Ismail (switches still off, "Before real users", open decisions, every package's judgment
calls): `docs/WASSLA_L_SERIES_RELEASE_REPORT.md`. Detail: `docs/PHASE_L10_FINAL_ACCEPTANCE.md`.

## Wassla L18B — Loose ends before acceptance, mobile (2026-11-15)

- Own rating from the server ("Rating"), welcome caption with no number, one "Contact support" action
  (absent without a server address), one handler for "confirm your email first" with "Send the code
  again", "Verify email" in Profile, password reset ends on sign-in. The verify-email route is now open to
  signed-in members. Helper knowledge notes updated.
- Flutter 1,521 to 1,533 tests; analyze clean. Screenshots in `l-series-screens/L18B/`.

Detail: `docs/PHASE_L18B_LOOSE_ENDS_MOBILE.md`.

## Wassla L18A — Loose ends before acceptance, backend (2026-11-15)

Status: **merged** into `feature/discovery-professional-delivery` (PR #47, `7ad5f36`). No migration; `main` untouched.

- **Removed** the staff dispute paths nothing called: `open_dispute(as_admin=True)` (skipped every
  check) and `close_dispute` (left a payout frozen). Only a party opens a dispute, inside its window.
- **A sender verifies their email** before posting a parcel: `email_verification_required` (403).
  New `POST /api/auth/verify-email/resend` sends a fresh code. Google accounts pass.
- **Own rating from the server**: `GET /api/users/me/ratings/summary`, the public profile card's
  numbers through `countable` (one average, `rating_summaries`).
- **Support contact**: `GET /api/support` answers `EMAIL_SUPPORT_ADDR` or `null`.
- **Proving the email ends what an unproven person held**: one `end_all_sessions` (refresh tokens
  revoked, push devices off). A Google claim of an unconfirmed account replaces its password and
  profile fields as for a new account; a completed password reset ends every session and confirms
  the email, for every account.
- **Payout setup needs a confirmed email**: every member payout write answers
  `email_verification_required` (403) through the same `EmailVerifiedToWrite` permission as posting;
  reads and staff routes unchanged.

Detail and the L18B contract: `docs/PHASE_L18A_LOOSE_ENDS_BACKEND.md`.

## Wassla L17 — AI helper skill (2026-11-15)

Status: **merged** into `feature/discovery-professional-delivery` (PR #47, `7ad5f36`). No migration; `main` untouched.

- **One skill, `wassla`**: a 139-line core file (briefing, "how do I ...?", changes, rules) and 14 notes
  files read from the code that answer any question about the app: pricing, money, deliveries, trips,
  disputes, reviews, verification, messages, the walkthrough, the console and roles, settings, the
  helper itself, the structure with ASCII and mermaid diagrams, and the questions an outsider asks.
  Written for the Super Admin. Fact-checked against the code; where the code is silent the notes say so.
- **Console card**: "Download the skill" (zip) and "Copy the instructions" (generated text), served from
  the files; `manage.py build_helper_instructions` regenerates the text, a test fails when stale.
- **Helper**: the deal record now lists its `payments` (needed to prepare a refund).
- **Proof**: eleven conversations with the smallest model, transcripts in the phase doc.

Detail: `docs/PHASE_L17_ADMIN_HELPER_SKILL.md`. Staff guide: `docs/ADMIN_OPERATIONS.md` (Using the AI helper).

## Wassla L16 — AI helper, changes (2026-11-14)

Status: **merged** into `feature/discovery-professional-delivery` (PR #45, `a3449e1`). Backend and
console only; three additive migrations (`admin_helper/0002`, `admin_panel/0008`,
`finance/0032`); `main` untouched.

- **Change key:** each admin creates their own on the AI helper card ("Create change key (30
  minutes)", behind a fresh two-step code). With it the assistant adds internal notes and acknowledges
  problem reports directly, and **prepares** every other listed change: refund request, dispute status
  and resolution, no-show, ban and restore, profile hide and show, journey pause and resume, sea
  crossing on and off, job retry and resolve, bank payout retry, and the four review decisions.
- **Nothing prepared happens until the admin confirms it** on the console, from a two-step-verified
  session, once. Confirm checks the admin's rights now, the console's own form and offer rule, and
  that the record is as it was when prepared (for a dispute resolution, the same amounts); otherwise
  "This no longer applies". It then runs the console's own function as the admin, and the audit row
  is the console's, marked as via the AI helper. Proven row for row against the console for every
  action.
- **The registry is the complete list**: a test holds every console POST to it or to the "never"
  list (staff, settings, keys, two-step, document reviews, payout details, manual dinar steps,
  payment reconcile and resolve, refund settlement, exports).
- **Internal notes** on deliveries, disputes and people (append only, audited, never in a member or
  helper read payload), and an **audited account ban** on the person page replacing the technical
  admin's unaudited bulk action.
- Changes expire after 24 hours (setting), and at once when their key is stopped early or the helper
  is switched off; switched off, the waiting list is read only.

Detail: `docs/PHASE_L16_ADMIN_HELPER_CHANGES.md`. Staff guide: `docs/ADMIN_OPERATIONS.md` (AI helper).

## Wassla L15 — AI helper, keys and read access (2026-11-14)

Status: **merged** into `feature/discovery-professional-delivery` (PR #44, `db32121`). Backend and
console only; new app `apps.admin_helper` (`admin_helper/0001`) and one job kind (`finance/0031`);
`main` untouched.

- **Keys:** each admin creates their own read key on the Overview's AI helper card, after a two-step
  code from the last 10 minutes. It is shown once as one line, `/wassla <address> <key>`; only its
  SHA-256 is stored. One per admin, 1 to 8 hours from Business settings, never extended. Stopped by its
  admin, by a Super Admin with a reason, by a two-step reset, and all at once for good when the helper
  is switched off. Every refusal is the same `401 admin_helper_key_invalid`.
- **Read API** `/api/admin/helper/v1/`: `guide`, `briefing`, `queues/<code>`, `records/<type>/<id>`
  (11 types), `search`, `tasks` (38 how-tos covering every console page). Bearer header only, JSON and GET
  only, `no-store`, a per-key rate limit and a 30-day call log without query strings. Each call
  answers exactly when the admin's console page would, checked fresh every call. Plan 2.11 holds for
  every payload: a person is a short name, an id and a link; no contact, document, address, payout,
  code, chat or key data; member-written text only under `untrusted_user_text` on records.
- **One work list:** `apps/admin_panel/worklist.py` builds the overview and the briefing from the
  same items, each with its console page's gate, oldest wait and a fixed severity rule; the overview
  now shows the most urgent first.

Detail: `docs/PHASE_L15_ADMIN_HELPER_READ.md`. Staff guide: `docs/ADMIN_OPERATIONS.md` (AI helper).

## Wassla L14 — Staff two-step sign-in and finance exports (2026-11-14)

Status: **merged** into `feature/discovery-professional-delivery` (PR #43, `15d5f9e`). Backend and
console only; one additive migration (`admin_panel/0007`); `main` untouched.

- **Two-step sign-in:** every staff sign-in needs a 6-digit code from an authenticator app (RFC 6238,
  standard library, replay refused, five wrong codes lock it for 15 minutes). First sign-in shows a QR
  code and ten one-time recovery codes. Nothing under `/admin/` and no `/api/admin/` route answers
  before the second step, except `invitations/accept`. The staff API is now session-only with CSRF;
  a bearer token opens no staff route. Role changes and resets need a code from the last 10 minutes.
  Super Admins reset it on Staff; `manage.py reset_admin_two_step` covers the last Super Admin.
  Production refuses to start with `ADMIN_TWO_STEP_REQUIRED=false` or without the payout keyring.
- **Finance exports:** Finance → Exports (`export_finance`, Finance and Super Admin) streams
  transactions, commissions or payouts as an Excel-safe CSV for one money mode and up to 366 UTC days,
  stored amounts only, people by id and name only, one audit row per download.

Detail: `docs/PHASE_L14_ADMIN_SECURITY_EXPORTS.md`. Staff guide: `docs/ADMIN_OPERATIONS.md`.

## Wassla L13B — Reviews, mobile (2026-11-14)

The Reviews screen (person and trip), reached by tapping the rating on the Person page, Trip preview
and Find Travelers trip sheet; lazy paging on the server cursor; "Comment removed by Wassla"; report
sheet with five reasons and a note; reported state; My ratings shows "Removed by Wassla, not counted",
hidden comments and report. No review text on any card. Also fixes cards always reading "New": the
person card's `rating` is the server's `{state, average, count}` object. Flutter 1,521 tests pass.

Detail: `docs/PHASE_L13B_REVIEWS_MOBILE.md`.

## Wassla L13A — Reviews, reports and moderation, backend (2026-11-14)

Status: **merged** into `feature/discovery-professional-delivery` (PR #41, `2624cdf`). Backend and
console; two additive migrations; `main` untouched.

- **Reviews:** wherever a card shows a rating, its reviews can be read: score, tags, comment, month and
  which side wrote it, never the author. `GET /api/discovery/people/<id>/reviews` (both sides) and
  `GET /api/discovery/trips/<id>/reviews` (as a traveler; from Find Travelers the app passes its own
  request, checked by the matching engine, so it works while listings are off).
- **One rule:** every public average, count and list is computed over `apps.ratings.public.countable`
  (revealed and not removed), including `trust_signals`, so a removed rating leaves every card.
- **Reports:** `POST /api/ratings/<id>/reports`, once per person, five reasons and a note; the reporter
  sees "received" then "reviewed". "My ratings" marks staff decisions and the user's own report.
- **Staff:** "Reported reviews" queue and review page (`moderate_ratings`, Trust / Verification and
  Super Admin): dismiss, hide the comment, remove the rating, lift a decision, each with an audited
  reason; each closes all open reports. Overview item "Reported reviews".

Detail: `docs/PHASE_L13A_REVIEWS.md`.

## Wassla L12B — Proposal deadline and trip-fit alerts, mobile (2026-11-14)

Status: **merged** into `feature/discovery-professional-delivery` (PR #40, `8f81454`). No backend change; `main` untouched.

- Proposal screen, Open offers and a request's proposals show "Answer by" or "Waiting for an answer until",
  and a calm countdown in the last hour. An expired proposal is a designed state: nothing was reserved, and
  the next step is "Propose to another traveler" (sender) or "Browse parcels" (traveler). The server's
  `offer_expired` refusal lands there, not in an error banner.
- The reminder opens the proposal. "A parcel fits your trip" opens that parcel's preview with "I can carry
  this" for the named trip, and says so when the parcel is gone.

Detail: `docs/PHASE_L12B_PROPOSAL_DEADLINE_MOBILE.md`.

## Wassla L12A — Proposal deadline and trip-fit alerts, backend (2026-11-14)

Status: **merged** into `feature/discovery-professional-delivery` (PR #39, `05ab258`). Backend and console; two
additive migrations; `main` untouched.

- **Response deadline:** every proposal and counter-proposal must be answered within 6 hours, or by
  the pickup time of that trip if that comes first (the time the matching engine already computed).
  One reminder 1 hour before, to the person who must answer (`offer.response_reminder`). At the
  deadline it expires for both, exactly as a decline ends it, and nothing else moves. From the
  deadline on, accept, counter, decline, withdraw and cancel answer `offer_expired`, even before the
  expiry job runs. Admin settings, switch on.
- **Trip-fit alerts:** when a request opens, travelers whose published trip really fits it (the
  engine's own list and ranking) are told once (`discovery.request_fits_trip`): at most 30 per
  request, 5 per traveler a day, never twice for one request and trip; they get no route alert for
  the same request. Admin settings, switch on.

Detail: `docs/PHASE_L12A_PROPOSAL_DEADLINE_TRIP_FIT.md`.

## Wassla L9B — Problems and route changes, mobile (2026-11-13)

Status: **in review** (PR into `feature/discovery-professional-delivery`). No backend change; `main` untouched.

- Deal screen: the "did not come" action (driven by the server's `can_report_no_show`), the other person's
  banner with "Reply in chat", the report list and the "Report a problem" sheet. Reports change nothing and
  refund nothing; the sheet says so first.
- Traveler "Change times" with a server preview (who must agree, who is told, the ticket re-check line),
  waiting state and withdraw. Sender answer screen (old vs new, Accept, Decline with the server's cancellation
  quote and "counted as the traveler's"); a collected parcel is told only, with the two actions the server names.
- New channels reach the right screen from push, bell and live events. EN, FR, AR, 360 px screenshots.

Detail: `docs/PHASE_L9B_PROBLEMS_ROUTE_CHANGES_MOBILE.md`.

## Wassla L9A — Problems and route changes, backend (2026-11-13)

Status: **merged** into `feature/discovery-professional-delivery` (PR #37, `9ceb40e`). Backend and
console; four additive migrations; `main` untouched.

- **Problem reports** (`apps.problems`): either party reports a problem on a funded delivery
  (`GET`/`POST /api/deals/<id>/problems`); the other party is told on `deal.problem_reported`, and
  damaged, mismatched and no-show reports go to staff at once. A report never changes the delivery
  or its money. No-show reports open at the agreed pickup time and close at pickup; the read tells the
  app whether one is possible and why not.
- **Staff:** Disputes › Problems queue and page, acknowledge and close with an audited reason, and a
  "Record a no-show" link to a new console page for the existing no-show action. Recording it closes
  the open no-show reports with a reference to the audit row.
- **Route changes:** a traveler changes leg times on a live journey. Small changes apply at once and
  tell the senders; a change that misses a parcel's deadline, or moves its arrival or (before
  collection) its pickup more than the setting (6 hours) from what its sender agreed, or moves the
  pickup earlier than agreed, waits for that sender. A collected parcel's sender is told, not asked.
  A decline keeps the old times and makes the sender's cancellation the traveler's (full refund, no
  penalty). Applying reschedules leg reminders and sends a re-timed ticket back to review; the deal's
  arrival snapshot and payout floor never change.

Detail: `docs/PHASE_L9A_PROBLEMS_ROUTE_CHANGES.md`.

## Wassla L6A — Staff verification inbox (2026-11-13)

Status: **merged** into `feature/discovery-professional-delivery` (PR #36, `a4f72db`). Backend and
console only; no migration; `main` untouched.

- The console's **Verification** entry is one inbox with two tabs, ID and Tickets (flight and sea),
  each with the number waiting; the entry shows the total. Opening it lands on the first tab with work.
  The old "KYC review" and "Ticket proofs" entries are gone; their routes stay, so existing links land.
- One review screen for both kinds with three decisions: approve, ask for a new upload, reject. The last
  two need a reason. "Ask for a new upload" stores the existing rejected status and tells the person "we
  need a new upload" (push and email, EN, FR, AR); every decision is audited with its `outcome`.
- The two unused settings sections left by the parked features (`courier_handoff`, `professional`) are
  removed; a settings revision that names either is refused.

Detail: `docs/PHASE_L6A_VERIFICATION_INBOX.md`. Staff guide: `docs/ADMIN_OPERATIONS.md`.

## Wassla L-series scope narrowed to fast delivery (2026-11-13)

Status: **planning only, no code changed.** Decided by the owner on 2026-11-13, after L5B was merged.

- Wassla targets fast delivery: urgent parcels, mostly on flights and drives made the same day. This is
  the target, not a rule the app enforces. Sea legs stay built and switched off.
- **Parked, not part of this build:** professional transporters (profile, business document check,
  Professional Mode, Pro badge, ticket exemption), the manifest dashboard, custody history and courier
  handoff. Packages L6B, L7A, L7B, L8A, L8B and the professional half of L6A. Their complete text is in
  `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`, kept for a later subdomain.
- **Remaining order:** L6A (staff verification inbox with ID and Tickets tabs; removes two unused
  policy sections), L9A, L9B, L12A, L12B, L13A, L13B, L14, L15, L16, L17, L10.
- A proposal will wait 6 hours for an answer, or until the pickup time if that comes first, with one
  reminder 1 hour before (was 48 and 12 hours). Built in L12A.
- Final delivery stays the V1 rule: only the traveler confirms it, with the recipient's code.

Detail: `docs/WASSLA_DISCOVERY_PRO_PLAN.md` section 5.1e; `docs/WASSLA_DISCOVERY_PRO_SPEC.md`,
"Scope change of 2026-11-13".

## Wassla L5B — Progress updates and reminders, mobile (2026-11-12)

Status: **merged** (PR #35, `c078060`, into `feature/discovery-professional-delivery`). No backend change; `main` untouched.

- Journey page "Trip progress" stepper with one button for the next step the server offers and a 10-minute
  undo; Home asks "Did you depart from {place}?"; the reminder push and inbox row open the same question as
  a sheet; the sender's deal timeline shows each live report marked "Reported by the traveler".
- A report needs the network: no queue, and the message says so. Backend state stays authoritative; a
  report never moves a deal, a payment or a payout.

Detail: `docs/PHASE_L5B_PROGRESS_UPDATES_MOBILE.md`.

## Wassla L5A — Progress updates and reminders, backend (2026-11-12)

Status: **merged** (PR #34, `73d5169`, into `feature/discovery-professional-delivery`). No deployment; `main` untouched.

- A traveler reports "at the port" (sea legs), "departed" and "arrived" per leg, in order, no more than 24
  hours early, and can take a report back for 10 minutes. Each funded parcel on the leg gets a timeline
  line marked "reported by the traveler" and its sender a notification. No deal field, status, amount or
  payout gate changes.
- Reminders are durable `leg_reminder` jobs scheduled when a journey is published; they ask only when the
  leg carries a funded parcel and nothing was reported, repeat up to the admin setting, and resolve in the
  inbox once answered. `GET /api/journeys/progress/pending` feeds Home.
- Additive migrations (`trips/0011`, `deals/0011`, `finance/0028`), two new channels in all three places.

Detail: `docs/PHASE_L5A_PROGRESS_UPDATES_BACKEND.md`.

## Wassla L11B — Tracking number, mobile (2026-11-12)

Status: **merged** (PR #33, `75640c0`, into `feature/discovery-professional-delivery`). No backend, migration or
contract change; `main` untouched.

- One shared widget, `TrackingNumberView`, shows the parcel's `WSL-` number in the mono face, always left
  to right (also in Arabic), spelled out for screen readers, with a copy button that confirms. A payload
  without a number renders nothing, not a placeholder.
- Shown on request detail, the delivery screen, each proposal, the payment screen, the dispute screen,
  and the traveler's payout detail and payout lines. Never on discovery, browse, Find Travelers or
  public previews; nothing opens a parcel from a number.
- Flutter tests 1,374 to 1,399; EN, FR and AR strings; gate screenshots in the shared project folder.

Detail: `docs/PHASE_L11B_TRACKING_NUMBER_MOBILE.md`.

## Wassla L11A — Tracking number, backend (2026-11-12)

Status: **merged** (PR #32, `1021c89`, into `feature/discovery-professional-delivery`). No deployment;
`main` untouched.

- Every parcel request has one tracking number, `WSL-` and 8 characters without look-alikes (for
  example `WSL-7K3M9QXD`), drawn on the first save, unique, and never changed; a reopened request
  keeps it. Three migrations add, fill and lock the column; the fill is proven on a database that
  already holds requests.
- `apps/parcels/tracking.py` is the one place that creates, formats and parses the number. Every API
  payload, email and console page that printed `ST-<id>` now shows it; the old deal reference and its
  context key are gone from the code, templates and preview tools.
- The sender, the traveler once a proposal exists, the recipient and staff see it. Public discovery,
  Find Travelers, the price quote and every guest payment surface never carry it (privacy tests).
- Staff find a parcel by typing its number (any case, with or without `WSL-` and the hyphen) in the
  console lists, the finance control plane and the JSON admin lists. A number never opens anything by
  itself.
- No list gained a query per row.

Detail: `docs/PHASE_L11A_TRACKING_NUMBER.md`.

## Wassla L4B — Traveler pricing, mobile (2026-11-12)

Status: **merged** (PR #31, `c685db0`, into `feature/discovery-professional-delivery`). No deployment;
`main` untouched. No backend, migration or contract change.

- Travelers can set "Price per kg" and "Minimum per parcel" (optional, both or neither) when creating
  or editing a journey and from the journey page, which changes it on its own endpoint even while the
  route is locked. Senders see "from €X per kg, minimum €Y" on trip cards and previews, the listed price
  for their parcel on each Find Travelers card, and a "Lowest price" sort.
- The propose sheet opens on the traveler's listed price with the fee and total from the server;
  "Offer €X" sends it, "Offer a different amount" opens the field with Wassla's minimum. The app does
  no price arithmetic.
- A route edit always resends the stored price (leaving it out clears it); with pricing switched off
  the fields are hidden and the stored price is untouched.
- Flutter tests 1,353 to 1,374; EN, FR and AR strings; gate screenshots in the shared project folder.

Detail: `docs/PHASE_L4B_TRAVELER_PRICING_MOBILE.md`.

## Wassla L4C — CI time limit and backup ferry distances (2026-11-12)

Status: **in review** (PR #30 into `feature/discovery-professional-delivery`). No deployment; `main`
untouched. No product change for members, no migration.

- The Django tests run in CI as four parallel shards by whole test file (`config/test_shards.py`,
  measurements in `config/test_durations.json`). The required check `Django — migrations + tests +
  lint` keeps its name and fails unless every shard passed and every collected test ran exactly once.
  On two consecutive runs the slowest shard took 13 min 10 s and 13 min 8 s against a 25-minute limit; the old single job took 33 to 44
  minutes against 45.
- L3A's backup ferry distances are gone: no port coordinates in the seed file, no staff-typed
  kilometres, no `distance_km` on `create_crossing`. A crossing's distance comes from the catalogue
  only; a city without coordinates cannot be a port (`sea_crossing_coordinates_missing`). A test
  written before the removal pins every shipped crossing's distance and the match and price of a
  sailing on every live line, and passes unchanged after it.

Detail: `docs/PHASE_L4C_HOUSEKEEPING.md`.

## Wassla L-series plan extended: L11A to L17 (2026-11-12)

Status: **planning only, no code**. Approved by Ismail on 2026-11-12.

The specification gained sections 16 to 20 and the no-show reports in section 12; the plan gained
packages L4C and L11A to L17. Order of work (plan section 3): L4C, L4B, L11A, L11B, L5A to L9B, L12A
to L17, then L10 (final acceptance stays last):

- L4C: the Django CI time limit and the removal of L3A's backup ferry distances. Runs first.

- L11A, L11B: one tracking number per parcel (`WSL-` plus 8 characters), replacing `ST-<id>`.
- L12A, L12B: a response deadline and reminder for proposals (they had no expiry before), and an alert
  to travelers whose trip really fits a new request.
- L13A, L13B: the reviews behind a rating, with report, hide and remove.
- L14: two-step sign-in for every staff account, and finance exports.
- L15, L16, L17: the admin AI helper (per-admin keys with that admin's rights, a briefing, prepared
  actions confirmed in the console, then the skill).
- L9A, L9B: "the other person did not come" reports, decided by staff through the existing no-show
  action.
- Running the plan: a question that only the owner can answer blocks its own package, not the build;
  spec and plan questions go to the advisor (plan 1.0, 1.1); gate screenshots are kept for a final
  gallery (plan 1.6). The `/wassla` skill draft is in `docs/admin-helper-skill/`.

Detail: `docs/WASSLA_DISCOVERY_PRO_SPEC.md` sections 12 and 16 to 20,
`docs/WASSLA_DISCOVERY_PRO_PLAN.md` sections 2.10 to 2.12, 3, 4 and 5.1b, and the board in
`docs/WASSLA_L_SERIES_PROGRESS.md`.

## Wassla L4A — traveler pricing, backend (2026-11-12)

Status: **in review** (PR into `feature/discovery-professional-delivery`). No deployment; `main`
untouched.

Any traveler can put a price on a journey: a price per kg and a minimum per parcel, in EUR cents, both
or neither, within the policy's typo-guard ceilings, on create, on a route edit or through
`PATCH /api/journeys/<id>/pricing` (allowed while the journey can still be offered on, even once the
route is locked). Every change writes a `trips.JourneyPriceChange` row. `listed_reward` in
`apps/matching/listed_price.py` is the only formula: the largest of ceil(price per kg × chargeable
weight), the traveler's minimum and Wassla's minimum, with fee and total from
`calculate_offer_economics`. Find Travelers carries it as `economics.listed` and sorts by it
(`sort=listed_price`, unpriced last) with no extra query; the discovery trip card shows the price per kg
and minimum. Offers are unchanged in what they accept (anything at or above Wassla's minimum) and
record the listed price in `terms_snapshot.listed_price` for audit. The switch
`marketplace.traveler_pricing.enabled` (on) and its ceilings are in the console's Marketplace features
form; off means no new price and no price shown or pre-filled. Detail:
`docs/PHASE_L4A_TRAVELER_PRICING_BACKEND.md`.

## Wassla L3B — routes for everyone, mobile and admin screens (2026-11-12)

Status: **in review** (PR into `feature/discovery-professional-delivery`). No deployment; `main`
untouched.

A traveler can now build a route with a ferry leg: Lille → Marseille → Algiers → Constantine works on
a 360 px phone in Arabic. The route editor offers Ferry only where the server's crossing list joins two
cities and the owner's switch is on, says in one line when the switch is the only thing missing, shows a
refused ferry leg's reason on that leg, and never lets a failed list block a flight or road leg. Legs
take optional volume and parcel limits; each stop takes pickups and drop-offs, a time window and a note
(with a line saying who sees it); a "What you carry" section sets refused categories and fragile items.
The ticket screen speaks for a flight or a ferry and follows the server's `proof_required` and
`proof_state`. Journey detail pauses and resumes (a staff pause shows no reason and no Resume). Senders
see ferry legs, "Ferry ticket verified", a volume caveat and, after funding, the meeting window and
note. The console gains Sea crossings in Geography, the Sea legs switch in Settings, Ticket proofs with
a Mode column and filter, and pause, stops, carry options and per-leg capacity on journey detail.
Detail: `docs/PHASE_L3B_ROUTES_MOBILE_ADMIN.md`.

## Wassla — French and Spanish city coordinates (2026-11-12)

Status: **merged** (PR #27, `0119c96`) into `feature/discovery-professional-delivery`. No deployment;
`main` untouched.

Every French (34,875) and Spanish (8,132) catalogue city now has coordinates from an official source
joined by official code: France from `geo.api.gouv.fr` (town hall point, by INSEE code), Spain from
Eurostat GISCO LAU 2024 (boundary centroid of the largest part, by INE code). Identities, names,
hierarchy, airports and mappings are unchanged; only coordinates, their provenance
(`source_version` suffix, `metadata.coordinate_authority`, two `sources` rows with SHA-256) and
`generated_at` changed. New uncompressed manifest SHA-256
`4d11cbad0df3d2428f3f7d4c5ece7324f5083c75a8cafcf35a0efe1c03f266ee` (was `47bf4f76…`).
`normalize_sources.py` gains the supplements, a `--supplement-coordinates` mode that refreshes only
coordinates on the reviewed manifest, `--gzip`, and a gate refusing any DZ/FR/ES/DE city without
coordinates; the release-data test enforces the same and checks real distances. French and Spanish
road legs now price on distance; the distance floor remains only as a crash guard. Airport
suggestions within 100 km now also work for French and Spanish cities without a served airport row.

## Wassla L3A — routes for everyone, backend (2026-11-12)

Status: **merged** (PR #26, `b10cda8`) into `feature/discovery-professional-delivery`. No deployment;
`main` untouched.

Sea legs exist: a `SEA` leg joins two catalogue cities on an active `locations.SeaCrossing`, only while
the "Sea legs" switch is on (it ships off). The 38-row reviewed crossing list seeds idempotently
(`seed_sea_crossings`, run by the VPS catalogue step) and staff manage lines through audited services;
`GET /api/geography/sea-crossings` lists the live ones. `apps/trips/proofs.py` is now the only rule for
"does this leg need a ticket": flight and sea legs need one for publication, matching and listings, and
every journey leg carries a server-authored `proof_required` and `proof_state`. Routes gain per-stop
pickup and drop-off options with a private handover window and note (served to a sender only in a
funded deal), the traveler's refused categories and fragile choice, optional volume and parcel-slot
capacity (reserved on acceptance, race-tested), and owner and staff pause (audited; a paused journey
leaves every discovery surface and takes no offer). Matching adds seven checks and becomes
`v1-matching-2`. The ticket channel is `leg_proof.status_changed` and its push and email copy name the
mode. Detail: `docs/PHASE_L3A_ROUTES_BACKEND.md`.

## Wassla L2B — discovery on Home, mobile (2026-11-12)

Status: **merged** (PR #25, `c2e279f`) into `feature/discovery-professional-delivery`. No deployment;
`main` untouched.

Home now shows the L2A discovery tiers below the member's own content: Matches for you, a one-time
opt-in card, Trips leaving soon or Parcels looking for a traveler with corridor chips, and a People
row. Browse trips, Browse requests and People page lazily on the server's cursor with from, to and
date filters and a preview sheet; "I can carry this" is a signal, never an offer. Person page with a
route-alert switch per usual route; Profile gains Public profile (opt-in, off by default, exact
preview) and Route alerts. The two new notification channels open the right screen from the bell,
from push and from the live socket. Every section loads on its own and has skeleton, empty, error,
and disabled states; a cold start to Home still costs 7 requests. Old `searchPage` and `openFeedPage`
callers are removed. Detail: `docs/PHASE_L2B_DISCOVERY_HOME.md`. Analyzer clean; Flutter 1,303 passed
(1,087 before).

## Wassla L2A — discovery backend and marketplace policy (2026-11-12)

Status: **in review**, pull request into `feature/discovery-professional-delivery`. No deployment;
`main` untouched.

The marketplace policy (`apps/core/marketplace_policy.py`) reads the `marketplace` section of the active
business settings with the defaults of spec 2.1 and refuses unknown keys, wrong types and out-of-bound
values at save time; the Settings page has a "Marketplace features" form for the three discovery
switches. New app `apps.discovery` serves the three Home tiers under `/api/discovery/`: Matches (a
fan-in over `find_travelers` and `compatible_requests_for_journey`), Listings (`trips`, `requests`,
matched on canonical localities) and People (opt-in public profiles), plus the person page, the own
profile with its exact public card, route alerts (durable `ScheduledJob` fan-out, one per alert per six
hours) and "I can carry this" (engine-proven, capped, notification only). Two new channels,
`discovery.route_alert` and `discovery.traveler_interested`, have push copy and are in the Go dispatcher.
Staff can hide and show a public profile (audited) from a new Discovery tab on the person page.
`GET /api/journeys/search` and `GET /api/parcels/open` are removed. Every public card is an allowlist,
checked by a privacy walk over the five public payloads; query counts are flat at 1 and 20 rows.
Contract: `docs/PHASE_L2A_DISCOVERY_CONTRACT.md`.

## Wassla L1B — mobile and docs cleanup (2026-11-11)

Dead code removed from `mobile/lib` with no behaviour or visual change: unused repository methods
(`compatibleJourneys`, `airports`, `uploadPhoto`, `cancelMatch`, `unreadActiveCount`, `retiredHistory`),
the `Airport` model, the six removed channel names and six retired refusal codes, `wilayas.dart`, about
45 unused getters and helpers, and 202 unused ARB keys in EN, AR and FR. `legacy_removal_test.dart`
gained four checks so these stay removed. `CLAUDE.md` and `AGENTS.md` titles say Wassla. Detail:
`docs/WASSLA_L1_CLEANUP_INVENTORY.md` section 4. `flutter analyze --fatal-infos` clean; Flutter 1,083
passed (1,079 before).

## Wassla L1A — backend cleanup and Railway removal (2026-11-11)

Status: **in review** on `claude/project-thread-po89ml`, pull request into
`feature/discovery-professional-delivery`. No deployment; `main` untouched.

Railway is removed and the VPS (`infra/vps/`) is the only host: the launcher and internal gateway
config moved into `infra/vps/`, the embedded Redis, boot-time migrate and import, and Go's `PORT`
fallback are gone. The legacy DZD payments, wallet, match-handover, airport-trip and
`compatible-journeys` APIs, the unrouted traveler-first matching views and the DZD pricing engine
were deleted; their tables, models and migrations stay, and their Django admin pages are now
view-only. Every removed route answers `404`, including the six paths the plan had kept as `410`
tombstones (no released client exists). Two settings and six Redis channels that only removed code used were deleted.
Matching cancel, decline and withdraw now take the canonical no-key row lock. `ARCHITECTURE.md` was
corrected. No migration, price, lifecycle or payout result changed.

Ismail confirmed the app has no real users, so the Railway data-migration runbook
(`infra/vps/MIGRATION.md`) is deleted too. Evidence and decisions: `docs/WASSLA_L1_CLEANUP_INVENTORY.md`. Details and test counts:
`docs/PHASE_L1A_BACKEND_CLEANUP.md` (Django 2,438 passed, 0 skipped; Go 199; VPS unit 29).

## Wassla L0 — discovery and professional delivery specification and plan (2026-11-10)

Status: **documentation only; no application code changed.**

Created `feature/discovery-professional-delivery` from `feature/wassla-v3-baseline`
`dd7f8200615e3433bab4af5977b8c0a2c2e6114e`. Added the owner-locked addendum
`docs/WASSLA_DISCOVERY_PRO_SPEC.md` and the implementation plan
`docs/WASSLA_DISCOVERY_PRO_PLAN.md` (packages L1A to L10: cleanup, Home discovery, routes for
everyone with sea legs and ticket proof, traveler pricing, progress reminders, professional
transporters, manifest, custody and courier handoff, problems and route changes, final acceptance).
`SHIPTRIP_V1_SPEC.md`, `CLAUDE.md` and `AGENTS.md` now point at both. Nothing is implemented yet; the
V1 rules remain what the code enforces. Main is untouched; no deployment.

Updated 2026-11-11 with the owner's follow-up answers: effort level per package, the "start" runbook
and the agent brief, the shared progress file `docs/WASSLA_L_SERIES_PROGRESS.md`, the researched sea
crossings (spec 5.3.1), and Railway removal moved into package L1A. Still documentation only.

## Wassla V3 integration baseline (2026-10-26)

Created `feature/wassla-v3-baseline` from V2 `bdec34f3236eb4ddc2c102a80b9a5627808ac634`,
which contains V1 `b215c5936146e2f0045d74c801e70b1b34e7f36b`, and merged
the original V3 `77245abfbe04de4ce3891a6edf68e1e4bcdd7c8d`. The original
V3 was a sibling of V1/V2; this integration supplies the complete lineage.

Conflicts retain V2 delivery gates, backlog review, SMTP handling, invitation
security/localization, migrations and fluid email layout. Supplied Wassla
artwork and V3 mobile runtime are retained. Django/Go default sender display
names use Wassla; configured addresses and overrides remain intact. Provider
request descriptions retain V2 Waçla text for replay/fingerprint compatibility;
guest-payment presentation converts historical names to Wassla. VPS runtime,
contracts and Railway launcher match V2; only the VPS example display name
and branding assertion change. External sending remains disabled.

Integration verification: Django PostgreSQL **2,529 passed / 34 skipped**,
Flutter **1,083 passed** across the full run and isolated unchanged benchmark
rerun, Go build/vet and all **14** unit/race and integration packages passed
(**353** integration test/subtest passes, no skips), VPS **29** unit tests and
all **nine** container integration groups passed, **432** email layout checks
and **eight** globe tests passed. Analysis, formatting, Ruff, static routing,
migration and schema checks are clean. Details and the CPU-contention rerun
are recorded in `docs/WASSLA_V3_INTEGRATION.md`.
Main is untouched; no deployment or external activation is part of this work.

## Waçla V2 — transactional email readiness (2026-10-18)

Status: **PASS — local/code preparation; external sending disabled.**

Prepared on `work` from verified V1 commit
`b215c5936146e2f0045d74c801e70b1b34e7f36b`, preserving the original Waçla rename
and VPS foundation. Reused the PostgreSQL outbox, ScheduledJobs, Redis/Go SMTP
and trusted Django secret-email path with `EMAIL_PROVIDER=sender_net`.
Added shared database send/rate gates, safe SMTP failure classification and
bounded Go socket deadlines, sender/Reply-To parity, localized invitations and
stored-expiry copy, current-capability checks and audited pre-activation backlog
holds/review. Two additive migrations add review evidence and rate-query indexes;
the generated PostgreSQL schema is updated. Existing Flutter language/receipt
fields were confirmed; no mobile changes were needed. Signup/reset issuance now
commits account/capability/outbox state atomically, and reset redemption cannot
reactivate an older unused code after a newer reset succeeds. Added the missing
localized browser invitation landing using the existing account-bound acceptance service,
fragment capability URLs, CSRF, login throttling and private response headers.
Both VPS proxy layers preserve stricter application referrer policies without
changing Railway configuration. Local Chromium checks found/fixed French facts
overflow and fluid inline-style fallback (432 checks across all 24 templates,
EN/FR/AR and 320/390/800px). The non-root backup image now assigns explicit script
read permissions, preserving backup/restore across build-context file modes.

VPS defaults remain `EMAIL_ENABLED=false`, `EMAIL_ACTIVATION_APPROVED=false`,
domain verification false and SMTP credentials empty. Financial TEST/off guards
remain. No external email, provider activation, DNS/mailbox change, Railway
operation, deployment, production migration, APK, push or main merge occurred.

Local verification: broad Django **2,520 passed / 34 retired-contract skips**;
final affected account/email/admin/startup suite **349 passed**, Go unit and
integration/race **14 test packages passed** (no integration skips), VPS unit
**29 passed**, **432** local Chromium viewport/style checks, Ruff/build/vet/
format/static/localization/schema checks clean. VPS durability/routing/restart/
backup/restore/corruption regression passed all nine groups on the final
`813d4564f1d1628a6341aa458bd20974fad7a4e6` runtime images.
Full results and scope limits: [V2_EMAIL_READINESS.md](V2_EMAIL_READINESS.md).
See [the email operator runbook](../infra/vps/EMAIL.md) for DNS/mailboxes,
credential injection/rotation, monitoring, per-row backlog decisions and V3 gates.

## Product rename — Waçla (17 October 2026)

Implemented on `codex/rebrand-waçla`. The product name is **Waçla**, with a
cedilla (`ç`, U+00E7). Updated the Android/iOS display names and permission
copy, Flutter title, wordmark, accessibility label, profile stamp and EN/FR/AR
catalogues (including generated Dart), the public website and metadata,
SVG/ICO favicons and brand seals, admin/Finance copy, hosted payment and Stripe
Connect return pages, checkout descriptions, transactional emails and push
notifications. Recompiled both Django translation catalogues. Current product
documentation and example sender display names use Waçla; historical release
records retain their original names.

Railway is preserved: no deployment, resource, service, variable or domain was
changed, and all Railway/gateway configuration and CI workflows are untouched.
Existing `SHIPTRIP_*` environment keys, package/bundle IDs, Dart and Go module
names, static paths, URLs, email addresses, Redis namespaces, signing salts,
provider metadata/idempotency keys and database identifiers remain compatible.
Existing environment overrides of email sender names are retained as configured.
No model, migration, schema or sqlc contract changed. Runtime Python review
confirmed that all 23 changed modules have identical ASTs after normalizing
only the brand text; money, authorization and transactional behavior are intact.

Validation: Flutter 158 targeted tests passed, including the wordmark and
accessibility name in EN/FR/AR, profile, guest payments, payment rails,
navigation/RTL and unchanged API configuration. Analyzer clean; all 200 Dart
source/test files formatted; generated localizations and ARB key parity clean.
Django 254 distinct targeted tests passed on local SQLite across notification,
email/localization, checkout/guest payment, Stripe onboarding and admin access
suites. All 50 Finance console/dashboard/operator tests also passed against an
isolated local PostgreSQL cluster, covering the 39 cases SQLite skips. Ruff,
`makemigrations --check --dry-run`, static links/CSP/edge routing (8 HTML pages),
all 8 globe tests, modified XML/JSON parsing and `git diff --check` passed.
No APK was built and nothing was deployed or pushed to a remote.

## Waçla V1 — VPS foundation prepared (managed cloud verification, 2026-10-18)

Implemented `infra/vps/` for the planned Ubuntu 24.04 / x86-64 / 8-vCPU / 16-GB
single Hetzner server, without provisioning or deploying anything externally.
The six-service Compose package retains the existing combined application
supervisor and exactly one finance/lifecycle owner, isolates durable PostgreSQL 16
and authenticated Redis 7, and adds a configurable TLS edge, explicit locked
maintenance, encrypted offsite backup tooling and isolated restore verification.
It includes a non-root/read-only application and backup image, reviewed-SHA build/
deploy/rollback CLI, safe bootstrap/SSH/firewall scripts, host monitoring/timers,
secret contracts, a single-writer Railway migration runbook and test-only CI.

All providers remain TEST/inactive, mock payments are forbidden in production,
DZD/automatic Connect payout execution is off and `EMAIL_ENABLED=false`. No
Sender.net integration, real email, financial transaction, DNS/storage migration,
mobile API-origin change, release APK, push, merge or Railway operation occurred.
Existing financial, authorization, outbox and storage behavior is reused.

Final verification on the combined Waçla rename and V1 source: Django PostgreSQL
**2,369 passed, 34 retired-legacy skips** (43m17s); Flutter **1,077 passed** serially,
analyzer/format/localization clean; full Go/race/real-Redis integrations and vet
passed; **23** VPS safety tests,
fresh container durability/TLS/WebSocket/worker/backup/isolated-restore/corruption
drill and 14 website/static/health routes passed. Full commands and conditions are
in [the V1 readiness report](V1_VPS_READINESS.md). The source-level deployment
safety test accepts the launcher's optional initialization arguments. One Flutter
regression test now waits for sign-in before counting live-event reads; its exact
one-read and unchanged-badge assertions remain intact, with no mobile runtime change.
Restrictive-checkout configuration permissions, non-root backup secret access,
streamed backup verification and deployment-user/private-state guards were fixed
and retested. V1 code and applicable cloud verification are complete; V2 preparation
can proceed. No actual Hetzner production capacity or external-provider readiness
is claimed.

**Resolved supplied-checkout discrepancy:** starting branch `work`, SHA
`07c2a11111b26357da5ddedc2fa428854c4ee3ee`, had a clean tree/no stashes but did not
contain the described completed Waçla rename. Inspected the original owner commit
`26ab73aca27ceb50b9396d9d63e5dc419e60af3e` and based only the new unpublished V1
commits on it, retaining all 101 owner-changed files and the original rename SHA.
Stayed on `work`; main and remote branches were unchanged. Actual Ubuntu
boot/firewall/Docker restart, domain/TLS, offsite/provider connectivity and target
capacity remain V3 gates. See [operator instructions](../infra/vps/README.md),
[secret reference](../infra/vps/ENVIRONMENT.md) (the migration procedure,
`infra/vps/MIGRATION.md`, was deleted in L1A). Historical records below are intact.

## Wassla rebrand (2026-10-18)

Implemented on the existing `work` branch, preserving the completed V1/V2
behavior and layout. Supplied bilingual logos and icons now cover Flutter,
Android/iOS launcher and native launch assets, landing/legal pages, Django
operations, public payment pages and transactional email. English, French and
Arabic catalogs, notification copy, document titles, accessibility labels and
native display names use Wassla. The original package is retained byte-for-byte
under `branding/wassla/`, with deterministic asset generation documented in
`branding/README.md`.

Brand emerald is replaced by `#042D49` / `#021E33`. Dark foreground ink uses the
supplied ivory for contrast. Success/verification green, transport colors,
orange, yellow and existing neutral surfaces remain. Dark-mode badges, stamp
fills and thin indicators were reviewed separately to avoid losing contrast.

Compatibility boundaries: package IDs, routes, imports, storage/channel keys,
sender addresses, provider settings and migrations are unchanged. Historical
provider request descriptions remain unchanged because they participate in
Stripe idempotency and account-creation fingerprints; the local guest-payment
presentation says Wassla. Email changes affect content and the default display
name only. No new diagnostic logging was needed. No deployment, push, merge,
external activation or APK build was performed.

Validation: static site/edge checks and eight globe tests pass; Flutter analysis
passes. The 162-test backend notification/admin/payment-presentation suite,
104 compatibility/admin/payment tests and 24 email presentation tests pass.
A full PostgreSQL run exercised 2,405 tests (34 skipped): its initial failures
were traced to the workspace's enabled-email setting plus rebrand assertions;
the failed cases were rerun successfully with CI's `EMAIL_ENABLED=false`
default after fixing the assertions and admin title override. No migrations
are generated and Ruff is clean. The final serial Flutter suite passes all
**1,080 tests**. The 124 screenshots and detailed local verification are
recorded in `build/rebrand/verification.md`.

Visual verification uses real Flutter widgets with synthetic account data and
Chromium-rendered pages, covering EN/FR/AR, phone/desktop and light/dark modes.
The public landing site and email retain their existing light presentation
under dark system preferences. Native image dimensions, opacity, proportional
scaling and resource XML were checked; native OS rendering requires a device
or simulator, which was not available. Screenshots and the local gallery are
in `build/rebrand/`; they are review artifacts, not release assets.


## K7 — Realtime, High-Scale Tuning & Final Certification (merged and released, 2026-09-23)

Merged with K5 and K6 in is-bo/shiptripis#20 as `a08a87a`; released to TEST as
`v1.0.0-rc.50+a08a87a`. Realtime: keep
WebSocket (no SSE); a slow client no longer loses events silently, and three
arrival events now reach live sockets. No replicas, partitioning, `pg_trgm`,
search engine, CQRS or sharding, each with a written trigger. Find Travelers
108 → 7 queries, admin evidence checks 26.0 → 3.7 s against a hung store,
Offers list 47,941 → 11,869 bytes. Launch capacity ~125–190 active users today,
~250–375 with `WEB_CONCURRENCY=4`. Redis cutover stays pre-launch (owner).
See [the K7 record](PHASE_K7_FINAL_PERFORMANCE_CERTIFICATION.md) and
[the K-Series Master Report](K_SERIES_MASTER_REPORT.md).

K5–K7 merged as `a08a87a` (merge commit of #20, head `84fb8d5`; draft #19
closed as superseded). CI's first run failed only at the Flutter format check;
after the fix all six jobs are green. Locally on the final tree: Flutter 1074
passed with analyze clean; Django PostgreSQL 2369 passed, 34 skipped, 0 failed;
Go vet clean and all 14 packages pass; Ruff clean, no migrations. Released to
Railway TEST as `v1.0.0-rc.50+a08a87a` (deployment
`25861ac4-91cb-48c7-92eb-bbd2f7a71a20`) from a byte-verified clean archive.
`/healthz` and `/readyz` both report that release, with database, migrations
and rate-limit cache ok. Unauthenticated smoke: seven API paths answer 401 and
the landing page 200. Drill: a rolling redeploy with full worker restart
(`2452e4fa-a5b9-4a79-899c-0a7804706d2b`, now active) kept `/readyz` at 200 for
all 122 one-second checks, and the old container stopped every service cleanly
within the 30 s drain. Redis restart was not drilled (owner-deferred cutover);
provider slowdown and email/FCM outage are covered by tests only. LIVE was not
touched. The K5 and K6 branches are deleted locally and on `origin`.

## K7 D — Three measured performance defects (2026-09-23)

Stacked on K7 C `41fc5fb`. Local measurements, not Railway.

* **Admin evidence storage checks.** The KYC-image HEADs on KYC detail, the
  payout identity check and the payout-method review now make one attempt
  (2 s connect, 3 s read, no retry) and run side by side. Three slots against
  a hung store: 26.0 s before, 3.7 s after; with nothing listening: 13.6 s
  before, 2.0 s after. The check, the "temporarily unavailable, try again"
  message, the audited evidence route and every permission are unchanged.
  The K6 note "4 s × 2 attempts" is superseded.
* **Dispute JSON list.** The served `GET /api/admin/disputes` (admin panel
  view) already paged, but ordered by `-opened_at` alone, so same-instant
  disputes could be skipped between pages; it now breaks ties on id. The
  disputes-app view on the same path, shadowed by URL order, still sliced
  `[:100]`; it now pages with `paginated_array_response` and keeps its bare
  array of the newest 100.
* **Offers list.** `GET /api/matches` drops `compatibility_snapshot` and each
  nested offer's `terms_snapshot`, which no list consumer reads (the app
  parses them and never uses them). Detail, the offer chain and mutation
  responses are unchanged. A redundant `DISTINCT` (about 65 ms of PostgreSQL
  planning) is gone. Five rows: 47,941 B / 87.6 ms before, 11,869 B /
  28.6 ms after, 3 queries both.

## K6 — Infrastructure, Caching, Workers, Observability & Load (merged and released with K7, 2026-09-23)

On `claude/k6-infrastructure-scaling`, stacked on K5 `b5e1118`. Shared-Redis
cutover is ready (lost-pending-push and lost-group fixes, a boot gate on
unsafe eviction, a read-only stream inspector, runbook); provisioning and the
restart proof are deferred to pre-launch by owner decision. Worker retries are
now bounded, Railway gets a 30 s drain window, Google sign-in and SMTP calls
have timeouts, and a per-request log line replaces Gunicorn's access log.
Local load, final numbers from a traffic mix built from the app's screens:
100 active users at p95 100 ms and 250 at p95 240 ms on today's 2x2 shape
(about 20 ms web CPU per request); safe envelope ~125–190 active users,
~250–375 with `WEB_CONCURRENCY=4`; the test box's knee is ~130 RPS (500 users). One service, no PgBouncer and no caching
needed yet. Merged in #20 (`a08a87a`) and released as `v1.0.0-rc.50+a08a87a`. See
[the K6 record](PHASE_K6_INFRASTRUCTURE_SCALING.md).

## K5 — Mobile Performance (merged and released with K7, 2026-09-23)

Merged in #20 (`a08a87a`) and released as `v1.0.0-rc.50+a08a87a`. Built on
`claude/k5-mobile-performance` from `main` `b5e33e4`. Checkpoint 1: the Deal
list row now carries the viewer's pending actions (`attention`), so Home no
longer fetches every Deal's detail (cold start 26 → 6 requests); `/api/deals`
gains `scope=current|history` and the app reads current Deals in full and history
lazily, fixing Deals beyond the first 20 being unreachable; own requests,
journeys and matches read beyond 100 rows (bounded); push-state changes no longer
rebuild the app root; a presentation-only account snapshot lets a signed-in user
open the app without waiting for `/api/me`. Later packages: Firebase starts
after the first frame; abandoned reads are cancelled and simultaneous `/api/me`
reads shared; growing lists render lazily and photos decode at display size;
returning from the notification shade no longer redials sockets, a dead socket
is detected by ping, and checkout polling runs one bounded loop. Flutter 1069
passed; Django matching/deals/ratings/handover/notifications 282 passed after the
one full-suite failure (Deal-list query budget) was fixed. Not yet merged or
released. Details,
decisions and remaining packages:
[the K5 record](PHASE_K5_MOBILE_PERFORMANCE.md).

Package B (request lifetime): reads are cancelled when their provider is
disposed or superseded, never writes; concurrent `/api/me` reads share one
request; the bell and inbox counts share one read; finished Deal history
survives a one-minute filter round trip; a profile refresh no longer rebuilds
Deal rows; sign-out no longer throws in debug, and a new sign-in no longer
inherits the previous account's in-memory role.

Review fixes: `scope=current` now keeps exactly the Deals the inbox would still
ask to rate (including partial refunds after delivery, and legacy rows by their
frozen policy); sign-out and launch-confirmation session races closed; paged
reads drop a row repeated across pages.

## K4 — General Backend & API Performance Remediation (2026-09-21)

Implemented on `codex/k4-backend-api-performance` from exact `main`
`9dac1d37b0d79f603bba54eec65c3c8a53b05738`; independent Gemini verification,
CI, merge, and deployment are pending. PostgreSQL measurement confirmed the chat
inbox Deal N+1 and reduced five funded threads from 14.77 ms/11 queries to
7.72 ms/1 query. Journey lists now omit detail-only route/proof data, reducing the
representative payload from 15,532 to 10,991 bytes, while Journey detail lost one
hidden lifecycle query.

Active hard-sliced collections gained backward-compatible pagination, payout
history now has one envelope contract, route-provider work is request-memoized,
FCM fanout uses one Redis pipeline, and the delivered-event sweeper is bounded.
Public country/airport catalogues have ETag/conditional caching. Live Railway TEST
evidence rejected the stale compression finding: `/api/airports` is already gzip
encoded exactly once at the platform edge (13,683 identity bytes versus 3,611
transferred), so no duplicate Django/Caddy layer was added. Matching/locality,
Request, Deal, unread badge, language fanout, reservation `SKIP LOCKED`, and index
suggestions were retained or rejected where measurement did not support change.

Short Codex gates passed 96 targeted PostgreSQL tests plus changed-file Ruff and
diff checks. No domain behavior, permission, throttle, financial rule, schema,
migration, index, Go, Flutter, or required-Redis architecture changed. See
[the K4 implementation record](PHASE_K4_BACKEND_API_PERFORMANCE.md).

Gemini independently returned **GREEN** on exact implementation SHA
`e0721bf9ba7a44e6ac63d51602d33a0f6aab2a79`, reproducing the 11-to-1 chat
query reduction, Journey payload/query improvements, matching parity, and edge
compression finding. It reported focused backend, Go, Ruff, migration,
production, static-web, and native Caddy gates green. A few descriptive labels
in the supplied report were corrected in the K4 record without changing its
substantive GREEN verdict.

Claude then took the phase over from the repository's actual state, preserving
Codex's commit and uncommitted record edits rather than restarting, re-derived
the risky claims from the code, and ran the gates directly. Two defects in the
inherited work were fixed: the bounded outbox sweeper could permanently starve
newer events once enough unrecoverable rows accumulated, so it gained a
validated trailing window; and the newly paginated Journey and Request lists had
no primary-key tie-break, so rows could swap between pages. Codex's payout
envelope change had also left `apps/finance/tests/test_api_contracts.py`
asserting the old bare array; those assertions now read the envelope with the
same authorization meaning.

Full local verification: 2,298 Django PostgreSQL tests passed with 4 failures —
the two payout-shape ones fixed here, and two boost-seed failures that reproduce
identically at pre-K4 `9dac1d37b0d79f603bba54eec65c3c8a53b05738` and were then
traced to this workstation's gitignored `config/settings/test_pg.py`, which
fabricates a business-settings revision labelled as the J2 one while carrying no
boost economics. CI cannot reproduce them and ran green on the K4 pull request. Flutter ran 974 tests green with
format and analyze; Go build, vet and tests are clean; Ruff, migration check,
production `check --deploy` and the static-web check all pass.

K4 merged as `89de1ece5077cafe48131e731f7ab1ab8b796246` with all six required CI
jobs green, and is released to Railway TEST as `v1.0.0-rc.49+89de1ec`
(deployment `c05b4a53-f994-4e3a-8a74-09a09e6f002a`). `/healthz` and `/readyz`
both report that release, with database, migrations and rate-limit cache ok.
Unauthenticated smoke probes confirmed the reference catalogues now revalidate
to 304 and every authenticated K4 surface still answers 401. The merged branch
was deleted locally and on `origin`; no APK was built, in line with the batched
release practice.

## K3 — Finance & Admin Performance Remediation (2026-09-21)

Implemented on `codex/k3-finance-admin-performance` from exact `main`
`e462dc5469955e255378208616b6109987112b4b`; independently verified, merged,
and released to Railway TEST. Finance
operational pages now use narrow request-scoped projections while comprehensive
reconciliation remains intact on its explicit surface. Local PostgreSQL medians improved from
3,861 ms/88 queries to 605 ms/27 for Finance Overview, 5,910 ms/101 to
648 ms/22 for Payouts Hub, and 5,742 ms/101 to 640 ms/22 for Manual DZD.
Payout-review detail fell from 842 ms/780 queries to 43 ms/24. The People
multi-relation Cartesian aggregate was replaced with page-bounded correlated
counts; manual detail, Admin Overview, and disputes shed confirmed query waste.

No financial/domain rule, permission, cache, schema, migration, index,
provider mode, Go, Flutter, or infrastructure change was made. PostgreSQL plan
evidence did not justify any candidate index on the measured data. The final
short Codex gate passed 12 targeted cases; full PostgreSQL, broad regression,
scale, CI, and deployment checks are explicitly handed to Gemini/CI. See
[the K3 record](PHASE_K3_FINANCE_ADMIN_PERFORMANCE.md).

Gemini's first independent pass on exact `a56e455` confirmed financial parity,
authorization, transaction consistency, all query ceilings, the major latency
reductions, and the no-index conclusion, but returned RED because three H5.2
tests still expected the removed implicit Overview reconciliation. The
test-only follow-up aligns those assertions and its operational-snapshot mock
with K3; the full H5.2 file plus K3 suite now passes 17 tests locally. Gemini
re-verification returned GREEN on exact SHA
`fe1e5bffcf09b52a2bf6bfba7bf949114bc8a1bb`: the three previous failures are
resolved, Ruff and both focused suites pass, and application behavior remains
unchanged.

[PR #14 CI](https://github.com/is-bo/shiptripis/actions/runs/35627721395)
passed all six jobs on final branch head `a460dd5`: Django PostgreSQL reported
2,293 passed and 34 skipped, Flutter reported 974 passed, and Go unit/race,
real-Redis integration, Ruff, migrations, schema drift, production/static, and
native Caddy checks passed. PR #14 merged to `main` at
`80100463edfbf1d03a0f3add32bce433069954bc`.

The clean exact reviewed application tree at `fe1e5bf` is deployed to Railway
TEST as `v1.0.0-rc.48+fe1e5bf`, deployment
`bfa3336f-e0ce-42d2-90b9-a8f2fb42fbc1` (**SUCCESS**). `/healthz` and
`/readyz` returned 200 with database, migrations, and rate-limit cache ready;
there were no post-deploy 5xx responses. Read-only authenticated TEST medians
were 420 ms/23 queries for Finance Overview, 785 ms/29 for Payouts Hub,
577 ms/17 for Manual DZD, 22 ms/4 for Payout Reviews, 24 ms/3 for People,
36 ms/13 for Person detail, 22 ms/13 for Admin Overview, and 9 ms/2 for
Disputes. Permission checks passed, all K3 query ceilings remained satisfied,
and no financial/provider mutation was performed. Stripe and Chargily remain
TEST, mock payments and DZD execution remain off. The merged application
branch was deleted locally and remotely.

## K2 — Admin UX Foundation & Workflow Continuity (2026-09-21)

Implemented on `codex/k2-admin-ux` from exact `main`
`5f562a96c8176a5d3aa15ecf73234201520fae73`. Server-rendered Admin
redirects now use named routes, stable fragments, and per-queue query
allowlists. Manual DZD payout, dispute, KYC, Flight Proof, Settings, and Staff
retain relevant section and safe operator context. Shared query-preserving
pagination, Finance Scope Apply styling, scoped buttons/forms/file inputs,
long-page navigation, Person subnav overflow, and a friendly 403 are in place.
Sensitive payout reveal deliberately remains request-scoped POST rendering.

Targeted K2 tests passed (14); Gemini independently returned GREEN on exact
application SHA `c47eac7`. A test-only follow-up `87a4c53` fixed two initial
CI compatibility checks; fresh PR #12 CI passed all six jobs, including 2,287
Django tests (34 skipped), Ruff, schema drift, and production/static checks.
PR #12 merged at `bf8dd8b`. The exact reviewed application tree is deployed
to Railway TEST as `v1.0.0-rc.47+c47eac7`, deployment
`5b0f10e6-2661-45af-8c92-ac930a8b6e10` **SUCCESS**. Health/readiness and
read-only authenticated Admin/Finance/Manual DZD/Disputes/KYC/Flight Proof/
People/Payments/Staff/Settings smoke checks passed. No financial action was
executed. Post-merge branch cleanup is recorded separately. No financial/domain
rules, permissions, migrations, provider modes, or Railway architecture changed. See
[the K2 record](PHASE_K2_ADMIN_UX.md).

## K1 — Reliability & Performance Safety Foundation (2026-09-20)

Implemented on `codex/k1-reliability-foundation` from
`8bcf1ada37614342a1bf3feec007fcea45954d29`. K1 prepares a production-style
shared persistent Redis contract
while retaining explicitly enabled embedded Redis for local use, makes Redis
failure visible but degradable at Django readiness, aligns route-specific Caddy
KYC allowance with the 25 MiB service cap, adds thread-local bounded provider
connection reuse and explicit 3.05-second connect/15-second read timeouts with
no automatic mutation retry, changes Gunicorn from 2 sync slots to 2 workers ×
2 threads, removes KYC's readiness-only PostgreSQL pool, and reduces the
per-container connection model from 13/43 minimum/peak to 11/22 (44 rolling).

Slow-request logs now use safe route templates and allow-listed structured
fields; optional query count/time capture is off by default. Stripe/Chargily
timings contain provider, operation, duration, and outcome only. Targeted
Codex gates passed: 73 health/performance/provider tests, 57 Stripe Connect
adapter tests, 46 deployment-safety tests, changed KYC Go tests, Ruff, Python
compile, static edge checks, and diff checks. No migration or financial
economics change occurred.

Gemini returned GREEN for exact SHA `0de9533`. PR CI then exposed a backward-
compatibility issue in six tests that directly called provider `_request`
without an operation label. The narrow `2be5df3` fix restored the safe default;
124 affected tests passed locally and fresh CI passed all six jobs, including
2,273 Django tests (34 skipped), Go race/real-Redis integration, Flutter,
schema drift, and native Caddy validation. PR #10 merged at `fdf62e9`.

Exact runtime SHA `2be5df3` is deployed to Railway TEST as
`v1.0.0-rc.46+2be5df3` (deployment `04a4d51f-4e01-4993-8928-5458284ac484`,
SUCCESS). Health/readiness, service ports, caches, route cache, DRF throttling,
FCM consumer/heartbeat, chat/notification routing, provider timings, memory,
connections, and Admin timing baselines passed. Stripe and Chargily remain
TEST; mocks and DZD payout execution are off; no money mutation or LIVE change
occurred.

Persistent Redis remains an explicit open exception. Railway rejected the
post-GREEN Redis create because the Free plan resource limit is reached, and
the owner deferred provisioning. TEST uses `SHIPTRIP_EMBEDDED_REDIS=true` with
RDB/AOF disabled; durable FCM/queue risk is therefore **not resolved**. The K1
record contains the exact later persistent-volume/AOF cutover and verification
steps. See [the K1 record](PHASE_K1_RELIABILITY_FOUNDATION.md).

## Post-funding DZD payout setup reconciliation (2026-09-20)

Implemented a narrow, audited transition from a funded manual-DZD placeholder
instruction to the Traveler's later submitted and approved first usable DZD
profile. Funding economics and the original instruction snapshot remain
immutable. Profile approval on console or API rechecks qualifying payouts;
replays are idempotent. An auditable dry-run/execute command supports existing
TEST data after independent verification and deployment. The manual payout
presenter and gate now recognize cancellation-compensation and dispute
settlement awards without successful-delivery prerequisites while retaining
award, source-funding, hold, evidence and DZD execution checks. Payout #1's
legacy quarantine remains outside this path. At implementation, no TEST data
repair, merge, deployment or live financial activation had occurred. See the
[reconciliation record](PAYOUT_POST_FUNDING_SETUP_RECONCILIATION.md).

Gemini's PostgreSQL verification of the initial finance SHA `05251e5` returned
RED: the reconciliation method lock included nullable joined rows. A follow-up
at `3bc2a98e69d18f9a321e566ca21203765fdf82c7` scopes `FOR NO KEY UPDATE`
to the method row. Gemini's PostgreSQL 16 re-verification returned GREEN: all
10 scoped tests passed, including the row-lock race and dry-run/execute test;
the full Django suite passed 2,164 tests with 34 skips and no failures. Ruff,
migrations, schema drift, deployment safety, Go unit, and static web gates
passed. [PR #9 CI](https://github.com/is-bo/shiptripis/actions/runs/35521405759)
passed all six jobs; PR #9 merged at `05c9b3fe91595c33cc4838094f70660e869ac5e8`.
Exact reviewed SHA `3bc2a98` was deployed to TEST Railway as
`v1.0.0-rc.45+3bc2a98` (deployment `16b65066-aea6-412e-b93a-3d3a677371fd`,
SUCCESS). `/healthz` and `/readyz` returned 200 with database, migrations and
rate-limit cache ready. TEST dry run found one safe candidate, Payout #8;
targeted execution reconciled one and skipped zero. Its active instruction
moved from version 14 to approved version 48/profile revision 4, with one
amendment and one Admin audit record. It is `eligible`, its setup block is
cleared, and Admin now presents the masked destination and crossed cheque.
The original funding snapshot and economics are unchanged; Payout #1 remains
quarantined. A post-repair dry run found zero candidates. Stripe and Chargily
remain in TEST, DZD execution remains disabled, and no payout was initiated.

## Public landing hero — dimensional Mediterranean globe (2026-09-20)

Implemented the hero on `/`, `/en/`, `/fr/`, and `/ar/` using native WebGL
perspective sphere rendering, locally bundled Natural Earth geography, and a
separate ambient journey canvas. Algeria is emphasized in emerald; Morocco
and Tunisia remain map context only. Controlled plane/car routes randomize
selection, direction, progress, duration and respawn timing, with duplicate
and immediate-repeat guards. Existing header, brand, fonts, buttons, section
anchors and downstream content remain. No runtime dependency or build step.

Reduced motion, pause/resume, offscreen suspension, WebGL fallback, DOM-removal
cleanup and BFCache restoration are implemented. Rendered at 1440×900,
1024×768, 390×844, 320×640 and 844×390, with FR and Arabic RTL checks.
Independent visual review returned **ship**. Eight scoped Node tests, 40
existing deployment/public-routing tests, 54 animated and 51 reduced-motion
browser assertions, static/module/CSP checks, changed-file Ruff, JavaScript
syntax and diff checks pass. No backend runtime, financial configuration,
migration, LIVE activation or deployment changed. Existing J9.4 documentation
edits are preserved. See [implementation record](LANDING_HERO_IMPLEMENTATION.md).

The landing commit `91753678577381daa58748cab0703583910d9e45` was merged
separately through PR #8 at `5b7e3f0b5dd38c71c524165af81d390614238e2b`.
The same TEST Railway release above now serves the approved hero on `/`, `/en/`,
`/fr/`, and `/ar/`; each route and `/assets/hero-globe.mjs` returned HTTP 200.
The landing implementation was not modified during the finance repair.

## J9.4 — Final Post-J9 Release Candidate Verification & TEST APK Build (2026-09-20)

Phase J9.4 consolidation, cross-system regression verification, and packaging completed on clean `main` HEAD `5bf55f1e665e69551ec428570bcb05975ae987f4` (runtime source identical to deployed `61d4419eedb11b864f0efadb14c89978fab38067`). All J9 findings across J9.1, J9.2, and J9.3 remain verified and resolved: 0 CRITICAL, 0 MAJOR, 0 MINOR remaining.
All quality gates verified: full Flutter suite passed (974/974), analyzer reported 0 issues, dart format reported 188 files unchanged, EN/FR/AR localization catalogues 100% complete (`mobile/l10n_untranslated.json` is `{}`). Full Django PostgreSQL suite passed in CI (2,245 passed, 34 skipped, 0 failed), J9 targeted tests (15/15 passed), deployment safety (40/40 passed), Ruff clean, schema drift clean (0 drift), production deployment checks clean. Go unit, race, and real-Redis integration tests passed. Static web and Caddy checks passed. Deployed Railway TEST backend (`v1.0.0-rc.44+61d4419`) verified: `/healthz` 200 OK, `/readyz` 200 OK, `/terms` 200 OK, `/privacy` 200 OK. Financial safety reconfirmed: Stripe TEST, Chargily TEST, `PAYOUT_DZD_EXECUTION_ENABLED=false`, 0 real-money operations.
Official J9.4 TEST Release Candidate APK compiled and staged via GitHub Actions workflow run 35511147551: `shiptrip-v1.0.0-j94-test-5bf55f1-profile-arm64.apk` (36,785,781 bytes, SHA-256 `af844feb64f2c93bc315a9d49aa21f1434d08ee2d008b27d7d76a778c04aadbe`, artifact ID 10605397360). Supersedes the J8.3 APK. Testing rule: uninstall previous APKs before installing J9.4; matching verification requires a NEW Journey with explicit valid arrival times. Release candidate accepted; safe to proceed to controlled LIVE operational checklist.
See [J9.4 record](PHASE_J94_FINAL_RELEASE_CANDIDATE.md).

## J9.3 — Final Remaining Defect Remediation (2026-09-20)

Initial implementation SHA `e0e9b5ff062dcb93a9ca9e6821163d935826d2af` was staged
on `codex/j93-final-defects` from
`35b3d4fbafb07a9e55489e5ca39622cb369a20a8`. Independent Gemini
verification returned GREEN. `J9-BE-01` is classified MAJOR and addressed with
strict future first-departure checks on Journey route writes and publication.
The remaining known Admin and mobile J9 findings (`DEF-ADM-02`, `DEF-ADM-03`,
`DEF-MOB-13`, `DEF-MOB-04`, `DEF-MOB-10`, `DEF-MOB-11`, `DEF-MOB-12`) have
implementation fixes. Finance PostgreSQL snapshot guarantees are unchanged;
unsupported environments receive a controlled unavailable result. Journey
leg capacity is bounded at the inherited 0.01–200.00 kg server limit and
mirrored by mobile. Deal privacy and EN/FR/AR validation/error copy are covered.

Codex ran only targeted checks: 14 new and 22 existing Journey/Admin Django
tests, 31 matching tests, 1 J9.1 banned-admin regression, 18 new and 59
existing Flutter tests, changed-file
Ruff/analyzer, localization generation, changed-screen design detection and
schema drift (none). Gemini reported full Flutter 974 passed, Admin/Finance 100
passed, Journey/matching 133 passed and 10 skipped, six adversarial probes,
Ruff, analyzer, formatter, localization, deploy checks and schema drift green.
Its broader SQLite Django discovery had one PostgreSQL-only assertion failure;
that test passed on PostgreSQL. [PR #7 CI](https://github.com/is-bo/shiptripis/actions/runs/35477127627)
then passed five jobs but exposed one PostgreSQL Django payout-review queue
query-budget regression (16 queries, limit 14; 2,244 other tests passed, 34
skipped). The enabled route had duplicated the fresh capability check; the
follow-up fix retains the existing enabled-route authorization and checks
capability separately only for the disabled-feature 503 path. Focused SQLite
query-budget and J9.3 Admin tests now pass 8/8, and the J9.1 banned-admin
regression passes 1/1; changed-file Ruff passes. Local
PostgreSQL test authentication was unavailable locally. Follow-up independent
Gemini verification returned GREEN on clean SHA
`24fefb3a66f1520a03877c5e7c95c933765c59f9`: the queue cost is 13 queries
for one and ten submissions on PostgreSQL (limit 14), J9.3 Admin/banned tests
pass 8/8, Admin/Finance 587/587, full PostgreSQL Django 1,656 passed with 34
skipped, and full Flutter 974/974. Analyzer, formatter, localization, Ruff,
deployment safety, schema drift and deploy/static checks passed. All eight
J9.3 defects and J9.1/J9.2 regressions were reconfirmed closed, with 0
CRITICAL, 0 MAJOR and 0 MINOR findings.

[PR #7 CI run 35480881618](https://github.com/is-bo/shiptripis/actions/runs/35480881618)
passed all six jobs on final branch head `8222eb4629e4007e266cf3ab9c92b9074e7923bc`:
PostgreSQL Django 2,245 passed with 34 skipped; Flutter 974 passed; Go
unit/race and real-Redis integration, schema drift, analyzer, formatter and
production/static checks were green. PR #7 merged as
`61d4419eedb11b864f0efadb14c89978fab38067`.

Exact merge SHA `61d4419eedb11b864f0efadb14c89978fab38067` was deployed
from a byte-verified archive to Railway TEST as deployment
`62c02882-d625-4c80-a8e0-d15517a32623`, release
`v1.0.0-rc.44+61d4419`: **SUCCESS**. `/healthz` and `/readyz` returned 200;
database, migrations and rate-limit cache reported `ok`.
`PAYMENTS_ENVIRONMENT=test`, Stripe and Chargily TEST credentials,
`PAYMENTS_ALLOW_MOCK_PROVIDER=false` and `PAYOUT_DZD_EXECUTION_ENABLED=false`
were verified after deployment. No provider or real-money operation occurred.
No APK was built. All known J9 remediation is complete; the next step is final
post-J9 release-candidate verification/build.
See [J9.3 record](PHASE_J93_FINAL_DEFECTS.md).

## J9.1 — Critical Security, Privacy and State Isolation (2026-09-19)

J9.1 fixes only `DEF-ADM-01`, `DEF-MOB-07`, and `DEF-MOB-08` on
`codex/j91-critical-isolation` from `c78d9eab1e978da27d374b63ccd8f997be10afba`.
Banned staff are denied by the shared Admin capability boundary, staff-only
console routes, and Django's model Admin site. Received ratings, payout details,
and signed parcel photo URLs are scoped to account and authentication generation;
Find Travelers discards pagination from a superseded query. Focused Codex tests:
4 Admin, 3 ratings isolation, 4 race, and 27 existing Find Travelers/profile
passes. Gemini verified the follow-up implementation commit
`07d62437bc3fc4e2bd6cc2d95d2552d8d3c6e0ce` GREEN: full Flutter 941 passed,
ratings/discovery 7 passed, related mobile 76 passed, Admin/deployment 53 passed,
and banned Admin passed on SQLite and PostgreSQL. Analyzer, formatter,
localization, Ruff, schema drift, static web, and deploy checks passed. The J9
adversarial Admin suite had 13 passes and 2 failures from open `DEF-ADM-02`;
Gemini did not run full Django. [PR #5 CI](https://github.com/is-bo/shiptripis/actions/runs/35457906053)
passed all 6 jobs, including full Django (2,231 passed, 34 skipped). PR #5
merged at `c63f9aa455fde16650b82e2e741a8e7160867ff9`, which deployed to
Railway TEST as `2c5bf9e8-9a80-4144-99a9-b33da68bc8e2` with SUCCESS status;
`/healthz` and `/readyz` returned HTTP 200. Payments remained TEST and DZD
execution false. No migration, APK, LIVE activation, or real-money operation. The J8.3
APK remains not launch-ready, and J9 MAJOR/MINOR findings remain open. See
[J9.1 record](PHASE_J91_CRITICAL_ISOLATION.md).

Gemini's independent pass of the first J9.1 commit was RED: all three critical
reproduction attempts passed, while three payout-detail widget tests, a Dart
formatter gate, and the Admin test's clean-checkout static-file dependency
required correction. The follow-up updates the authenticated payout test
fixtures, adds the standard staticfiles test override, and formats the
discovery source. The J8.1 test file's canonical Git content passed the local
targeted formatter check without a content change. Focused Codex reruns pass;
a second broad Gemini report returned GREEN for the three J9.1 defects.
The two J9 Admin adversarial failures tied to disabled payout profiles remain
the separate, open `DEF-ADM-02` finding.

## J8.4 — Public Legal Route Edge Fix (2026-09-19)

**J8.4 — narrow edge routing remediation making canonical legal URLs (`/terms`, `/privacy`) resolve cleanly with HTTP 200 on public TEST gateway without APK rebuild.**
- Root cause: Edge Caddy configuration matched `@public path` for `.html` files only; extensionless clean URLs fell through to Django and 404'd.
- Fix: Added clean URLs (`/terms`, `/terms/`, `/privacy`, `/privacy/`, `/prohibited-items`, `/support`) to `@public path` in `backend/railway/Caddyfile` and `backend/gateway/Caddyfile` and added internal `rewrite` directives to `.html` inside `handle @public`.
- Backward compatibility: `.html` routes continue serving HTTP 200 directly; Django/API/WebSocket routes completely unaffected.
- Automated tests: `tools/check_static_web.py` verified; `test_deployment_safety.py` added `PublicEdgeRoutingTests` (40 passed); Django deploy check clean; schema drift 0.
- Mobile compatibility: Mobile source code untouched (0 mobile changes); existing J8.3 APK `shiptrip-v1.0.0-j83-test-07f777e-profile-arm64.apk` fully functional against deployed edge.
- Deployed to Railway TEST origin `https://shiptrip-production-f7f7.up.railway.app` and verified live: `/terms` (200 OK), `/privacy` (200 OK), `/terms.html` (200 OK), `/privacy.html` (200 OK), `/healthz` (200 OK), `/readyz` (200 OK).
- Full deliverable: [docs/PHASE_J84_LEGAL_ROUTE_EDGE_FIX.md](PHASE_J84_LEGAL_ROUTE_EDGE_FIX.md).

## J8.3 — Final Pre-LIVE Release Candidate Sign-Off & TEST APK Build (2026-09-19)

**J8.3 — consolidated pre-LIVE release candidate sign-off after J8 Certification, J8.1 UI/i18n remediation, and J8.2 SQLite deadline compatibility. Final TEST APK produced.**
- Source SHA verified at `07f777ee3b88df801eb920479edb0699ebc948b4` (main == origin/main, clean working tree).
- Zero source code changes introduced during J8.3.
- J8.1 mobile remediations verified: Arabic route progression (`الجزائر ← باريس`), localized route accessibility semantics (EN: `to`, FR: `vers`, AR: `إلى`), profile legal links (`/terms`, `/privacy`), hidden support contact row, and clean removal of dead deposit field.
- J8.2 SQLite review deadline compatibility confirmed: 3/3 passed on SQLite; PostgreSQL production interval expression unchanged.
- Quality gates: Full Flutter test suite **934 passed, 0 failed**; `flutter analyze --fatal-infos` **0 issues found**; Dart format 100% formatted; `tools/check_static_web.py` passed; `l10n_untranslated.json` is `{}`; backend deployment safety 37 passed; matching 31 passed; finance results 50 passed; boost economics 58 passed; Go microservices passed; schema drift 0 drift.
- GitHub Actions CI push run [35446943356](https://github.com/is-bo/shiptripis/actions/runs/35446943356) green on all 6 jobs.
- Edge verification: `https://shiptrip-production-f7f7.up.railway.app` `/healthz` and `/readyz` healthy (200 OK); `/terms.html` and `/privacy.html` served (200 OK); extensionless `/terms` and `/privacy` 404 logged as MINOR pre-launch edge routing configuration item.
- Official TEST APK built via GitHub Actions run [35450999164](https://github.com/is-bo/shiptripis/actions/runs/35450999164): `shiptrip-v1.0.0-j83-test-07f777e-profile-arm64.apk` (SHA-256: `621394886c2548c20519b260258e92d4353ccb5f2e7c7daee53dd6a1c2cbb5d3`, 36,785,781 bytes).
- Full deliverable: [docs/PHASE_J83_FINAL_PRELIVE_SIGNOFF.md](PHASE_J83_FINAL_PRELIVE_SIGNOFF.md).

## J8.2 — SQLite Review Deadline Compatibility (2026-09-19)

`DEF-ADM-01` implementation passed owner-run Gemini verification.
`with_review_deadline()` retains the Deal's frozen per-row review duration and
the original PostgreSQL expression; its SQLite branch uses JSON integer type
validation and integer microseconds as a Django duration. There is no migration,
product behavior change, provider configuration change, or APK. The new SQLite
regression first reproduced the original operator error, then passed with
focused J1 notification, rating window, and reveal tests (**10 passed**).
Gemini reported **3 SQLite deadline**, **92 SQLite related**, **136 PostgreSQL
related**, and **2,227 full Django PostgreSQL** passes (34 skips, 0 failures).
Backend lint, schema drift, deployment safety, production settings, and static
web gates passed. PR #4 CI runs
[35443360745](https://github.com/is-bo/shiptripis/actions/runs/35443360745)
and [35445042583](https://github.com/is-bo/shiptripis/actions/runs/35445042583)
passed all six jobs; PR #4 merged to `main` at `ee094e9`. Railway TEST
deployment is unnecessary because
the production PostgreSQL expression is unchanged and Gemini verified its
behavior. See [J8.2 compatibility record](PHASE_J82_SQLITE_DEADLINE_COMPATIBILITY.md).

## J8.1 — Pre-Launch UI/i18n Remediation (2026-09-19)

**J8.1 — narrow pre-launch remediation resolving UI, i18n, accessibility semantics, and dead field defects from J8 Certification.**
- `DEF-SND-01` (MAJOR | Resolved): Replaced inverted string concatenation on `HomeScreen` and `DeliveriesScreen` with `RouteSummary`. Arabic RTL route progression now renders Origin on the right, Destination on the left, with left-pointing arrow and proper logical direction.
- `DEF-SND-02` (MINOR | Resolved): Localized `RouteSummary` accessibility semantics for screen readers (EN: "to", FR: "vers", AR: "إلى") with `excludeSemantics: true` on visual row to prevent duplicate reading.
- `DEF-SND-03` (MINOR | Resolved): Profile legal links (Terms of Service `/terms` and Privacy Policy `/privacy`) wired with canonical URL resolution via `AppConfig.webBaseUrl`, external browser launcher, and graceful failure snackbar (`profileLinkOpenFailed` in en/fr/ar). Contact Support hidden awaiting authoritative destination.
- `DEF-SND-05` (MINOR / DEAD CODE | Resolved): Removed unused `_chosenDepositCents` field and argument from `RequestCreateScreen`.
- `DEF-SND-04` (+€15 Boost Preset): Strictly excluded per phase instructions.
- Full deliverable: [docs/PHASE_J81_UI_I18N_REMEDIATION.md](PHASE_J81_UI_I18N_REMEDIATION.md).

**Verification metrics & automated gates:**
- Flutter mobile test suite: **934 tests executed, 934 passing, 0 failing** across all 56 test files.
- Static analyzer: `flutter analyze --fatal-infos` — **0 issues found** (clean).
- Dart formatter: `dart format --output=none --set-exit-if-changed .` — **183 files 100% formatted**.
- Web check: `tools/check_static_web.py` — **Passed** (8 HTML files, 1 CSS stylesheet).
- Localization parity: `mobile/l10n_untranslated.json` — **`{}`** (100% translated).
- Responsive matrix: 320×640, 390×844, 411×869, 1.6× text scale verified with zero overflow.
- Railway deployment: **NO** (mobile only).
- APK build: **NOT BUILT**.

## J8 — Deep Pre-Launch Product Certification (2026-09-19)

**J8 — complete pre-launch certification across all 50 product parts, all screens, routes, dialogs, roles, financial paths, matching, payouts, admin console, public web, responsive matrix, and localization.**
Strict audit-first methodology: zero product code modified during J8; zero real money (Stripe TEST, Chargily TEST, `PAYOUT_DZD_EXECUTION_ENABLED=false`).
Coordinated multi-agent architecture with Lead QA Agent (integration, cross-role, invariants, adjudication) and 3 specialized subagents (Sender QA Agent, Traveler QA Agent, Admin QA Agent).
Full deliverable: [docs/PHASE_J8_DEEP_PRELAUNCH_CERTIFICATION.md](PHASE_J8_DEEP_PRELAUNCH_CERTIFICATION.md).

**Verification metrics & automated gates:**
- Flutter mobile test suite: **906 tests executed, 906 passing, 0 failing** across all 55 test files.
- Static analyzer: `flutter analyze --fatal-infos` — **0 issues found** (clean in 3.8s).
- Dart formatter: `dart format --output=none --set-exit-if-changed .` — **182 files 100% formatted**.
- Web check: `tools/check_static_web.py` — **Passed** (8 HTML files, 1 CSS stylesheet).
- Backend deployment safety: `test_deployment_safety.py` — **37 passed, 0 failed**.
- Route matching reliability: `test_phase_j7b_route_matching.py` — **31 passed, 0 failed**.
- Schema drift: `python manage.py makemigrations --check --dry-run` — **0 changes detected (0 drift)**.
- Production check: `python manage.py check --deploy --fail-level WARNING` — **0 issues identified**.
- Go services suite: `go test ./...` in `backend/services` — **All 12 packages passed**, `go vet` clean.
- Admin console suite: 67 passed (`test_phase8d_console.py`, `test_phase8fg2_console_rows.py`, `test_phase_j64_person_profile.py`).
- Payout review & payment results: 62 passed (`test_phase_j64_payout_review.py`, `test_j7c_guest_link_ux.py`, `test_j7d_payment_results.py`).
- Handover isolation: 16 passed (`test/phase8ff5_handover_test.dart`).
- Canonical place picker: 44 passed across all viewports (320×640, 390×844, 411×869, landscape) and locales (en, fr, ar).

**Core invariants certified:**
- EUR canonical marketplace currency / DZD representation / snapshot server FX.
- 100% Boost to traveler / strictly post-publication (zero Boost pre-publication).
- Delivery code secrecy / 30-min buffer post-pickup / traveler strictly locked out.
- Deal funding guard: traveler payout preference required before funding begins.
- 48h payout protection window / dispute immediately freezes payout.
- Route freeze: journey route locked once offer accepted or deal attached.
- Leg transport modes: Algeria ↔ Europe flight only; road networks isolated.
- Arrival timing validation: leg `arrive_at` required and strictly after `depart_at`.
- Zero Kaba / ProductRequest in live product flows.

**Findings & Defect Register:**
- `DEF-SND-01` (MAJOR | Gemini-safe): Inverted route progression in Arabic RTL string formatting on `HomeScreen` & `DeliveriesScreen`.
- `DEF-SND-02` (MINOR | Gemini-safe): Hardcoded English semantics in `RouteSummary` screen reader label (`route.dart:339`).
- `DEF-SND-03` (MINOR | Gemini-safe): Dead action rows in Profile Support section (`profile_screen.dart:114-119`).
- `DEF-SND-04` (IDEA | Gemini-safe): Missing `+€15` quick preset chip on `BoostScreen`.
- `DEF-SND-05` (IDEA | Gemini-safe): Unused `_chosenDepositCents` field on `_RequestCreateScreenState`.
- `DEF-ADM-01` (MINOR / HARNESS | Codex Recommended): SQLite test harness date arithmetic `DatabaseError: Invalid arguments for operator *` in `ratings/services.py:192`.

**Certification Verdict:** PASS (with identified defects). Safe to begin final defect-fix phases before LIVE: YES. Safe to activate LIVE today: NO (remediate DEF-SND-01/02 and run final production verification first).

## J7E — Combined J7 Acceptance, Regression Sweep & Final TEST APK (2026-09-19)

**J7E — full J7 acceptance consolidated, cross-phase verification (J7A–J7D) complete,
universal Arabic currency isolation implemented, localized route accessibility
introduced, and final TEST profile ARM64 APK built.** Branch `gemini/j7e-combined-acceptance`,
from `f27c111`. Mobile presentation and test suite updates; no backend changes, no
migrations, no schema changes, zero real money. **APK BUILT:** Profile ARM64 test
build for owner testing against `https://shiptrip-production-f7f7.up.railway.app`.
[Consolidated acceptance, Arabic formatting, route accessibility, and verification matrix](PHASE_J7E_COMBINED_ACCEPTANCE.md).

**Mobile presentation fixes.** `Money.format` (`core/money/money.dart`) universally
strips Right-to-Left marks (`\u200f`) and wraps Arabic figures in Left-to-Right
Isolates (`\u2066` … `\u2069`), ensuring numbers precede symbols (`35,00 €` / `40.500 DA`)
naturally in all contexts (buttons, sentences, headers, breakdowns). `paymentResultFigure`
in `features/common/payment_result.dart` forwards cleanly to `amount.format(locale)`.
Route accessibility was localized (`design/components/route.dart` via `routeSemanticLabel`
and `InlineRoute`) to announce natural language connectors (EN: "to", FR: "vers",
AR: "إلى") while preserving visual origin → destination travel progression across
LTR and RTL viewports.

**Integration & verification.** New comprehensive test suite
`test/phase_j7e_combined_acceptance_test.dart` verifies J7A pricing steps (€0.50) &
boost exclusion, J7B route ordering & arrival time compatibility, J7C guest payer
token seeds & checkout lockout, J7D payment result layout & *Paid in full* stamp,
and multi-viewport responsiveness (320×640, 390×844, 411×869, landscape 844×390,
and 1.6× dynamic text scaling). `GuestPayScreen` audited and confirmed as an
unreachable legacy route without synthetic navigation.

**Owner testing rules.**
1. Test device must uninstall any previous ShipTrip APK before installing this build.
2. Target backend: `https://shiptrip-production-f7f7.up.railway.app` (Stripe/Chargily TEST,
`PAYOUT_DZD_EXECUTION_ENABLED=false`).
3. To test matching, create a NEW Journey with explicit arrival times (legacy journeys
without arrival times remain cleanly incompatible).

## J7D — Payment success, return and completion UX (2026-09-19)

**J7D — every payment result is one ShipTrip system with purpose-specific
words, and the provider return page now tells the payer what the server knows.**
Branch `claude/j7d-payment-success-ux`, from `667ddcb`. Backend, public web and
mobile; no migration, no schema change, no payment accounting touched. **APK:
NOT BUILT** — deferred to the combined J7 acceptance build. [Inventory, system,
states, navigation, tests and visual QA](PHASE_J7D_PAYMENT_SUCCESS_UX.md).

**Mobile.** `PaymentSuccessView` is gone; `features/common/payment_result.dart`
draws every result: wax-seal mark (no tick while checking), purpose eyebrow, one
Fraunces heading, the payment just made as the hero, the request's own route,
and a receipt-style ledger with a *Paid in full* stamp instead of "Remaining
€0.00". Deposit → *Your request is now published* + **View request**; full
obligation at posting → *Paid in full* without promising nothing can ever be due
again; Deal → *Payment protected*, *Funds are held pending delivery* +
**View delivery**; partial → *Remaining* + *Pay remaining €Y*; guest-paid →
"Someone else paid €X for this payment."; reopened → *This payment is already
complete*. The checkout hands the whole page to *Checking your payment* /
*still confirming* / *didn't go through* / *cancelled* results, and its backup
re-reads went from 40 fixed to 9 backing-off, then stop. CTAs pop back to the
request/delivery underneath or replace the payment screen — Back never reaches a
payable form. Three bugs found by the new tests were fixed: a lost in-flight
checkout when the summary hid, a stale order after *Back to payment* (double-pay
path), and a same-frame double tap opening two checkouts. Arabic figures render
"30,00 €" (hero LTR; LTR isolate inside sentences; measured in a test).

**Backend / web.** `settlement` gains `last_payment_eur_cents` and
`last_paid_by`; the posting-deposit endpoint serves `settlement` too.
`/pay/<ref>/return` is now a view on the J7C shell (`_shell.html`) that reads the
order: *Payment complete* (guest: "You can close this page."; app payer: back
to the app), *already completed*, *We're confirming your payment* with a bounded
re-check then *Still confirming*, *wasn't completed*, *Payment cancelled*, *no
longer active*. `?result=` never decides the outcome. A receipt is mentioned only
when email is on and a live receipt is queued/dispatched. A reopened guest link
whose payment is done says so instead of "ask for a new link".

**Verification (local).** Backend: 25 new tests in
`apps/finance/tests/test_j7d_payment_results.py`, 8FC/J2/J7C tests updated;
related finance suites 177 passed on SQLite; `ruff`, `manage.py check`,
`makemigrations --check` clean. Mobile: 49 new tests in
`test/phase_j7d_payment_result_test.dart`, J3/J6/8F-F4 updated; full suite
**886 passed**; `flutter analyze --fatal-infos` and `dart format` clean;
`l10n_untranslated.json` empty. Real screens rendered at 390×844 EN (A–H),
FR 1.6×, AR, 320×640, 411×869 and 844×390; public pages inspected at 390/320,
light and dark, EN/FR/AR.

**J7D release.** Branch CI run
[35428829236](https://github.com/is-bo/shiptripis/actions/runs/35428829236)
passed at `ee5ff63b9f1ec3022ba309433b92ec78fe166cd8` with **all six jobs green**,
including **2,224 Django passes / 34 skips**; the full Django suite on local
PostgreSQL matched it exactly (2,224 / 34 / 0 failed). `main` fast-forwarded to
`ee5ff63`, pushed, verified identical to `origin/main`; the branch was deleted
locally and remotely. Deployment `09d09f28-29b1-46b7-8358-b08f9baa58fa`
**SUCCESS**, release `v1.0.0-rc.43+ee5ff63`, uploaded from a
`core.autocrlf=false` archive of the exact SHA (every changed runtime file
hash-identical to the commit). Public `/healthz` and `/readyz` **200**
(`database ok`, `migrations ok`, `rate_limit_cache ok`). On TEST an unknown
`/pay/<uuid>/return` renders the new shell's *This link is no longer active* at
404 in EN and in AR (`dir="rtl"`) with `no-referrer` and the site's fonts; an
unknown guest link reads *Ce lien n’est plus actif* in FR; the deposit endpoint
answers 401 unauthenticated. `RELEASE_ID` was the only variable changed. Stripe
TEST, Chargily TEST, `EMAIL_ENABLED=false`, `PAYOUT_DZD_EXECUTION_ENABLED`
false, no LIVE, no real money. **APK: NOT BUILT** — deferred to the combined J7
acceptance build.

## J7C — Guest payer ("Someone else can pay") UX (2026-09-18)

**J7C — the guest-payer flow redesigned on both sides, and a link-breaking
defect fixed underneath it.** Branch `claude/j7c-guest-payer-ux`, from J7B
`8461ff7`. Backend and mobile; one additive migration
(`finance.0026_guestpaymentlink_token_seed`), schema contract updated; no
payment accounting touched. **APK: not built** — deferred to the combined J7
build. [Email investigation, contract, hierarchy, public page, tests and
rendered QA](PHASE_J7C_GUEST_PAYER_UX.md).

**The email field was the payer's, not the Sender's.** The Sender's sheet never
had one. The field was the guest payer's receipt address on the public page and
the in-app payer screen, shown as required everywhere — but the server requires
it only when `EMAIL_ENABLED` is on, and TEST runs with it off, so in TEST it was
collected and never used. It now appears only when ShipTrip will really send a
receipt (`receipt_email_required` on the guest view, the same rule the checkout
serializer applies), labelled "Email for your receipt" with one line of why, and
is validated server-side on the page. The Sender is never asked for an email;
"send by email" was deliberately not built (ShipTrip-sent payment links to
arbitrary addresses would be a phishing amplifier — the share sheet covers mail).

**Opening the sheet used to break the shared link.** J3 issued a new link on
every open, and issuing revokes the previous one. Links now carry a random seed
and the token is an HMAC of it under the app key, so the server can show the
live link again while a database read alone still cannot produce one.
`GET .../guest-link` reads state (`none/active/expired/revoked/paid/closed`,
`checkout_in_progress`, `can_create`, `can_revoke`) without issuing;
`POST` reuses the live link. **Deliberate rule change:** revoking is refused
mid-checkout (`guest_checkout_in_progress`) — it could not stop the open hosted
session, so allowing it told the Sender something untrue.

**The Sender's sheet** leads with the purpose and the server's amount (Fraunces
hero), one sentence, **Share link** (ink pill) and **Copy link** (confirms in
place), and a sunken live-region status panel with the expiry, the link preview
and ⋯ → Revoke. Paying, expired, revoked, not-showable, paid and closed each
have their own state; nothing stale stays actionable; errors are words. The
entry point stays a quiet tertiary under Pay and no longer disappears when the
Sender selects Chargily for themselves. Related fix: while a guest is mid-
checkout the Sender's section no longer offers "Continue your payment" into the
guest's session. Realtime is the existing `payment.*` event; the fallback poll
runs only while a link is live and stops after 10 minutes.

**The public page** is rebuilt in the app's tokens and faces with a language
switch (reader's browser → link language → English), the amount as the hero,
purpose in words, one Pay button, a clear provider hand-off line and the link's
remaining life in words; a rail outage is no longer shown as a dead link.

**Verification (local, before CI).** Backend: 25 new tests in
`apps/finance/tests/test_j7c_guest_link_ux.py`; guest/J2/6C suites 82 passed on
SQLite; `ruff check` clean, `manage.py check` clean, `makemigrations --check`
no changes; `schema.sql` regenerated from a migrated PostgreSQL (only
`token_seed` differs). Mobile: 82 new tests in
`test/phase_j7c_guest_payer_test.dart`, full suite **837 passed**,
`flutter analyze --fatal-infos` clean, `dart format` clean,
`l10n_untranslated.json` empty. Sheet rendered to PNG in every state at
320/390/411, landscape and 1.6× in EN/FR/AR; public page rendered for 11
states and inspected in a browser at 320/390/160 %, light and dark. Full
Django suite on local PostgreSQL: **2,199 passed, 34 skipped, 0 failed**.

**J7C release.** Branch CI run
[35375639693](https://github.com/is-bo/shiptripis/actions/runs/35375639693)
passed at `311c804691b115cc1f8d1952e056d0017a69c35b` with **all six jobs
green**, including **2,199 Django passes / 34 skips** (identical to local) and
the schema-drift gate. `main` fast-forwarded to `311c804`, pushed, verified
identical to `origin/main`; the branch was deleted locally and remotely.
Deployment `99cc109d-751f-420a-9309-95a6c396bce9` **SUCCESS**, release
`v1.0.0-rc.42+311c804`, uploaded from a `core.autocrlf=false` archive of the
exact SHA (all 13 changed runtime files hash-identical to the commit).
`finance.0026_guestpaymentlink_token_seed` applied; every process started.
Public `/healthz` and `/readyz` **200** (`database ok`, `migrations ok`,
`rate_limit_cache ok`). On TEST: an unknown `/pay/guest/<token>` renders the new
uniform page at **404** in EN, in AR (`dir="rtl"`) via `?lang=ar`, and in FR from
`Accept-Language`, with `no-referrer`; `GET`/`POST .../guest-link` answer **401**
unauthenticated; the page's fonts are served. `RELEASE_ID` was the only variable
changed. Stripe TEST, Chargily TEST, `EMAIL_ENABLED=false`,
`PAYOUT_DZD_EXECUTION_ENABLED` false, no LIVE, no real money. **APK: not built**
— deferred to the combined J7 build.

## J7B — Published request route and matching reliability (2026-09-18)

**J7B — two owner-reported defects, two different root causes, each fixed at the
layer it starts in.** Branch `claude/j7b-route-matching-reliability`, from J7A
`9b2cde1`. Backend and mobile; no schema change, no migration, no financial code
touched. [Reproduction, pipeline trace, compatibility audit and test
matrix](PHASE_J7B_ROUTE_MATCHING_RELIABILITY.md).

**The empty route was a mobile read of the wrong field.** A published request's
route is its two canonical places, and the server serves them at every status
and in every language. The request detail, the Deliveries row and the Home row
drew the route from the sender's *optional* meeting points instead, which most
requests have not had since 8F-B made the map optional — so the card rendered
empty and the rows showed a bare arrow. Journeys had the identical bug and J1.2
fixed it; requests now use the same endpoint naming through
`request_labels.dart`: canonical place first, a legacy row's coarse location as
fallback, "Route not recorded" (EN/FR/AR) when a historical row has neither, and
an airport endpoint as the spec's `Algiers · ALG` — the full airport name was cut
to "Houari Bou…" at 320 pt and lost the code, which the rendered screenshot, not
an assertion, showed. Meeting points, when set, are detail rows inside the route
card.

**The missing match was a Journey write contract that disagreed with matching.**
Reproduced on PostgreSQL through the real endpoints (Journey created and
published over HTTP; request created over HTTP and published by a Stripe-TEST
deposit settling through `reconcile_attempt`): with a leg arrival the pair meets
at every stage; with the arrival left blank — which the traveller app labelled
"Optional" — the Journey is published, `active` and discoverable, and
`evaluate_compatibility` refuses every request ending on it on
`route_time_order_feasible` and `delivery_before_deadline`, because the arrival
is what the deadline is checked against. The evaluator is right and is
unchanged. The write contract now requires `arrive_at` on every leg (create and
edit), publication refuses a pre-rule draft with `journey_leg_arrival_required`
(409), and the route editor marks arrival required and explains why, in EN/FR/AR.
Existing arrival-less active Journeys cannot be repaired without inventing an
arrival; they stay unmatchable until they expire, and the traveller republishes.

**Audited and correct:** canonical locality matching (ALG → Algiers, CDG/ORY →
Paris through `SERVED` mappings only), contained and whole multi-leg coverage,
inclusive timing boundaries, UTC on both write bodies, capacity in `DECIMAL` kg
with active allocations subtracted, request and Journey lifecycle, KYC,
self-match, `awaiting_deposit` and `already_matched`. **Not changed, recorded:**
the ready-window rule (departure must fall inside the sender's window) is policy,
and the draft pricing quote's naive local datetimes are a pricing input.
**Limitation:** the owner's own deployed records could not be read — the TEST
Postgres has no proxy and none was opened — so which case they hit is inferred.

**Verification (local, before CI).** Backend: 31 new tests in
`apps/matching/tests/test_phase_j7b_route_matching.py`, `apps/trips` 95 passed,
`ruff check` clean, `makemigrations --check` no changes; mutation check fails the
arrival tests against the old contract. Find Travelers: 9 queries per HTTP call
and 7 per page at 1, 10 and 40 candidates — flat, J4's figure. Mobile: 26 new
tests in `test/phase_j7b_route_matching_test.dart`, full suite **755 passed**,
`flutter analyze --fatal-infos` clean, `dart format` clean,
`l10n_untranslated.json` empty; the pre-J7B screens fail all 15 route widget
tests. Detail screen rendered to PNG at 320 pt in EN/FR/AR and inspected.

**J7B release.** Branch CI run `35347405783` green on
`68f5ddee06516fa2b2ea024ccda692b473220489`, all six jobs (Django **2,174 passed,
34 skipped**; Flutter **755**); the same full Django suite also ran locally on
PostgreSQL: 2,174 passed, 34 skipped. Main fast-forwarded to that exact SHA and
pushed, local `main` equal to `origin/main`, phase branch deleted locally and
remotely. Push CI run `35350464997` on the same SHA: attempt 1 failed one test,
`apps/finance/tests/test_phase8fh5_control_plane.py::test_user_dispute_is_separate_and_postgres_plan_uses_existing_indexes`,
which asserts the planner picks a ledger index and did not on that run — a
statistics-dependent Finance test J7B does not touch, green on the branch run and
locally; re-running the failed job (attempt 2) passed, all six jobs green.

TEST Railway deployment `8d2e798d-77e1-4388-84e6-ebf6a2756016` **SUCCESS**,
release `v1.0.0-rc.41+68f5dde`, uploaded from a `git archive` of that SHA taken
with `core.autocrlf=false`; the two changed backend runtime files,
`backend/railway/Dockerfile` and `railway.json` were hash-compared against their
blobs and match. `/healthz` 200 and `/readyz` 200 on the new release with
database, migrations and rate-limit cache `ok`; "No migrations to apply"; Redis,
Gunicorn, the KYC gRPC server, reservation releaser, finance worker, chat,
notification (dispatcher subscribed, FCM consumer started), KYC, email (consumer
disabled, `EMAIL_ENABLED=false`) and the gateway all started; the bundled
geography catalogue was already current. Unauthenticated `GET /api/journeys`,
`GET /api/parcels/1`, `GET /api/matches/find-travelers` and
`POST /api/journeys/1/publish` answer 401, with a 404 control. Railway variables
compared before and after: only `RELEASE_ID` changed.
`PAYMENTS_ENVIRONMENT=test`, Stripe `sk_test_`,
`STRIPE_CONNECT_EXPECTED_MODE=test`, Chargily `/test/api/v2` with a `test_sk_`
key, `PAYOUT_DZD_EXECUTION_ENABLED=false`, `PAYMENTS_ALLOW_MOCK_PROVIDER=false`.
The probes were unauthenticated reads; nothing was created on the deployed
database or at a provider, and no LIVE or real-money operation was performed. A
signed-in two-account run on the deployed service was not possible — this
environment holds no TEST credentials — so the owner scenario was run against
PostgreSQL through the real endpoints instead.

QA APK `shiptrip-v1.0.0-rc.41-68f5dde-profile-arm64.apk` from build run
`35350523297` on `68f5dde`, **36,654,913 bytes**, SHA-256
`476f3a6dc8190ac8228bba059de20e9301219880de4c3c8bfe5f5a3d3ef3ce26` — matching the
workflow's own `SHA256SUMS.txt`, recomputed after download. profile/arm64, built
against `https://shiptrip-production-f7f7.up.railway.app`. `libapp.so` carries the
API origin, "Route not recorded" in English, French and Arabic, the new arrival
help and the `journey_leg_arrival_required` mapping, and no longer carries the
old "Optional" arrival help. Uninstall the J7A build first; profile APKs are
signed with a per-run debug key.

## J7A — Request-creation UX cleanup: Boost moves after publication (2026-09-18)

**J7A PASS — 45 new mobile tests, full mobile suite 729 green, 0 analysis
issues, no backend change and no schema change.** Branch
`claude/j7a-request-create-ux`, from J6.4 `92a9fe8`. [The Boost timing decision,
the one-component price control and the device coverage](PHASE_J7A_REQUEST_CREATE_UX.md).

**Boost was the wrong question at the wrong moment, and it is gone from
creation.** Before a request exists there is nothing to make more attractive,
and a sender who wants a traveller to look harder can simply offer more — two
controls for "pay the traveller more", one of which also charges its own fee, is
a decision nobody should be asked to make about a parcel they have not posted
yet. Creating a request is now route → parcel → timing → **your offer** →
deposit → pay, with no Boost chips, no Boost fee, no Boost explainer and no
"total including Boost". The create body omits `boost_eur_cents` entirely rather
than sending a zero; the server's creation serializer already defaults it
(`required=False, min_value=0, default=0`), so nothing changed on the backend and
an older client that still sends one is accepted exactly as before. The pricing
quote is likewise asked without a Boost parameter.

**Boost is offered where it has an answer.** A published, unmatched request
exposes **Add Boost** twice on its detail screen: in a card whose first sentence
says why it is appearing now — the request is live — and in the footer beside
Find travelers, which is where the sender is standing when they decide the
request is not moving. Both read "Change Boost" once one is set. The J2
economics, the Boost screen, `PUT /api/parcels/<id>/boost` and the J6.1–J6.3
authoritative totals are untouched: this phase changed *when* the question is
asked, not what the answer costs. A post-publication Boost still posts
`boost_eur_cents` and still shows the server's 15 % Boost fee rather than the
25 % delivery rate.

**The `−`/`+` misalignment had no padding fix, so the control became one
widget.** It was three unrelated widgets in a `Row` aligned on its top edge, each
button nudged down by a hard-coded 8 points. The amount field carries its own
label above its input box, so the buttons started 8 points below the top of the
*label* while the box started below the whole label line — about twenty points
of drift on a phone, growing with the text scale, because the label grows and the
8 does not. `AppAmountStepper` now draws one bordered box with hairline rules and
stretches both ends to exactly the input's height via `IntrinsicHeight`, so they
share its vertical centre by construction. The step stays **€0.50**, still stops
at the server's minimum, and now prices through the same 350 ms debounce as
typing — holding `+` through five steps moves the field five times and reads the
price once, where each old chip tap fired a read immediately.

**Two defects found while testing this, both fixed.** The boosted
request-detail card's header row put "Active Boost: €5.00" beside a status pill
with no flex and overflowed by 211 points in English at 411 wide — present in
every build since J2. And the form's footer gave Back a fixed third of the bar,
which split "Retour" across two lines in French and "Back" itself at 1.6× text.

**Device coverage was looked at, not only asserted.** 18 alignment cases —
320×640, 390×844, 411×869, landscape 844×390, and 390×844 at 1.3× and 1.6× text,
each in EN/FR/AR — assert one vertical centre, matched heights, symmetrical ends,
≥48 pt tap targets and nothing clipped off either edge. The same matrix plus the
published request detail was rendered to PNGs on a throwaway golden rig and
inspected; the pictures are what caught "Your offer" printed twice (heading and
field label), the two footer button splits, and confirmed the Arabic control
mirrors as a whole without mirroring the arithmetic.

`phase_j63_request_boost_total_test.dart` was trimmed from 21 to 10 tests: its
pricing-contract and deposit groups are untouched and green, and the three groups
that drove the creation screen's Boost chips were testing a control that no
longer exists. Its header names where that coverage lives now — the refresh,
debounce and latest-answer-wins guard in the J7A file, and the itemised Boost
money lines on the Offer and Deal surfaces in `phase_j61` and `phase_j62`.

**J7A release.** Branch CI run `35289709384` green on
`7c1ef2323f32bd5f232a2be80fc8ae0c93bd70fd`, all six jobs; main fast-forwarded to
that exact SHA and pushed, local `main` equal to `origin/main`, phase branch
deleted locally and remotely. Push CI run `35292044052` on the same SHA: green,
all six jobs.

**No Railway deployment, deliberately.** The change set is `mobile/lib`,
`mobile/test` and `docs/` only — no backend runtime file changed — so the
deployed TEST service stays on the J6.4 release `v1.0.0-rc.39+b879724` and every
TEST guarantee is unchanged: `PAYMENTS_ENVIRONMENT=test`, Stripe `sk_test_`,
`STRIPE_CONNECT_EXPECTED_MODE=test`, Chargily `/test/api/v2` with a `test_sk_`
key, `PAYOUT_DZD_EXECUTION_ENABLED=false`. No Railway variable was read or
written this phase, nothing was created at a provider, and no LIVE or real-money
operation was performed.

QA APK `shiptrip-v1.0.0-rc.40-7c1ef23-profile-arm64.apk` from build run
`35292049718` on `7c1ef23`, **36,654,913 bytes**, SHA-256
`87894484bb3946d4676fe5682f7e7adf4de33b714e7db191cb3de63ba8b702fe` — matching the
workflow's own `SHA256SUMS.txt`. `libapp.so` and `libflutter.so` are arm64-v8a
only (the other two ABI folders carry small plugin stubs), and the binary carries
`https://shiptrip-production-f7f7.up.railway.app` as its API origin. Profile
builds are signed with the runner's auto-generated debug key, which differs on
every run: uninstall the previous QA build before installing this one.

## J6.4 — Admin People profile and simplified payout-method review (2026-09-17)

**J6.4 PASS — 17 new backend tests, 377 console-touching backend tests green, no
schema change.** Branch `claude/j64-admin-people-payout-review`, from J6.3
`b842622`. [The identity prerequisite, the two-control review page and the Person
profile](PHASE_J64_ADMIN_PEOPLE_PAYOUT_REVIEW.md).

**Approve did not work because one prerequisite had no console surface.**
`review_profile` refuses every decision — approve, reject and correction — without
a current `PayoutIdentityAttestation`, which needs `assign_identity_review`
followed by `attest_identity`. J1.2 gave the first a console control; the second
existed only as a JSON endpoint, so the owner could assign an identity review and
then had no way to complete it. J6.4 gives it a surface and composes both audited
commands for the one role holding both capabilities, without weakening the gate:
a Super Admin confirms the legal name from the approved ID image on the review
page and may approve in the same step, Finance is told whose move it is and
requests the check, and Trust completes it under **Verification → Payout identity
checks**. When the name is spelled differently the combined step records the
attestation and stops, so the name difference is decided with the cheque in view.

**A pending payout method is now operational work on the main Overview.**
"Payout methods awaiting approval — N" sits with disputes and KYC in Action
queues, from the same `awaiting_review_count()` the Finance Overview publishes,
so the two pages cannot disagree; it clears the moment a decision is recorded
(QA: 5 → 2, no manual step).

**The review page is Person, payout method, cheque, decide.** Approve is one
click; Reject is a small confirmation; "Ask for a correction" is under More.
Warnings, revision numbers, status codes and history moved into collapsed Details
and Review history. Posting Approve over a name difference without the explicit
acceptance is now refused with a sentence instead of quietly recording a
correction request against the Traveler — the domain substitution is unchanged
for the API. Masking, the audited reveal, the scoped audited cheque route and
every capability check are untouched.

**People became the operational page for a user.** `/admin/users/<id>/` keeps its
route and name and now carries a header (identity, account state, verification)
and eight tabs: Overview, Identity, Activity (requests · journeys · offers with
J6.1 economics), Deliveries (active/completed/cancelled with payment and payout
state), Payments, Payouts (readiness, DZD review state, payout history), Trust &
support (disputes · revealed ratings · notifications) and Audit. Reaching it needs
any capability that already showed the person's name; every section below the
header is gated again on the capability owning its data, so Support sees no
payment, payout or phone data. No payout account value, ID image, chat content,
hidden rating or notification payload appears on any tab, and the console has no
authorized chat access to offer.

**Bounded by construction.** One tab loads at a time. On PostgreSQL: main
Overview 15 queries, payout queue 10, review page 14–17, profile Overview 13–20,
each history tab 7–19 — and a test adds 25 more requests, journeys, notifications
and audit rows and asserts every count is identical. The Finance dashboard's
~90-query snapshot is untouched.

**Browser QA on real PostgreSQL rows** covered both overviews, the queue, all six
review stages, Approve, Reject, the audited reveal, the Super one-step identity
flow, the Trust check, the count falling after decisions, the profile with Sender
and Traveler activity, the Support view, and 11 pages at 390 px with no horizontal
scroll. Nine visual defects were found there and fixed before commit. Every person
and document was synthetic and only the mock payment rail was used.

**Reported for Codex, not changed here:** `review_profile` requires an attestation
even to reject; ban/unban writes no audit row; an identity check assigned to
someone else cannot be closed when a Super Admin confirms the identity directly;
`payout_identity.compared` is written on every review-page render; a parcel request
with no Deal has no console detail page.

**J6.4 release.** Branch CI run `35280666862` green on
`b879724ff84926f0637f5d6160ac135c213e5787`, all six jobs; main fast-forwarded to
that exact SHA and pushed, local `main` equal to `origin/main`, phase branch deleted
locally and remotely. Push CI run `35283477110` on the same SHA: green, all six
jobs. The run before it failed only on five profile tests asserting a hashed
staticfiles manifest CI never builds; the tests now render with plain static
storage, verified locally with the manifest moved aside.

TEST Railway deployment `0bd75246-21d7-4ec6-949a-ca062f16f8b0` **SUCCESS**, release
`v1.0.0-rc.39+b879724`, uploaded from a `git archive` of that SHA taken with
`core.autocrlf=false`; the eleven changed backend runtime files and `railway.json`
were hash-compared against their blobs and match. `/healthz` 200 and `/readyz` 200
on the new release with database, migrations and rate-limit cache `ok`; "No
migrations to apply"; web, gRPC, reservation releaser, finance jobs, chat,
notification (dispatcher subscribed, FCM consumer started), KYC, email and gateway
all started. The served console stylesheet
`/static/shiptrip/admin.7adbec2b68d9.css` carries the J6.4 rules
(`st-plist`, `st-person-tabs`, `st-confirm-dialog`, the review grid) and
`/static/shiptrip/payout.b79c202839b1.js` — the hash Django derives from this SHA's
blob — carries the dialog handlers, so the deployed assets are this SHA's. `/admin/`,
`/admin/users/1/`, `/admin/payout-reviews/` and `/admin/verification/payout-identity/`
all redirect to the console login unauthenticated.

Only `RELEASE_ID` was set (`v1.0.0-rc.38+2e97157` → `v1.0.0-rc.39+b879724`), with
deploys skipped; every other variable is byte-identical before and after.
`PAYMENTS_ENVIRONMENT=test`, Stripe `sk_test_`, `STRIPE_CONNECT_EXPECTED_MODE=test`,
Chargily `/test/api/v2` with a `test_sk_` key, `PAYOUT_DZD_EXECUTION_ENABLED=false`.
Probes were unauthenticated reads; nothing was created on the deployed database or
at a provider; no LIVE or real-money operation. The console screens themselves were
not exercised against the deployed runtime, which needs a signed-in TEST staff
account; all operator QA was on the local PostgreSQL preview of the same code.

## J5 — Find Travelers Mobile Redesign (2026-09-16)

**J5 PASS — 24 new mobile tests, full mobile suite 618 green, 0 analysis issues, 0 schema changes.** Branch `gemini/j5-find-travelers-ui`, from J4. [The dense route-first UI, trust badges, state separation and responsive layouts](PHASE_J5_FIND_TRAVELERS_UI.md).

**Dense, route-first candidate card replacing 540dp legacy card.**
The legacy Discovery card measured ~540dp and barely fit 1.2 cards on a 390×844 display. The J5 card measures ~155dp, displaying 3 to 4 visible, scannable cards on screen simultaneously. The layout prioritizes the inline route, departure timing, and route fit at the top, traveler identity and trust signals in the middle, and suggested pricing with the primary Propose action at the bottom.

**`InlineRoute` with airport facets, continuation indicators, and RTL mirror support.**
Visualizes journey stops (`Paris · CDG → Algiers · ALG → Jijel`). Supports `continuesBefore` (`… →`) and `continuesAfter` (`→ …`). In RTL (Arabic), arrows flip direction (`←`) and the layout flows from right to left, preserving the true semantic journey sequence (Stop 0 → Stop 1 → Stop 2).

**Honest trust signals and rating state.**
Travelers display first name and avatar (with initials fallback). Identity-verified travelers display a verified badge. Completed deliveries are displayed when > 0. Verified ratings display star and numeric score; unrated travelers display a "New" badge with no fabricated rating score.

**Match reasons bottom sheet with strict J4 backend codes.**
Displays match explanation mapping frozen J4 backend codes (`picks_up_in`, `arrives_in`, `direct_leg`, `transfers`, `whole_trip_matches`, `arrives_before_deadline`, `has_room_for`, `flight_proof_approved`, `identity_verified`). Safely falls back or ignores unknown future codes without crashing. Distinguishes route match reasons from trust signals (verified identity and flight ticket verification).

**Distinct zero-candidate and ineligible states without Boost CTA.**
Ineligible states (`awaitingDeposit`, `alreadyMatched`, `closed`, `inProgress`) provide appropriate recovery actions without dead ends. The `no_candidates` state provides Back and Refresh actions and strictly omits any "Boost request" CTA, honoring the invariant that Boost never creates compatibility or alters traveler candidate order.

## J4 — Find Travelers contract, match explanation and discovery architecture (2026-09-16)

**J4 PASS — 63 new backend tests, 22 new mobile tests, full mobile suite 594
green, no schema change.** Branch `claude/j4-find-travelers-contract`, from J3
`d27dbe0`. [The frozen contract, the privacy allowlist and the J5 card
hierarchy](PHASE_J4_FIND_TRAVELERS_CONTRACT.md).

**The old discovery payload answered the wrong question.**
`compatible-journeys` repeats the Sender's own request on every row, sends the
covered legs twice, carries a pricing diagnostic, and names no Traveler at all —
only a `traveler_id`. Worse, two of the rows it fed the card were constants
dressed as measurements: canonical V1 compatibility is locality *identity*, so
`pickup_detour`, `delivery_detour` and `added_distance` are a hard zero on every
canonical candidate and every band reads `under_5km`. The app was inviting the
owner to read "2 km away" into a model with no such concept. J4 drops the whole
distance vocabulary and a test now fails any payload that reintroduces it.

**`GET /api/matches/find-travelers` is the frozen browse contract.**
`compatible-journeys` is untouched and still serves the shipped J3 app; J5
renders the new one. A row is route and fit first, person second, money last:
the carrying sub-route as ordered stops (city label with the airport as a facet
— `Algiers · ALG`, the spec's locked route UX), mode per segment, a route-fit
and timing-fit classification, the Traveler's first name, rating state and
completed-delivery count, a coded match explanation, server-authored actions and
the frozen propose leg range. One request renders a whole list; there is no
per-candidate profile fetch and no N+1.

**Route fit is "how much of this Traveler's trip is your route", never
proximity.** Canonical matching resolves both request endpoints to route nodes,
so the covered-leg span records exactly where the parcel joins and leaves:
`excellent` when it rides the whole published Journey, `good` when it shares one
end, `compatible` when the Traveler passes through. A pure function of
`(covered_leg_positions, journey_leg_count)`. The ranking engine's own
`route_fit` factor is deliberately unused — it is the constant 1000 on every
canonical candidate, and `public_contract` documents ranking factors as
reversible into corridor geometry.

**"Nobody matches" and "this request cannot be matched" are now different
screens.** Before J4 a cancelled request and a route nobody travels both
produced an empty list, because every candidate failed the `request_active` gate
one by one — a Sender who had not paid their posting deposit was told "no
travellers yet". The envelope carries `results` / `no_candidates` /
`request_ineligible` (with a reason), all HTTP 200, plus real pagination:
default page 10 over a deterministic total order, `next_offset` from the server,
capped at the policy `result_limit`. Sorting is `best_match` (the authoritative
ranking) or `soonest_departure`, both server-side. No filters in V1, each
deferral reasoned.

**Boost, honestly reported.** Compatibility effect: none — a €1,000 Boost on an
unroutable request still returns an empty list, asserted by test. Ranking effect
on Find Travelers: **none**, because `rank_compatible_candidate` reads the Boost
from the delivery request and every candidate on this screen shares one request,
so the bonus is a constant; a test adds a Boost and asserts the order is
identical. Its real ranking effect lives on the traveller-facing scan. Display
effect: no badge on a Traveler card, because there is no effect to claim.

**Ratings respect the blind window and never fabricate a score.** Aggregated in
SQL over Sender-written ratings that have revealed — the window has passed or
both sides have spoken. An unrated Traveler is `{"state": "new", "average":
null}`, never `5.0`. Completed deliveries come from `Deal.status == COMPLETED`,
never from journeys, offers or matched requests.

**Cost and size.** Seven queries at 1, 10 and 40 candidates — J1.2's five-query
scan plus exactly two grouped trust aggregates, and the split is pinned by test.
The default page is 24 KB at any candidate volume; the old endpoint ships 229 KB
in one body at 40 candidates.

**Privacy.** The candidate payload's shape is the allowlist. Refused, asserted
against real values rather than key names: exact points, coordinates, addresses,
email, phone, surname, KYC state or evidence, payout data, delivery codes, deal
or chat data, ranking scores and factors, gate details, per-leg capacity, and
every distance band. Sender-only; `403` for a stranger and for the Traveler on
the list.

**Browser UX review.** Today's card and the proposed hierarchy were rendered
side by side at 390 × 844 with the real design system: **≈540 dp per card, one
visible** today versus **≈155 dp, four visible** proposed. The route goes
horizontal for the browse card — the vertical rail stays where the line is the
screen — and `identity_verified`, being true of every row, moves off the card
into the match explanation.

**J4 release.** CI run 35044758964: all six jobs SUCCESS at
`9614db64840345dd71c35c68aee4215a3eb9464d`. Main fast-forwarded to that commit
and the phase branch deleted locally and remotely. Deployment
`bee7d628-eb3b-4892-87c1-0e985ecf0cd1`, release `v1.0.0-rc.35+9614db6`, SUCCESS
from a clean `git archive` of the exact reviewed SHA whose four changed runtime
files were hash-checked first. `/healthz` and `/readyz` both 200 with that
release, database, migrations and rate-limit cache all `ok`, no migrations to
apply, and all ten child processes started. `GET /api/matches/find-travelers`
answers 401 unauthenticated against a 404 control, so the new route is live and
gated. `RELEASE_ID` was the only variable touched; Stripe TEST, Chargily TEST,
`PAYMENTS_ENVIRONMENT=test`, `PAYOUT_DZD_EXECUTION_ENABLED=false` and
`EMAIL_ENABLED=false` all unchanged. Verification was unauthenticated reads only
— no row was created or modified on the deployed database.

**Deferred to Gemini J5.** All card visuals, the inline route component and its
RTL behaviour, the four envelope states as presentations, pagination UI, the
"Why this trip fits" surface, the propose-sheet layout, and rebuilding
`discovery_screen.dart` against the new contract. `discovery_screen.dart` is
untouched here and still reads the old endpoint, so the shipped app is
unaffected.

## J3 — Mobile Pricing, Deposit, Guest Payer, Boost & Payment Success UX (2026-09-16)

**J3 PASS — 572 mobile tests green, flutter analyze 0 issues, trilingual (EN/FR/AR RTL).** Branch `gemini/j3-mobile-payment-ux`, from main. [Mobile UX, contracts and verification](PHASE_J3_MOBILE_PAYMENT_UX.md).

**Three prices, stepper and additive Boost.** Senders see minimum, recommended, and chosen rewards authoritatively quoted via `POST /api/parcels/pricing-quote`. The stepper cannot drop below minimum, and notices highlight competitive and below-recommended choices. Additive Boost chips (+€5, +€10, +€15, Custom) pass 100% to the traveler with platform fee on top.

**Flexible deposit with deduplication.** Presets (Minimum €3, Recommended clamped €3–€7, Full deposit, Custom) automatically deduplicate when amounts coincide. Full deposit renders authoritative note: "Your current amount is paid in full. If you increase the reward or Boost later, an additional balance may be due."

**Universal guest payer sheet.** Senders can share unauthenticated checkout links via native ShareSheet or clipboard copy, with live settlement polling every 3 seconds and modal revocation.

**Wax seal payment success UX.** Receipts display the canonical wax seal ('✓'), contextual route `[Origin] → [Destination]`, parchment receipt card with amount, payment method, transaction reference, date/time, and purpose-aware "What happens next" explainer.

**Strict backend authority & test mode.** Editability is strictly gated by backend capabilities (`can_edit` / `can_edit_boost`), matched boost is read from frozen Deal economics, and all payment flows remain strictly in TEST mode.

## J2 — Pricing, flexible deposit, universal guest payer and Boost economics (2026-09-15)

**J2 PASS — all six CI jobs green, merged to main, TEST release verified.** Branch `claude/j2-pricing-deposit-guest-boost`, from
J1.3 `aa92cd7`. [Contract, economics and the J3 mobile surface](PHASE_J2_PRICING_DEPOSIT_GUEST_BOOST.md).

**Three prices, named apart.** A sender now sees the enforced minimum, ShipTrip's
recommendation and their own chosen reward as three distinct values, and sees
them *before* choosing: `POST /api/parcels/pricing-quote` prices a draft without
writing a row. Choosing below the recommendation is allowed and uncommented;
choosing below the minimum is refused at creation with `price_below_minimum`,
before a request or an order exists. The posting-time band is computed from the
request's own great-circle route with no detour and no urgency premium — a
deliberate lower bound, so the floor can never reject a price a real matched
journey would have accepted. The matched re-validation in `v1_services` is
unchanged and still binding.

**The deposit became a choice.** The €3–€7 clamp now bounds only the
*recommendation*. A sender may choose any amount from €3 up to the obligation it
pre-pays — their chosen reward, its commission and their Boost with its own —
with no artificial €7 ceiling. One live obligation per request throughout: a new
choice reprices that order rather than creating a second, and only while it is
untouched and has no checkout open. The deposit is still credited exactly once
through the one-to-one `credit_source` link; a deposit equal to the full
obligation funds the Deal with no second charge. Recommendation, floor, choice
and remaining balance are all frozen onto the order for audit.

**Guest payer, completed rather than rebuilt.** It already worked on any
PaymentOrder through the same attempt, verification, ledger, funding and refund
path; J2 adds the shareable `payment_link`, a real unauthenticated page at
`/pay/guest/<token>` (the link previously answered raw JSON), a machine-readable
`purpose`, and a refusal to replace a link while a payer is mid-checkout. The
capability is still exactly one thing: paying one obligation. No Deal access, no
chat, no delivery code, no counterparty. Duplicate funding was already
structurally impossible — one live link, one open attempt, unabsorbable money
recorded and refunded — and is now covered end to end for a guest/sender race.

**Boost is extra reward, not a package.** The timed paid visibility product is
retired: no purchase, no 24h window, no countdown, no separate payment order.
A Boost is an editable EUR-cent amount on the request; the Traveler receives all
of it and ShipTrip's commission is charged on top at a rate the Admin sets
independently of the delivery commission. It lasts as long as the request can be
matched, is editable up/down/away while unmatched, and freezes with the Deal the
instant an offer is accepted — a sender cannot reduce compensation a Traveler
already agreed to. Every change appends an immutable `BoostIntentEvent`.

**The rematch question J1.3 left open is answered structurally.** `fund_deal`
clears the request's Boost. An unfunded reservation release therefore returns an
unpaid Boost to the open pool with its request, intact and editable again, while
a Boost that was actually paid for is already zero and cannot revive onto a
reopened request. A funded Deal's cancellation also makes the request terminal,
so lifecycle and accounting provenance agree.

**Accounting.** The Boost rides inside the Deal balance, so it funds, refunds,
settles and reconciles through the same path as the reward it belongs to and no
orphan Boost revenue can exist. Funding posts two transactions — base and Boost
— both releasing from the same pooled deal liability, which nets to zero. They
are kept apart so H5 can tell delivery commission from Boost commission; a new
read-only `boost_commission` metric reports the split. H5 needed no change to
its definitions: the Boost commission entry carries the same account, deal and
recognition trigger as the base.

**Historical data is not reinterpreted.** `BoostPurchase` rows keep the amount,
split, package and settings version they were sold with; a payment in flight
still reconciles, activates, expires and refunds. `DealTermsSnapshot` now records
`boost_economics_version`, so a split-model Deal is never read as an additive
one, and the sum constraint is conditional per model. The package catalogue,
preview and purchase answer 410 with a pointer to the replacement rather than
404. Migrations are additive.

**Verification.** The full Django suite on PostgreSQL: **2,036 passed, 34 skipped, zero failures
in 36m55s**. Ruff passes, `manage.py check` reports no issues and
`makemigrations --check --dry-run` detects no changes. The schema contract was
regenerated: the diff is the new `boosts_intent_event` table with its indexes
and deferred foreign keys, `parcels_delivery.boost_eur_cents`, and the
`DealTermsSnapshot` Boost columns. The single removal is the unconditional
`deals_terms_boost_total_sum` check, replaced by a version-conditional pair so
a `traveler_split_v1` row still has to sum and an `additive_commission_v2` row
has to pay the Traveler the whole Boost.

Two defects were found by the new tests and fixed rather than accommodated. A
Boost posted together with a request recorded its first audit event as
`chosen -> chosen`, because the row was written with the column already set;
the request is now created at zero and moved by the same transition a later
edit uses, so the trail opens on a real `0 -> chosen`. And lowering a Boost
could strand an already-paid deposit above the obligation it pre-pays, which is
now refused by name.

`apps/finance/tests/test_j2_h5_regression.py` is the phase's financial gate. It
builds a whole J2 delivery through production services on the Stripe TEST rail
— chosen deposit, Boost, guest payer, funding, payout profile, settled Deal —
and requires the H5 control plane's own reconciliation to return integrity
`ok`, every comparison at a **zero difference with zero row mismatches**
(funding, Traveler liability, revenue partition and refunds alike), **zero
unbalanced ledger transactions** and no data issues. It also asserts the money:
balance €35.00, deposit credited €10.00 exactly once, Boost €8.00 with €2.00
commission charged on top, and the Traveler owed €28.00 — the reward plus the
whole Boost.

One observation is recorded because it is *not* a J2 effect: with
`PAYOUT_PROFILES_ENABLED` off, `ensure_payout_for_deal` takes the legacy branch
and the Payout row is stamped `legacy_unknown`, which places it outside H5's
mode scope and makes the two Traveler comparisons read zero against a live
ledger liability. That is pre-H3 legacy behaviour and predates J2; the
regression runs with profiles on so its comparisons are real ones.

CI [35032771625](https://github.com/is-bo/shiptripis/actions/runs/35032771625)
passed at `0cd4e25e2997c251f50f26b239f2851a2db6cafb` with **all six jobs green**,
including **2,036 Django passes / 34 skips** and the schema drift gate — the same
counts as the local run. An earlier run, `35030148804`, failed schema drift on a
single missing trailing blank line in the dump; the local regeneration script was
corrected to match CI's `pg_dump` and the commit amended before merge. Main was
fast-forwarded to `0cd4e25`, pushed, and verified identical to `origin/main`; the
phase branch was deleted locally and remotely.

Deployment `de71a0fe-ede3-4450-b15b-e1d7c80af36c` **SUCCESS**, release
`v1.0.0-rc.34+0cd4e25`. Public `/healthz` and `/readyz` both **200**, the latter
reporting `database ok`, `migrations ok`, `rate_limit_cache ok`. All four J2
migrations applied in order — `boosts.0003`, `parcels.0010`, `core.0010`,
`deals.0009` — and every expected process started: django-web, django-grpc,
gateway, reservation-releaser, finance-jobs, chat, notification, kyc, email, with
no error-level log entries. `RELEASE_ID` was the only variable changed.

The new public surface was checked on TEST: `/pay/guest/<token>` with an unknown
token renders the uniform trilingual "no longer valid" page at **404**, revealing
nothing about whether that obligation exists. `/api/boosts/policy`,
`/api/parcels/pricing-quote` and `/api/admin/health/deep` all answer **401**
unauthenticated, as intended.

**Access limitation.** The H5 gate that ran is the synthetic one, in CI and
locally. Reading the *live* TEST control plane's integrity block additionally
requires an operator login, which this session does not hold; that check is
outstanding rather than passed, and is reported as unavailable rather than
inferred.

**TEST only.** Stripe TEST, Chargily TEST, `PAYMENTS_ENVIRONMENT=test` and DZD execution false
throughout. No LIVE activation, no real-money operation, no production cutover
and no mobile work: J3 consumes the frozen J2 contract.

## J1.3 — ParcelRequest lifecycle alignment (2026-09-15)

**J1.3 PASS — Gemini, all six CI jobs and TEST release checks passed.**
Branch `codex/j13-parcel-request-lifecycle`.
[Mapping, historical behavior and release gates](PHASE_J13_PARCEL_REQUEST_LIFECYCLE.md).

Deal pickup/delivery/completion/dispute transitions now persist request progress
in the same locked transaction. Delivery immediately means DELIVERED; the
existing Deal completion decision means COMPLETED independently of payout or
ratings. Cancellation/refund precedence and unfunded reservation reopening remain
intact. Shared SQL projection fixes historical API/admin list reads and status
filters without rewriting historical rows. Raw unannotated historical fields
remain stored values. No migration or mobile change.

Ten focused PostgreSQL tests pass (6.61s), Ruff passes, migration dry-run reports
no changes. Gemini verified `75f82314555fef9e8a404482143fcef607fd754b` on a fresh
local PostgreSQL database: **535 passed, 24 skipped, zero failures/errors in
331.51s**; migration seeds passed and tracked files remained clean. Saved XML
and log agree with the returned report. This checkpoint adds documentation only.
CI [35004301377](https://github.com/is-bo/shiptripis/actions/runs/35004301377)
passed at `96a2d9a667aa9a1913e1b2f9ea6693a4e38ae305`, including **1,984 Django
passes / 34 skips** and schema drift. Retrieved after user-confirmed completion.
Deployed main `8f4026ccc1dc812e03a4502e6bd24729eac5e83d` adds docs only after
CI. Deployment `1c858eb7-fba3-4b88-883c-f61486a40f72` **SUCCESS**, release
`v1.0.0-rc.33+8f4026c`. Public health/ready **200**, zero pending migrations,
all ten expected process types present; seven runtime file hashes match the
archive. Seven historical stored-MATCHED requests project COMPLETED correctly
without rewriting data. Main pushed; phase branch removed locally/remotely.
Final completion evidence changes documentation only.

Runtime confirms Stripe/Chargily TEST, DZD execution false, email disabled;
only RELEASE_ID changed. No LIVE operation or Finance H5 work. No J1.3 blockers
remain; prior device/FCM and LIVE cutover prerequisites retain their separate
status. **Request lifecycle ready for J2; J2 has not started.**

## J1.1 — Real-app acceptance closure and mobile reliability (2026-09-15)

**Flutter-only. No backend runtime change and no deployment.** Branch
`claude/j11-mobile-acceptance`, starting
`25cf5028d5a1a220f12ccd161495e54675a8ae69`. Deployed TEST runtime unchanged at
`v1.0.0-rc.31+5ea3a4c`; the J1 backend and CI evidence therefore still stands.
[J1.1 evidence](PHASE_J11_MOBILE_ACCEPTANCE.md).

Verified by running the **real client**, not a stub: there is no Android SDK or
device on this workstation, so the app was built for web in profile mode from
the same `lib/` and driven in a browser against a local Django server running
this repository's code, configured with the deployed TEST payout flags and **no
provider secret**. Sign-in, Home, Deliveries, Chat, Profile and Payout methods
were exercised by hand.

The payout symptom reproduced in that app and was fixed there: *Set up EUR
payouts* returned `409 stripe_connect_unavailable` and the app answered with a
red snackbar reading only **"Refresh"** — the fallback in `staleMessage` is the
Refresh *action label*, and none of the six payout refusal codes was mapped, so
every distinct failure looked identical. All six now carry a real sentence in
en/fr/ar; the same 409 now explains itself and leaves the page usable. The page
was never collapsing: Riverpod carries the previous value through a failed
refresh. The EUR card's country row was also labelled "Switch role".

Home's stale shipments trace to a backend gap: `ParcelRequest.status` stops at
`matched` and no non-test path ever assigns `IN_TRANSIT`/`DELIVERED`/
`COMPLETED`. Home and Deliveries now read settlement from the linked Deal's
authoritative `activity_state` via `settledRequestIdsProvider`; History also
fetches the `cancelled` bucket, which no provider had been requesting at all.
Advancing the parcel lifecycle itself is **Requires Astra backend phase**.

An absent route rendered nothing, indistinguishable from a failed render; it now
distinguishes "not recorded for this delivery" from "appears once funded".
Ratings decode the J1 `state` field instead of guessing from booleans, so a
submitted or expired rating stops asking and `revealed` renders the counterpart
rating under the double-blind rule. Two further dispute CTAs — the cancel screen
and the dispute form itself — still inferred permission from lifecycle and a
client clock, and a *resolved* dispute passed the old gate; both now read
`available_actions`.

Chat's "leave and reopen" symptom was resume/reconnect reconciling go_router's
**base** uri, which stays `/chat` while `/chat/thread/<id>` is pushed, so the
open conversation — and every pushed detail route — got no catch-up. The
composer also cleared when the controller refused the message.

Device registration is not broken: the contract matches exactly and the four
Firebase variables are configured. It is gated on a permission the app only ever
requests from Profile → Notifications, so a reinstall never registers until the
owner grants it there; sign-out deactivates the device, which explains both
inactive rows. That rule was not overridden. Fixed instead: push state
restoration no longer loses the permission and the launch notification to one
unhandled exception, the three `deal.arrival_*` channels were missing from the
client allowlist and were dropped outright, the bell now reads `active` with
"Mark all read" gated on `unread_active`, and four stale-badge paths refresh.

544 Flutter tests pass, analyze and format clean, with
`mobile/test/phase_j11_acceptance_test.dart` pinning each symptom to the server
fact that settles it. Stripe/Chargily TEST, DZD execution false, no LIVE or
real-money operation, no J2 work.

Push receipt and deep links, live two-device chat receipt, and Android rendering
remain owner device checks — the web harness runs the real Dart code but has no
FCM and no `dart:io` socket.

## J1 — Lifecycle, payout setup and realtime foundations (2026-09-14)

**TEST release deployed (2026-09-15); device acceptance pending.** Branch
`codex/j1-lifecycle-payout-realtime`, starting `f68731f4203a05fb5e64a7bdad3aa0a80b530bae`.
[J1 evidence and contracts](PHASE_J1_LIFECYCLE_PAYOUT_REALTIME.md).

[58-item release report](PHASE_J1_RELEASE_REPORT.md). Reviewed runtime `9c1f7b7`;
main/archive release `5ea3a4c04f563a4503b4dd96a5a81fafbd8acbd4` adds docs only.
Main synchronized and phase branch deleted locally/remotely. Deployment
`40a8a568-7ac1-4994-b923-f36cc7ae67a6` **SUCCESS**,
`v1.0.0-rc.31+5ea3a4c`; health/ready **200**, zero pending migrations, all ten
expected processes present, 21 source hashes match the exact uploaded archive.
One H5 snapshot at `2026-09-15T00:15:45.520133+00:00`: integrity **ok**, every
comparison difference/row mismatch zero, global ledger balanced. One existing
TEST payout needs attention; integrity has no warnings.

Deployed EUR/DZD/Both preference rollback/readback checks pass for six synthetic
Both users. Eight payout/DZD reads return 200; public authenticated HTTP also
passes. Existing synthetic Stripe TEST account: hosted onboarding **201**,
refresh **200**, no-store preserved. Three elapsed stored-active Journeys are
projected completed and excluded from discovery; seven completed Deals are
excluded from Active. Detail returns one frozen route and seven honest historical
null routes. Notification bucket/badge counts and unread resolved History pass.
Both WebSocket handshakes **101**. No eligible funded synthetic chat pair exists;
end-to-end deployed send/echo remains unproven. Zero active push devices means
actual registration/receipt and original phone UI regressions remain blockers.
**Full J1 acceptance FAIL/incomplete; J2 readiness NO.** Stripe/Chargily TEST,
DZD execution false, email disabled; no real-money operation or LIVE activation.

Final [CI run 34898155599](https://github.com/is-bo/shiptripis/actions/runs/34898155599)
passed all six jobs at `9c1f7b7df5e037ad1aecdac08cc1ede3d74f60b5`, including
schema drift. The release checkpoint adds documentation only, preserving that
verified runtime and the passing `cc55084` Android artifact. Deployed contracts
and H5 now pass as recorded above; device acceptance remains required.

CI at `cc55084` completed: **1,946 Django passed / 34 skipped**, Flutter,
Go race/unit, real-Redis integration and production/static checks passed.
Only schema comparison failed: the local dump omitted the `\restrict` /
`\unrestrict` wrappers retained by CI's newer pg_dump. Restored the existing
paired export wrappers; SQL and runtime are unchanged. The final CI above passes.
The TEST ARM64 profile APK build passed and its artifact is available from
[Android run 34894794431](https://github.com/is-bo/shiptripis/actions/runs/34894794431).
Device acceptance remains pending.

Gemini round 1 at `11e07d6`: ten J1 tests passed, but full Django failed on a
depleted reused seed database and Flutter had one timer-lifecycle regression.
The timer cancellation and H6A missing-policy fixture are corrected with focused
tests. A fresh dedicated PostgreSQL full run was required; race/Redis and
APK checks were blocked by local prerequisites at that checkpoint.

Round 2 at `ee86382`: fresh PostgreSQL **1,944 passed / 2 failed / 34 skipped**;
all **57 affected Flutter tests passed**. Both remaining failures were stale
live-event test expectations: transactional inbox timing and payment-vs-Deal
resource payloads. The corrected live-event module now passes **9/9 (4.66s)**,
with no runtime change. Subsequent CI/Android results above resolve the local
Go race/Redis and APK prerequisite blockers.

Adds explicit EUR legal-country selection/fresh payout revisions/nested Stripe
decoding, query-derived Journey expiry, server dispute actions/rating state,
honest historical route unavailability, transactional notification inbox/retry
jobs with active/read/resolved/History semantics, and chat UUID retries/sender
echoes. Existing active/Home filtering and frozen funding remain authoritative.
Two additive migrations and SQL schema export; no financial-routing rewrite.

Focused PostgreSQL, Flutter and Go checks pass. Deployed TEST diagnosis confirms
missing-country EUR/Both errors, three elapsed stored-active Journeys, no active
push devices, valid FCM project alignment, HTTP 200 and both WS handshakes 101.
Blanket DZD/device Home/route/chat reproduction remains unresolved; do not call
the full phase PASS from source/widget tests. Release/H5 are complete as above.
Only the release ID changed in runtime configuration; DZD execution remains
false. J2 has not begun.

## H8B — Controlled production cutover (2026-09-13)

**H8B FAIL — halted at the H8A step-2 backup gate. No LIVE activation, no runtime
or configuration change.** Full record:
[H8B production cutover](PHASE_H8B_PRODUCTION_CUTOVER.md).

Starting main `67c0241cce4823586edb1fbe3a9dd068fe68a9e8`; runtime baseline
`4ec23a1` / `v1.0.0-rc.30+4ec23a1` unchanged. Every H8B action was a read. No
Railway variable was written, no deployment triggered, no business-settings
revision created, no outbox message cancelled, no provider dashboard changed and
no real-money operation performed. `PAYMENTS_ENVIRONMENT` stays `test`, Stripe and
Chargily stay TEST, email stays disabled, DZD execution stays `false`.

Pre-cutover H5 **PASS**: `mode=test` and `mode=live` both `ok`, all
funding/liability/revenue/refund differences and row mismatches zero, ledger
balanced, `payout_attention` 0. LIVE scope is entirely empty.
`mode=legacy_unknown` carries its two disclosed warnings with zero differences.

Five blockers, all infrastructure/provider/operational — no runtime-code defect:

1. **Backup/recovery.** The production Postgres volume has **zero backups and no
   schedule**, and both Railway backup mutations return `Not Authorized` on a HOBBY
   workspace with `customer.state INACTIVE` and `isTrialing true`. Recovery is
   currently impossible. H8A places this before the TEST work freeze, so the freeze
   was correctly not executed.
2. **Email backlog.** 77 pending, all `attempts 0` and all past due, so enabling
   email releases every one at once. 73 target RFC-reserved undeliverable domains;
   **4 target real addresses**, including an 8-day-old secret-bearing
   `recipient_delivery_code` to a real recipient with no account. Owner data-policy
   decision required; nothing was cancelled.
3. **Email provider.** SMTP host/username/password/from all empty, sending domain
   unverified. LIVE startup requires email, so a LIVE boot would refuse.
4. **Stripe LIVE platform.** `acct_1TLWM93aixfgmaTz` reports `details_submitted`,
   `charges_enabled` and `payouts_enabled` all **false** with empty capabilities —
   never activated. H8A's pre-transfer guard would defer every payout.
5. **Chargily LIVE / DZD process.** Merchant activation needs dashboard access, and
   no approved manual DZD fulfilment process exists, so DZD execution stays false.

Also outstanding: TEST payout 4 (`ca7be06e…`, 6,000 EUR cents) sits in `processing`
at stage `connected_funds` awaiting a TEST Connect `payout.paid`. Replacing the
Connect signing secret before it settles would strand it permanently.

TEST endpoint record captured for the eventual H8A §9.11 overlap close: platform
`we_1UAYk83aixfgmaTzEQr2WKS0` (16 events) and Connect
`we_1UDSGx3aixfgmaTzPxCXmtOB` (11 events), both `2026-03-25.dahlia` and both
matching the H8A event sets exactly, plus one already-disabled stale endpoint on
the superseded origin. Mobile release origin handling and FCM project alignment
verified by inspection.


## H8A — Production readiness implementation checkpoint (2026-09-13)

Implementation on `codex/phase-h8a-production-readiness`, starting from
`7c67093e88ac9b89386674384158fddeb7147605`. Authoritative phase record and
sequential H8B contract: [H8A production readiness](PHASE_H8A_PRODUCTION_READINESS.md).
**H8A PASS — Gemini verification, CI and TEST release complete.**

Reviewed/deployed SHA: `4ec23a17a41a150ba5afe58d410ed5c3d6722631`.
CI [34755880830](https://github.com/is-bo/shiptripis/actions/runs/34755880830)
passed all six jobs, including **1,936 Django passes / 34 intentional legacy skips**.
Main was fast-forwarded and the phase branch deleted locally/remotely. Deployment
`a400f0d4-e4cd-4b85-9817-35ab03f79e35` is **SUCCESS**, release
`v1.0.0-rc.30+4ec23a1`. Health/readiness both **200**, zero pending migrations,
all expected worker/service processes present. The single read-only H5 snapshot at
`2026-09-13T12:38:18.505573+00:00` is **ok**: funding/liability/revenue/refund
differences and all row mismatches zero; ledger net and unbalanced transaction count
zero. Ten deployed source hashes match the exact reviewed Git archive.

Stripe and Chargily remain **TEST**, Finance enabled, DZD execution **false**,
email **false**. Only release ID and explicit `PAYMENTS_ENVIRONMENT=test` changed.
No LIVE operation or provider-dashboard change. H8B may start as a separate phase;
LIVE provider/email activation, backlog review, TEST obligation reconciliation and
DZD/mobile operational prerequisites remain mandatory. Completion documentation is
a later docs-only main commit and does not change the deployed runtime.
Full 53-item result: [H8A release report](PHASE_H8A_RELEASE_REPORT.md).

Gemini verified `34bff5bc8859c7336111f312a88564b4c62af019`: full PostgreSQL suite
**1,932 passed / 3 failed / 34 intentional legacy skips**, all 528 Flutter tests
passed, analysis/Ruff clean, 74 migrations applied and no model/contract changes.
Two failures were stale expectations (LIVE key now requires explicit intent;
Overview now groups the authoritative nullable blocker owner). The third required a specific
ledger index name despite equivalent selective indexes and passed in isolation.
The follow-up updates those tests, adds explicit unintended-LIVE rejection, and
checks actual indexed ledger conditions rather than a single planner choice.
No runtime code changes. Local schema comparison confirms identical SQL: the only
dump difference was optional boundary `\\restrict`/`\\unrestrict` wrappers and their
spacing, not schema drift. The committed schema and canonical CI gate remain intact.
Gemini round 2 is scoped to the affected Finance compatibility modules and schema
comparison; the full 32-minute Django suite and unchanged mobile suite need no repeat.

Round 2 verified `8888d59369c5b9450b2a021fc56045d9041880a8`: all 56 H5/H5.1
tests passed, as did the corrected Chargily contracts; schema SQL, migration checks
and Ruff were clean. Total **74 passed / 16 failed**: the older currency module
implicitly depended on migration-seeded business settings, absent after round 1's
transactional tests flushed the reused database. Codex's reuse-only verifier prompt
exposed that fixture dependency. Policy-dependent currency test classes now seed
their own class-transaction policy with the existing Finance fixture helper. Two
previous failures passed locally in 2.46 seconds. This is test setup only; runtime,
schema and Railway remain unchanged. Round 3 reruns only the 34-test currency module;
the passing H5/H5.1 batch and other round 1 evidence remain valid.

Round 3 verified `c3a4e23ae28d0ba7dce8c4c2c49dfa14e11ba5cb`: **34 passed /
0 failed / 0 skipped** on the reused PostgreSQL database; all 16 fixture failures
are resolved. Ruff and whitespace are clean. The three original round 1 failures
are now covered by passing scoped verification. No full-suite rerun is claimed.

- Overview consumes the common safe payout blocker projection through a new H5
  snapshot aggregate and paginated attention drilldown. Headline counts unique
  payouts, groups the authoritative nullable owner, includes setup before delivery,
  and keeps failed refunds separate. No sensitive destination data or invented money
  totals. Bounded classification reports unavailable rather than partial totals.
- `PAYMENTS_ENVIRONMENT=test|live` is explicit deployment money intent, default TEST.
  Production refuses mixed/unknown key modes, contradictory Connect expectations,
  API origins/signing-secret configuration, or LIVE without frozen payout profiles
  and email. All three provider transports enforce intent before I/O. Finance defaults
  to this mode, with explicit TEST/legacy audit scopes retained.
- Historical attempts, credits/Boost, refunds, payouts and connected accounts cannot
  be reused across deployment modes. Signed webhook and polling evidence must carry
  the correct boolean mode. Financial detail screens label mode. Existing replay,
  permissions, locking, claim and evidence rules remain authoritative.
- Final EUR/DZD execution rechecks the funded arrival floor. LIVE Stripe money POSTs
  first verify platform identity/activation. Existing payout execution flags and
  business authorization remain required. Manual DZD's old TEST literal now compares
  deployment mode; its flag stays false in H8A. LIVE DZD deal funding is refused while
  its execution path is disabled.
- Mobile release startup now requires an explicit HTTPS API/KYC origin. The previous
  statement that `API_BASE_URL` had no fallback was incorrect: debug retains the
  emulator default, release does not. WebSocket derivation remains unchanged.
- Read-only Railway audit confirmed release `v1.0.0-rc.29+7c67093`, both providers
  TEST, Finance enabled, DZD false, email false, FCM enabled. SMTP configuration is
  empty/unverified. Runtime policy enables Stripe, Chargily/new checkouts and auto
  Stripe payouts. **77 pending email obligations** require review before H8B email
  activation; no messages were sent/cancelled. No provider request or Railway mutation.

Schema/migration/backfill: **NO**. Focused Python checks complete in seconds, including
guard/production-entrypoint tests, a PostgreSQL blocker/webhook/history regression,
synthetic LIVE-labelled DZD claim/flag regression, arrival-floor check, Ruff and one
Flutter release-origin test. Three-file Flutter analysis passed in 34.9 seconds;
broader mobile verification is delegated. Broad Finance/payment/auth/I1 compatibility, migration/
schema checks and any full Django run belong to Gemini. CI runs after Gemini passes;
merge/cleanup, TEST deployment and one deployed H5 integrity snapshot remain pending.
H8B and H8C are not executed. No LIVE provider call or real-money transaction occurred.

## Pre-H8 — Finance blocker visibility and frozen DZD identity (2026-09-12)

Implemented on `codex/pre-h8-finance-identity-hardening`, starting from
`8311cd1ba6d235a9e4858405a5a2ab91d26d9f74`. The contract and policy are documented
in [Pre-H8 Finance and identity hardening](PRE_H8_FINANCE_IDENTITY_HARDENING.md).

H5 payout drilldowns expose safe `block_reason`, `needs_attention` and nullable
`attention_owner` from the same backend evaluator used by mobile. Profile/setup
blocks no longer have to be inferred from payout status. The H5.2 queue presenter
consumes this field; its only remaining direct operational read is waiting time.
No template, CSS, navigation, financial metric or permission changes are included.
The Overview's aggregate attention count remains a later consumer change, with
H5 pagination/completeness explicitly required by this backend contract.

An originally bound DZD profile approved before funding remains valid when its
identity attestation gains a later successor. Existing immutable review and funding
timestamps provide the evidence; adverse review, revocation, KYC and evidence
checks still apply. New snapshots and current/replacement profiles retain current
identity requirements. Release, manual execution, mobile and the manual detail
approval projection agree. Destination, method version and frozen FX are unchanged.
There is no migration, schema/sqlc change, backfill or historical financial rewrite.

Local final gate: **160 PostgreSQL tests passed** (21 new hardening regressions,
26 H4 including concurrency, 28 H5, 40 H6A mobile, 34 H1 foundations and 11 H5.2
compatibility tests). Ruff, Django system checks and diff whitespace checks passed.
The existing local PostgreSQL cluster first required restart after an interrupted
shutdown; stale reusable fixtures then required one fresh task-specific test DB.
Those setup failures are not counted as passing tests. Final consolidated run:
1564.42 seconds; the full Django suite was not run locally.
Final mobile-copy compatibility review found that the existing client treats an
unknown blocking code as attention. Connected-balance deferral therefore remains
informational in Finance and null in mobile's blocker field. Its focused PostgreSQL
regression passed separately (1 test, 6.38 seconds); the changed files passed Ruff.
The earlier CI dispatch was superseded so the release gate covers this correction.
CI then found one I1A compatibility failure (1,904 passed): legacy payouts without
H1 snapshots were incorrectly assigned setup attention while awaiting arrival.
Readiness evaluation now requires snapshot/instruction evidence or an explicit
setup gate; operational gates still apply to legacy rows. The I1A regression and
all 21 hardening regressions passed together after this correction (22 tests).
The release gate is rerun for the corrected commit.

CI, exact main/deployment identifiers, runtime flags and the single deployed
read-only H5 reconciliation are recorded in the task's release report. No provider
money operation or real H7 record mutation is authorized by this implementation.
H8 remains unstarted.

## Phase 8F-H5.2 — Finance operator experience (2026-09-12)

**H5.2 PASS.** A ground-up information-architecture redesign of the Finance
experience. Authoritative documentation: [the H5.2 operator UX
specification](PHASE_H52_FINANCE_OPERATOR_UX.md). No file under
`apps/finance/control_plane/` was touched: no metric renamed, no definition
rewritten, no state machine altered, no permission widened.

- **The audit, measured.** The deployed H5.1 dashboard was 7,241px (8.0 screens)
  at 1440x900 and 14,814px (18.2 screens) at 375px, with 11 filter controls and
  63 money values above the first work queue, which sat 2,839px down on desktop
  and 6,783px down on a phone. Four tables scrolled sideways at 720-835px inside
  a 311px column. The first phone screen carried no financial information at all.
- **Five destinations replace one page.** Overview, Payouts, Manual DZD, Refunds
  & disputes, Reconciliation. `finance-dashboard` keeps its url name — the flag,
  the navigation and every bookmark address it; the page behind it changed.
- **Overview is five zones**: head/health/scope, needs attention, work queues,
  three amounts, recent activity. Health, attention, both queues and one-click
  entry to Manual DZD are above the fold at 1440x900, achieved by removing
  information rather than shrinking type.
- **Operator cohorts, not the bucket taxonomy.** H5's 25 operation stages are
  regrouped into five payout cohorts and four dinar cohorts; every stage lands
  in exactly one and none is dropped. The stages themselves are unchanged.
- **No invented totals.** An amount appears only where H5 published that exact
  figure; a cohort spanning two published figures carries a count and no amount.
  Counts may be grouped because H5's stages are disjoint. Null stays "Partial"
  or "Not available", never `EUR 0.00`.
- **One direct model read, fenced and documented.** `_operational_facts` reads
  `eligible_at`/`created_at` and `block_reason` for the payouts already on
  screen — a queue needs waiting time and blockers, H5 publishes neither, and
  neither is money. No figure on any page comes from it.
- **Reconciliation kept whole.** All six comparisons with differences and
  mismatched-row counts, ledger conservation, data issues, warnings, provenance,
  liability by state and by rail/funding, provider attribution, the metric
  dictionary and the stated limitations all moved intact to their own page.
- **Manual DZD detail.** Every H4.1 safety property preserved. The current
  required step is now stated above the context that explains it, and the
  breadcrumb returns to the queue cohort the operator came from — validated
  against the queue's own keys, never an echoed `?next=`. No "next payout"
  shortcut and no batch payment, deliberately.
- **Filters.** Eleven controls became three on the Overview; the rest moved to
  the queues where they apply. The full H5 filter form stays on the drilldown,
  which is the audit surface.
- **Responsive.** Queues are lists at every width, aligned into columns by CSS
  grid from 1080px and becoming cards below 760px. Nothing on an operational
  page scrolls sideways. At 375px the order is action, queues, money, health.
- **Permissions unchanged.** Finance and Super reach all five; Ops, Support and
  Trust reach none. With the flag off the five disappear and the raw Payouts,
  Refunds, Payout accounts and Ledger queues return, so the console never loses
  its route to a payout because a reporting flag is off.
- **Recent activity** reads the existing immutable `AdminAuditLog`; no new event
  model. Access events (evidence viewed, profile revealed) are excluded by
  design.

## Phase I1B — Early Arrival, Route Visibility & Delivery Lifecycle Mobile UX (2026-09-12)

**I1B PASS.** The Flutter/mobile half of Phase I1 completes the user-facing implementation of Early Arrival, Route Visibility, and Delivery Lifecycle separation. Authoritative documentation: [the I1B mobile UX specification](PHASE_I1B_JOURNEY_TIMING_MOBILE_UX.md).

- **Traveler Early Arrival Reporting Flow**: Affordance enabled strictly from server permissions (`deal.arrival.report_available == true`). Confirmation modal details early arrival scope and presents the explicit anti-abuse payout floor consequence (`earlyArrivalPayoutFloorExplanation`). POST `/api/deals/<id>/arrival/report` is dispatched idempotently. Pending state displays "Waiting for Sender confirmation".
- **Sender Review & Decisions**: High-visibility banner alerts sender of traveler's early arrival. Actions "Confirm arrival" (`POST /api/deals/<id>/arrival/confirm`) and "Decline" (`POST /api/deals/<id>/arrival/decline`) update state idempotently. Clear banners reflect confirmed or declined arrival without confusing arrival with delivery.
- **Strict Separation of Arrival & Delivery Security**: Traveler never receives or views delivery code (`traveler_can_view_delivery_code == false`). 30-minute post-pickup delivery code buffer remains locked and uncompromised.
- **Route Timeline**: Renders ordered carrying legs using the design system `RouteLine` component with departure and arrival timestamps, mode badges (FLIGHT/DRIVE), and frozen snapshot basis indicator (`funded_snapshot` -> "Frozen at booking").
- **Authoritative Server-Side Activity Lists**: Active and History deliveries lists use `activeDealsProvider` (`GET /api/deals?activity=active`) and `historyDealsProvider` (`GET /api/deals?activity=completed`). Delivered deals immediately depart Active Sending and reside in History.
- **Protection & Payout Floor Presentation**: Renders scheduled arrival floor and payout eligible instant from `protection.payout_floor` and explains that arriving early does not expedite payout release.
- **Notifications & Deep-Linking**: Handles channels `deal.arrival_reported`, `deal.arrival_confirmed`, and `deal.arrival_declined` routing to `OpenDeal(dealId)`.
- **Trilingual Localization & RTL Layout**: Fully localized in English, French, and Arabic. Zero RenderFlex overflows across small, standard, and large device viewports in Arabic RTL.
- **Verification**: 12/12 Phase I1B automated tests passing, 16/16 Phase H6B tests passing, 0 analyzer issues, formatting checked.

## Phase I1A — Journey timing, early arrival and the payout-floor contract (2026-09-12)

**I1A PASS.** The hard half of I1: post-delivery lifecycle semantics, a funded
arrival snapshot, an anti-abuse payout floor, the early-arrival request and
confirmation flow, the active-Sending fix and the sender's route projection. The
frozen contract for Gemini's I1B work is
[the I1A journey-timing contract](PHASE_I1A_JOURNEY_TIMING_CONTRACT.md).

Three facts that looked alike are now separate and stay separate: **the traveler
arrived**, **the parcel was delivered**, **the payout may be released**. A
confirmed early arrival does not deliver a parcel, does not release a delivery
code, does not start protection and does not pay anybody.

**Funded arrival snapshot.** Funding freezes the arrival basis inside the funding
transaction, beside the Phase 4 policy snapshot it already wrote.
`Deal.funded_scheduled_arrival_floor_at` holds the instant and
`Deal.arrival_snapshot` its provenance, policy version, timezone context,
Journey/leg basis, materiality threshold and the ordered carrying route. The
instant resolves most-specific-first from the accepted Match's own
`compatibility_snapshot["delivery_at"]` — the interpolated arrival the
compatibility decision was actually taken against — then the allocated legs'
latest `arrive_at`, then the matched end leg's. Nothing in the arrival or payout
path reads a Journey row after funding, so a leg time that moves under a live Deal
cannot move the floor, the route or the payout timing. A Journey edit is already
refused while a Deal exists; the snapshot is the wall that holds if one ever is
not.

**Payout floor.** Eligibility becomes
`max(delivery_confirmed_at + protection_window, funded_scheduled_arrival_floor_at)`,
read from two stored columns and recomputed from neither, with
`Payout.eligibility_basis` naming which gate bound. On-time and late deliveries
behave exactly as before — the full 48 hours from the actual delivery. A delivery
days earlier than the funded schedule no longer pays out days early. The release
gate closes the Deal out when protection expires and holds only the payout,
because the delivery contract is finished at that point; no `block_reason` is set,
because a Deal waiting on its own schedule is not the traveler's problem to fix.
The durable obligation is rescheduled to the exact floor instant rather than
retried on a generic backoff, so a five-day floor costs one wake-up and not
hundreds.

**Early arrival.** Materially early is one server-owned threshold — six hours —
snapshotted per Deal so a later change cannot reinterpret a running one. The
traveler reports; the sender confirms or declines; nothing self-confirms and an
answer cannot be reversed. `DealArrivalReport` is the audit row, with partial
unique indexes making one open claim and one confirmed claim per Deal a database
guarantee, so a retried POST resolves to the row the first attempt created.
Confirmation stamps `Deal.arrival_confirmed_at` and touches nothing else.

**Delivery-code security unchanged.** `traveler_can_view_delivery_code` is still
stated and still false, the 30-minute post-pickup buffer still applies, and a
confirmed early arrival reveals nothing.

**Active Sending.** `activity_state` (active / completed / cancelled) is decided
by the server on both the list row and the detail payload, with a matching
`?activity=` filter on `GET /api/deals`. `delivery_confirmed_at` rather than the
status column decides active vs completed, because `disputed` overwrites the
status and a dispute can be opened either side of a delivery; a refund outranks
the delivery fact. A delivered Deal leaves active Sending while its payout stays
fully readable in the payout projection.

**Sender route.** `deal.route` serves the ordered legs that carry this parcel,
from the frozen snapshot, with canonical places and scheduled times and nothing
else — no polyline, route metadata, airport metadata, proof, measured distance,
duration, capacity or flight number. Pre-funding surfaces are untouched and the
route rules are unchanged.

Three notification channels (`deal.arrival_reported`, `deal.arrival_confirmed`,
`deal.arrival_declined`), one inbox row and one push each through deterministic
idempotency keys, payloads carrying resource ids only. No new email template.

**Migration** `deals.0008_phase_i1a_journey_timing` is additive: three nullable
Deal columns, one table, four `DealEvent` kinds. Its backfill recovers a floor for
in-flight pre-I1A Deals from the immutable Match snapshot only, never from mutable
leg rows, and only where no release decision has been taken — so it cannot move an
already-eligible payout and cannot make any payout eligible earlier. Where nothing
is recoverable the floor stays null and the snapshot records `unavailable`; no
timestamp is invented, and a null floor reproduces the pre-I1A rule exactly.

Review corrected three pre-I1A finance fixtures that fabricated a delivery 72
hours in the past while leaving the funded arrival eight hours in the future.
Nothing read that column before, so the contradiction was invisible; the arrival
floor read it and correctly refused those releases. The fixtures now describe a
possible world rather than the gate being weakened. **Operational consequence: any
deliberate clock-shift of a Deal — an H7-style rehearsal control, a support fix —
must move `funded_scheduled_arrival_floor_at` with the other six lifecycle
timestamps.** `apps.deals.tests.phase4_factories.rewind_deal` already does.

The focused suite passes 63 tests on PostgreSQL, covering the snapshot and its
provenance, a Journey edit after funding, all four worked payout cases, the
material-early threshold, both idempotency paths, authorization for both parties
and an outsider, route order and privacy, delivery-code secrecy after a confirmed
arrival, the Finance hold still blocking, and the migration's own data step. The
full backend suite passes 1,873 with 34 skipped, including the H6A page-length
query-count guard. All six required CI jobs are green on
`4d8d715a5a051994c3ff0141ddc2041b52cf486a`, which is now `main` and is deployed as
`v1.0.0-rc.26+4d8d715` (Railway deployment
`cc9ecd21-3e70-4d32-b5e1-282913e03d4a`, SUCCESS). `/healthz` and `/readyz` return
200 with migrations current, `deals.0008_phase_i1a_journey_timing` applied, and
gunicorn, the kyc gRPC listener, the four Go HTTP services, the FCM consumer, the
finance worker and the reservation releaser all started with no error line. The
three arrival routes answer 401 rather than 404 on the deployed service. Stripe
TEST, Chargily TEST, `PAYOUT_DZD_EXECUTION_ENABLED` false, Finance dashboard
enabled, email disabled.

No money was moved for this phase. I1A created no Stripe or Chargily operation,
no Transfer, no bank payout and no dinar settlement: H7 already proved money
movement, and the release gate this phase changed can only refuse earlier than it
used to, never pay sooner. **The post-deployment H5 integrity snapshot was not
taken**: it lives behind an operator login on `/admin/finance/control-plane/`,
the production database has no public proxy, and signing in with a password is
outside what this session does. That is an access limitation, not a clean result —
the owner should open that page and confirm `integrity = ok` with every difference
at €0.00. What can be said without it: the migration writes only
`funded_scheduled_arrival_floor_at` and `arrival_snapshot` on Deal rows, touches
no `Payment*`, `Payout*` or `Ledger*` table, and creates no ledger entry, so there
is no mechanism in this change by which a financial total could move.

No LIVE Stripe or Chargily operation, no real DZD transfer, and no H8 work. The
H7 identity-attestation MINOR remains separately tracked as a pre-H8 issue and was
deliberately not touched here. No BLOCKER and no MAJOR finding. I1B and H8 were
not started.

## Phase 8F-H7 — Full TEST payout rehearsal and release validation (2026-09-11)

**H7 PASS.** A controlled end-to-end TEST rehearsal of the whole payout system on
the deployed service, from `f6db163` with no source change required. Full evidence
is in [the H7 rehearsal record](PHASE8F_H7_FULL_TEST_PAYOUT_REHEARSAL.md).

Two funded Deals were driven through complete lifecycles against release
`v1.0.0-rc.25+c73a4fc` on `https://shiptrip-production-f7f7.up.railway.app`, and
both reached `paid`. Stripe TEST, Chargily TEST, email disabled, Finance dashboard
enabled. No LIVE operation and no real dinar transfer.

Path A (`ST-6` / `PAYOUT-6`, Traveler `TR-14`): €58.75 paid through the
application's own Stripe Checkout Session, captured once by a signature-verified
`checkout.session.completed`. Routing froze to Stripe EUR on method version 2 and
connected account `acct_1UDSCo…`. Protection measured exactly 172,800 seconds and
refused release while open. The deployed finance worker then did the rest
unattended: one platform Transfer `tr_3UEbSe…` for 4,700 cents, one connected bank
Payout `po_1UEbzs…` to `ba_1UDSht…`, paid at 21:28:37. Award, Transfer and bank
payout are the same 4,700 cents with no deduction; three balanced ledger
transactions leave the payable untouched until settlement.

Path B (`ST-7` / `PAYOUT-7`, Traveler `TR-52`): 19,250.00 DZD paid on a real
Chargily TEST checkout, captured once by a signature-verified `checkout.paid`
after two earlier attempts had legitimately failed and expired. Routing froze to
manual DZD on method version 10 / profile revision 2, FX 280,000,000 micros from
business settings v9, settlement exactly `ceil(5500 × 280 / 100) = 15,400` DZD
under `ceil_whole_dzd_v1`. The Finance workflow ran over the deployed HTTP API —
prepare, begin, synthetic receipt upload, confirm settled — reaching `paid` with
`sent_at` and `paid_at` both preserved. A second operator was refused at both
prepare (400) and begin (403).

Immutability held in both directions: preference changes after funding left both
payouts on their frozen rails, and a replacement DZD profile (version 13 /
revision 3) did not move `PAYOUT-7` off version 10 / revision 2.

Idempotency and race safety: both providers' events redelivered as HTTP 200
duplicates with one stored row, no new ledger entry and no new notification;
`execute_payout` on the settled payout returned `PayoutBlocked: Terminal payout`;
an `admin_refresh_payout` re-read Stripe and produced no second Transfer, bank
payout or disbursement; the DZD confirm repeated idempotently at state version 9;
a Finance hold blocked release with `finance_hold_active` and cleared cleanly.

Seventeen payout notifications across both Travelers carry seventeen distinct
`event_id` values, and a scan for Stripe object ids, `stripe.com` URLs and
CCP/RIP-shaped data returned zero matches. The H5.1 dashboard tracked both objects
through every bucket and shows them settled at €47.00 / 47.00 EUR and €55.00 /
15,400 DZD at 1 EUR = 280 DZD, beside the H4 object still frozen at 260.

One H5 snapshot after both paths: `integrity = ok`, applied funding €512.88 =
€512.88, finalized refunds €0.00 = €0.00, paid settlements €282.00 = €282.00,
traveler liability €60.00 = €60.00, platform recognition €85.50 = €85.50, every
difference €0.00, zero row mismatches, zero unbalanced transactions, no warnings.
The global ledger sums to zero across 71 entries in 32 transactions. Totals moved
because H7 created real TEST transactions; the contributing rows agree exactly.

Two deliberate, disclosed test controls. Each Deal's six lifecycle timestamps were
shifted back a uniform 72 hours after its protection state had been verified, so
every interval — including the 48-hour window itself — was preserved and only made
to have already elapsed; no status, amount, rate, payout, ledger or provider record
was touched. `PAYOUT_DZD_EXECUTION_ENABLED` was set true so the manual workflow
could run through the real API, then restored to false; both redeploys of the same
release returned `/healthz` and `/readyz` 200 with all workers running, and every
payout, provider, email and dashboard flag is back at its pre-H7 value.

Returned and failed payout behaviour is **simulated test coverage, not
real-provider evidence**: six passing tests (`TestBankPayoutFailure` plus the two
H6A returned-payout mobile tests). `payout_returns` is €0.00 with zero rows — no
returned state was fabricated. Mobile UI smoke reused the existing H6B suite, 16
of 16 passing including Arabic RTL; no new APK was built.

One MINOR finding, reported and not fixed: a superseded identity attestation
retroactively invalidates the approval of an already-funded manual payout's frozen
profile revision, blocking it as `payout_setup_required` — a reason that
misdescribes a profile which is complete and approved, and which the Traveler
cannot clear alone. Money is never at risk and the frozen destination never moves;
a Finance operator recovers with one audited re-review, which is what was done
here. The successor rule is deliberate H1/H4 identity anti-abuse design, so the
remedy is a product decision for the payout identity owner rather than a bug fix.
No BLOCKER and no MAJOR finding. I1 and H8 were not started.

## Phase 8F-H6B — Traveler mobile payout UX (2026-09-11)

Implemented complete traveler mobile payout experience in Flutter consuming the frozen H6A backend contract (`docs/PHASE8F_H6A_MOBILE_PAYOUT_CONTRACT.md`, backend commit `c73a4fc`, release `v1.0.0-rc.25+c73a4fc`).
- **Domain & State**: Additive domain models (`PayoutPreference`, `EurPayoutState`, `DzdPayoutState`, `PayoutDisplayState`, `PayoutRail`, `PayoutMethodsSummary`, `PayoutMobile`, `PayoutHistoryPage`, `PayoutListItem`). Riverpod providers for methods, paginated history, and live detail, wired into `refreshVolatileState()`.
- **Payout Methods Screen**: Preference selection (`eur_only`, `dzd_only`, `both`) with optimistic locking revision tokens and future-scope notice. EUR Stripe card with status pill, hosted onboarding / dashboard via `url_launcher`, and app lifecycle observer for auto-refreshing readiness on return. DZD CCP / BaridiMob card with masked account numbers and dynamic action triggers.
- **DZD Setup Screen**: Strictly 6 inputs (`first_name`, `last_name`, `ccp_number`, `ccp_key`, `rip`, `crossed_cheque_photo`). Zero NIP field anywhere. Mandated cheque photo copy in FR/AR/EN. Form uses `SingleChildScrollView` to prevent field recycling and ensure complete validation.
- **Payout Detail Screen**: Canonical EUR amount, snapshotted DZD amount and frozen rate formula (`1 EUR = X DZD`), server-authoritative display states, safe blocking reasons, and contextual action buttons.
- **Payout History**: Paginated list displaying EUR and DZD amounts, status pills, and direct item navigation to detail.
- **Delivery Screen**: Integrated `deal.payoutSummary` into traveler delivery flow, presenting real-time payout status, amounts, rate, and method setup shortcuts.
- **Deep Linking & Notifications**: Route paths `/profile/payout-methods`, `/profile/payout-methods/dzd`, `/payouts/:reference`. Push notification routing handles `OpenPayoutDetail` and `OpenPayoutMethods`.
- **Quality Gates**: All 9 widget/flow tests in `mobile/test/phase8fh6b_payout_screens_test.dart` pass. Static analysis passes cleanly with 0 issues (`flutter analyze`). Zero regressions in existing test suite (`money_test.dart`, `phase8fc_payment_rails_test.dart`, `phase8fd_push_test.dart`).

## Phase 8F-H6A — Mobile payout contract (2026-09-11)

Implemented additive `h6a.v1` summary, atomic three-value preference PATCH,
owner-only payout detail, optional paginated history, and Traveler-only Deal
payout projection. H2/H4 remain readiness authorities; funded destination and
FX snapshots remain unchanged. Existing payout notifications gain transactional
inbox persistence and deterministic IDs; profile review decisions reuse the
same channel. No schema/migration or Flutter changes, no provider money calls.

Review corrected one real defect before release: the mobile read model derived a
returned bank payout from the platform Transfer's `PayoutAttempt`, which H3 puts
back to `accepted` on a return and never marks `returned`. The EUR bank stage now
reads `StripeDisbursementAllocation.disbursement.status` — H3's authority — so a
paid-then-returned payout maps to `needs_attention` / `payout_returned` while the
`paid_at` history and the restored obligation stay exactly as H3 recorded them.
The financial state machine itself is untouched; H6A only consumes it. History
rendering was also made bounded: dispute, hold and setup facts are read once per
page and DZD profile verdicts memoised, so page length no longer drives queries.

The focused PostgreSQL suite passes 40 tests, including a regression that fails
against the previous Transfer-derived mapping and a page-length query-count
guard; a consolidated compatibility run over the shared payout, deal and
notification read paths passes 280. All six required CI jobs are green on
`c73a4fc20165283153fb45909c8f31fbcc2345ab`, which is now `main` and is deployed
as `v1.0.0-rc.25+c73a4fc` (Railway deployment `e996c8b0-ffa9-47aa-93f8-eabac5865d83`,
SUCCESS). `/healthz` and `/readyz` return 200 with migrations current, the
finance worker and reservation releaser running, Stripe and Chargily in TEST,
email disabled, the Finance dashboard enabled, and the EUR/DZD execution flags
unchanged. A bounded deployed check with two synthetic QA travelers confirmed
the summary, preference PATCH, safe DZD projection, detail, history, owner
isolation and unauthenticated refusals, with no provider identifier or
plaintext DZD value anywhere in the mobile surface. Gemini's authority is
[the mobile payout contract](PHASE8F_H6A_MOBILE_PAYOUT_CONTRACT.md).
Transport callback crash can still miss a push, while the payout inbox survives;
H6B UI and I1 delivery-list lifecycle work remain separate.

Latest backend phase: **Phase 8F-H2.5 PASS; H3 prerequisites satisfied**.
H1/H2 and the retry repair remain deployed at
`dcb8c52f02fe20efb8d7409f52fd2b6ed5a2668b` (`v1.0.0-rc.14+dcb8c52`).
Final durability deployment `6ee72bc8-137d-48ef-ba85-2d7c6bc45829` reached SUCCESS.
Health/readiness 200; zero pending migrations. H3 was not started.

Synthetic Traveler 14's single TEST FR account `acct_1UDSCoKWXRqQfWCd` is
**ready**: transfers active, details submitted, payouts enabled, EUR bank present,
manual schedule and empty requirements. Both failed intents remain auditable.
The owner completed hosted onboarding and confirmed Express Dashboard access
using links from ShipTrip's authenticated backend. No hCaptcha bypass occurred.
Connected account/capability/bank events have valid signatures and correct TEST
scope, safe payload storage and duplicate safety before/after redeploy.
Real-account isolation, DZ refusal, ready-state masked Finance visibility and
Support/Ops denial pass. Existing EUR 3 Checkout remains applied exactly once.
See [H2.5 verification report](PHASE8F_H25_TEST_ACTIVATION_VERIFICATION.md).

Connect and payout profiles are enabled for FR only. All payout execution flags,
finance dashboard and email remain disabled. Stripe and Chargily remain TEST.
No Transfer, bank Payout, reversal, cancellation, Chargily money or LIVE mutation;
EUR 60 QA payout remains unpaid. H3 prerequisites means readiness to implement
H3, not authorization to execute payouts. The deployed retry fix passed all six
CI jobs; this final continuation required operational verification and docs only.

Product gap (owner-reported): the current mobile APK payout page only shows
"No payouts yet" and lacks a "Set up payouts / Continue Stripe onboarding"
entry point. Tracked separately; no mobile implementation or rebuild in H2.5.
Prior historical reconciliation-job and gateway runtime-inspection findings are
retained in the report for separate follow-up.

Current phase: Phase 5 **IMPLEMENTED / DEVICE REVIEW PENDING**; Phase 5C visual restoration **IMPLEMENTED / HARDWARE QA PENDING**; Phase 6B **IMPLEMENTED / NATIVE-LANGUAGE, EMAIL-CLIENT AND LEGAL REVIEW PENDING**; Phase 6C **IMPLEMENTED / EXTERNAL SENDING INACTIVE**; Phase 6D mobile communication-language integration **IMPLEMENTED**; Phase 7A production hardening **IMPLEMENTED / EXTERNAL ACTIVATION PENDING**; Phase 8A mobile reliability **IMPLEMENTED / RELEASE-MODE HARDWARE QA PENDING**; Phase 8B authoritative geography catalogue **IMPLEMENTED**; Phase 8C canonical location UX and locality matching **IMPLEMENTED / DEVICE REVIEW PENDING**; Phase 8C UX review pass **IMPLEMENTED / HARDWARE QA PENDING**; Phase 8D admin rebuild, 8D-R matching lock repair, 8D-F finance deadlock repair and 8D-V visual pass **IMPLEMENTED**; Phase 8E integration and private release candidate **IMPLEMENTED / OWNER DEVICE QA AND PROVIDER-MODE READ PENDING**; Phase 8F-A journey UX and flight-proof repair **IMPLEMENTED / RELEASED**; Phase 8F-B parcel posting UX, validation flow and required item photo **IMPLEMENTED / RELEASED**; Phase 8F-C provider/storage integration **IMPLEMENTED / RELEASED**; Phase 8F-D real phone push notifications **IMPLEMENTED / RELEASED, SERVER-SIDE FCM ACTIVE, HARDWARE QA PENDING**
Latest repair phase: Phase 8F-F6 final consolidation **IMPLEMENTED / RELEASED, OWNER DEVICE QA PENDING** — F1–F5 consolidated as `v1.0.0-rc.9+b3bad99`, deployed to production and built as one private profile ARM64 APK; physical phone push receipt remains unproven and is the owner's step.
Overall status: Phase 1–4 backend lifecycle work remains complete and the V1 delivery lifecycle runs end to end. Money is
server-authoritative and double-entry ledgered, every cross-domain transition
follows one global lock order, the traveler can never read a delivery code, the
delivery code stays sealed for 30 minutes after pickup, payout waits 48 hours
and is frozen by any active dispute, and every delayed obligation is a
PostgreSQL row rather than a timer. The Phase 5 Flutter V1 rebuild is now
implemented against the real V1 contracts: the client uses no retired endpoint,
computes no authoritative money, and cannot put a delivery code in front of a
traveler. `flutter analyze --fatal-infos` is clean and the mobile suite passes.
What remains before Phase 5 can be called finished is rendering on real
devices — every layout claim is currently backed by widget tests at real device
metrics rather than by hardware.

## Completed

- V1 product specification installed
- Codex rules installed
- Claude rules installed
- Phase 1A multi-perspective audit completed (`docs/PHASE1_AUDIT.md`)
- Core-domain/migration ADR accepted (`docs/decisions/0002-v1-core-domain-and-migration.md`)
- Immutable Location model/API with public/coarse privacy boundary
- Journey, ordered FLIGHT/DRIVE legs, private flight proof, KYC/proof publication gates, and active Journey search
- DeliveryRequest V1 Location/timing/decimal parcel/EUR/safety contract
- ProductRequest and legacy Trip/DZD/traveler-first public writes retired with history preserved read-only
- Versioned business settings and server-authoritative EUR-cent Offer economics
- Sender-first Offer/counter/accept services with immutable economic snapshots
- Deal, DealTermsSnapshot, DealEvent, and transactional per-segment capacity allocations
- Breaking API/Flutter contract handoff (`docs/PHASE1_API_CHANGES.md`)
- PostgreSQL schema regenerated with normalized drift clean
- Independent security/API, database/concurrency, and contract/regression reviews completed and valid findings fixed
- Current Phase 2 verification: SQLite 303 passed/39 skipped and PostgreSQL 308
  passed/34 skipped; Django checks, migration drift, Ruff, and schema repeat-dump
  stability pass
- Go build, vet, and unit tests pass; the race gate remains assigned to Linux CI
- Provider-neutral routing/geocoding contract with validated/cache-namespaced
  results, bounded external calls, deterministic fakes, status API, and explicit
  unavailable/spatial-fallback behavior
- Trusted airport-coordinate provenance and transactional reviewed-CSV import;
  no fabricated legacy coordinate backfill
- Ordered multi-leg FLIGHT/DRIVE sub-route matching, alternate-anchor search,
  covered-leg proof/trust gates, DRIVE detour distance/time, carried-subroute
  distance, and internal rejection explanations
- Versioned Phase 2 pricing: chargeable/volumetric weight, distance bands,
  global floor, minimum/recommended reward, urgency/detour adjustments, EUR-cent
  commission, and immutable Offer/Deal/Match snapshots
- Deterministic post-compatibility ranking with a sender-request boost hook only;
  no paid boost product
- Capacity-safe acceptance revalidated under PostgreSQL row locks, including
  per-segment allocation, concurrent last-capacity rejection, and no partial
  Deal/Offer/allocation state
- Route-provider calls complete before negotiation row locks; locked
  revalidation uses frozen preflight outcomes and fails closed on changed route
  inputs
- Acceptance serializes KYC, Journey-wide approved flight-proof, and account
  eligibility witnesses through Deal commit; PostgreSQL revocation-race tests
  cover both KYC and proof rows
- Database-backed pending-payment reservation expiry, idempotent release,
  pre-funding Deal cancellation, safe Journey cancellation, and audit events
- Phase 2 discovery/quote/explanation/API handoff and operational notes
  (`docs/PHASE2_MATCHING_PRICING.md`)
- Phase 2 migrations applied and reverse/forward rehearsed on PostgreSQL 16;
  SQL schema contract regenerated with normalized repeat-dump stability
- Discovery query-count/performance regressions pass at 24 candidates (three
  queries per direction, zero exact-node route calls, bounded cached misses),
  with PostgreSQL p50/p95 and index plans recorded in the Phase 2 handoff

### Phase 2B review fixes

- Public/internal split for every matching representation
  (`apps/matching/public_contract.py`). The internal compatibility, pricing,
  ranking and policy snapshots stay persisted for audit and admin, and are no
  longer serialized to a party
- Pre-funding exact-location reconstruction closed: route positions, exact
  detour metres, partial routed components, interpolated pickup/delivery
  instants, per-leg capacity and ranking factors are removed from every
  counterparty payload and replaced with detour/distance bands, a covered-leg
  summary and leg-schedule windows
- Adversarial privacy regression that runs the actual inference attack from an
  off-corridor pickup, with the internal admin payload as a control that must
  still be solvable
- `POST /matches/quote` is a narrow sender contract; the internal explanation
  stays behind `IsAdminUser` on `GET /matches/explain`
- Structured domain failure contract: distinct machine codes for
  journey/request/offer/match state, `rejection_codes`,
  `minimum_reward_eur_cents`, `journey_leg_ids`; an unmapped exception is
  `internal_error`/500 instead of a mislabelled business-settings outage
- Server-declared `awaiting_party` / `awaiting_user_id` / `allowed_actions` per
  caller on every Offer representation, with mutations still authoritative
- Discovery candidates carry `start_leg_id`, `end_leg_id` and a safe covered-leg
  summary at zero additional queries per candidate
- Offer/Deal terms serialize the agreed economics only; ranking weights, boost
  parameters, detour limits and scan caps stay internal
- V1 EUR offers no longer serialize legacy DZD economics; legacy offers and the
  database are unchanged
- Journey legs publish a distance band to non-owners instead of the exact routed
  distance and duration (found while auditing, same defect class)
- `/api/parcels/open` rejects retired IATA filters with 400 instead of returning
  a silently impossible empty V1 result
- `DeliveryRequest.traveler_reward_eur_cents` is documented and exposed as
  `sender_proposed_reward_eur_cents`: sender intent, never an agreed price
- Decline and withdraw both terminate a Match as `CANCELLED`; `EXPIRED` is
  reserved for system-driven endings
- Phase 2B verification: SQLite 339 passed/39 skipped and PostgreSQL 344
  passed/34 skipped; Django checks, migration drift, Ruff, schema contract
  stability, Go build/vet/test, and Flutter format/analyze/test all pass

### Phase 2C — remaining Phase 2B minors closed

- Decline and withdraw speak the same structured V1 domain-error contract as
  propose/counter/accept: `not_authorized`, `offer_not_pending`,
  `match_not_pending`, `product_request_retired`, each with the offending
  status as a structured field. No V1 negotiation failure returns prose only
- Location privacy can no longer be reduced by a commercial settings change.
  `PUBLIC_DISTANCE_BAND_MAXIMA` is the privacy ladder, the published band labels
  are derived from it, and a settings revision whose pricing distance bands
  subdivide one of those buckets is refused at activation and again on every
  read (`pricing_bands_reduce_location_privacy`). The published
  `distance_band_base_cents` therefore cannot resolve a carried distance more
  finely than `matched_distance_band` admits
- `covered_legs` is a key-level allowlist in both directions: the internal
  builder and the public projection are both driven by
  `PUBLIC_LEG_SUMMARY_FIELDS` / `PUBLIC_LOCATION_SUMMARY_FIELDS`, so a field
  added to the internal leg summary is invisible to a counterparty by default,
  including inside a snapshot persisted by an older build

## Phase 3 — payments, posting deposit, providers, payouts

Full engineering detail in `docs/PHASE3_PAYMENTS.md`.

- `PaymentOrder` (canonical EUR obligation) / `PaymentAttempt` (one provider
  attempt) replace the legacy one-PaymentIntent-per-Offer model. Legacy
  `apps.payments` rows stay untouched, keep serving legacy flows, and remain
  firewalled from V1 Deals; no legacy DZD payment is reinterpreted as EUR
- Money is integer EUR cents with no floating point anywhere. FX is stored at
  micro precision and snapshotted onto the attempt that used it
- Order money and status are **recomputed** from the order's own attempts and
  refunds rather than incremented, so a replayed event converges instead of
  double-counting. Over-collection, over-refund, double deposit credit, and a
  released payout without eligibility are all refused by database constraints,
  not only by application code
- Posting-deposit mode: `clamp(10% of the recommended sender total, EUR 3,
  EUR 7)`, server-calculated, snapshotted. A request is created
  `awaiting_deposit` and becomes discoverable only when a reconciled payment
  says so; the expiry refund is armed in the same transaction as publication
- The deposit is credited into the accepted Deal's balance, never charged twice,
  and is returned on unmatched expiry, on sender cancellation before an accepted
  offer, and — after a defect found in review — when an accepted Deal expires
  unfunded
- Stripe: EUR checkout against the documented REST contract, manual
  `Stripe-Signature` verification, `Idempotency-Key` on every mutation,
  third-party guest payer, and a payout-capability lookup that never infers a
  capability from a country
- Chargily: DZD settlement of a canonical EUR obligation at an immutable
  snapshotted rate, with separate switches for "disabled" and "no new
  checkouts". It has no refund API, so its refunds are operator-settled through
  an audited admin route rather than faked
- Guest payer: `secrets.token_urlsafe(32)`, hash-only storage, single use,
  expiring, revocable, uniform 404 on every rejection, and a payload containing
  amount, currency, a generic description and an expiry — no party, parcel, deal
  or identifier of any kind
- Append-only double-entry ledger with five accounts and six recorded facts.
  Every transaction sums to zero; corrections are new linked transactions and
  history is never rewritten
- `ScheduledJob` is the durable obligation store for delayed financial work,
  claimed with `FOR UPDATE SKIP LOCKED`, retried with backoff, and requeued
  after a worker death. Redis is never the record
- Payout architecture exists and cannot release: Phase 3 has no code path out of
  `not_eligible`, and `fin_payout_release_requires_eligibility` makes that
  structural. Manual settlement records actor, reference, currency, amount and
  rate, and is refused until Phase 4 releases the payout
- MOCK cannot function as a production rail: the registry refuses to construct
  it without an explicit deployment opt-in, production refuses to boot with that
  opt-in set, and nothing anywhere falls back to it from a misconfigured real
  provider
- Independent security and finance-state reviews run; both valid findings fixed
  with regression tests (trapped deposit credit, unreachable manual refund
  settlement), plus four defects found by our own verification: a Decimal
  ceiling-division bug in FX conversion, a PostgreSQL `FOR UPDATE` outer-join
  failure, a lock-order deadlock between refund and reconciliation, and
  `payment.captured` being published for failed attempts
- Phase 3 verification: SQLite 596 passed/53 skipped; PostgreSQL 615 passed/34
  skipped including 14 financial concurrency tests; migrations rehearsed forward
  and reverse on PostgreSQL 16; schema contract regenerated with repeat-dump
  stability; Ruff, Django checks and migration drift clean; Go build/vet/test
  clean; Flutter format/analyze/test clean

## Phase 3B — financial correctness, lock order and durable recovery

Closes every BLOCKER and MAJOR from the Phase 3 Claude review gate below. Full
engineering detail in `docs/PHASE3_PAYMENTS.md` sections 6a, 11 and 12.

- **One global lock order, declared in `apps/core/financial_locks.py`.**
  Request -> Match -> Offer -> Journey -> JourneyLeg -> eligibility witnesses ->
  Deal -> DealLegAllocation -> PaymentOrder -> PaymentAttempt ->
  PaymentProviderEvent -> PaymentRefund -> Payout -> ledger -> ScheduledJob.
  Three helpers implement it (`lock_request_graph`, `lock_deal_aggregate`,
  `lock_payment_order_aggregate`) and payment reconciliation, Deal funding,
  grace expiry, Deal cancellation and request cancellation all enter through
  them. Two rows of the same type are always taken in ascending id
- **The `PaymentOrder` <-> `Deal` cycle is removed**, not retried around.
  `reconcile_attempt` takes the complete domain aggregate before any finance
  row, so payment and grace expiry approach the graph from the same direction.
  The original stranded-payment reproduction (12 rounds of payment racing grace
  expiry, 2 of which used to deadlock and lose the money) is now a repeated
  stress test that asserts a single coherent terminal state every round
- **The `PaymentOrder` <-> `ParcelRequest` cycle is removed.** Request
  cancellation is a transactional domain service
  (`apps/parcels/services.py::cancel_delivery_request`) that locks the request
  graph before its orders and decides the refund from locked financial state
  instead of an unlocked read of `paid_eur_cents`
- **Provider events have a durable processing lifecycle**: `received`,
  `processing`, `applied`, `ignored`, `retryable`, `failed`, with
  `processing_attempts`, `next_retry_at`, `last_error_code/message`,
  `processed_at`, a `payload_fingerprint` that catches a provider reusing an
  event id, and a `normalized_event` sufficient to replay reconciliation after
  a crash. Uniqueness still prevents a duplicate economic effect; it no longer
  suppresses an effect that never happened
- **A committed event always has a live obligation to finish.** The
  `provider_event_process` job is created in the same transaction as the event,
  re-armed on every retry, and re-armed by a redelivery *before* the inline
  attempt — so a process killed mid-apply still leaves the work scheduled
- **External money reconciliation outlives business cancellation.**
  `cancel_order` closes the collection window and cancels only `attempt_expiry`
  jobs; `provider_reconcile`, `provider_event_process` and `refund_reconcile`
  survive. A provider that settles after the Deal expired or the request was
  cancelled is recorded truthfully, flagged `is_unapplied`, ledgered, and given
  a refund obligation — and does not revive the Deal or restore capacity
- **Every non-terminal refund is re-driven.** `refund_reconcile` is a real job
  kind with backoff and a stable provider idempotency key. A remote refund that
  succeeded before a local crash is rediscovered rather than re-issued (one
  external refund from two calls, asserted). A rail that has failed
  `REFUND_MANUAL_ESCALATION_ATTEMPTS` times sets `requires_manual_action` and
  joins the operator queue while the automatic retries continue
- **No provider HTTP call runs under a financial lock.** Checkout, checkout
  recovery, refund settlement and provider polling all use record-intent ->
  commit -> call -> reconcile. `request_refund` defers the provider call to
  `transaction.on_commit`, so a refund raised inside payment reconciliation or
  cancellation cannot hold domain locks across the network
- **Deployment cannot select development settings by accident.** `manage.py`,
  `config/wsgi.py`, `config/asgi.py`, both Dockerfiles, both Railway service
  files and the combined Railway launcher all name `config.settings.prod`
  explicitly. New tests boot the real production entrypoint in a clean
  interpreter and assert it *refuses to start* with
  `PAYMENTS_ALLOW_MOCK_PROVIDER`, `PAYMENTS_MOCK_WEBHOOK_ENABLED` or
  `PAYMENTS_LEGACY_MUTATIONS_ENABLED` set, or with no public base URL
- **The legacy mock rail is firewalled, not merely unused.**
  `PAYMENTS_LEGACY_MUTATIONS_ENABLED` (default false, refused in production)
  gates `choose_provider`/`get_provider` and every legacy mutation view; the
  unauthenticated legacy mock webhook answers 404. A V1 Deal or Offer gets its
  own `v1_deal_payment_not_available` refusal before the blanket retirement
  gate, so the client can tell "wrong rail" from "API gone". Historical rows
  are untouched and still readable
- **`Offer.economics_version` has no creation default.** A new V1 Offer states
  `v1_eur` explicitly; an Offer created without a version is an `IntegrityError`
  against `offer_economics_consistent`, not a silent legacy DZD price
- **Financial conservation is asserted against the provider, not the
  database.** `MockGateway` keeps its captures in module-level dictionaries
  Django never writes to; the race and recovery tests capture the provider
  session id before the race and assert local accounting against the rail's own
  record, so a payment lost to a rollback fails the test instead of agreeing
  with itself
- **Concurrency test quality.** Every future is joined, every worker exception
  propagates, and the two remaining either-branch assertions were replaced with
  enumerated terminal outcomes (`test_accept_and_counter_share_one_lock_order`
  now asserts the full state the winner implies; the grace-expiry race asserts
  the attempt succeeded unconditionally, because the provider charged before
  either thread started)
- **Crash/recovery points covered by local fault injection**: after event
  persistence before financial application, after attempt success before order
  recompute, after remote refund success before local commit, after a
  ScheduledJob claim before completion, and a killed worker mid-apply

### Phase 3B takeover repairs

Codex stopped mid-task. Three defects in its working tree were repaired before
anything else could be verified:

- `apps/core/tests/test_phase1_migrations.py` created a historical `Offer` with
  `economics_version`/`currency`, which matching.0002 does not have. `setUp`
  raised, so `tearDown` never restored the schema, and the shared test database
  stayed migrated backwards — 14 later `TransactionTestCase` classes failed with
  "no such table". The kwargs are gone (Phase 1 backfills those defaults, which
  is what the test asserts) and the restore is now an `addCleanup` registered
  before the backwards migration, so a failing `setUp` can no longer poison the
  rest of the suite
- `apps/matching/tests/test_v1_matching.py` had a new test header inserted into
  the middle of `test_sender_proposes_first_with_frozen_eur_terms`, orphaning
  its second half against an undefined `offer`. The original test is restored
  and the economics-version test is now standalone
- The legacy retirement gate ran before the V1-specific refusal, so a V1 Deal
  got 410 `legacy_payment_retired` where the contract (and the existing test)
  expects 409 `v1_deal_payment_not_available`

### Phase 3B verification

- SQLite: 650 tests, 591 passed / 59 skipped, 0 failures. PostgreSQL: 650
  tests, 616 passed / 34 skipped, 0 failures
- PostgreSQL finance + deals: 273 tests clean, including 20 financial
  concurrency tests and 14 crash/recovery tests — among them the 12-round deal
  payment/cancellation stress and the 8-round parcel payment/cancellation
  stress
- Repeated stress: three consecutive PostgreSQL rounds of
  `test_concurrency` + `test_recovery` + `apps.deals` (40 tests each) clean
- Ruff, `manage.py check`, `makemigrations --check` clean; no new migrations, so
  the committed SQL schema contract is unchanged
- Go build, vet and tests clean
- **Not run on this host**: the `-race` Go gate (no CGO toolchain), the
  docker-based `task check-drift` (no Docker), and the Flutter
  format/analyze/test gate (no Flutter SDK installed). No Flutter file was
  changed in Phase 3B
- Stripe and Chargily remain **CODE-CONTRACT VERIFIED**. No credentials exist
  and no live or sandbox provider call was made
- Phase 4 was not implemented and no Phase 4 behaviour was added

### Phase 3B residual findings (MINOR, legacy-only)

- `apps/payments/views.py::PaymentIntentRefundView` still performs its provider
  call inside a row-locked transaction. It is historical shape and unreachable
  in production: the legacy retirement gate refuses before it, and production
  refuses to boot with that switch set. Left as-is rather than restructuring a
  retired engine
- `apps/verification/services.py` locks `HandoverCode` before `Match` while
  legacy payment paths lock `Match` first. Legacy-only — V1 handover is refused
  with 409 `v1_deal_handover_not_available` — and handover is Phase 4's to
  rewrite
- `activate_business_settings` locks the candidate revision and then the active
  one. Reviewed and **not** a cycle: `core_settings_one_active` is a partial
  unique index, so there is at most one active row and all concurrent
  activators wait on the same second row
- The test suite logs Redis connection timeouts wherever `redis_bus` is not
  patched. Publishing is already fail-open and audited, so this is test noise
  and runtime slowness, not a correctness issue
- A provider that reuses an event id with a *different* signed payload marks
  the event `failed`, but the original delivery's `provider_event_process` job
  may still be pending and will then apply the **original** normalized event and
  move the row to `applied`. Reviewed and deliberately left: the original event
  was signature- and amount-verified, applying it exactly once is the correct
  financial outcome, and the alternative would strand it. The status transition
  is the only confusing part

## Phase 4 - handover, protection, disputes, cancellation, ratings, boosts

Full engineering detail in `docs/PHASE4_HANDOVER_DISPUTES.md`.

### Legacy handover audit - nothing was reused

`apps/verification` was audited before anything was written and found unusable
for V1 Deals on six independent counts, any one of which would have been
disqualifying: it hangs off a `Match` rather than a Deal; it locks
`HandoverCode` *before* `Match`, inverting the global order; it publishes the
plaintext code on the Redis bus to **both** parties, which for a delivery code
means straight to the traveler and into their database inbox row; it issues the
delivery code immediately on pickup with no safety buffer; its codes carry about
20 bits of entropy; and it settles the legacy DZD wallet with no protection
window and no dispute freeze. It keeps serving its historical rows, stays
refused for V1 (409 `v1_deal_handover_not_available`), and no migration moves a
legacy row into the new tables.

### Deal lifecycle

- `apps/deals/lifecycle.py` is the state machine and the only writer of a Deal
  lifecycle field. Every `apply_*` takes an already-locked aggregate, is
  idempotent, and reads its deadlines from the Deal's own frozen policy
- `Deal.lifecycle_policy` and `Deal.agreed_pickup_at` are snapshotted once, at
  funding. A settings revision published tomorrow cannot shorten today's safety
  buffer, move today's protection deadline or change a cancellation penalty a
  party has already been quoted
- Five database check constraints state the handover order independently of the
  application: no delivery-code window before a confirmed pickup, no release
  before a window, no confirmed delivery before a release, no protection window
  before a confirmed delivery, no no-show without an actor and a timestamp
- `DealEvent` gained 26 Phase 4 kinds. `apps/deals/timeline.py` projects it per
  viewer through a payload-key **allowlist**, so a key added by a future
  transition is invisible to a party until somebody deliberately allows it

### Handover codes

- New `apps/handover`. Codes are 8 Crockford base32 characters (2^40) from
  `secrets`, verified against `HMAC-SHA256(pepper, "deal:kind:code")` with
  `compare_digest`, and additionally stored **sealed** - encrypt-then-MAC under
  a separate derived key with `(deal_id, kind)` as associated data
- The seal exists because the specification requires the sender to re-open both
  codes and a hash cannot answer that, while rotating on every view would
  invalidate a code the traveler or the recipient already holds. Plaintext is
  never stored; ciphertext is. Verification never decrypts and revealing never
  compares; unsealing has two callers, both authorization- and state-gated, and
  both write a `HandoverCodeAccess` audit row that never holds the value
- Production refuses to boot unless `HANDOVER_CODE_SECRET` is at least 32
  characters and differs from `DJANGO_SECRET_KEY`, so compromising session
  signing is not the same event as compromising parcel handover
- **The traveler has no delivery-code read path at any layer**: none in the
  service, none in the URL conf, none in a serializer, none in an event payload,
  none in a notification, none in the Django admin (`code_hash` and
  `sealed_code` are excluded from every admin surface). `handover_state` states
  `"traveler_can_view_delivery_code": false` as an assertable contract
- Attempts: five failures per code trigger a timed lockout, three lockouts
  retire the code permanently, and an append-only `HandoverAttempt` table backs
  a per-Deal sliding window - a table rather than a counter, because a counter
  cannot answer "how many attempts in the last hour" after a restart. Both
  submit endpoints carry a `handover_submit` scoped throttle. Every
  value-dependent rejection collapses to one uniform message, and the serializer
  deliberately does not validate the code's shape

### The 30-minute buffer

- `delivery_code_available_at` is a stored column; the delivery code is created
  `buffered` with that instant copied onto it and a constraint refusing a
  buffered row without one
- `release_delivery_code` is the only way out, compares against the stored
  instant under the Deal row lock, and promotes the code **and** arms the
  recipient's email in one transaction - so "the code was revealed early" and
  "the recipient was emailed early" are the same impossible event
- A sender who looks after the window but before the worker runs triggers the
  identical release inline, so a stopped worker delays only the email

### Recipient and the durable notification

- `DealRecipient` is required before pickup - the delivery-code email has
  nowhere to go without it, and discovering that after the parcel has changed
  hands is unrecoverable. The traveler is shown a name and a delivery note only
  once carrying, and never the email address
- New `OutboundMessage` is a durable PostgreSQL obligation; the Redis stream is
  only how it is carried. The code is **not in the row**: `secret_ref` names the
  sealed code and the outbox opens it at render time, so the plaintext is never
  at rest in the notification table, the in-app inbox or the published-event
  audit. Dispatch is claim then carry then mark, so a crash re-carries an
  identical body: exactly-once logically, at-least-once physically

### Protection, payout eligibility and the race

- `apps/finance/payout_release.py` is the only normal path out of
  `not_eligible`, and requires all four of: verified delivery confirmation, the
  stored `protection_ends_at` passed, no active dispute, and clean financial
  state (order paid, nothing refunded, no refund in flight)
- **The dispute/timer race has no losing interleaving.** Both writers enter
  through `lock_deal_lifecycle`, which takes the Deal row before disputes and
  before the payout, so the second transaction blocks and then reads committed
  state. `Payout.Status.FROZEN` was added outside the constraint's released set
  so a freeze can never leave a payout the database considers releasable
- A clean expiry completes the Deal; the payout continues on its own lifecycle
  and each later state change is recorded on the Deal timeline. Holding a
  finished delivery open until an operator's bank transfer clears would
  misreport it for days, and V1 payouts are manual by default

### Disputes

- `Dispute`, `DisputeEvent`, `DisputeEvidence`. One active dispute per Deal
  enforced by a partial unique index; a retrying client resolves to the existing
  row rather than creating a rival with its own resolution
- Window: a party may dispute while the parcel is in carriage (the "no
  cancellation after pickup" path) or after delivery while inside the protection
  window. Only an admin may open one outside it, and a dispute opened after a
  payout was paid records `payout_already_settled` rather than pretending the
  money is still here
- The evidence bundle is captured at open time as immutable **references** -
  timeline, offers, terms, payments, refunds, payout, handover and attempt
  events, chat, journey and proof references, request snapshot, no-show - and
  contains no code in any form, no recipient contact details and no exact
  private location labels
- User evidence is size-, count- and content-type-capped, with the declared type
  verified against the actual bytes, stored in a private bucket, and reachable
  only through a short-lived signed URL issued after an authorization check

### Money: one settlement engine

- `apps/finance/settlement.py` serves dispute resolution, post-funding
  cancellation and no-show alike, so they cannot disagree about what
  "reconciles" means: every collected cent is refunded, paid out, or kept
- Checked three times over - `plan_settlement` refuses a split that does not sum
  to the collected total, `ledger.post` refuses an unbalanced transaction, and
  `disputes_resolution_reconciles` refuses to store a disagreeing resolution
- Fixed order of operations: re-recognise the liabilities first, release **only**
  the deposit credit about to be refunded, refund balance-order-first, then set
  the payout. Partial splits are integer-exact (`proportional` gives the
  traveler the floor and the platform the rounding remainder)
- Everything is keyed on one `settlement_key`, so two administrators serialize
  on the Dispute row and the loser returns the resolved row unchanged

### Cancellation, no-show, ratings, boosts

- Post-funding cancellation implements the seeded policy - traveler cancels:
  full refund; sender >24 h: full refund; sender <24 h: 10% of the reward capped
  at EUR 15 to the traveler, remainder refunded - all snapshotted onto the Deal.
  `GET /api/deals/<id>/cancellation` prices it without performing it. After
  pickup there is no normal cancellation; the API points at a dispute
- No-show is admin-reviewed with a named permission; a verified traveler no-show
  refunds the sender in full through the same settlement engine
- Ratings are bidirectional, one per side, immutable, and blind until both sides
  submit or the 14-day window closes. Visibility is recomputed as well as
  stored, so a worker that has not run cannot hide a rating past its window and
  an early one cannot expose it
- Paid boosts reuse the Phase 3 payment rails unchanged. Activation happens only
  on the authoritative provider event; a payment landing after the request is no
  longer boostable is **refunded**, not stranded. The only columns a boost ever
  writes on a request are the two ranking fields

### Durable obligations and the Phase 4 lock order

- Six job kinds added: `delivery_code_release`, `protection_expiry`,
  `rating_reveal`, `boost_expiry`, `outbound_message`, and
  `payout_release_check` turned from a Phase 3 stub into a real gate. Each
  handler is idempotent, refuses to act early against its stored instant, and is
  armed in the same transaction as the fact that made it true
- The global order is extended, not replaced:
  Request -> Match -> Offer -> **BoostPurchase** -> Journey -> JourneyLeg ->
  witnesses -> Deal -> DealLegAllocation -> **DealRecipient** ->
  **DealHandoverCode** -> **Dispute** -> **Rating** -> PaymentOrder ->
  PaymentAttempt -> PaymentProviderEvent -> PaymentRefund -> Payout -> ledger ->
  ScheduledJob
- Everything Phase 4 adds sits between `Deal` and `PaymentOrder`, except
  `BoostPurchase`, which sits with its request graph and never touches a Deal.
  `lock_deal_lifecycle` takes the whole set in one function, so the ordering is
  a property of that function rather than of every caller's discipline. The
  legacy `HandoverCode`-before-`Match` ordering is not reintroduced

### Admin primitives

- `apps/core/permissions.py` checks named Django permissions with `is_superuser`
  as the only blanket override and staff membership required on top. Migration
  `core.0007` seeds four groups matching the specification's roles. Reading a
  party's evidence and moving their money are separate capabilities, and neither
  is the same as viewing a payout queue. Final role/admin UX remains Phase 6

### Defects found and fixed during Phase 4

- **A funded Deal accepted a pickup with no recipient recorded.** `_deal_accepts`
  allowed status `funded`, so the parcel could change hands before anyone knew
  where the delivery code was to be sent - discovered 30 minutes later, with the
  parcel already gone. Pickup now requires `pickup_ready`
- **Funding crashed under a pre-Phase-4 settings revision.** `ensure_pickup_code`
  let `InvalidPhase4Policy` propagate out of `fund_deal`, so rolling settings
  back would have stopped every payment - the exact opposite of the documented
  degradation contract. Handover policy now falls back to the documented seeds,
  and `snapshot_on_funding` also catches a missing active revision
- **An unauthorized code submission was audited and then rolled back** by the
  exception it raised, losing the one attempt record most worth keeping. Every
  refusal now defers its exception until after the attempt row commits
- **`handle_boost_expiry` recorded an early fire as success**, discharging an
  obligation it had not performed and leaving the purchase `active` forever. It
  now raises and retries, like its siblings
- **The handover API mapped every exception to a handover-shaped 500**, hiding
  serializer and database failures from DRF's own handling. The catch is now
  narrowed to the mapped domain failures

### Phase 4 independent review

Two adversarial reviews ran before sign-off, both instructed to break invariants
rather than to describe the code.

**Security review** (handover secrecy, delivery-code isolation, the 30-minute
buffer, recipient privacy, the guest surface) found **no reachable defect**. It
enumerated every `unseal_code` call path, every serializer that could carry code
material, every logger and event payload, and the legacy refusal, and named the
specific gate that stopped each of its nine attack paths.

**Correctness review** (lock ordering, settlement arithmetic, idempotency,
state-machine gates, durability) reproduced its findings with throwaway probes
rather than reasoning about them. It confirmed **no deadlock cycle** — every
`select_for_update` across the six apps takes a prefix of the declared global
order, and no provider HTTP call happens under a financial lock — and verified
`plan_settlement` against 336 amount combinations, every Phase 4 transition for
replay safety, and every state-skip attempt. It also found this, which the
existing suite structurally could not:

- **BLOCKER, fixed — a second dispute could pay the same euro twice.** A Deal
  resolved as `full_traveler_payout` and then actually settled could have a
  second dispute opened inside the same protection window and resolved as
  `full_sender_refund`. `read_deal_money` reported what the Deal had *collected*
  and knew nothing about what had already been *paid out*, so the refund was
  computed against money that had already left. Reproduced end to end through
  shipped endpoints: 4 500 out against 2 500 in, with the ledger left claiming
  the traveler owed the platform the reward back. Fixed in two independent
  places — `plan_settlement` now bounds every refund by `settleable`
  (collected minus paid out) and floors the traveler's share at what they were
  already sent, and a party can no longer open a second dispute once one has
  been resolved. `apps/finance/tests/test_phase4_settlement_bounds.py` replays
  the original sequence
- **MAJOR, fixed — the ledger could be double-posted by a second settlement.**
  `_post_reallocation` derived its deltas from the price frozen at acceptance,
  which is correct only for a Deal's first settlement. It now derives them from
  the ledger's current position, so a second settlement posts nothing
- **MAJOR, fixed — two safety nets that did not exist.**
  `payout_release_check` is armed at funding and first fires 48 hours later,
  usually mid-transit; it returned a string, so the job was marked succeeded and
  the net was consumed before it could catch anything. `dispatch_due_messages`,
  the outbox backstop for a message whose job was lost, had no caller anywhere.
  The first now raises so it retries; the second runs in the finance worker loop
- **MINOR, fixed — a live delivery code could be issued on a refunded Deal.**
  Cancellation retired live codes; dispute resolution did not, and
  `rotate_code`'s delivery branch never checked Deal status. A sender whose Deal
  had just been refunded could mint a fresh code and have the platform email it
  to a third party
- **MINOR, fixed** — three disagreeing "closed Deal" status lists, which made
  the delivery-release job retry a correct refusal 24 times and raise an ERROR
  alert; `handle_rating_reveal` retiring itself on an early fire; the dispatch
  flag and its timeline entry written outside one transaction; a dead lock
  helper documenting an order no caller took and the settlement contradicts; and
  `complete_manual_payout` — the endpoint that actually sends the money — gated
  on bare `is_staff` while the decision authorising it required a named
  permission
- **Accepted, documented** — a payout that is already `paid` can coexist with a
  dispute an administrator opens afterwards. No code can recall a bank transfer;
  the dispute records `payout_already_settled` and the settlement bounds mean it
  can allocate only what is left. The guaranteed invariant is stated precisely
  in `docs/PHASE4_HANDOVER_DISPUTES.md` rather than overclaimed

## In progress

- **Phase 5: IMPLEMENTED / DEVICE REVIEW PENDING.** The Flutter V1 client is
  rebuilt end to end against the real V1 contracts, extracted from the URL
  configuration and serializers rather than from documentation. Engineering
  detail is in `docs/PHASE5_FLUTTER_V1.md`. Summary:
  - Final navigation is Home / Deliveries / Chat / Profile, with notifications
    on the header bell. The bottom-overlap bug is fixed *structurally* — a
    docked bar plus one shared inset — and no screen carries a hand-tuned
    bottom padding
  - One account, one identity: role context reorders Home and re-points the
    primary action, and hides nothing
  - Complete sender and traveler lifecycles: request creation with the five
    separate safety declarations, posting deposit, discovery, sender-first
    proposal and counter, funding, recipient, pickup, the 30-minute delivery
    buffer, delivery confirmation, the 48-hour protection window, disputes with
    evidence, cancellation quotes, bidirectional blind ratings, boosts, chat,
    notifications, KYC, multi-leg FLIGHT/DRIVE journeys with flight proof
  - Money is server-authoritative by construction: `Money` defines no
    arithmetic operators, so a client-side total is a compile error
  - The traveler can never obtain the delivery code. `revealDeliveryCode` has
    exactly one call site, guarded by the sender branch and the server's own
    `can_reveal_delivery_code`; codes are never persisted, never logged, and
    redact themselves in `toString()`
  - English, French and Arabic catalogues at 928 keys each, machine-verified
    for key parity, placeholder survival, Arabic's six ICU plural categories
    and the absence of embedded bidi control characters
  - `flutter analyze --fatal-infos` clean; 107 mobile tests green across six
    device profiles including small Android, gesture navigation, iPhone home
    indicator, landscape and 1.6x text
  - A temporary web build against a live local backend was used to actually
    look at the app, there being no Android/iOS toolchain on this machine. It
    found four defects no test had caught, including a **BLOCKER**:
    `restore()` was never called, so the app sat on its splash screen forever.
    All four are fixed and the harness removed
  - **Not yet done:** rendering on real Android/iOS hardware, and a
    native-speaker review of the French and Arabic catalogues
  - One backend BLOCKER found and fixed (V1 chat eligibility); further MAJOR and
    MINOR findings are listed in `docs/PHASE5_FLUTTER_V1.md` for Codex
- **Phase 6A: engineering foundation implemented; release gates remain.** Fixed admin roles, secure
  invitations, audit/operations APIs, dashboard and health visibility,
  versioned settings administration, Sender.net through the durable generic
  SMTP boundary, localized public web, and policy/support drafts. Engineering
  detail is in `docs/PHASE6A_ADMIN_EMAIL_LANDING.md`. Focused verification on
  2026-08-28 passed 56 Django admin/notification/account tests, Django system
  and migration-drift checks, Ruff, the Go email/config suites, localized-route
  and Arabic RTL assertions, the frontend anti-pattern detector, and a stable
  two-pass PostgreSQL 16 schema export. sqlc generation remains an explicit
  no-op because the configured query directories contain no `.sql` files
- **Phase 6A stabilization checkpoint (2026-08-28).** Full SQLite: 819 passed / 65
  skipped / 2 failed; full PostgreSQL 16: 850 passed / 34 skipped / 2 failed.
  Both failures pre-date Phase 6A: the uncommitted
  `apps/chat/tests/test_zzz_probe.py` diagnostic deliberately failed and was
  removed at this final cleanup checkpoint, while the Phase 1–4 V1 chat test
  expected legacy `v1_payment_unavailable`; it now correctly asserts the
  current funded-Deal gate's `payment_pending` response. Phase 3
  finance/concurrency/recovery: 62 passed; Phase 4
  lifecycle/concurrency: 172 passed; admin/notifications/accounts: 56 passed.
  Three stale Phase 4 test fixtures were updated to the fixed Phase 6A role
  names, and a reproduced payment/cancellation deadlock was fixed by making
  cancellation enter the canonical aggregate lock order. Django check,
  migration drift/apply, Ruff, Go build/vet/test, and clean-database schema
  drift/repeat-export gates pass; sqlc remains an explicit zero-query no-op.
- Production data reconciliation is awaiting an authorized Railway SSH key
- Production migration lock-duration rehearsal awaits production row counts and an approved window
- Trusted airport-coordinate dataset selection before any legacy Trip/Journey backfill
- Production route-provider adapter/credentials and cache configuration
- PostGIS-capable Railway database rehearsal before replacing bounded spatial fallback

## Next

- Phase 5 close-out: render the client on representative devices and fix any
  visual regressions; have the French and Arabic catalogues reviewed by native
  speakers; wire pagination for `/api/deals`, `/api/notifications` and chat
  history before users accumulate long histories
- Phase 5 backend follow-ups for Codex: the MAJOR findings in
  `docs/PHASE5_FLUTTER_V1.md` — handover/dispute/rating events publish no
  notifications, the guest payer has no post-payment status endpoint, and
  `kyc_status` cannot distinguish "never submitted" from "expired"
- Superseded: Phase 5 resume using `docs/PHASE1_API_CHANGES.md`,
  `docs/PHASE2_MATCHING_PRICING.md` and `docs/PHASE4_HANDOVER_DISPUTES.md`.
  The Phase 4 API exposes every authoritative timestamp the client needs, so no
  deadline or amount is ever computed on the device
- Phase 6A release review: apply final visual judgment after Phase 5 resumes,
  complete counsel review/localized legal text, and activate the deployment
  configuration described in `docs/PHASE6A_ADMIN_EMAIL_LANDING.md`
- Provider activation: real Stripe and Chargily credentials, production webhook
  registration, Sender.net configuration, and the final environment variables
  including `HANDOVER_CODE_SECRET`

## Important known legacy assumptions

- Airport Trip, DZD Offer, ProductRequest, Offer-bound PaymentIntent, wallet,
  verification, and notification rows remain historical compatibility data.
- New V1 marketplace writes do not use those legacy contracts.
- The existing Flutter UI still uses the legacy contracts and must not be
  released against the V1 write switch before its planned redesign.
- Legacy verification currently exposes codes and lacks the V1 timing rules;
  it is prohibited for new Deals.
- The Go race suite is configured in Linux CI; it cannot execute on the current
  Windows host because no CGO-compatible GCC toolchain is installed.
- The prior Flutter client was entirely legacy. Phase 5 contains an unfinished,
  checkpointed V1 replacement; because integration and testing are incomplete,
  it still must not be released against the V1 write switch.
- The bottom-navigation redesign (Home/Deliveries/Chat/Profile, notifications in
  the header bell, one shared bottom inset) remains recorded for Phase 5.

## Phase 3 Claude review gate — 2026-08-25 (all findings closed in Phase 3B)

Verdict: **NEEDS CODEX FIXES**. Codex's own gates are green (596 passed /
54 skipped on SQLite; 251 passed on PostgreSQL for `apps/finance` +
`apps/deals`; Ruff clean; `manage.py check` clean; no migration drift), and the
financial architecture is sound in design. The blockers below were found by
adversarial probing, not by the existing suite, which structurally cannot fail
on them.

- **BLOCKER — `PaymentOrder` <-> `Deal` lock-order cycle strands captured
  money.** `reconcile_attempt` locks `PaymentOrder` then `Deal` (via
  `_fund_deal_if_covered` -> `fund_deal`); `release_pending_deal_reservation`
  locks `Deal` then `PaymentOrder` (via `cancel_deal_balance_orders`).
  Reproduced on PostgreSQL: 2 of 12 runs of a payment racing grace expiry
  deadlocked, the webhook rolled back, and the customer was charged with no
  succeeded attempt, no ledger entry and no refund.
- **BLOCKER — `PaymentOrder` <-> `ParcelRequest` is the same cycle again.**
  `_publish_request_after_deposit` locks `ParcelRequest` while holding the
  order; `ParcelCancelView` and `handle_deposit_expiry_refund` take them the
  other way round.
- **BLOCKER — the idempotency gate commits ahead of the money.**
  `apply_provider_event` commits `PaymentProviderEvent` in its own transaction
  before calling `reconcile_attempt`. Any rollback in reconciliation turns
  every provider retry into a `duplicate_event` no-op, permanently.
- **BLOCKER — `cancel_order` cancels the `provider_reconcile` job**, which is
  the only path that could recover money the webhook lost.
- **MAJOR — nothing reads `PaymentProviderEvent.processing_result='pending'`**,
  so the stranded state is undetectable.
- **MAJOR — a provider refund HTTP call runs inside `reconcile_attempt`'s
  transaction**, holding order and attempt row locks for up to the 15s timeout
  and widening both deadlock windows.
- **MAJOR — a `pending` refund is never re-driven.** `request_refund` returns
  an existing row before reaching the provider, and there is no
  refund-settlement `ScheduledJob` kind.
- **MAJOR — `ParcelCancelView` decides whether to refund from an unlocked
  read** of `paid_eur_cents`, so a deposit paid in that window is cancelled
  without a refund obligation.
- **MAJOR — deployment settings selection.** `manage.py` defaults to
  `config.settings.dev`, which defaults `PAYMENTS_ALLOW_MOCK_PROVIDER` and
  `PAYMENTS_MOCK_WEBHOOK_ENABLED` to true; nothing committed selects
  `config.settings.prod`. The Phase 3 mock guards are correct but only run
  under `prod`.
- **MAJOR (latent) — legacy `apps.payments`** still mounts an ungated
  instant-success mock provider (`choose_provider` always returns mock) and an
  unauthenticated mock webhook. Confined today only because legacy offer
  creation is retired; `Offer.economics_version` still defaults to
  `LEGACY_DZD`.

Verified sound and not regressed: `PaymentOrder` derivation and constraints,
`PaymentAttempt` transitions including `processing`, posting-deposit pricing and
clamps, deposit credit/release, FX immutability (attempts serialize their own
frozen rate), guest-payer isolation, ledger double-entry and append-only
behaviour, `fund_deal` as the sole writer of `Deal.FUNDED`, the payout
`not_eligible` gate, Stripe/Chargily signature verification, the absence of a
fabricated Chargily refund, object-level authorization across all Phase 3
endpoints, and the three Phase 2 minors.

Provider status: Stripe and Chargily are **CODE-CONTRACT VERIFIED** only. No
credentials exist, no live or sandbox provider call has been made, and neither
may be described as LIVE-PROVIDER VERIFIED.

At the time of this historical Phase 3 review, Phase 4 had not yet been
implemented. The Phase 4 sections above record its later completion.

## Phase 7A — production hardening and release engineering (2026-08-29)

Implemented locally without touching `mobile/`, activating providers, or
deploying production:

**Phase 5C is IMPLEMENTED / HARDWARE QA PENDING.** The original ShipTrip
visual identity has been restored on top of the Phase 5 V1 engineering, using
commit `76ce129` as the reference rather than recollection: parchment ground
with paper grain, the original ink and terracotta, the sun accent, ink pill
buttons, passport stamps, boarding-pass cards, wax seals, perforated postage
marks, the animated flight path, and the staggered entrance choreography. The
welcome screen and the three-chapter benefits carousel are restored; the auth
screens use the original masthead instead of an app bar. Two MAJOR findings
were fixed — the app defaulted to dark mode (the original had no dark theme,
so every dark-mode device saw a product that looked nothing like ShipTrip),
and the ink/terracotta ramps had drifted from the original values. Details,
including the deliberate accessibility deviation on the tertiary grey and the
confirmation that the original had no gradients or image assets, are in
`docs/PHASE5C_VISUAL_RESTORATION.md`. `dart format` clean,
`flutter analyze --fatal-infos` clean, 107 tests green, no behavioural
assertion weakened. Phase 7A introduced no breaking response-shape change for
mobile; the client now reads `Retry-After` and `X-Request-ID`. Rendering on
real Android/iOS hardware remains the outstanding gate.

- production boot now requires an explicit production environment label,
  database/Redis/HTTPS object-storage configuration, safe hosts/origins, strong
  independent secrets, and all payment escape hatches closed; Stripe/Chargily
  credentials remain optional while disabled
- public liveness and database/migration readiness probes plus a granular,
  permissioned deep-health endpoint for Redis, durable jobs, provider-event
  recovery, email backlog, provider configuration and storage configuration
- shared Redis-backed production throttles for authentication/OTP, discovery,
  payment, handover, upload/evidence, chat, and admin-invitation surfaces;
  global request-body bounds at Django and Caddy
- server-generated request IDs, allow-listed JSON production logging, release
  metadata, Sentry PII-off environment/release metadata, secure cookies/origins,
  gateway/static security headers and CSP
- defensive fixes for Google unverified-email account linking, concurrent OTP
  attempt-budget bypass, legacy finance/dispute granular authorization/audit,
  parcel bucket/key response leakage, and unbounded legacy list responses
- validated PostgreSQL/Redis Go connection URLs, an authoritative expanded
  `.env.example`, and a loopback-only read-only load probe
- release artifacts: `docs/PHASE7A_PRODUCTION_READINESS.md`,
  `docs/DEPLOYMENT_RUNBOOK.md`, `docs/ROLLBACK_RUNBOOK.md`, and
  `docs/PROVIDER_ACTIVATION_RUNBOOK.md`

Local Phase 7A verification is green: the complete SQLite application suite
passed **943 tests / 65 expected infrastructure-specific skips**, and the
full PostgreSQL 16 suite passed **974 tests / 34 expected skips** against the
local server (using the repository's ignored `config/settings/test_pg.py`
helper only for the earlier collection setup, not as a test module). A clean
fresh-migration PostgreSQL schema dump matched `contracts/sql/schema.sql` after
the CI-documented generator-noise normalization; the temporary schema database
was verified empty of active connections and dropped. Ruff, Django checks,
migration checks, explicit production `check --deploy`, Python compilation, Go
format/build/vet/unit tests, static route/link/CSP checks, Railway JSON parsing,
and diff integrity passed. A bounded authenticated local read probe completed
500/500 requests successfully at concurrency 10 (140.87 req/s, 13.95 ms
median, 466.39 ms p95) on Django's development server and file-backed SQLite;
this is stability evidence, not a production capacity claim. No schema/model
migration was added.

Phase 7A remains **NO-GO for public launch**. External Railway backup/restore
and production-sized migration rehearsal, real-Redis and Caddy container
validation, legal/support content, provider activation, monitoring/on-call
ownership, and Phase 5C mobile/device compatibility approval remain required.
Stripe, Chargily, and Sender.net are still not configured or live-verified.

### Phase 7A release-hardening continuation — 2026-08-30

- The authenticated Go KYC upload now has a Redis-backed, atomic fixed-window
  account budget before multipart parsing/storage (default 6/hour). Multiple
  service instances consume one shared counter; concurrent calls cannot exceed
  the budget; denial is structured HTTP 429 with `Retry-After`; missing or
  failed Redis is a safe HTTP 503 with no object/recorder work. The optional
  hashed-IP budget is off by default and requires an explicit trusted client-IP
  source when enabled.
- The combined Railway launcher now requires a validated non-loopback
  `KYC_RATE_LIMIT_REDIS_URL` and maps it into only the KYC child. The existing
  loopback Redis remains isolated to the combined container's ordinary
  pub/sub/cache work and cannot accidentally become a per-replica KYC limiter.
- KYC image verification now completes a full decode after signature, decoder
  format and 48-megapixel checks, closing header-valid truncated-image uploads.
  Private object keys were also removed from orphan-cleanup logs.
- A real PostgreSQL gate exposed a payment/cancellation interleaving that could
  mark captured money cancelled with no refund obligation. `cancel_order` now
  becomes a no-op when captured applied cents are not fully covered by durable
  refund rows; the focused PostgreSQL race and deterministic regression pass.
- Focused gates are green: Go KYC/config/Redis packages, 26 production
  boot/launcher refusal tests, 61 finance/deployment tests, the isolated
  PostgreSQL account suite (25 tests), and the focused PostgreSQL financial
  race/regression. Full PostgreSQL (974/34), full SQLite (943/65), and fresh
  migration schema drift are now complete; ordinary Go build/vet/tests and
  final lint/check evidence are recorded above and in
  `docs/PHASE7A_PRODUCTION_READINESS.md`.

Phase 7A remains **NO-GO for public launch**. Distributed limiter code is no
longer the blocker; provisioning the shared managed Redis and exercising the
tagged real-Redis outage/recovery suite are. Caddy container validation, the Go
CGO race gate, production-sized migration/restore rehearsal, external legal and
operational approval, provider activation, and mobile/device compatibility also
remain open. No provider was activated, no production system was deployed, and
`mobile/` was not modified by this continuation.

## Phase 6B stabilization continuation handoff — 2026-08-29

Phase 6B is **not visually complete**. Claude's established public, admin, and
email visual direction is preserved for a later Impeccable pass. The engineering
stabilization found and fixed the admin journey proof-count contract and made
the Go email consumer reject messages that still lack a durable event ID after
stream backfill; it did not redesign any surface. On the supported Python 3.12
runtime, the complete SQLite suite passes 871 tests with 65 expected
infrastructure-specific skips.

### ENGINEERING ISSUE

- Authenticated Django-admin template integration is green on the project's
  supported Python 3.12 runtime. A login capture exists, but representative
  authenticated admin screenshots with populated data remain a visual-review
  task; the available browser harness does not automate the login flow.
- This stabilization pass could not independently recapture exact 320 px,
  375 px, and 430 px viewports because the available headless Edge build clamps
  the layout viewport to roughly 500 px. Claude's Phase 6B notes record a
  passing 375 px emulated-browser review; desktop and 500 px narrow captures
  also show no horizontal overflow. Exact-width evidence should be repeated
  during the continuation pass.

### DESIGN REVIEW NEEDED

- Resume Claude's final Impeccable review of the complete EN/FR/AR landing
  composition, including exact phone, tablet, desktop, and wide-desktop sizes.
- Review authenticated admin dashboard, users, KYC, proofs, marketplace,
  disputes, finance, settings, and health states with representative data,
  especially dense/empty/error rows and financially important statuses.
- Review the shared transactional email shell and representative messages in
  Gmail, Outlook, and Apple Mail at desktop and narrow widths; RTL/localized
  email presentation has not been implemented.
- Revisit Terms, Privacy, Prohibited Items, and Support only after qualified
  legal review and native FR/AR copy are supplied. They remain English-only
  product/legal drafts and must not be treated as approved legal text.

## Phase 6B final visual/product review — 2026-08-29 (Claude)

The continuation pass the stabilization handoff asked for is **done**. Every
surface was reviewed as rendered, at the sizes and in the states it will be met
in, and the visual BLOCKER/MAJOR findings are fixed. Full detail, with severities
and before/after reasoning, is in `docs/PHASE6B_VISUAL_PRODUCT_QUALITY.md` §15.

### What was reviewed, and how

- **Public site**: `/en/`, `/fr/`, `/ar/` at 320, 375, 430, 768, 1024, 1440 and
  1600 CSS px, plus the four document pages at 375 and 1440. Phone widths were
  measured in an emulated viewport at 2× — this closes the exact-width evidence
  gap the stabilization handoff recorded, which was a limitation of headless
  Edge (no layout below ~492 px), not of the site. At every width and locale
  `scrollWidth == clientWidth`.
- **Admin**: rendered against a seeded database carrying four deals driven
  through the real services, an open dispute with evidence and timeline, a
  resolved dispute, a failed attempt, an unapplied payment, a refund needing
  manual action, an unverified provider event, three job states, pending and
  rejected KYC, three flight proofs and a failed outbound email. Pages were
  produced with `force_login` server-side rather than by typing credentials into
  the login form, which is also the answer to the handoff's "harness does not
  automate the login flow" note. `tools/preview/` holds the seed, dump and
  render scripts, with a README.
- **Email**: all 24 documents rendered to files and reviewed at desktop and
  375 px, plus a mechanical audit of every document for client-hostile
  constructs.

### Visual fixes landed

Public site — hero italic collision; Arabic FAQ arrow pointing up while closed;
six trust items leaving a two-cell hole; the FAQ leaving half a band empty; a
three-row 149 px sticky header at 320 px; the eyebrow rule sliding between lines
of a wrapped eyebrow; the mobile table of contents reading as damage; the
policy pages not marking the current language; the two boarding-pass seams
sitting at different heights in French.

Admin — a **Needs attention** queue panel on the dashboard (nine queues, each a
count linked to the changelist filtered to exactly those rows); a read-only
`OutboundMessage` admin, which is the first operator visibility of transactional
email at all; worded status chips replacing boolean icons on the user queue,
where a red cross under IS BANNED meant the account was fine; a confirmation
step on the bulk ban action; the scheduled-job change form frozen so `requeue`
is the only mutation, as its own docstring already claimed; a **Key values**
reading of the settings policy in operator units; a **Where the money is** panel
on the dispute page.

Email — the plain-text part now carries the anti-phishing and transactional
footer the HTML part always had; two sentences that interpolated a context value
mid-sentence now stand alone when the value is absent, which a durable outbox
makes a real case.

### Decisions recorded

- **Email localization is not presentation work** and was not implemented:
  there is no `LANGUAGES`, no catalogue, no `gettext` call, no language on
  `User` and none on `OutboundMessage`. `docs/PHASE6B_VISUAL_PRODUCT_QUALITY.md`
  §15.4 specifies the required launch behaviour (FR + AR + EN for every
  user-facing kind, `ADMIN_INVITATION` excepted), the priority order, and
  exactly what a focused Codex task has to cover — including RTL email
  rendering and the guest/recipient language resolution, which has no user row
  to read from.
- **Six unwired templates are LAUNCH REQUIRED**: `KYC_STATUS`,
  `FLIGHT_PROOF_STATUS`, `SECURITY_EVENT`, `PAYMENT_FAILED`, `REFUND_STATUS`,
  and `GUEST_PAYMENT` if the guest rail ships. `PROTECTION_ENDING` is strongly
  recommended. `PAYMENT_PROCESSING` is NOT NEEDED. §15.5 has the reasoning per
  template. **No backend event was wired in this pass.**
- `SECURITY_EVENT` is the sharpest of them: `PasswordResetConfirmView` sets a
  new password and notifies nobody, so an attacker with mailbox access takes an
  account over silently. The template is already written.

### Still open after this pass

- Native French and Arabic review of both the site and the email copy. Mechanical
  RTL is verified; linguistic quality is not claimed.
- No real email client was used. Gmail, Outlook desktop and Outlook.com, Apple
  Mail and a narrow Android client remain unverified; the construct audit is
  what the design is built to survive, not evidence that it did.
- Model `verbose_name_plural` is unset on several models, so the admin reads
  "O auth identitys", "Matchs", "Ledger entrys", "Wallet entrys", "Handover code
  accesss", "Kyc submissions". Fixing it touches model `Meta` and generates
  migrations, so it was left out of a visual pass.
- Policy pages remain unapproved English-only drafts, and support mailboxes
  remain placeholders. Neither was changed.
- No provider was activated, no webhook registered, no DNS or deploy touched,
  and no Flutter file was read or written.

## Phase 6C — transactional email wiring and localization (2026-08-29)

Phase 6C is implemented with external sending inactive. `User.preferred_language`
and Deal-scoped `DealRecipient.communication_language` accept only `en`, `fr`,
or `ar`; historical blanks resolve to English without rewriting intent. Guest
payment links snapshot an explicit language (or the owner's resolved language).
`OutboundMessage.language` snapshots the locale at enqueue time, so profile
changes cannot mutate queued obligations.

French and Arabic Django gettext catalogues provide localized subjects,
preheaders, bodies, CTAs, footers, plain text and conservative HTML. Arabic
documents are RTL with explicit LTR isolation for codes, URLs and money. The
delivery-code path remains `secret_ref` to trusted final renderer to SMTP; the
plaintext code is absent from all persisted context, events, logs and jobs.

Authoritative, deterministic, idempotent wiring now covers KYC approval/action
required, flight-proof approval/action required, password-reset security
notification, actual payment failure, refund pending/completed, guest payment
failure/receipt, and one protection-ending reminder 24 hours before expiry.
Opening a dispute cancels pending protection-ending reminders. Transient
payment processing, payment-required/succeeded, and evidence-request mail stay
deliberately unwired; admin invitation remains English-only for launch.

The four additive migrations and PostgreSQL schema contract were regenerated
and repeat-dump checked. Phase 6C tests cover language snapshots/fallbacks,
three-locale delivery-code secrecy, event idempotency, security notification
confidentiality, late payment success cancellation, refund/guest privacy,
protection cancellation, migration reversibility and Redis-independent outbox
durability. Required Flutter selectors and guest receipt-email collection are
documented follow-up; `mobile/` was untouched.

Verification completed locally: full SQLite application suite **937 passed / 65
skipped**; fresh PostgreSQL Phase 6C, recovery and localization suite **34
passed**, plus PostgreSQL migration forward/reverse rehearsal **1 passed**;
Ruff, Django checks, migration drift, Python compilation, static email rendering,
Go build/vet/tests and normalized PostgreSQL schema repeat-dump all pass.

### Local toolchain note

This machine runs Python 3.14.3 while CI and the image pin 3.12. Django 5.1.4
copies a template context with `copy(super())`, which returns the proxy from
3.14, so every admin render raises inside `InclusionAdminNode` — two admin tests
were failing here for that reason alone. `backend/monolith/conftest.py` restores
the pre-3.14 behaviour behind a version guard; on 3.12 it does nothing.

## Phase 6D — mobile communication-language integration (2026-08-30)

Phase 6D is a bounded Flutter compatibility patch closing the client-side gap
Phase 6C left open. No backend file, no email template, no landing or admin
surface, no payment logic and no handover cryptography was touched, and no
provider, webhook, DNS record or deployment was configured. The Phase 5C visual
identity is unchanged; no screen was redesigned.

### App language and communication language are now two named settings

`Profile -> Language` holds both, one under the other, because they are one
question to a user and two different answers in the system:

- **App language** is the interface. It is a device setting, it never leaves
  the phone, and it is the only thing that decides text direction.
- **Email language** is what ShipTrip writes to the account in — payment and
  refund receipts, KYC and flight-proof decisions, dispute, cancellation and
  payout notices, account-security mail. It is stored on the account and
  follows the user to every device.

Each carries a one-line explanation naming that difference, and every option is
written in its own language so a user who landed in the wrong interface can
still recognise theirs. Splitting them into two Profile rows was rejected: two
rows offering the same three languages is the confusing duplicate the
distinction exists to prevent.

The two settings are independent after account creation. Changing the interface
language sends nothing to the server and cannot overwrite a stored preference.
The one legitimate synchronisation is at sign-up, where the account does not
exist yet: `POST /api/auth/sign-up` now carries `preferred_language` resolved
from the language the form was filled in. Google sign-in accepts the same
optional field, which the server applies only when it creates a fresh account.

Selecting Arabic email does not mirror the app. Only the app-language setting
does, and the Arabic option label is direction-scoped to itself.

### API mapping used

Verified against the Phase 6C serializers rather than assumed:

| Surface | Call | Field |
|---|---|---|
| Profile read | `GET /api/me` | `preferred_language` (resolved by the server) |
| Profile write | `PATCH /api/me` | `preferred_language` — the only writable field |
| Recipient write | `PUT /api/deals/{id}/recipient` | optional `communication_language` |
| Recipient read | deal aggregate, sender projection | `communication_language` |
| Guest link | `POST /api/payments/orders/{ref}/guest-link` | optional `communication_language`, echoed back |

Values are exactly `en`, `fr`, `ar`. The client never sends a region tag, a
`Locale`, or a null.

### Legacy behaviour

`CommunicationLanguage.parse` mirrors
`apps.core.languages.normalize_communication_language`: a blank, missing,
unknown or wrongly-cased value resolves to English. Accounts created before the
preference existed therefore show English selected rather than an empty
selector, and a deployment that omits the key entirely still parses. No
migration-time intent is invented on the client.

### Recipient language

The recipient form gained an EN/FR/AR row directly under the email address it
governs, using the existing `AppSegmentedChoice` — the app's own selector, not
a Material dropdown. `AppSegmentedChoice` gained `helper`, `errorText` and
`enabled` so it keeps the form's footnote rhythm and stays visible-but-inert on
a form the server has locked after pickup.

- A **new** recipient defaults to the sender's stored communication language,
  which is what the server snapshots when the field is omitted.
- An **existing** recipient loads the stored server value and keeps it unless
  the sender changes it. Correcting a phone number cannot rewrite the language
  of an email somebody is waiting for.
- A **legacy blank** recipient row, and a deployment that omits the field, both
  edit as English — the server's own fallback — not as the sender's preference.
- The language is never inferred from a name, an email address, its domain, a
  nationality, or a city. The sender chooses; that is the only input.

### Guest payment

`PaymentRepository.createGuestLink` now accepts and forwards
`communication_language`, and `GuestPaymentLink` parses the snapshot the server
returns. There is still no guest-link issuing screen in the mobile build, so
today the server's own snapshot of the owner's resolved preference is what
applies; the client no longer prevents an explicit choice when that screen
lands. No guest-payer UI was added and no guest authority was granted.

### Delivery-code isolation is unchanged

`secret_ref -> trusted localized renderer -> SMTP` is untouched. Flutter renders
no transactional email and receives no delivery-code secret as traveler. The
traveller's recipient projection still carries no email, no phone and no
language, `RecipientView.toString()` still redacts, and the sender reveal
endpoint still has exactly one call site. Regression coverage for all four is in
`mobile/test/handover_isolation_test.dart`.

### Verification

`mobile/test/support/fake_api.dart` installs a fake Dio adapter under the real
`ApiClient`, repositories, session controller and screens, so the tests assert
on the JSON that would actually reach Django rather than on a stubbed
repository.

- `dart format --set-exit-if-changed lib test` — clean, 109 files, 0 changed.
- `flutter analyze --fatal-infos` — no issues.
- `flutter test` — **192 passed**, up from the 107 that passed before this
  phase; every pre-existing Phase 5C test remains green.
- ARB key parity: 975 keys in each of EN, FR and AR; `l10n_untranslated.json`
  is empty.

New coverage: profile blank/EN/FR/AR/change/persisted-PATCH/server-error;
recipient default-from-sender, explicit EN/FR/AR, edit-preserves, legacy blank,
missing field, change-existing, payload shape; the AR-app/EN-mail,
AR-app/FR-mail, EN-app/AR-mail and FR-app/AR-mail combinations; guest-link
propagation and omission; sign-up language; and a render matrix over six device
profiles times three locales for both screens.

### Findings

- **Historical MINOR — resolved in the final bounded closeout.**
  `SkeletonDetail` overflowed a short landscape viewport. The shared component
  now scrolls only when its parent supplies a finite height; list-hosted uses
  keep their natural column layout. The old landscape exception is gone.
- **Historical MAJOR, not MINOR — resolved in the final bounded closeout.**
  Guest checkout sent no payer `email`. With transactional email enabled the
  server rejected every anonymous checkout before creating an attempt, so the
  launch-enabled guest rail could not work in its intended configuration.
- **Historical BLOCKER, not MINOR — resolved in the final bounded closeout.**
  Normal email sign-up required an Algerian `wilaya`, which blocked legitimate
  France/EU-side senders and travelers from the active mobile account path.
  The backend Google endpoint did not require it, but the Flutter application
  exposes no social-sign-in trigger, so that was not a launch workaround. The
  V1 specification contains no residence-wilaya requirement.

## Final bounded application closeout (2026-08-30)

This is a closeout pass over the three findings above, not a new product phase.
No provider, webhook, DNS record, production environment or deployment was
configured or activated.

### Sign-up domain correction

The wilaya control was stale Algeria-only onboarding. The account model already
allowed a blank value, but the normal sign-up serializer and Flutter form made
it mandatory. That field is not a KYC input and no matching, Journey, payment
or marketplace policy reads it. Actual V1 pickup and delivery locations carry
their country and region on delivery requests and Journeys.

Normal email sign-up now omits wilaya. Django accepts an omitted or blank value
and keeps validating a supplied two-character Algerian code for older clients.
Google registration was already optional; it now applies the same allowlist
validation when a legacy value is supplied. No speculative residence-country
or profile-region field was added. New accounts remain `BOTH`, so the same
France/EU-side or Algeria-side account can act as Sender, Traveler or switch
between those contexts. No migration was required because the model column was
already blank-capable.

### Guest payer receipt email

ShipTrip owns the receipt-email input before redirect; the hosted provider owns
payment credentials. The anonymous screen now requires and validates a
localized payer email, then sends only `provider` plus the trimmed `email` to
the existing guest checkout endpoint. The guest-link language snapshot still
selects receipt/failure/refund language; the payer does not gain a language or
identity mutation surface.

The server stores the address only on the payment attempt and never echoes it
from the guest response. The anonymous contract still exposes no Deal id,
counterparty, recipient, exact location, chat, dispute, refund, payout or
handover authority. Focused tests cover the enabled-email requirement, invalid
input, accepted input, minimal response, localized payment facts and all guest
authority denials.

### Shared responsive loading state

`SkeletonDetail` was a fixed natural-height `Column` placed directly into a
short finite viewport. The shared component now detects that finite constraint
and supplies its own vertical scroll root, while preserving the Phase 5C
spacing, shape and unbounded list-hosted behavior. A selected guest provider
also exposed the shared `AppCard` accent rail stretching inside an unbounded
`ListView`; the rail now takes the card's intrinsic height instead of requesting
infinite height.

Coverage includes 320-pixel narrow portrait, Android and iPhone safe areas,
large text, 844x390 landscape, and a deliberately short 844x240 landscape with
both a top bar and pinned footer. The recipient landscape test no longer
suppresses the old overflow.

### Closeout verification

- `dart format --set-exit-if-changed lib test` — clean, 112 files, 0 changed.
- `flutter analyze --fatal-infos` — no issues.
- `flutter test` — **205 passed**.
- Django account/auth regression suite — **29 passed**.
- Django guest checkout/email/privacy/authority suites — **20 passed**.
- Ruff — clean.
- Django system check — no issues.
- `makemigrations --check --dry-run` — no changes detected.

Final application finding state for this bounded pass: wilaya requirement
**BLOCKER resolved**; guest payer email **MAJOR resolved**; shared skeleton
overflow **MINOR resolved**. No application BLOCKER, MAJOR or MINOR finding from
the three-item closeout remains open. Provider credentials and the other
external release-activation prerequisites below remain intentionally untouched.

## Pre-launch release checkpoint (2026-08-30)

The release candidate now has an operator-triggered **Build Android** GitHub
Actions workflow. It derives artifact names from the authoritative Flutter
version (or an explicit RC label), accepts only a credential-free HTTPS API
origin, and produces a signed release APK plus AAB when the four documented
GitHub signing secrets are present. The keystore exists only in the runner's
temporary directory. A separately selected, clearly named debug APK remains
available for controlled installation before signing is configured; release
builds never fall back to the debug key.

Normal CI now includes production-profile fail-closed tests, Django deployment
checks, static route/link/CSP validation, and both Railway Caddyfile validation
in addition to the existing Flutter, Django/PostgreSQL, Ruff, migration/schema,
and Go gates. Root Railway health routing now targets `/readyz` rather than
liveness alone.

The seeded immutable Business Settings version 5 is the pre-launch provider
baseline: Stripe, Chargily, mock payments, new Chargily checkouts, and automatic
Stripe payouts are disabled. Transactional email dispatch also honors
`EMAIL_ENABLED=false` before touching either transport and retains the durable
outbox obligation for later replay. No provider credential or signing material
is stored in the repository.

Local release evidence after the final safety edits:

- Flutter format/analyze/tests: clean, **205 passed**.
- Django application suite: **987 passed**, 65 intentional skips.
- Ruff, Django system check, and migration drift: clean.
- Deployment fail-closed suite and production `check --deploy`: clean.
- Go format/build/vet/tests: clean.
- Static web validation: clean (8 HTML files, 1 stylesheet).
- Railway configuration JSON: valid.
- Local Android packaging is unavailable on this workstation because no
  Android SDK is installed; the GitHub runner is the authoritative packaging
  environment.

This checkpoint does not authorize public launch. Provider credentials,
provider webhooks, outbound email, Google Play submission, and public
announcement remain disabled or pending explicit operator action.

## Phase 8A — mobile reliability, performance and missing states (2026-08-31)

Phase 8A is implemented. This was a bounded mobile reliability pass; it did not
start the Phase 8B geography/location work, redesign the admin, activate a
provider, or replace the Phase 5C visual identity.

### Insets and compact layouts

The shared `AppScaffold` applied horizontal `SafeArea` only and assumed an app
bar, footer or shell navigation would always own both vertical insets. Welcome,
authentication and onboarding routes have no app bar, and ordinary surfaces
without a footer had no shared bottom owner, so their content could enter the
Android status/cutout or navigation/gesture regions.

`AppScaffold` now consumes the top system inset for app-bar-less or deliberately
behind-app-bar bodies and the bottom inset whenever no footer owns it. Footer
safe area, the docked shell navigation, `resizeToAvoidBottomInset`, and
`AppScrollPadding` continue to own their existing parts without double-padding.
The contract applies to welcome/onboarding, login/sign-up/password flows, Home,
Deliveries, Chat, Profile and the task/form routes built on the shared scaffold.
Sheets retain their existing modal safe-area handling. Coverage exercises
Android buttons, Android gestures, an iPhone-style home inset, narrow portrait,
844x390 landscape, 1.6x text, and a 280-pixel keyboard inset.

The same device matrix exposed a separate shared empty-state defect: a
full-surface `AppEmptyState` inside a sliver received an unbounded height and
asked a nested scroll view to fill infinity. It now lets the parent own
scrolling when height is unbounded, eliminating blank/exceptional list empties.

### Performance and Android artifact evidence

The reported slow artifact is a debug build, which carries JIT, assertions,
service-protocol and widget-inspection overhead and is not a production
performance measurement. The bounded code audit found no tab-switch refetch
loop (the indexed shell keeps tabs mounted), no repeated Chat request loop, and
the important lists already use lazy builders or have bounded result sets. No
useful motion or identity element was removed.

Two real paint costs were fixed. The full-screen `PaperGrain` painter is now
isolated by a repaint boundary, and the looping route trace no longer redraws
its static dashed path and city marks on every plane frame; the backdrop and
moving plane are separate paint layers. Reduced-motion behavior remains intact.

Android packaging evidence is deliberately split between observed and measured:

- The device-tested debug footprint is the tester's approximately **160 MB**
  observation. No ShipTrip debug APK file is present in this workspace, and a
  fresh local ARM64 debug build stops with `No Android SDK found`, so that number
  could not be independently re-measured here.
- The available signed universal release APK is **58,651,019 bytes**
  (**58.65 MB / 55.93 MiB**), SHA-256
  `149370e8ac386efe7352d3557f18cc5435510b1087fa72b08c4aca9741641451`.
  This AOT artifact is the realistic production-size evidence; a separate
  profile APK was not built on the SDK-less workstation.
- Its compressed native payload is the dominant contributor: x86_64
  **19.74 MiB**, ARM64 **18.32 MiB**, and ARMv7 **16.01 MiB**. The complete
  `country_flags` vector set is next at **1.15 MiB**; all other Flutter assets,
  fonts and Android resources are small. No required font, animation, package
  or asset was removed for a cosmetic size win.
- An ARM64-only APK was not built locally. Removing the other two ABI payloads
  from the measured universal artifact projects approximately **21.17 MB /
  20.19 MiB**, before build-specific ZIP differences. The operator-triggered
  Android workflow now defaults private phone-test APKs to ARM64, retains a
  universal choice, and still builds the full signed release AAB.

### Chat, empty/error states and Profile passport

Chat now calls the server's authoritative eligibility pre-flight before message
history. Loading, intentional inbox/thread empty, `payment_pending`, ready,
offline and retryable failure states are distinct. An unfunded Deal is explained
as a payment gate (with a payment action when the Deal id is known), not rendered
as a raw 402/403-like failure, and history is not requested before funding.
Closed funded conversations remain readable while their composer stays blocked.

Chat, Notifications, Payouts and Ratings now render their intentional shared
empty language without the unbounded-list failure. Deliveries and Home
discovery/matching already had explicit loading, empty, error and ready states,
so they were verified rather than redesigned. The user-facing failure audit
found no screen rendering `DioException`, `serverDetail`, HTTP status or backend
codes. Structured codes remain internal for control flow and map through the
shared localized feedback/retry component; regression coverage proves both a
network-offline state and a `capacity_exceeded` conflict hide raw details.

The passport account concept was recovered from git revision `1640a45`, not
recreated from memory. Its dark passport/stamp composition is restored with
current authoritative name/email, KYC and email trust markers, Sender/Traveler
capabilities, an exact server-filtered completed-Deal count, a clearly labeled
recent received-rating average, join date and communication language. The old
hard-coded member number, demo statistics and 12,400 DZD wallet were not
restored; no internal id is exposed. Missing or failed optional facts render
honest empty/unavailable values rather than invented data.

### Verification and remaining findings

- `dart format lib test` — clean, 115 files.
- `flutter analyze --fatal-infos` — no issues.
- `flutter test` — **224 passed** (205 baseline plus 19 Phase 8A tests).
- Focused coverage includes all requested safe-area, Chat, Notifications,
  Payouts, Ratings, passport populated/partial, structured-error and network
  cases, plus the authoritative paginated completed-count contract.
- Impeccable UI detector — no findings on the changed UI targets.
- Workflow YAML parses; `git diff --check` is clean.

No Phase 8A application **BLOCKER**, **MAJOR** or **MINOR** defect remains known.
Release/profile frame timing and the exact ARM64 APK size remain hardware/build
evidence gaps, not claimed measurements; the GitHub ARM64 option is the path to
close them on the next explicitly authorized device build. Existing external
release blockers below are unchanged.

## Phase 8B — authoritative geography catalogue (2026-08-31)

Phase 8B is implemented as a backend data foundation only. It does not start
the Phase 8C Flutter country/place picker, alter Journey/DeliveryRequest
matching, change exact-coordinate Location records, redesign the admin, or
activate a provider.

The new `locations.Country` and `locations.Place` catalogue uses stable
`(source, source_id)` identities with an internal immutable primary key,
canonical and normalized names, parent administration, optional coordinates,
active state and source/version metadata. `Place` represents administrative
regions, localities/communes and airports. `PlaceAlternateName` stores only
source-backed localized names. `AirportLocalityMapping` is an explicit,
inspectable relationship for an airport's commercially served locality;
physical context remains on the airport's parent/metadata and is never guessed
from a display name. Existing user-owned `Location`, legacy `trips.Airport`,
Journey, JourneyLeg and DeliveryRequest relationships remain intact.

`manage.py import_geography --manifest ...` is transactional, rerunnable and
source-identity based. It preserves primary keys across renames, updates
metadata, supports additions and can inactivate missing records only for
explicitly refreshed sources. `tools/geography/normalize_sources.py` downloads
fixed allow-listed sources on operator request and produces the normalized
manifest; bulk geography is intentionally not embedded in migrations.

The verified 2026 manifest contains 56,134 places and 3,833 source-backed
alternate names. Coverage is 69 Algerian wilayas and 1,541 communes (including
wilayas 59–69), 34,875 INSEE communes plus 119 parents, 8,132 INE
municipalities plus 52 provinces/19 autonomous communities, and 10,749
Destatis AGS municipalities plus 16 states/401 district parents. Germany
excludes 194 uninhabited
municipality-free `Textkennzeichen=66` rows and retains the two inhabited type
65 rows. The conservative OurAirports policy yields 161 scheduled-service
airports (DZ 31, FR 49, ES 42, DE 39) and excludes closed/unsupported types and
all unscheduled military, private and general-aviation records.

Algeria now parses the official ONS CGN 2021 PDF for all 1,541 stable commune
W/C identities and the official JORADP Law 26-06 PDF for every amended mother
and new-wilaya commune list. Each ONS identity must reconcile exactly once and
each Law 26-06 list must match exactly. The third-party JSON contributes only
coordinates, Arabic names, daïra hints and reviewed spelling reconciliation;
its five-digit `post_code` is not represented as an official ONS identifier.
France uses INSEE COG 2026, Spain the INE register at 1 January 2026, and
Germany the Destatis GV-ISys 30 June 2026 extract.

The public API is bounded and read-only: `GET /api/geography/countries` and
paginated `GET /api/geography/places` support country, query, place type,
parent and active filters. Responses include stable IDs, parent context,
airport labels/codes and served-locality context when an explicit mapping is
present. Search normalization is Unicode-aware (case/accents/combining marks,
hyphens/apostrophes and Arabic retained) and searches canonical plus
source-backed alternate names. Catalogue/admin indexes cover source identity,
country/type/parent/active and normalized names. PostgreSQL partial
`varchar_pattern_ops` indexes support the default active prefix search without
requiring another extension; one-character queries use exact matching and
punctuation-only queries are rejected. Querysets use select/prefetch to avoid
N+1 responses.

Every airport has a canonical administrative parent through a reviewed
country-specific ISO-region crosswalk. The versioned mapping file retains the
seven reviewed commercial contexts (ALG, CDG, ORY, BCN, MAD, FRA and MUC) plus
separate physical links for ALG, CDG, ORY and BCN. Phase 8C expands this into
161 active primary served mappings through deterministic source-identity and
municipality resolution. No display-name inference occurs in the Django
importer.

Focused import/API/data-quality tests cover idempotence, rename preservation,
source-scoped retirement, invalid boundary values, hierarchy cycles, Unicode,
same-name context, inactive filtering and mapping safety. Phase 8C adds an
exact coverage gate: every selectable airport has one active primary served
locality, and an unresolved airport is unavailable for matching. OurAirports
municipality hints are never promoted without deterministic catalogue
resolution.

Final Phase 8B verification:

- the Phase 8B baseline normalizer completed with 4 countries, 56,134 places,
  3,833 alternate names and 11 reviewed mappings; nine input artefacts have recorded SHA-256
  checksums, and the focused PDF/airport normalizer suite passed 3/3;
- the complete manifest imported transactionally into PostgreSQL 16 and a
  populated rerun completed in about 143 seconds with counts unchanged;
  Aflou retained internal ID 56106 / ONS source ID `0319` while remaining
  parented to wilaya 59;
- focused final geography import/API tests passed 14/14 on SQLite and 14/14 on
  PostgreSQL; the wider 251-test Locations/Trips/Parcels/Matching suite was
  green on both databases (SQLite: 39 expected skips; PostgreSQL: 34 expected
  skips);
- PostgreSQL `EXPLAIN (ANALYZE, BUFFERS)` used the partial normalized-name
  pattern indexes for canonical and alternate-prefix branches (0.256 ms in the
  local 56k-row rehearsal); API serialization is held to three queries by a
  regression assertion;
- Ruff, Django check, `makemigrations --check --dry-run`, and `git diff
  --check` are clean. Two UTF-8 PostgreSQL schema exports were byte-identical
  at SHA-256 `B16C470B0D25FB851AABE98D01AD6B1778CB90B31A742A670C9C1092AF1FCAA3`.
  The sqlc query directories remain empty, so no generated Go repository was
  changed.

## Phase 8C — canonical location UX and locality-based matching (2026-09-01)

Phase 8C is implemented end to end. Active V1 creation now follows
**Country → canonical Place → optional preferred exact point** for both Sender
requests and Traveler journeys. Flutter receives only bounded server-side
catalogue search results; it never downloads the 56k-row catalogue, creates
matching cities, or infers a locality from a pin. The same canonical Place
references are used by `DeliveryRequest`, `Journey`, and ordered `JourneyLeg`.

Matching locality is derived authoritatively from the selected `Place` (rather
than snapshotted or copied): a locality/municipality/commune resolves to itself,
and an airport resolves through its one active primary `SERVED`
`AirportLocalityMapping`. This keeps the identity stable and avoids drift if a
reviewed mapping changes. Compatibility compares only these canonical locality
IDs. Preferred coordinates, free-text labels, nearby cities, radius, and
geographic detour do not change basic V1 compatibility. Ordered multi-leg
subroutes, mode semantics, capacity, proof requirements and start/end leg
selection remain intact.

Every one of the 161 selectable scheduled-service airports has a deterministic
primary served-locality mapping: DZ 31, FR 49, ES 42, DE 39. The normalized
manifest contains 165 mappings total (161 served + four physical context
rows). `tools/geography/airport_locality_mappings_2026.json` seeds seven
high-impact served-city policies and four physical contexts. Of the remaining
154 airports, 81 use the maintained stable-ID source-context override table
for commercial semantics or ambiguous municipality nomenclature, and 73 use a
unique authoritative/source municipality-context resolution. Display-name
guessing is rejected. CDG and ORY both resolve to canonical Paris; ALG resolves
to the canonical Alger Centre commune under the reviewed commercial Algiers
policy. An airport that cannot be resolved is not selectable for matching.

Preferred exact points retain the legacy `Location` model but must reference
the selected canonical Place. The backend uses the existing route-provider
reverse-geocoding abstraction to validate country/locality context, ignores
client-supplied provider metadata, fails safely when provider context is
insufficient, and never promotes a point into a new city. Exact address,
coordinates, provider metadata and private notes remain hidden before the
funded Deal state under the existing backend authorization rules.

Legacy schema-2 requests and schema-1 journeys remain readable for private
fixtures and bounded compatibility tests. They are not guessed or backfilled
from arbitrary historical pins. The active DeliveryRequest and Journey write
contracts reject location-only payloads, and the active Location write API
requires `canonical_place`: all new V1 records use canonical Place references,
while optional Location IDs must be scoped to those Places. No unrelated
accounts or lifecycle/finance records were deleted.

Mobile localization covers English, French and Arabic, including RTL. Picker
states include loading, empty, error/retry, selected, debounce and stale
request cancellation; changing country clears incompatible results. Optional
preferred points can be skipped or marked flexible. Flight legs require airport
endpoints; DRIVE legs accept catalogue localities or airports.

Phase 8C migrations are additive and Django-owned:
`locations.0005_location_canonical_place`,
`parcels.0008_remove_deliveryrequest_parcels_delivery_schema_ver_and_more`, and
`trips.0007_remove_journey_journey_distinct_endpoints_and_more`. The
PostgreSQL `contracts/sql/schema.sql` was regenerated after applying them;
sqlc query directories remain empty, so no generated Go repository changed.

Verification:

- Django canonical/location/trips/parcels/matching plus posting-deposit
  integration suite: **97 passed** on SQLite and **97 passed** on PostgreSQL.
  The broader matching plus posting-deposit suite passes **181 tests with 29
  expected skips**.
- Flutter targeted Phase 8C picker/contract tests: **15 passed**; full mobile
  suite: **239 passed**; `flutter analyze --fatal-infos`: clean; Dart format:
  clean.
- Geography normalizer: **4 countries, 56,134 places, 3,833 alternate names,
  165 airport mappings**; normalizer unit tests **3/3**; exact airport coverage
  **161/161**.
- `manage.py check`, `makemigrations --check --dry-run`, Ruff on changed
  backend/tools paths, schema export and `git diff --check`: clean. Two local
  PostgreSQL schema dumps differed only in pg_dump's per-run nonce/version
  headers and were byte-identical after the repository's documented narrow
  normalization; sqlc generation is an explicit no-op because all query
  directories are empty.

Stripe, Chargily, email, map/geocoding and other external providers were not
activated.

### Phase 8D-V — admin visual and taste pass (2026-09-02, Claude)

A presentation-only pass over the Phase 8D operations console. No business
logic, no financial locking, no matching, no permission check and no migration
was touched; no provider was activated; no Flutter file was opened; Phase 8E
was not started. The work was reviewed against representative seeded states
rather than blank pages, using a new local dump of all 34 console screens.

**What was wrong.** The Phase 8D information architecture was right, but it
read as Django admin wearing a new palette. Two `.st-` layers fought Django's
own variables at the wrong specificity; the navigation was a wrapping band of
twenty flat links with no current-section anchor; routes printed as
`Paris · CDG · France → Algiers · ALG · Algeria` run-on strings; money sat in
prose; the "attention" panel disappeared when it was empty; a KYC operator met
tiny thumbnails and a generic dropdown instead of an evidence viewer and two
obvious decisions; and commission, deposit and FX were raw numeric fields with
no read-back.

**Design system.** `apps/core/static/shiptrip/admin.css` was rewritten as a
single token layer (canvas / surface / surface-2 / surface-3, three ink tones,
two line weights, six status families each with text/ground/line, accent, seal,
plus scales for radius, spacing, shadow and type). Both themes are defined for
every token. The shell keeps a dark ground in both themes, so it now carries
its own `--st-shell-fg` / `--st-shell-muted` that do not invert with the
content palette.

**Navigation.** One row of ten sections with icons and a seal-coloured current
underline, plus a second band listing the destinations inside the current
section only. Because a section tab alone would hide its siblings, the overview
carries a role-filtered map of every destination the signed-in role can open,
so nothing is more than one click from the landing page.

**Screens.** Overview separates raised queues from cleared ones without hiding
either. KYC and flight proof lead with large evidence, a waiting-time alert and
a distinct Approve / Reject pair in a bordered decision card. Journeys, Deals
and proofs render routes as a node ribbon with airport codes and per-leg mode.
Deal and Dispute lead with money. Settings explains commission as a worked
euro example from the real pricing engine, the deposit as a floor/rate/ceiling
band, and the Chargily rate as `1 EUR = 150.00 DZD` with the euro obligation
still named as canonical. System reports Healthy / Degraded / Needs attention
with a dot plus words, and still refuses to imply a worker heartbeat.

**Defects found and fixed during the pass** (all presentation-layer):

- Django's `#container` is a viewport-height column flex box, so the header
  shrank back to one line on any page tall enough to overflow, clipping the
  navigation under the breadcrumbs. Fixed with `flex: 0 0 auto`.
- Django's `responsive.css` turns the header into a column below 1024px, which
  gave the full-width navigation a 100% *height* basis and broke the shell at
  laptop and tablet widths. Beaten with a `body`-scoped rule.
- `#header a:link` outranks a two-class selector, so navigation links took
  Django's header link colour; in dark mode that resolved to dark ink on the
  dark shell and the whole navigation went invisible. Fixed by stating the
  navigation's own `:link`/`:visited` colours.
- A Django `{# … #}` comment cannot span lines (`tag_re` has no `DOTALL`).
  Three multi-line comments would have rendered as literal text on the page;
  one already did. All converted to `{% comment %}`.
- `--st-ink-3` failed WCAG AA at 11px on the sunken surface (3.58:1), which
  covered every table header, field label and secondary line in the console.
  Darkened to `#55636e`; the whole console now passes AA in both themes.
- The Approve button used `--st-ok`, a *text* token that inverts to a light
  mint in dark mode, putting white on mint at 2.24:1. Given its own
  `--approve-button-bg`, dark enough for white text in both themes.
- The overview's queue counts never reached the template, so the page said
  "Every queue is empty" beside "7 queues with work waiting".
- Evidence was listed twice on the KYC screen — once as a preview, once as a
  link row. The link row is now shown only for files that cannot be previewed.

**Accessibility.** Every rendered console page was audited with a computed
contrast sweep in both themes; the sweep reports zero failures. Status is never
colour alone (chip = dot + word); table headers are scoped; the search and
filter controls are labelled; `:focus-visible` is a 3px ring; destructive
actions are visually distinct from confirmations; `prefers-reduced-motion` is
honoured.

Files: `apps/core/static/shiptrip/admin.css` (rewritten),
`apps/core/admin_display.py`, `apps/core/templatetags/shiptrip_admin.py`,
`apps/admin_panel/console_views.py`, `apps/admin_panel/console_presenters.py`,
`apps/admin_panel/console_forms.py`,
`apps/admin_panel/tests/test_phase8d_console.py`, all fifteen
`templates/admin/console/*.html` (including a new `_route.html` partial),
`templates/admin/base_site.html`, `templates/admin/index.html`,
`tools/preview/dump_console_pages.py` (new),
`tools/preview/enrich_admin_preview.py` (new), `tools/preview/README.md`,
`docs/ADMIN_OPERATIONS.md`, `.claude/launch.json`.

Verification: full SQLite suite **1074 passed** (80 skipped);
PostgreSQL `admin_panel` + `core` + `disputes` + `kyc` + `accounts`
**206 passed**; `apps.admin_panel` **43 passed**; Ruff clean;
`manage.py check` clean; `git diff --check` clean. Four console tests were
updated where they asserted on copy this pass deliberately changed, and one
where it depended on an unescaped `&` the templates no longer emit.

Known remaining items, none blocking:

- **MINOR** — `apps/core/admin_display.py` and roughly thirty pre-existing
  files are not `ruff format` clean. The project gate is `ruff check`, which
  passes; this pass did not reformat files it only edited.
- **MINOR** — the brand seal's single letter sits at 3.9:1 on the terracotta
  disc. It is `aria-hidden` decoration rather than content, so it is exempt,
  but a darker disc would clear AA if the mark is ever made meaningful.
- **MINOR** — the payments table's provider column is sized for the seeded
  "Mock (tests/local only)" label and will read tighter than it will in
  production, where the values are "Stripe" and "Chargily".

### Phase 8D-F — finance refund/reconciliation deadlock repair (2026-09-02)

A focused concurrency repair for the MAJOR Phase 8D-R handed off. No payment,
pricing or refund product semantic changed, no migration was added, no provider
was activated, no Flutter file was touched, the admin visual redesign was not
started and Phase 8E was not started.

**The deadlock, reproduced.** `RefundRaceTests.
test_a_refund_racing_a_reconciliation_never_exceeds_the_capture` was run
repeatedly against a local PostgreSQL 16.2 cluster with `log_statement = all`,
`log_lock_waits = on` and `deadlock_timeout = 200ms`. It deadlocked in 2 of the
first 5 runs, and PostgreSQL reported:

```
ERROR:  deadlock detected
DETAIL: Process 4396 waits for ShareLock on transaction 2818; blocked by 14900.
        Process 14900 waits for ShareLock on transaction 2819; blocked by 4396.
        Process 4396: COMMIT
        Process 14900: SELECT ... FROM "finance_payment_attempt" ...
CONTEXT: while locking tuple (0,2) in relation "finance_payment_order"
         SQL statement "SELECT 1 FROM ONLY "public"."finance_payment_order" x
                        WHERE "id" = $1 FOR KEY SHARE OF x"
```

**The two transactions.** The statement log named them exactly.

* **A — `finance.services.request_refund` (pid 14900).** `_order_for_update` ->
  `PaymentOrder` id 1 `FOR UPDATE`; then `PaymentAttempt` id 1 `FOR UPDATE`.
  Order then attempt: the canonical direction.
* **B — `finance.services._persist_provider_event` (pid 4396),** the short
  transaction the webhook opens before any business row.
  `INSERT INTO finance_provider_event (..., attempt_id, order_id, ...)`, then a
  `ScheduledJob` insert, then `COMMIT`. It asks for no row lock at all.

**The cycle.** Django emits every foreign key as `DEFERRABLE INITIALLY
DEFERRED`, so B's foreign keys are not checked when the `INSERT` runs; they are
checked at `COMMIT`, as one `SELECT 1 FROM <parent> WHERE id = $1 FOR KEY SHARE`
per constraint, fired in constraint-creation order. For
`finance_provider_event` that order is `finance_payment_attempt` first and
`finance_payment_order` second — model field order, chosen by no application
code.

```
A holds  PaymentOrder   FOR UPDATE     ->  waits for PaymentAttempt FOR UPDATE
B holds  PaymentAttempt FOR KEY SHARE  ->  waits for PaymentOrder   FOR KEY SHARE
```

`FOR KEY SHARE` conflicts with `FOR UPDATE`, so each transaction blocks the
other and PostgreSQL kills B. The failure is intermittent because it needs B to
reach `COMMIT` inside the window where A holds the order row and has not yet
taken the attempt row.

**Root cause.** *Not* the ordering Phase 8D-R suspected. `reconcile_attempt`
does take `lock_payment_order_aggregate` before `PaymentOrder`, and
`request_refund` takes only `PaymentOrder -> PaymentAttempt`, but a suffix of the
canonical order is not an inversion, and the two never met in this deadlock —
`_persist_provider_event` commits before `reconcile_attempt` ever runs. The real
inverted order was the database's referential-integrity trigger order, and no
amount of reordering application statements can fix it, because one of the two
orders does not belong to the application.

**Canonical order, restated with a strength rule.** The order in
`apps/core/financial_locks.py` is unchanged:

```
DeliveryRequest/ParcelRequest -> Match -> Offer -> BoostPurchase -> Journey
  -> JourneyLeg -> KYC/proof/User witnesses -> Deal -> DealLegAllocation
  -> DealRecipient -> DealHandoverCode -> Dispute -> Rating -> PaymentOrder
  -> PaymentAttempt -> PaymentProviderEvent -> PaymentRefund -> Payout
  -> ledger -> ScheduledJob
```

What is new is the mode. **Every row in that graph is now acquired
`FOR NO KEY UPDATE`** — `select_for_update(no_key=True)` — never a bare
`select_for_update()`. PostgreSQL's row-lock conflict matrix is the whole
argument: `FOR KEY SHARE` conflicts with `FOR UPDATE` and with nothing else,
while `FOR NO KEY UPDATE` still conflicts with `FOR SHARE`, `FOR NO KEY UPDATE`
and `FOR UPDATE`. Two writers therefore still exclude each other exactly as
before, and a deferred foreign-key check no longer waits on either of them. The
stronger mode buys only the right to delete a locked row or change its primary
key; no writer in this graph does either — every row here is append-only or
updated in place — so nothing was given up. This removes the whole class of
implicit reverse edges in one move, including two more the audit found:
inserting a `finance_ledger_entry` or a `notification_outbound_message` while
holding a `PaymentOrder` lock takes `FOR KEY SHARE` on `deals_deal` at commit,
which inverts against every writer that enters through `lock_deal_aggregate`.

**Sibling paths audited.** Refund request, provider-event persistence, webhook
processing, `reconcile_attempt`, payment success and failure, manual refund
settlement, `refund_order_in_full`, deposit-expiry refund, order cancellation
and close-to-collection, guest links, payout release and freeze, dispute
settlement and manual payout were all read for application-level inversion.
None was found: every one of them either enters through `lock_deal_aggregate` /
`lock_payment_order_aggregate` or takes a suffix of the canonical order.
`_fund_deal_if_covered` and `apply_posting_deposit_credit` re-enter
`lock_deal_aggregate` from inside a finance transaction, and both callers
already hold that aggregate, so the re-lock is a no-op rather than a reverse
edge. `BusinessSettingsVersion` was added to the rule because
`PaymentOrder.business_settings_version` and
`PaymentAttempt.fx_settings_version` reference it, so an FX/pricing activation
held a lock a concurrent checkout's commit needed.

**One idempotency strengthening.** `request_refund` promised idempotency on the
key but only looked the key up *before* opening its transaction. Three
simultaneous operator clicks therefore all missed it, one created the refund and
the other two were refused with `RefundExceedsCapture` — safe for the money,
wrong as an answer. The key is now re-read inside the transaction, after the
order row is held, so simultaneous duplicates receive the same refund the
sequential retry already received. No amount, status, provider behaviour, or
error surface for a genuine over-refund changed.

**Financial safety.** Nothing was unlocked and no lock was removed. Every writer
still serializes on the same rows in the same order; only the conflict class
against foreign-key references changed. The layered over-refund guard is
untouched: `request_refund` refuses to exceed the attempt's capture,
`_recompute_order_money` clamps `refunded_eur_cents` to `paid_eur_cents`, and
the `fin_order_refund_within_capture` check constraint holds at the database.
EUR-cent canonical truth, Stripe EUR settlement, the Chargily DZD conversion
model and its frozen per-attempt FX rate, traveler reward, ShipTrip fee, posting
deposit, guest payment, payment protection and refund policy are all unchanged.

**Concurrency evidence.** New module
`apps/finance/tests/test_phase8df_lock_order.py`, 14 tests:

- **Structural contract (2).** An AST guard over the ten modules that lock
  canonical-graph rows asserts every `select_for_update` passes `no_key=True`,
  and a second test asserts the contract is still written beside the helper.
- **Emitted SQL (2).** `lock_payment_order_aggregate` and `lock_deal_lifecycle`
  are run under `CaptureQueriesContext`; every locking statement must say
  `FOR NO KEY UPDATE` and none may say a bare `FOR UPDATE`.
- **A — refund vs reconciliation (3).** The reproduction, asserting the webhook
  answers 200 rather than the 500 a `DeadlockDetected` becomes; a **30-round**
  repeated stress on one order and attempt; and a full refund followed by a
  racing one-cent refund that must be refused.
- **B — webhook vs refund (1).** A first-time capture on a second attempt
  landing while the first attempt is refunded. Every succeeded attempt ends
  either applied or carried unapplied and fully obligated for refund.
- **C — duplicate refunds (2).** Two partial refunds that both fit, and three
  simultaneous identical operator requests returning one obligation.
- **D — reconciliation concurrency (3).** Three distinct provider events for one
  attempt captured once; reconciliation after webhook; webhook after
  reconciliation.
- **E — failure/rollback (1).** A refund transaction killed mid-flight leaves no
  refund row, no ledger fact and no money-column drift, and the attempt is still
  refundable afterwards.

Every race asserts the ledger transactions the order touched still net to zero.

Verification:

- **Negative control.** Reverting only the `PaymentOrder` and `PaymentAttempt`
  lock modes in `_order_for_update`/`request_refund` reproduces the deadlock in
  **6 of 6** runs, and the new test fails deterministically with
  `Round 0 lost the provider event: the webhook answered 500`. The original test
  passed silently on those same runs, because the webhook view converts every
  exception into a 500 and the assertion it made still held. Restoring the
  repair returns it to **0 of 6**.
- **Stress.** `RefundRaceTests` — both tests, so 80 executions of the racing
  pair — ran **40 consecutive times: 40 passed, 0 failed, and 0 deadlocks
  recorded in the PostgreSQL server log.** A separate earlier loop ran the
  single original test **12 times, 12 clean**. Before the repair the same test
  deadlocked in 2 of the first 5 runs and then in the very next run.
- `apps.finance` on PostgreSQL 16: **356 tests, OK.**
- New module on PostgreSQL: **14 passed**; on SQLite **2 passed, 12 skipped**
  (`no_key` is a silent no-op where `has_select_for_update` is false, and the
  concurrency classes are correctly gated).
- **Full Django suite on PostgreSQL 16: 1074 tests, OK, 34 skipped — zero
  failures and zero errors.** Phase 8D-R ended this gate at 1060 tests with
  1 error and 34 skips; that error was this deadlock, and no previously
  hidden failure appeared behind it. The test count rose by exactly the 14
  added here and the skip count is unchanged.
- Full Django suite on SQLite: **1074 tests, OK, 80 skipped** (the 1060/68
  Phase 8D-R baseline plus this phase's 14, of which 12 correctly skip).
- Phase 8D integration re-verification on PostgreSQL — `admin_panel`, `kyc`,
  the admin dashboard, `disputes`, `finance`, `payments` and `deals`
  together: **514 passed** (8D-R's 500 plus this phase's 14). Admin console,
  finance, payments, refunds, payouts, disputes and verification/settings
  are unchanged in behaviour and no admin visual was touched.
- **One stale sibling guard was updated, not weakened.** Phase 8D-R's
  `CanonicalOfferLockShapeTests._assert_locks_are_well_formed` selected locking
  statements by the literal substring `FOR UPDATE`, which `FOR NO KEY UPDATE`
  does not contain, so the first full run reported `0 not greater than 0: this
  backend locks rows, so the negotiation must emit locks`. The helper now
  recognises both modes and still asserts the rule it exists for — a locking
  query over a `LEFT OUTER JOIN` must name its tables — against whichever mode
  the statement used. `apps.matching.tests.test_phase8dr_offer_locks`:
  **17 passed** on PostgreSQL afterwards, and the guard is still non-vacuous.
- `ruff check .`, `manage.py check`, `makemigrations --check --dry-run` and
  `git diff --check`: clean. **No migration was added**; a lock-mode repair
  changes no schema, so `contracts/sql/schema.sql` and sqlc regeneration do not
  apply.

Local harness note: the workstation's embedded PostgreSQL data directory lived
under the user temp folder and had lost `global/pg_control` between phases. It
was re-initialised under LocalAppData and reached through the existing
`SHIPTRIP_TEST_PGDATA` override that `config/settings/test_pg.py` already
honours. No repository file changed for it.

Remaining findings:

- **MINOR — legacy rails still lock `FOR UPDATE`.** The unrouted legacy views in
  `apps/matching/views.py`, `apps/verification/services.py` (refused for V1
  Deals), `apps/wallet` and `apps/payments` were deliberately left out of the
  strength rule and out of the structural guard's module list. They cannot
  execute against a V1 Deal, and Phase 8D-R already recorded the first two as
  removal candidates. They belong to the Phase 8E cleanup, not to this repair.
- **MINOR — `AdminInvitation` and `OutboundMessage`** are still locked
  `FOR UPDATE` and are outside the canonical graph. Neither is a foreign-key
  parent of a finance row, so neither can produce this cycle.
- The Phase 8D-R MINORs (`_covered_legs` dead code, unrouted legacy matching
  views), the Phase 8D telemetry MINOR and the three Phase 8C MINORs are
  unchanged and were deliberately not touched.

Phase 8D-F files: `apps/core/financial_locks.py`,
`apps/core/business_settings.py`, `apps/finance/services.py`,
`apps/finance/jobs.py`, `apps/finance/payout_release.py`,
`apps/finance/settlement.py`, `apps/parcels/services.py`,
`apps/disputes/services.py`, `apps/trips/services.py`,
`apps/matching/v1_services.py`, `apps/admin_panel/services.py`,
`apps/admin_panel/views.py`, `apps/admin_panel/console_views.py`,
`apps/admin_panel/management/commands/bootstrap_super_admin.py`,
`apps/accounts/views.py`, `apps/finance/tests/test_phase8df_lock_order.py`
(new), `apps/matching/tests/test_phase8dr_offer_locks.py` (the stale guard above)
and this status document. Nothing else in the working tree was modified.

### Phase 8D-R — PostgreSQL matching lock repair (2026-09-02)

A focused transaction/query repair for the blocker Phase 8D handed off. No
matching rule, price, money semantic, API contract, migration or admin visual
was changed, no provider was activated, no Flutter file was touched, and
Phase 8E was not started.

**Blocker.** On PostgreSQL the V1 sender-offer transaction could not create a
single offer:

```
django.db.utils.NotSupportedError:
FOR UPDATE cannot be applied to the nullable side of an outer join
```

(`psycopg.errors.FeatureNotSupported`), raised while locking the covered
`JourneyLeg` rows in `apps/matching/v1_services.py`. Reproduced with
`apps.matching.tests.test_v1_matching.V1NegotiationConcurrencyTests` against a
local PostgreSQL 16 cluster: both tests errored inside `setUp`, at the very
first `create_sender_offer` call.

**Root cause.** `JourneyLeg.origin` and `JourneyLeg.destination` became
nullable with Phase 8C canonical geography, so
`select_related("origin", "destination")` compiles to two
`LEFT OUTER JOIN "locations_location"` clauses. The leg lock in
`_create_sender_offer_locked` and `_counter_offer_locked` was a bare
`select_for_update()`, which emits a trailing `FOR UPDATE` covering every table
in the query — including the nullable side of those joins. PostgreSQL rejects
that form outright. `_accept_offer_locked` already used
`select_for_update(of=("self",))` and was unaffected, which is why acceptance
paths looked healthy while every offer creation failed. The neighbouring
`DeliveryRequest` locks were likewise already scoped with
`of=("self", "parcelrequest_ptr")` and compile correctly despite their own
nullable `pickup_location`/`delivery_location` joins.

**Why SQLite never exposed it.** The SQLite backend reports
`has_select_for_update = False`, so Django drops the locking clause before the
query is compiled — `select_for_update()` is a silent no-op there and no
`FOR UPDATE` is ever emitted. The dedicated concurrency classes are
additionally gated on `@skipUnlessDBFeature("has_select_for_update")`, so no
SQLite run could reach the statement even in principle. The repository's CI
Django job does run on PostgreSQL 16, but the Phase 8B–8D canonical-geography
work is still uncommitted, so CI has never seen this tree.

**Repair.** One documented helper, `_lock_journey_legs(journey)`, now performs
the leg lock for creation, counter and acceptance with
`select_for_update(of=("self",))`, emitting
`... FOR UPDATE OF "trips_journey_leg"`. The locked set is unchanged in intent:
the per-segment capacity rows the transaction actually writes. The read-only
`Location` rows — which this statement could never have locked, and which no
caller meant to lock — are simply read through the same join. The identical
latent defect was found by audit and repaired in the unrouted legacy
`OfferAcceptView` (`Match.select_related("trip")`, also nullable). No other
`select_for_update` call site in the monolith joins to a nullable relation.

**Transaction safety.** Nothing was unlocked to make the query compile. Before
the repair PostgreSQL took no leg lock at all, because the statement never
executed; after it, the leg rows are locked on that backend for the first time.
The lock order is unchanged and consistent across every writer:

```
DeliveryRequest (+ ParcelRequest base) → Match → Offer → Journey → JourneyLeg
  → KycSubmission → JourneyLegProof → User
```

Creation takes request → journey → legs and then inserts its Match/Offer, so it
never holds a negotiation row lock ahead of the journey; `counter_offer`,
`accept_offer` and `core.financial_locks.lock_deal_aggregate` approach the same
rows in the same direction. The request-row lock still serializes competing
writers for one request, the `match_unique_pending_journey` partial unique index
still makes a duplicate pending Match impossible, and the post-lock re-reads of
request status and journey status are still what decide — not the pre-lock
preflight.

**Regression coverage.** `apps/matching/tests/test_phase8dr_offer_locks.py`
(new, 17 tests) exercises the repaired path over the production shape: a
canonical Paris → Jijel request against a CDG → ALG → Jijel FLIGHT + DRIVE
journey whose legs carry `origin_place`/`destination_place` only and no
`Location` rows at all. It covers a valid offer with the correct start/end
legs, Match and Offer contents and the OFFER_CREATED event; wrong sender;
closed request; inactive journey; self-match; the target-traveler restriction;
canonical locality identity (a metres-away twin Paris is refused while the real
one is accepted, so proximity can never stand in for identity); an invalid leg
range; counter; and acceptance allocating both legs. Two tests flip request and
journey state *between* preflight and lock to prove the locked re-read decides.
A structural guard asserts that every `FOR UPDATE` the negotiation emits names
its tables whenever the query outer-joins. Three PostgreSQL-only concurrency
tests prove the lock is real: an in-flight proposal blocks a competing
`JourneyLeg` capacity write until commit (and the same write succeeds
afterwards), two racing proposals on one request/journey leave exactly one
pending Match, and two requests sharing one journey both settle without
deadlock.

Verification:

- The new module fails **8 of 17** against the pre-repair code and passes
  **17/17** on PostgreSQL; on SQLite it is **14 passed, 3 skipped** (the
  concurrency class is correctly gated).
- `apps.matching` + `apps.parcels` + `apps.trips` on PostgreSQL: **251 passed,
  34 skipped** (234 existing plus the 17 new; every skip is a retired legacy
  Trip/DZD path). `apps.matching.tests.test_v1_matching` alone: **18 passed**.
- Full Django suite on PostgreSQL 16, **before** the repair: 1043 tests,
  **413 errors**. The exact `FOR UPDATE cannot be applied to the nullable side
  of an outer join` message appears **826** times, across `finance` (209),
  `disputes` (47), `matching` (42), `handover` (40), `notifications` (33),
  `deals` (22), `ratings` (15), `admin_panel` (4) and `core` (1). Phase 8D's
  66 errors were a 102-test slice of this same cascade.
- Full Django suite on PostgreSQL 16, **after** the repair: 1060 tests,
  **1 error, 34 skipped** — the cascade is gone, and the one remaining error is
  the independent finance deadlock recorded below.
- Phase 8D integration re-verification on PostgreSQL — `admin_panel`, `kyc`,
  the admin dashboard, `disputes`, `finance`, `payments` and `deals` together:
  **500 passed**. Matching no longer poisons the integration run.
- Full Django suite on SQLite after the repair: **1060 tests, all passed,
  68 skipped**. Nothing regressed on the fast backend.
- `ruff check .`, `manage.py check`, `makemigrations --check --dry-run` and
  `git diff --check`: clean. **No migration was added** — this was a query and
  locking repair, and `contracts/sql/schema.sql` is untouched by it, so no
  schema or sqlc regeneration applies.

Local test-harness note: `config/settings/test_pg.py` is the gitignored local
PostgreSQL runner. It lacked the throttle-rate override that
`config/settings/test_local.py` and the CI Django job both carry, so a long run
tripped the 60/min anon budget and reported 429s as `apps.accounts` failures.
The same documented override was added to that local file; no repository file
and no product throttle changed.

Remaining findings:

- **MAJOR — independent finance deadlock, newly visible. RESOLVED in
  Phase 8D-F, above.** The suspected `lock_payment_order_aggregate`
  ordering below turned out not to be the cycle; the reproduction showed
  the inverted order was PostgreSQL's own deferred foreign-key check
  order on `finance_provider_event`, and the deadlock is on
  `finance_payment_order`, not `finance_payment_attempt`. The original
  observation is kept verbatim below because it is what led there.
  `apps.finance.tests.test_concurrency.RefundRaceTests.test_a_refund_racing_a_reconciliation_never_exceeds_the_capture`
  intermittently raises `psycopg.errors.DeadlockDetected` on
  `finance_payment_attempt` (roughly one run in three in isolation) when
  `finance.services.request_refund` races a webhook-driven
  `finance.services.reconcile_attempt`. `reconcile_attempt` takes the full
  cross-domain aggregate through `lock_payment_order_aggregate` before the
  `PaymentOrder` row; `request_refund` opens with `_order_for_update` and takes
  no aggregate first. This is not a matching defect and is not caused by this
  repair — before it, the same test errored on the nullable-join lock during
  fixture setup, so the deadlock could never be reached. It belongs to the
  finance/concurrency owner.
- **MINOR** — `apps/matching/v1_services.py:_covered_legs` is now unreachable;
  its `for_update` branch is dead code kept only by its own definition.
- **MINOR** — the legacy, unrouted `OfferAcceptView` and `CounterOfferView` in
  `apps/matching/views.py` are dead alongside the retired legacy routes. The
  nullable-join lock in the former was repaired rather than left broken, but
  the classes themselves remain candidates for removal.
- The three Phase 8C MINORs (parent `admin_level`, remaining Flutter semantic
  activation controls, retired manual-address strings) and the Phase 8D
  telemetry MINOR are unchanged.

Phase 8D-R files: `apps/matching/v1_services.py`, `apps/matching/views.py`,
`apps/matching/tests/test_phase8dr_offer_locks.py` (new) and this status
document. Nothing else in the working tree was modified.

### Phase 8D — Admin functional UX rebuild (2026-09-02)

The Django admin entry point is now a role-aware ShipTrip operations console
for the nontechnical owner and staff roles. `/admin/` opens an actionable
overview instead of the raw model directory. The primary navigation is filtered
by the existing Phase 6A capability matrix (Ops, Support, Finance, Trust /
Verification and Super Admin); the primary navigation exposes raw Django model
screens only through the explicit Super Admin “Technical records” escape hatch.
Existing model-level authorization on bookmarked technical URLs is unchanged.

Delivered surfaces:

- Action queues for KYC, flight proofs, disputes, payment failures, refunds,
  payouts, failed jobs, email and provider readiness. Counts are authoritative
  database counts and link to the matching filtered queue; zero queues stay
  visible as checked, quiet states.
- Users with name/email search, account and KYC state, activity totals and a
  safe detail page. Requests, Journeys, Deals and disputes link back to the
  user without exposing exact private locations to roles that cannot see them.
- KYC and flight-proof review with applicant/Traveler context, canonical route
  and flight details, previous attempts, authorized image previews and
  short-lived private evidence links,
  explicit Approve/Reject actions and required rejection reasons. Evidence
  access is capability-gated and audited; object-store bucket/key values never
  appear in HTML.
- Delivery requests, ordered FLIGHT/DRIVE Journeys, segment capacity and proof
  readiness, plus coherent Deal pages showing Sender/Traveler, canonical route,
  agreed EUR terms, payment attempts, lifecycle, protection and dispute state.
- Dispute queue/detail with age, participants, evidence, money at stake, payout
  freeze state, status notes and a two-step server-side resolution preview /
  confirmation. Final resolution re-locks and re-plans through the existing
  settlement service, so the preview is never authoritative and double
  settlement remains impossible.
- Finance pages for payments, refunds, payouts and append-only ledger. Amounts
  are rendered in human EUR units while provider currency/reference and failure
  context remain visible. Refund requests and manual refund/payout evidence
  use existing idempotent audited services; no mock payment path was added.
- Staff invitations, fixed role matrix, role replacement, access enable/disable,
  revoke and replace actions. Invitation plaintext tokens remain email-only and
  are never rendered in the browser; self-disable and Super Admin guardrails
  remain enforced by the service layer.
- Grouped business settings for commission, deposit, EUR floors, FX and
  provider availability, with human units, immutable revision creation,
  explicit confirmation/reason fields and readable policy guardrails including
  the 30-minute delivery-code buffer and 48-hour payout protection window.
  Existing Deal snapshots are not rewritten. No provider was enabled by this
  phase.
- System & operations health for database, Redis, routing, KYC limiter mode,
  durable jobs, email and finance worker signals; filtered failed-job and email
  queues; geography catalogue summary;
  and readable audited admin activity. Technical records are owner-only.

Implementation is additive and backend-only for Phase 8D: new console views,
forms, presenters, templates, navigation and CSS sit on top of the existing
audit services. No schema migration or contract regeneration was required.
No Flutter/mobile files, provider credentials, external
provider activation or Phase 8E work was included.

Verification:

- `manage.py check`: clean; all new Python modules compile; Ruff on changed
  backend/admin files: clean.
- Direct render smoke test against a freshly migrated SQLite schema: all 18
  overview, queue, finance, staff, settings, system, geography, audit and
  technical routes returned HTTP 200; KYC detail rendered evidence and review
  controls.
- The expanded SQLite regression slice passed **189 tests**, including the
  Phase 8D HTTP/session/CSRF task tests, Phase 6A staff and permission tests,
  review-email events, raw Django dashboard, KYC, Journeys, finance/policy/jobs,
  disputes and dispute presentation. The 24 new console tests exercise real
  HTTP handling, not direct view dispatch: confirmed KYC and proof decisions,
  private signed retrieval and denied roles, audit records, invite/revoke/role/
  access flows, commission and FX revision creation, dispute preview versus
  settlement, refund creation, currency exponents and sanitized storage errors.
- **33 PostgreSQL admin/verification/staff/settings tests passed** against a
  uniquely named disposable local database. The broader 102-test PostgreSQL
  finance/dispute/concurrency attempt had **66 errors**, predominantly during
  fixture offer creation, due to the pre-existing nullable-join lock failure
  below. It is not a green PostgreSQL integration result.
- Local Python 3.14 / Django 5.1.4 raises `Context.__copy__` errors even in
  unmodified admin tests. Verification was therefore rerun with Python 3.12
  and the repository's pinned requirements, matching the production Dockerfile;
  full HTTP and raw Django admin tests pass on that runtime. No production
  dependency was changed.
- Desktop and 700px-wide visual checks cover navigation, evidence, staff,
  settings and disputes. Review-only evidence is explicitly synthetic; no
  real private identity document or external provider was accessed. The
  Impeccable check returned no findings. Migration dry-run reports no changes.

Final review corrections within Phase 8D include visible staff confirmations,
atomic invitation replacement, private dispute text remaining evidence-gated,
currency-aware manual payout amounts (whole DZD versus EUR cents), proof
readiness across every flight leg, current KYC approval rather than a stale
denormalized flag, distinct form label IDs, and filtered queue destinations.

Remaining findings / handoff:

- **MAJOR — existing PostgreSQL matching integration regression. RESOLVED in
  Phase 8D-R, above.** `apps/matching/v1_services.py:603` applied
  `select_for_update()` to JourneyLeg with
  `select_related("origin", "destination")`. Those relations are nullable after
  canonical geography, so PostgreSQL rejected the outer-join lock before an
  offer could be created. Reproduced independently through the real scenario
  factory; this file had no Phase 8D edits. The broader finance/dispute/race
  regression could not be signed off until it was handled in a separately
  authorized integration fix, which Phase 8D-R is. Matching business behavior
  was not changed by Phase 8D or by the repair.
- **MINOR — telemetry limitation.** The existing system has durable queue
  state but no reliable per-worker heartbeat for email/finance/reservations.
  The console explicitly distinguishes queue state from worker liveness rather
  than inventing an “online” indicator.
- The three existing Phase 8C MINORs remain tracked below: parent `admin_level`,
  roughly twelve remaining Flutter semantic activation controls, and retired
  manual-address localization strings. They were not changed by Phase 8D.
- Functional UI is ready for Claude's focused visual review. PostgreSQL
  integration is not fully cleared; Phase 8E has not been started.

Phase 8D files: `apps/admin_panel/console_{forms,presenters,urls,views}.py`,
`apps/admin_panel/services.py`, `apps/admin_panel/tests/test_phase8d_console.py`,
`apps/disputes/services.py`, `apps/core/admin_display.py`,
`apps/core/templatetags/shiptrip_admin.py`, `apps/core/tests/test_admin_dashboard.py`,
`apps/core/static/shiptrip/admin.css`, `config/urls.py`,
`templates/admin/base_site.html`, `templates/admin/console/*`,
`tools/preview/dump_console.py`, `docs/ADMIN_OPERATIONS.md`, this status document
and the preview-tool README. Other existing working-tree changes were preserved.

### Phase 8C UX review pass (2026-09-02)

A bounded Flutter UX/quality review of the shipped Phase 8C flow. No backend
geography model, canonical Place identity, matching-locality derivation,
airport mapping, API semantics, privacy rule or Journey semantic was changed;
the pass is frontend-only and Phase 8D was not started.

What the review found and fixed:

- **Country selection.** The step was headed with `locationCountryField`
  ("Country code"), a leftover from the retired manual-address form, above raw
  Material `ChoiceChip`s, and the catalogue's English country names were shown
  verbatim in French and Arabic. It is now a titled question with flag-bearing
  ShipTrip pills, localized names for the four launch countries (server name
  retained as fallback), and a selected state carried by fill *and* a check
  rather than colour alone.
- **Search layout.** The search field lived inside the results `ListView`, so
  it scrolled away with its own results, and the list used a hard-coded
  48 dp bottom pad instead of `AppScrollPadding`. The country question now owns
  the page until it is answered, then collapses to one pinned row — chosen
  country plus a Change affordance — above a pinned search box, with the
  results scrolling beneath. A first attempt at a horizontally scrolled country
  strip was rejected because it pushed Germany off a 411 dp viewport.
- **Result rows.** Rows were `Card`+`ListTile` with an LTR-hard-coded chevron
  and a `Locality`/`Airport` type word. They are now a shared `PlaceResultRow`:
  a mode-tinted glyph tile, the name, an AIRPORT mark and a monospaced
  LTR-locked IATA badge for airports, a direction-aware chevron, and a merged
  semantic label.
- **Algeria and same-name context.** A commune whose wilaya shares its name
  rendered as two stacked copies of one word ("Jijel" over "Locality · Jijel").
  Context now falls through to the country when the parent adds nothing, and
  keeps the parent whenever it disambiguates. Exposing the parent's tier
  ("Jijel Wilaya", "Nord department") would need the API to serve the parent's
  `admin_level`; it is recorded below as a MINOR enhancement, not assumed.
- **Airports.** An airport with no catalogue parent fell back to the raw
  country code ("Airport · FR"). It now falls back to the country's localized
  name. The server's matching locality is still never surfaced.
- **Preferred point.** The field could set and replace a point but never
  remove one, and its copy did not distinguish the required matching place
  from the optional operational preference. `PreferredPointField` now shows
  "Flexible within {place}" as a real answer in primary ink, carries an
  Optional mark, states outright that matching runs on the place, and offers
  removal. The map step gained a Decide later action.
- **Map transition.** The map opened titled "Choose a place" with no indication
  of which place constrained it, and silently fell back to the Algiers frame
  for a catalogue row without coordinates. It now shows a persistent context
  strip naming the selected place, names that place in the confirm helper, and
  says so when the catalogue has no centre to open on.
- **Dependent resets.** Changing a canonical place silently discarded its
  preferred point. The user is now told. Changing country is a visible return
  to the country question rather than an invisible clear.
- **Review step.** Two rows both labelled "Preferred meeting point" were
  indistinguishable; they now name their end and state the flexible case
  instead of omitting it.
- **Accessibility.** `Semantics(button: true, …)` wrapped around
  `ExcludeSemantics` produces a control a screen reader announces correctly and
  cannot activate — the tap action is discarded on the way up. Fixed on the
  Phase 8C path (`AppSelectField`, `AppIconButton`, `PlaceResultRow`,
  `CountryChoiceTile`, the country row) and covered by a regression test. The
  same pattern remains elsewhere in the app and is recorded below.

Files changed: `mobile/lib/design/components/place.dart` (new),
`mobile/lib/features/location/preferred_point_field.dart` (new),
`mobile/lib/features/location/canonical_place_picker_screen.dart`,
`mobile/lib/features/location/location_picker_screen.dart`,
`mobile/lib/features/requests/request_create_screen.dart`,
`mobile/lib/features/journeys/journey_create_screen.dart`,
`mobile/lib/app/router.dart`, `mobile/lib/design/components/forms.dart`,
`mobile/lib/design/components/primitives.dart`, the three ARB files and their
generated localizations, plus `mobile/test/canonical_place_picker_test.dart`,
`mobile/test/preferred_point_test.dart` (new) and
`mobile/test/design/place_semantics_test.dart` (new).

Verification: `dart format` clean; `flutter analyze --fatal-infos` clean;
`flutter test` **269 passed** (239 baseline plus 30 review tests, including a
6-device x 3-locale render matrix over the picker). No Django, tools or
contract file was touched.

Known remaining items, none blocking:

- **MINOR** — naming a parent's administrative tier in a result ("Jijel
  Wilaya", "Nord department", "Madrid province") would need
  `GET /api/geography/places` to serve the parent's `admin_level` alongside
  `parent_name`. Left for Codex to decide; the client does not guess it.
- **MINOR** — the `Semantics` + `ExcludeSemantics` activation defect above
  still affects roughly a dozen controls outside the Phase 8C path
  (`chat_list_screen`, `home_screen`, `notifications_screen`,
  `language_screen`, `appearance_screen`, `rate_screen`, `guest_pay_screen`,
  `navigation.dart`, `sheets.dart`, `forms.dart` check/segmented/step
  controls). The fix is one `onTap:` on the outer `Semantics`; it belongs to an
  app-wide accessibility pass, not to a location review.
- **MINOR** — the retired manual-address strings (`locationCountryField`,
  `locationCountryHint`, `locationCountryInvalid`, `locationCityField`,
  `locationRecent`, `locationCityOnly`, `locationExactAddress`,
  `locationAirports`, `locationExactRequired*`) are now unreferenced in all
  three ARB files. They were left in place rather than removed inside a UX pass.
- Hardware QA on a physical device is still pending, as for Phase 8A/8C.

### Phase 8E — final integration, tracked cleanup and release candidate (2026-09-02)

Phase 8E closes the bounded items Phases 8C and 8D-V recorded, repairs two
defects found while assembling the release, ships the reviewed geography
catalogue inside the artefact, and takes the accumulated Phase 8A–8D worktree to
a committed, deployed private release candidate. No V1 decision was revisited:
Kaba/ProductRequest stays retired, economics stay canonical EUR, the sender
still proposes first, exact locations stay hidden until funding, the traveler
still cannot retrieve a delivery code, and matching still compares canonical
locality identities only.

**Geography parent tier (Phase 8C MINOR, closed).** `GET /api/geography/places`
now serves `parent_admin_level` beside `parent_name`, and inside
`matching_locality` / `served_locality`, taken verbatim from the reviewed
source — `wilaya`, `region`, `department`, `autonomous_community`, `province`,
`state`, `district`. It was already on every row; nothing was fabricated, and a
source that records no tier serves an empty string. Flutter uses it to say
"Jijel Wilaya" where it previously had to fall through to "Algeria", because a
commune stacked under an identically named parent read as two copies of one
word. A tier the app has no phrasing for falls back to the bare parent name
rather than being inferred from the country. Seven localized tier phrasings were
added in EN/FR/AR; the French and Arabic forms use apposition and idafa
respectively, so no elision or agreement is guessed. The place search stays at
three queries.

**Flutter activation defect (Phase 8C MINOR, closed).** `Semantics(button:
true, …)` wrapped around `ExcludeSemantics` announces a control correctly and
discards its tap action, so the control is a button a screen reader cannot
press — worse than an unlabelled one, because it looks finished. Phase 8C fixed
the five controls on the location path. The audit found 22 such pairs; 17 were
unfixed and 16 of those were genuinely interactive. All are now fixed: the
segmented choice, the check tile, the step indicator, the bottom navigation bar,
the option sheet, chat rows, notification rows, appearance and language options,
profile rows, boost packages, guest and checkout payment tiles, the rating tag
chips, and the star rating. Six of those nodes were also announcing *nothing* —
`ExcludeSemantics` had eaten the only text they had — and were given labels.
Two cases were not a missing `onTap:`:

- The star rating declares `slider: true`, which is operated with increase and
  decrease rather than a tap; it now carries `onIncrease` / `onDecrease`.
- The step indicator's outer node is a progress readout, not a button. Wrapping
  the whole row in `ExcludeSemantics` threw away back-navigation to completed
  steps. Each completed step is now its own semantic button; steps still ahead
  of the user stay out of the tree, as before.

`PlaceContextStrip` and the decorative glyphs stay excluded — they are not
controls. Beyond per-control tests, a source-level guard
(`test/design/semantics_activation_guard_test.dart`) fails the suite if any
`Semantics` node claiming an interactive role sits above an `ExcludeSemantics`
without the matching action. It was verified to actually catch a reintroduction
rather than pass vacuously.

**Retired localization strings (Phase 8C MINOR, closed).** The ten
manual-address keys (`locationCountryField`, `locationCountryHint`,
`locationCountryInvalid`, `locationCityField`, `locationRecent`,
`locationCityOnly`, `locationExactAddress`, `locationAirports`,
`locationExactRequiredNotice`, `locationExactRequiredRow`) were confirmed
unreferenced by a word-boundary search over `lib/` and `test/` and removed from
all three ARB files. No active key was touched, and `flutter gen-l10n` reports
no untranslated messages.

**Matching dead code (Phase 8D-R MINOR, partly closed).**
`apps/matching/v1_services.py:_covered_legs` had no caller anywhere in the
repository and was removed; `InvalidLegRange`, which it raised, is still used by
the live leg-range validation and stays. The unrouted legacy
`TravelerApplyView`, `SenderApplyView`, `CounterOfferView` and `OfferAcceptView`
are **retained and documented** rather than deleted. Nothing routes, imports or
calls them, but they are the pre-V1 traveler-first behaviour that comments in
`apps.parcels` still point at, and they are the reason
`apps/finance/tests/test_phase8df_lock_order.py` excludes `apps.matching.views`
from the canonical finance lock graph. Removing them is a legacy-retirement
change, not a release-candidate cleanup. The module docstring was corrected: it
had been advertising retired endpoints as if they were live, and now names the
routed set, points every V1 negotiation write at `v1_views`, and says outright
that the legacy classes must not be given a route.

**Legacy lock rails (unchanged, as instructed).** `apps.verification`,
`apps.wallet` and `apps.payments` were not refactored. Active V1 does not reach
them and they do not participate in the finance lock graph.

**Admin MINORs (Phase 8D-V, two closed, one declined).** The brand seal moved
from `#d0602c` (3.9:1 against its white letter) to `#b94e22` (5.03:1); it is
`aria-hidden` decoration and formally exempt, but the letter is still read by
eye. The console's leading table column got a 150 px floor and a non-wrapping
identity line, so a page of short real provider values ("Stripe", "Chargily")
no longer collapses a column that the long seeded label made comfortable. The
`ruff format` MINOR was **declined**: the project gate is `ruff check`, which
passes, and reformatting roughly thirty pre-existing files would bury this
release in an unrelated diff.

**Defect found: the SQL schema contract carried a foreign database.** The
worktree's regenerated `backend/contracts/sql/schema.sql` contained pre-Django
Prisma-era enum types (`MatchStatus`, `ParcelStatus`, `ParcelType`, `Role`,
`TransactionType`) and their tables — 1,384 added lines against HEAD's 7,296.
No migration creates those objects; the file had been dumped from a developer
database that still carried them. CI's schema-drift gate regenerates from a
fresh `migrate`, so this would have failed the gate, and as a contract it
described a database that does not exist. It was regenerated from a clean
PostgreSQL 16 database built by `migrate` alone: 7,955 lines, 671 added and 12
removed against HEAD — the five geography tables plus the constraints the Phase
8C migrations dropped, and nothing else. Two consecutive dumps were identical
after the documented nonce normalisation (SHA-256
`82B24DB8D0465BA1B86557197E732F123B30A0B1D7B337097763F7B56858C45C`).

**Defect found: the release had no geography data.** The Phase 8C write
contract refuses a `DeliveryRequest` or a `Journey` that does not reference a
canonical `Place`, and the catalogue lived only as a 28 MB manifest outside the
repository. A deployment of this code with an empty catalogue is a deployment on
which nobody can create anything — and the previously deployed release answers
404 for `/api/geography/countries`, so this is the first release that needs it.
The reviewed manifest now ships in the image as
`backend/monolith/apps/locations/data/geography_manifest_2026.json.gz`
(deterministically gzipped, 1.05 MB; uncompressed SHA-256
`b4aad209f4ae7ecb264fc9ae4b5d9b4b61b7ff9d918ca470729db93d1abb7692`), so one
release identifier carries the code and the exact reviewed data.

`import_geography` reads `.gz`, defaults to the bundled artefact, and gained
`--skip-if-current`, which compares the manifest's uncompressed-content digest
against a new `locations_geography_catalogue_import` row and returns after one
indexed read when they match. The marker is written inside the same transaction
as the rows it describes, so a rolled-back import cannot leave a marker that
makes the next boot skip a catalogue that is not there. `backend/railway/start.py`
runs it **after** the gateway is listening: a first import takes minutes, and
ahead of readiness it would fail the platform health check and roll the
deployment back. A failure is loud and non-fatal — the service keeps serving and
the console reports a catalogue that is not at the shipped digest.
`--deactivate-missing` is deliberately absent from the boot path, and a test
asserts all of this positionally, including that no `.dockerignore` pattern
drops the artefact.

Rehearsed against PostgreSQL 16: migrations applied clean, the first import took
145.7 s at a 280 MB peak and produced 4 countries / 56,134 places / 3,833
alternate names / 165 mappings, and the second run was a 2.9 s no-op. This
reverses the earlier "keep the data out of the release" position, and
`tools/geography/README.md` records why.

**Provider mode is now readable without reading a secret.** Configuration,
enablement and test-versus-live are three different facts, and only the first
two were reported anywhere. Each gateway now derives a `credential_mode` —
`test`, `live`, `unknown` or `not_configured` — from its credential's documented
shape: Stripe's key prefix, and for Chargily the key prefix cross-checked
against the API base, where a live key against the test base (or the reverse)
reports `unknown` rather than picking a half. It never returns, logs or compares
a key value. It surfaces in `/api/admin/health/deep`, in
`/api/admin/provider-health` through a new operator-only `as_operator_dict()`,
and on the console's System and Settings pages. The payer-facing `as_dict()`
contract is unchanged, and a test pins that the operational fields cannot leak
into a checkout response.

Deployed provider state was established **without reading any key**: an unsigned
webhook returns 400 `invalid_webhook_signature` when the signing secret is
configured and 503 `provider_not_configured` when it is not. Both Stripe and
Chargily answered 400 and the mock rail answered 503, confirming that both real
rails have signing secrets configured and that the mock rail is correctly
refused in production. Test-versus-live and business-settings enablement were
**not** determined in this phase: both need either an authenticated admin
session or the raw keys, and the operator reads them from the console once this
release is deployed. No provider was enabled, disabled or otherwise changed, and
no charge of any kind was created.

**Object storage.** KYC evidence is stored in the private `S3_BUCKET_KYC` and
reachable only through a short-lived presigned redirect behind `view_kyc` plus
`view_evidence`, audited, with `Cache-Control: no-store` and
`Referrer-Policy: no-referrer`. Dispute evidence **does** have a safe private
path — `S3_BUCKET_DISPUTE` (falling back to the KYC bucket), the same presigned
TTL, and an authorization check that admits only the two deal parties or staff.
The earlier concern that it lacked one is closed. The deployed gateway exposes
no bucket: unauthenticated `POST /api/kyc/submit` answers 401 through the Go KYC
service rather than 404, and the alias `/kyc/submit` behaves identically.

**Email.** Outbound transactional email remains intentionally inactive. It was
not enabled, and no transactional mail was sent in this phase.

**Local harness note.** A full SQLite run on a workstation that also has the
gitignored `config/settings/test_pg.py` reports one discovery error unless
`SHIPTRIP_TEST_PGDATA` points at a healthy embedded cluster: Django's test
discovery imports every module under `config/settings/`, and that module boots
an embedded PostgreSQL on import. It is a local-only artefact — the file is
gitignored and never reaches CI — but it will confuse the next person who runs
the suite without the variable set.

#### Phase 8E release record

- **Release commit** `0a61cba063e899092391613e05fde64ea959e00a`, pushed to
  `is-bo/shiptripis` `main` (`cef2a9c..0a61cba`). The `upstream`
  `islamouahab/ShipTrip` remote is push-disabled and was not written to.
- **Local gates on that exact tree:** PostgreSQL 16 **1102 passed / 34 expected
  skips**, SQLite **1102 passed / 80 expected skips**, Flutter `dart format`
  clean, `flutter analyze --fatal-infos` clean, `flutter test` **281 passed**
  (269 baseline plus 12 Phase 8E tests). Ruff, `manage.py check`,
  `makemigrations --check --dry-run`, `git diff --check`,
  `tools/check_static_web.py`, Go build/vet/unit tests all clean. Caddy
  validation needs Docker, which the workstation lacks; it runs in CI.
- **CI** run `33681208736` on `0a61cba`: **success**, all six jobs — Go unit,
  Go integration (real Redis), Django, Production config + static web, Flutter,
  and Schema drift. The drift job passing is the independent confirmation that
  the regenerated `schema.sql` matches a clean `migrate`.
- **Railway** deployment `32e74fb3-6085-455b-a7b2-f732357574ea`: **SUCCESS**,
  production environment, one replica (unchanged — the local KYC limiter
  requires exactly one). `RELEASE_ID` moved from `v1.0.0-rc.1+cef2a9c` to
  `v1.0.0-rc.2+0a61cba`; no other variable was read or written.
- **Migrations applied:** `locations.0004_country_place_airportlocalitymapping_and_more`,
  `locations.0005_location_canonical_place`,
  `locations.0006_geographycatalogueimport`,
  `parcels.0008_remove_deliveryrequest_parcels_delivery_schema_ver_and_more`,
  `trips.0007_remove_journey_journey_distinct_endpoints_and_more`.
- **Geography import on Railway:** started 21:00:11 UTC, committed 21:03:04 UTC
  (173 s), reporting content digest
  `b4aad209f4ae7ecb264fc9ae4b5d9b4b61b7ff9d918ca470729db93d1abb7692` and
  4 countries / 56,134 places / 3,833 alternate names / 165 mappings. Readiness
  was green throughout; the catalogue was briefly empty between readiness and
  the import's commit, exactly as designed.
- **Deployed catalogue verified through the public API:** DZ 69 wilayas and
  1,541 communes, FR 34,875 communes and 119 parents, ES 8,132 municipalities
  and 71 parents, DE 10,749 municipalities and 417 parents, 161 selectable
  airports (DZ 31, FR 49, ES 42, DE 39). Because an airport is only selectable
  with an active primary served mapping, that count is the 161/161 coverage
  gate. Wilaya identities 59–69 are all present (Aflou through El Abiodh Sidi
  Cheikh). CDG and ORY resolve to Paris, MAD to Madrid, FRA to Frankfurt am
  Main and ALG to Alger Centre. `parent_admin_level` is served on the
  deployment: Jijel/`wilaya`, Paris/`department`, Madrid/`province`,
  Frankfurt/`district`.
- **Deployed smoke:** `/`, `/en/`, `/fr/`, `/ar/` and the four legal/support
  pages 200; `/healthz` and `/readyz` 200 with database, migrations and
  `rate_limit_cache` all `ok`; `POST /api/auth/sign-in` 400 (validation),
  `/api/me` and `/api/parcels/open` 401; geography search 200; `/admin/` 302 to
  a 200 ShipTrip-branded login. Unauthenticated `POST /api/kyc/submit` answers
  **401**, not 404, through the gateway, and `/kyc/submit` behaves identically.
- **Payment webhooks on the deployment:** `/api/payments/webhooks/stripe` and
  `/api/payments/webhooks/chargily` both reject an unsigned probe with 400
  `invalid_webhook_signature`, which is only reachable when the signing secret
  is configured; `/api/payments/webhooks/mock` answers 503
  `provider_not_configured`, so the test rail cannot move money in production.
  No signed event was sent and no charge was created.
- **Android artifact:** workflow run `33682489873` on the same `0a61cba`,
  artifact `shiptrip-v1.0.0-rc.2-0a61cba-debug-arm64`. **Debug**, not signed
  release: the repository has no Actions secrets at all, so
  `ANDROID_KEYSTORE_BASE64` and its passwords are absent and the workflow
  correctly refuses to substitute a debug key into a release build. The APK is
  `shiptrip-v1.0.0-rc.2-0a61cba-debug-arm64.apk`, **96,481,615 bytes
  (92.01 MiB)**, SHA-256
  `0bbbc3287c385924ff3017351f21a67aa37cfdba52f61b1bdd902e84b7f828c2`,
  embedding `https://shiptrip-production.up.railway.app` and no provider
  secret of any kind.

  On size: the earlier figures are not comparable to this one. ~160 MB was a
  universal debug build, 58.65 MB a universal *release*, and the 21.17 MB
  projection an ARM64 *release*. This is an ARM64 *debug* build, and the ABI
  targeting did work — `lib/arm64-v8a/` holds 51.7 MiB of native code while
  `armeabi-v7a` and `x86_64` carry only a 0.1 MiB JNI shim each. The bulk is
  debug-only: a JIT `libflutter.so` at 38.8 MB, a
  `libVkLayer_khronos_validation.so` at 15.2 MB that ships only in debug, and
  the Dart kernel blob that a release build replaces with stripped AOT code.
  Nothing here indicates unexpected growth; a signed release ARM64 build
  remains the ~21 MB artifact, and it is blocked only on the signing secrets.

#### Phase 8E-A private profile artifact

A bridge step, not a phase: produce an artifact fit for judging real-phone
performance, and change nothing else.

- **Why the debug APK was the wrong instrument.** A debug build runs Dart under
  the JIT engine, ships the Vulkan validation layer, and carries the whole Dart
  kernel; it is slower than the product by a margin wide enough that any lag
  judged from it is unattributable. Profile is the mode Flutter provides for
  this question: release AOT code and the optimised engine, with only the
  tracing hooks a profiler needs left in.
- **Follow-up commit** `6a46c16914abe580a8361bcbba50ad678d13b6b9` — the Build
  Android workflow and `docs/ANDROID_BUILD_RUNBOOK.md`, nothing else.
  `git diff 0a61cba..6a46c16 -- mobile/` is empty: every line of Flutter
  application code and the entire Android Gradle configuration are identical to
  the deployed release. Backend runtime code is untouched, so the deployment was
  **not** redeployed and still serves `v1.0.0-rc.2+0a61cba`.
- **Three build types, kept separate.** `release` (signed, distributable),
  `profile` (private device QA), `debug` (install-only fallback). Profile uses
  the Flutter Gradle plugin's own `profile` build type, created with
  `initWith(debug)`, so it carries the runner's auto-generated Android debug
  signing config. Nothing in the release path moved: the Gradle guard still
  throws on any `*Release` task unless all four signing values are present, so a
  debug key cannot reach a release artifact. Production signing policy was not
  weakened, relaxed or bypassed.
- **CI** run `33689383484` on `6a46c16`: **success**, all six jobs.
- **Android** run `33689392364` on `6a46c16`, artifact
  `shiptrip-v1.0.0-rc.2-6a46c16-profile-arm64`.
- **The artifact.** `shiptrip-v1.0.0-rc.2-6a46c16-profile-arm64.apk`,
  **33,792,256 bytes (32.23 MiB)**, SHA-256
  `909ceac55c4494e0ddfedbff25a58afa3e026e91cd0ada58167f0ad992ccddcd`
  (recomputed locally, matching the runner's `SHA256SUMS.txt`).
- **Proved to be profile, not debug or release.** AOT `lib/arm64-v8a/libapp.so`
  present; `libvmservice_snapshot.so` present, which only a profile build ships;
  `kernel_blob.bin`, `isolate_snapshot_data`, `vm_snapshot_data` and
  `libVkLayer_khronos_validation.so` all absent. The workflow asserts three of
  these on the runner before upload, so a mislabelled artifact fails the build
  rather than reaching a phone.
- **ARM64 targeting held.** `lib/arm64-v8a/` carries 25.52 MiB of real code
  (`libflutter.so` 11.99 MiB, `libapp.so` 11.88 MiB,
  `libvmservice_snapshot.so` 1.56 MiB); `armeabi-v7a` and `x86_64` carry only a
  0.05 / 0.10 MiB `libdartjni.so` JNI shim each, the same pattern as the debug
  artifact.
- **Configuration.** `https://shiptrip-production.up.railway.app` appears twice
  inside the Dart AOT snapshot; the `10.0.2.2` development default does not
  appear. A ten-pattern secret scan over the whole APK (Stripe secret,
  restricted, publishable and webhook keys, Chargily keys, AWS keys, PEM private
  key blocks, bearer tokens, Postgres DSNs, SMTP password markers) found nothing.
- **Installable.** `apksigner verify` passed on the runner. The APK carries an
  APK Signature Scheme v2 block whose certificate is the standard
  `CN=Android Debug, O=Android` key AGP generated on that runner, fingerprint
  `591bdcb7b5189416b63534492cd524220853c14169967b7858fa3f9e81c6da45`. Manifest:
  `com.shiptrip.shiptrip`, versionName 1.0.0, versionCode 1, minSdk 24,
  targetSdk 36, `extractNativeLibs=false`, `debuggable=true` (inherited from the
  debug build type, which is how a profiler attaches; it does not change Dart's
  execution mode).
- **The Phase 8E debug APK must be uninstalled first.** Its certificate is
  `bb9314f908cf8a0ece3dfc017377946553c631bbe79fe8f5c5d0cfd154f88e83` — a
  different runner, a different auto-generated debug key, the same
  `applicationId`. Android refuses to update an installed app with a different
  signer, so an in-place install fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`.
- **Measured size comparison** (all figures from the artifacts themselves):

  | Build | APK | `lib/` | `assets/` | `classes*.dex` |
  | --- | --- | --- | --- | --- |
  | Debug ARM64 (`0a61cba`) | 92.01 MiB | 51.81 MiB | 104.00 MiB | 10.74 MiB |
  | **Profile ARM64 (`6a46c16`)** | **32.23 MiB** | 25.67 MiB | 4.24 MiB | 10.74 MiB |
  | Release universal (`32731448680`) | 55.93 MiB | 54.07 MiB | 2.66 MiB | 0.85 MiB |

  Profile is 65% smaller than the debug artifact. Almost all of that is the Dart
  kernel: debug ships `kernel_blob.bin` at 86.86 MiB uncompressed plus an 11.11
  MiB `isolate_snapshot_data`, which AOT compilation replaces outright, and it
  ships a 37.03 MiB JIT `libflutter.so` against profile's 11.99 MiB optimised
  one plus the 14.53 MiB Vulkan validation layer that only debug carries.
- **Profile is still not release size, and the gap is explainable.** A release
  ARM64 build would be roughly 21 MiB. Profile's extra ~11 MiB is three known
  things: `classes*.dex` is 10.74 MiB because R8 minification runs only on
  release (0.85 MiB there), the AOT `libapp.so` is 11.88 MiB against release's
  7.00 MiB because profile keeps symbol names and timeline instrumentation, and
  `libvmservice_snapshot.so` adds 1.56 MiB that release omits. Nothing here is
  unexpected growth.
- **How to read the numbers it produces.** Profile's tracing instrumentation is
  real work, so frame timings from it are marginally pessimistic. Treat them as
  an upper bound on release frame cost, not as the release figure. The
  `debuggable=true` manifest flag also makes ART run the Kotlin/Java side with
  debug-friendly settings, which matters far less than the Dart side but is not
  nothing.
- **No payment call of any kind was made** during this step, and no provider
  secret was read, printed or logged. Provider mode remains an owner reading
  from the admin console.

Known remaining items:

- **MINOR** — `ruff format` cleanliness across roughly thirty pre-existing
  files, deliberately not taken in a release phase (see above).
- Hardware QA on a physical device is still pending and is written up as
  `docs/PHASE8E_DEVICE_QA.md`. Judge it on the **profile** artifact
  (`shiptrip-v1.0.0-rc.2-6a46c16-profile-arm64`), not the debug one; the
  debug build's timings are not attributable to the product.
- **Owner-read, not determined here:** whether each payment rail's credentials
  are test or live, and whether business settings have each rail enabled. Both
  need an authenticated admin session; the console now states all three facts
  on one line. Provider end-to-end testing stays gated on that reading.
- **No signed Android release** until `ANDROID_KEYSTORE_BASE64`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`
  exist as repository Actions secrets. The debug artifact is for controlled
  private installation only, not distribution.

## Phase 8F-A — journey UX, editing, route validity and flight-proof repair (2026-09-03)

Five findings from the owner's second real-device QA on the Phase 8E-A profile
APK. Scope was held to exactly those: parcel creation, KYC admin evidence,
payment rails and push notifications were deliberately not touched, and Phase
8F-B was not started.

### 1. The route builder asked for the wrong noun

**The finding.** Start Jijel, destination Paris. The app immediately made one
leg, Jijel → Paris. The traveller then wanted Jijel → Algiers → Paris and had
no way in: "Add a leg" *appended*, producing Jijel → Paris → Algiers. The only
route to the answer was to delete Paris, add Algiers, and add Paris again.

**Root cause.** The screen was leg-centric. `_addLeg()` could only push onto
the end of the chain; there was no insert at a position, and changing leg 0's
destination moved the journey's destination instead of splitting the span.

**The change.** The model is now **stops**, and the legs between them are
derived. `mobile/lib/features/journeys/journey_route_draft.dart` holds an
ordered list of stops plus one segment per gap; segment *k* runs from stop *k*
to stop *k+1*. That makes three server rules structurally impossible to break
rather than merely validated — contiguous positions from zero, first leg
begins where the journey does, each leg starts where the last ended.

The affordance the old screen lacked sits between every pair of stops:
**"Add a stop here"**. Inserting Algiers between Jijel and Paris splits that
segment into two and leaves the destination alone. Also supported: change any
stop including an endpoint, remove an intermediate stop (the two segments it
separated rejoin), and move an intermediate stop earlier or later. No list
index is ever shown.

`JourneyLeg` and its ordered-position architecture are unchanged. This is a
different way of *editing* the same chain, not a different chain.

### 2. A stop is a place, and sometimes an airport at that place

The catalogue resolves CDG to Paris and ALG to Algiers, so an airport and the
city it serves are **the same stop**: "CDG then Paris" is not a leg, it is one
place twice. A stop therefore carries an optional airport it is *reached by*,
and the leg endpoints use that airport while the journey's own start and
destination stay the places the traveller named. The route reads

    Jijel  —drive→  Algiers · ALG  —flight→  Paris · CDG

A city is never silently converted into an airport. When a segment must fly
and an end is a city, the editor says so and asks which airport, seeding the
picker with that city's country.

### 3. DRIVE between Algeria and France was accepted

**Locked rule.** Countries belong to declared **road networks**; DRIVE is
available only within one. Algeria is its own network; France, Spain and
Germany share the continental European one; an undeclared country is its own
island, which fails closed.

So **any leg between Algeria and any non-Algerian country must be FLIGHT** —
Algiers → Paris, Jijel → Marseille, Madrid → Algiers. Algerian domestic DRIVE
is allowed. France → Germany and France → Spain DRIVE remain allowed. No
ferry or sea transport was invented.

**Enforced server-side**, not only in Flutter. `apps/trips/transport_rules.py`
owns the table; `JourneyRouteWriteSerializer._validate_leg_modes` refuses a
create *or* an edit with the structured code `journey_leg_mode_unavailable`,
carrying `leg_position`, `required_mode`, `origin_country` and
`destination_country`. `_validate_leg_sequence` re-checks at publication, so a
leg that became impossible after it was written — a legacy row, or a catalogue
refresh that moved a place — cannot reach senders. Flutter mirrors the table
in `mobile/lib/domain/transport_rules.dart` and simply does not offer DRIVE on
such a segment, with a sentence saying why.

Defaults help without ever proposing an impossible mode: airport→airport
across countries defaults to FLIGHT, locality→locality inside one road network
to DRIVE, and any pair that can only fly to FLIGHT.

### 4. A configured journey could not be edited

`PATCH /api/journeys/<id>` now rewrites an editable journey's endpoints, whole
leg chain and notes in one authoritative write under the aggregate lock,
re-validated exactly as publication would be.

**What may be edited.** DRAFT and PENDING_VERIFICATION, owned by the caller,
*and* carrying no dependent state. ACTIVE, IN_PROGRESS, COMPLETED, CANCELLED
and EXPIRED are refused, as is any journey with a Deal or a pending/accepted
Match — a draft can be uneditable because a sender is already proposing
against it.

**The refusal explains itself.** The detail endpoint serves `editable` and
`edit_blocked_code` to the owner only; the detail screen keeps the Edit button
visible but inert with the reason beneath it, and the edit screen states it
rather than showing a form that cannot be saved. Hiding the button explains
nothing to someone looking for it.

The edit screen reuses the create screen's route editor rather than growing a
second form.

### 5. Editing a flight leg no longer leaves stale proof attached

Changing a flight leg's origin airport, destination airport, flight number,
departure time or arrival time means its proof no longer evidences that
flight. A leg the client is keeping carries its `id`, so an **unchanged**
flight leg keeps its approved proof across an edit; a materially changed one
has its approved or pending proof returned to `pending` for re-review, with
the previous status, reviewer, review time and the changed field names
preserved in the row's `metadata` audit trail. A rejected proof is left
rejected. Proof on a leg the edit removes is discarded with it.

Both counts come back in the response, the app warns *before* sending an edit
that would cost a reviewed proof, and reports what actually happened after.
A capacity edit does not invalidate anything — a boarding pass does not stop
proving a flight because the traveller decided to carry less.

### 6. Flight-proof upload: the real root cause

**Reproduced on the deployment first.** Railway HTTP logs show four
`POST /api/journeys/1/legs/2/proof` → **500** at 12:09–12:10 UTC on 3 Sep,
455/411/279/1213 ms — long enough to have reached object storage and failed
there. The Django log line carried no provider detail.

**Root cause, proved directly.** Django writes flight proof with *Django's*
S3 credential, but the view wrote it to `settings.S3_BUCKET_KYC` — the bucket
whose credential belongs to the **Go KYC service**. Probing the deployed
endpoint with each credential:

| Credential | `shiptrip-kyc-…` | `shiptrip-media-…` |
| --- | --- | --- |
| Django `S3_*` | **403 AccessDenied** | put/get OK |
| Go `KYC_S3_*` | put/get OK | 403 AccessDenied |

`boto3` raised `ClientError`, nothing caught it, Django returned 500, and
Flutter's status mapping turned that into *"This isn't your fault. Try again
in a moment."* — which was both untrue and unactionable. This is why KYC
upload succeeded on the same phone in the same session: it goes through the Go
service with the other credential.

**The repair.**

- New `S3_BUCKET_PROOF` setting, defaulting to `S3_BUCKET_PARCEL`. Flight
  proof is journey evidence, not identity evidence, and belongs in the private
  media bucket Django owns — alongside dispute evidence, which already has the
  same shape. Storage stays private; the admin console still serves it only
  through an authorised, presigned, no-store redirect.
- Storage failures are caught and answered `503 proof_storage_unavailable`.
  The provider's own message names buckets and keys, so it goes to the log
  with the request id and never to the phone.
- Every proof refusal now carries a machine code: `proof_file_missing`,
  `proof_file_too_large`, `proof_media_type_unsupported`, `proof_kind_unknown`,
  `proof_only_for_flight`, `journey_not_owned`, `journey_proof_upload_closed`,
  `proof_storage_unavailable`.
- `manage.py check_object_storage` does a real put/get/delete round trip per
  configured bucket with the credential the application actually uses. A
  bucket name in an environment variable is not access, and nothing in
  `readyz`, settings validation or the console could previously tell the
  difference.
- `/api/ops/health` reports `proof_bucket_configured`.

**Client half.** `ApiException._kindFor` mapped 413 and 415 to `server`, so a
file that was too large or the wrong type told the user it was not their
fault; both are now `validation`. A failed upload keeps the chosen file and
offers Retry rather than sending someone back to the gallery, and the retry
carries the **same idempotency key** — new column plus a partial unique index
on `(leg, idempotency_key)` — so an attempt that reached the server before the
connection died attaches to that proof instead of leaving a reviewer a second
copy. The multipart part now states its content type instead of leaving the
transport to infer one from a gallery path that may have no extension.

### 7. € and kg sat above the digits

**Root cause, not a nudge.** Unit labels were passed to Material's
`suffixIcon` slot. That slot is laid out as an *icon*: centred inside a box
with a 48-point minimum height, with a bare `Padding` child pinned to that
box's **top edge**. The result was roughly thirteen logical pixels of drift
above the number. Material's other trailing slot, `suffix`, is baseline
aligned but fades to zero opacity until the field has focus or content, so a
unit put there vanishes from an empty field.

Fixed once, centrally: `AppTextField` gained a `unit` parameter that renders
the label in `suffixIcon` with `suffixIconConstraints` minimum dropped to
zero, which shrink-wraps the box to the text and lets the decorator centre it
on the input. The style matches the input's own `bodyLarge`, so centring the
boxes lines up the baselines rather than merely the middles. `AppAmountField`
(€), the request weight (kg) and dimension (cm) fields and the journey
capacity field all route through it; the one-off `_UnitSuffix` widget is gone.
No `Padding(top: …)` was added anywhere.

### 8. Route summary

The journey detail screen read `leg.origin?.coarseLabel` — a legacy
`Location` field that is **null on every journey created since Phase 8C** — so
the header and the leg list rendered blank endpoint labels. Endpoint naming
now goes through `journey_labels.dart`: canonical place first, coarse Location
only as a legacy fallback, an em dash rather than an empty string. Each stop
on the route line also carries its own context ("Jijel Wilaya", "Paris
department") and a Departs/Arrives prefix on its time.

### Matching semantics: unchanged

Compatibility is still equality of derived canonical matching-locality IDs.
Nothing in this phase touches `apps/matching`. No radius, pin, display-name or
nearby-city matching was reintroduced. Route editing changes which
`JourneyLeg` rows exist; it does not change how compatibility is calculated.
The 8C matching tests pass unchanged.

### Files changed

Backend: `apps/trips/transport_rules.py` (new), `apps/trips/services.py`,
`apps/trips/serializers.py`, `apps/trips/views.py`, `apps/trips/models.py`,
`apps/trips/migrations/0008_journeylegproof_idempotency_key_and_more.py`
(new), `apps/core/management/commands/check_object_storage.py` (new),
`apps/admin_panel/health.py`, `config/settings/base.py`,
`apps/trips/tests/test_phase8fa_journey_editing.py` (new).

Flutter: `domain/transport_rules.dart` (new),
`features/journeys/journey_route_draft.dart` (new),
`features/journeys/journey_route_editor.dart` (new),
`features/journeys/journey_edit_screen.dart` (new),
`features/journeys/journey_labels.dart` (new),
`features/journeys/journey_create_screen.dart`,
`features/journeys/journey_detail_screen.dart`,
`features/journeys/leg_proof_screen.dart`,
`features/requests/request_create_screen.dart`,
`design/components/forms.dart`, `domain/journey.dart`,
`data/repositories.dart`, `core/api/api_exception.dart`,
`core/api/error_codes.dart`, `app/router.dart`, the three ARB catalogues and
their generated localisations, `test/support/fake_api.dart`, and three new
Phase 8F-A test files.

### Migration

One, additive: `trips.0008` adds a defaulted `idempotency_key` column and a
partial unique index that excludes the empty string, so a client that sends no
key keeps today's behaviour. No backfill, no table rewrite, no lock beyond the
metadata change.

#### Phase 8F-A release, deployment and artifact

**Release** `v1.0.0-rc.3+fb49e60`, four commits:

| SHA | What |
| --- | --- |
| `9dc9afa` | The phase: stop-based routing, journey editing, the mode rule, the proof repair, the unit fix |
| `b8b952e` | Re-exported `contracts/sql/schema.sql` for the new column and index |
| `8c4fde6` | Made the route editor's stop rows operable, not merely announced |
| `fb49e60` | Dropped two unreachable bits of the editor — **the release SHA** |

Two of those exist because a gate caught something real, which is the point of
having them:

- **Schema drift failed on `9dc9afa`**, correctly: the migration added
  `trips_journey_leg_proof.idempotency_key` and its partial unique index, and
  the committed SQL contract still described the database without them. The
  regenerated contract's whole diff is those two objects.
- **A new Arabic/TalkBack test failed on the first editor**, and it was not the
  test's fault. The stop row wrapped an `InkWell` in
  `Semantics(button: true, excludeSemantics: true, …)`, which discards the
  child's tap action on the way up — a control a screen reader announces and
  cannot press, the exact defect Phase 8E went through the app to remove. Fixed
  the way the location picker's rows already do it: label *and* action on the
  Semantics node, `ExcludeSemantics` underneath.
- **Flutter CI failed on `8c4fde6`** where the local run passed: CI runs a
  newer Flutter in which `SemanticsData.hasFlag` is deprecated, and it analyses
  with `--fatal-infos`. The tap-action assertion is the one that matters and is
  what the existing activation tests check, so the flag assertion went.

**Local gates before the push.** Django 1159 passed / 34 skipped on PostgreSQL
16 (`--ds=config.settings.dev`), `ruff check .` clean, `makemigrations --check`
clean. Flutter 343 passed, `dart format` clean, `flutter analyze
--fatal-infos` clean.

**CI** run `33796400375` on `fb49e60`: **success**, all six jobs — Flutter,
Django, Go build/vet/unit, Go integration (real Redis), Schema drift,
Production config + static web.

**Railway deployment** `5a967012-0ff2-4bf7-84c0-43d1b2a3a2bf`, project
`shiptripis`, service `shiptrip`, production environment. `/readyz` 200 with
`release: v1.0.0-rc.3+fb49e60` and `database`, `migrations`,
`rate_limit_cache` all `ok`. Two variables changed and nothing else:
`RELEASE_ID` and a new explicit `S3_BUCKET_PROOF=shiptrip-media-h6a-np-6v`.
No payment rail was enabled, disabled or exercised, and no provider secret was
read, printed or logged.

##### The deployed proof upload, before and after

Railway's own HTTP log is the whole story. Before, on `v1.0.0-rc.2+0a61cba`:

```
12:09:43 POST /api/journeys/1/legs/2/proof 500  455ms
12:10:02 POST /api/journeys/1/legs/2/proof 500  411ms
12:10:08 POST /api/journeys/1/legs/2/proof 500  279ms
12:10:20 POST /api/journeys/1/legs/2/proof 500 1213ms
```

After, on `v1.0.0-rc.3+fb49e60`, with a synthetic traveller
(`phase8fa-…@shiptrip-test.invalid`) and no payment of any kind:

```
19:44:45 POST /api/journeys                   400  20ms   ← DZ→FR drive refused
19:44:45 POST /api/journeys                   201  48ms
19:44:47 POST /api/journeys/4/legs/5/proof    201 1266ms  ← the finding, fixed
19:44:47 POST /api/journeys/4/legs/5/proof    200   12ms  ← retry, same key
19:44:48 POST /api/journeys/4/legs/5/proof    415   10ms  ← PDF refused
```

Verified against the deployment, end to end:

- The Algeria → France **DRIVE** leg is refused with
  `journey_leg_mode_unavailable` and `required_mode: FLIGHT`.
- The proof lands at
  `shiptrip-media-h6a-np-6v/journeys/4/legs/5/proofs/l1fEu3tare9YW5Vf3VF_bg.png`
  — the bucket Django's own credential owns.
- **Read back with Django's deployed credential**: 513 bytes, `image/png`,
  byte-identical to what was uploaded. That is precisely the operation the
  admin console's evidence redirect performs, so the proof is servable for
  review. (The console *page* was not opened: that needs an authenticated
  admin session, which is an owner action.)
- A retry with the same idempotency key returns **200 and the same proof id**;
  the database holds one row, not two.
- `PATCH /api/journeys/4` with only the capacity changed: `proofs_reset_for_
  review: 0`. The same PATCH changing the flight number and dates:
  `proofs_reset_for_review: 1`, and the proof's own metadata records
  `flight_leg_materially_changed`, `['flight_number', 'depart_at',
  'arrive_at']`, `previous_status: pending`.
- `GET /api/journeys/4` serves the owner `editable: true`,
  `edit_blocked_code: null`.

`manage.py check_object_storage` run against the deployed credentials reports
`proof`/`parcel`/`dispute` (all `shiptrip-media-h6a-np-6v`) **writable and
readable**, and `kyc` (`shiptrip-kyc-i7wgelkvyjp9`) **403** — see the blockers
below.

##### Android profile artifact

- **Workflow** run `33798036038` on `fb49e60`, `build_type=profile`,
  `apk_architecture=arm64`,
  `api_base_url=https://shiptrip-production.up.railway.app`.
- **Artifact** `shiptrip-v1.0.0-rc.3-fb49e60-profile-arm64`, APK
  `shiptrip-v1.0.0-rc.3-fb49e60-profile-arm64.apk`, **33,792,232 bytes
  (32.23 MiB)**, SHA-256
  `e5afba162869c6781992b19b74a6d31f1ccf578265ce6fe24fbb3b7373b4c462`
  — recomputed locally, matching the runner's `SHA256SUMS.txt`.
- **Proved to be profile, not debug or release**, from the artifact itself:
  AOT `lib/arm64-v8a/libapp.so` present; `libvmservice_snapshot.so` present,
  which only a profile build ships; `kernel_blob.bin`, `isolate_snapshot_data`
  and `libVkLayer_khronos_validation.so` all absent.
- **ARM64 targeting held**: `lib/arm64-v8a/` carries 25.52 MiB of real code,
  while `armeabi-v7a` and `x86_64` carry only a 0.05 / 0.10 MiB JNI shim each
  — the same pattern as 8E-A, and the same 32.23 MiB total.
- **Configuration**: `https://shiptrip-production.up.railway.app` is inside the
  Dart AOT snapshot; the `10.0.2.2` development default does not appear. An
  eleven-pattern secret scan over every entry in the APK (Stripe secret /
  restricted / publishable / webhook keys, Chargily keys, Tigris storage ids
  and secrets, AWS key ids, PEM private-key blocks, Postgres DSNs, SMTP
  password markers) found nothing.
- **Same signer caveat as 8E-A.** This is an auto-generated debug key on a new
  runner, so it will not update an installed 8E-A APK in place. Uninstall the
  previous build first; Android refuses a same-`applicationId` update from a
  different signer with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`.

##### Findings that remain open

- **MAJOR, and out of this phase's scope — KYC admin evidence cannot be
  viewed.** The same credential mismatch that broke flight proof still applies
  to KYC: `admin_panel.console_views.kyc_evidence` presigns against
  `settings.S3_BUCKET_KYC`, and Django's key is denied on that bucket. Proved
  directly — `check_object_storage` reports `kyc … head_bucket failed: 403`,
  and a direct probe returns `AccessDenied` for Django's key and success for
  the Go service's. The reviewer therefore gets a broken evidence link, not the
  image. Phase 8F-A was explicitly scoped away from KYC admin evidence, so this
  was **not** fixed here; it is a one-line bucket/credential decision for
  8F-B, and the new management command is the tool for confirming it.
- **MINOR** — the two synthetic verification travellers, their draft journeys
  (ids 3 and 4) and two proof objects remain in the private environment as
  evidence. They are drafts, so no sender can see them.
- **MINOR** — `ruff format` cleanliness across roughly thirty pre-existing
  files, still deliberately untaken in a release phase. `ruff check` is clean.
- Unchanged from 8E-A: no signed Android release until the four
  `ANDROID_KEYSTORE_*` Actions secrets exist; provider mode remains an owner
  reading from the admin console.

## Phase 8F-B — parcel posting UX, validation flow and the required item photo (2026-09-04)

Two owner findings from posting a parcel on the device, and one new locked
product rule. Both findings turned out to be the same root disagreement seen
from two angles: **the client and the server did not agree on what a delivery
request requires**, and the form had no way to say so.

### 1. The form let a sender past a step the server would refuse

`DeliveryV1CreateSerializer` declared `length_cm`, `width_cm` and `height_cm`
as required `DecimalField`s. The Flutter form treated them as optional, and its
own helper text said so in as many words: *"Optional. Enter all three, or leave
all three empty."* So a sender who did not measure the box was waved through
the parcel step, the timing step and the review step, and was refused at Post.

That is the whole of the owner's first finding. The field that "was left empty"
and that "the app allowed progression" past was a required one — required by
the server, and only by the server.

**Locked**: parcel dimensions are **optional** in V1. All three, or none. An
empty set is accepted; a partial set is refused once, under a single
`dimensions` key, because pricing and capacity read a volume rather than a
side.

Making the write contract optional was not, on its own, enough — and this is
the part that mattered most. Three other places read the same three columns:

- `matching/pricing.py` raised `PricingError("The delivery request has no
  complete dimensions.")`. That call sits inside `ensure_posting_deposit_order`,
  so a dimensionless request would have **500'd at creation** rather than being
  posted.
- `matching/compatibility.py` counted them in `pricing_inputs_complete`, so a
  dimensionless request would have failed every compatibility check.
- `matching/discovery.py` filtered on `length_cm__isnull=False` and friends, so
  a dimensionless request would have been invisible to every traveller.

Loosening only the serializer would therefore have produced something worse
than the bounce it was meant to fix: a request that posts, charges a deposit,
and then can never be found or matched. So the contract change goes all the way
through. Absent dimensions now mean **zero volumetric weight**, which is the
ordinary freight treatment of an unmeasured consignment and yields the same
price a small dense box of the same weight would. Weight itself stays required
and its bounds are unchanged.

### 2. The refusal was invisible, and then the form deadlocked

When the server did refuse, it answered with `length_cm`, `width_cm` and
`height_cm`. Those keys were listed in the form's `_claimedFields` — the set
that suppresses an error from the catch-all banner on the promise that some
widget renders it — and **no widget rendered them**. `_DimensionField` did not
even accept an `errorText`. The screen therefore jumped the sender back to the
parcel step and said nothing whatsoever. That is the owner's second finding
verbatim: *"nothing clearly explained the problem."*

The third defect is the one that made the form unusable rather than merely
annoying, and it is worth stating precisely because it is not obvious from any
one file:

1. `AppTextField` passes its server error into the field's validator —
   `validator: (value) => errorText ?? validator?.call(value)`.
2. `_stepIsValid` gated the Next button on `_formKey.currentState.validate()`.
3. `_errors` — the map holding server errors — was cleared in exactly one
   place: the top of `_submit()`.

So one server error on any step-1 text field kept `validate()` false forever,
Next never advanced, `_submit()` was never reached, and the only code that
could have cleared the error sat behind the gate the error was holding shut.
Correcting the field changed nothing. The only escape from a four-step form
was to abandon it and retype everything.

**The repair is structural, not another `setState`:**

- **The screen owns its validation.** `request_create_screen.dart` no longer
  has a `Form` or a `GlobalKey<FormState>`. Every message is computed fresh in
  `_localProblems(step)` — a pure function of controllers and state — or read
  from `FieldErrorMap`, and passed down as `errorText`. There is no widget-tree
  validation state left to go stale.
- **A server error is superseded the moment its field is edited.**
  `FieldErrorMap.without(fields)` is new; every input on the screen calls it
  from `onChanged`. Per-field on purpose: correcting a weight says nothing
  about a title, so a title's error survives.
- **Every claimed key is now rendered.** `_DimensionField` takes an
  `errorText`; `length_cm`, `width_cm`, `height_cm` and `dimensions` all have a
  place to land.
- **Post cannot bounce silently.** Submission re-checks *every* step locally
  first, so the round trip that discovers step 1 was incomplete does not
  happen. When the server does refuse a field, the form moves to the owning
  step, marks it, scrolls the first refused field into view, focuses it, and
  puts a notice at the head of the step saying the server refused this and the
  problem is marked below.
- **A blocked Next explains itself.** It stays on the step, reveals the errors,
  announces them through `SemanticsService.sendAnnouncement`, and scrolls to
  the first one. The footer names the count.
- **Forward step-tapping cannot skip a prerequisite.** Backward navigation is
  free; tapping ahead lands the user on the earliest incomplete step with its
  problems revealed rather than on the step they asked for.

The final Post button stays enabled deliberately. A dead primary action with
nothing to explain it is the most common dead end in a form like this; pressing
it reveals exactly what is missing and goes there. What it will never do is
submit data the device already knows is incomplete.

### 3. Every delivery request now carries a photograph of the item

**Locked**: at least one photo of the actual item being sent is **required**.
Not an avatar, not a category icon — evidence of the physical object a
traveller is agreeing to carry across a border.

**The ordering is the enforcement.** The alternatives are both worse. Creating
the request first and uploading afterwards leaves a live, discoverable request
with no photo every time the second call fails, and on this corridor the second
call fails often. Folding the image into the create call would turn a strict
JSON contract into multipart. So:

1. `POST /api/parcels/media` stores the photo and returns a media id. The row
   is *staged*: `parcel IS NULL`, `uploaded_by` set, `purpose = item_photo`. It
   belongs to its uploader and to nobody else.
2. `POST /api/parcels/delivery/v1` takes a **required** `item_photo_media_id`,
   re-checks ownership and availability under `SELECT … FOR UPDATE`, and
   attaches the photo in the same transaction that writes the request.

There is therefore no window in which a schema-3 request exists without its
image, and a failed upload produces no request at all — it never yields an id
to send. A staged photo is single-use: a second create call naming the same id
is refused rather than quietly stealing the first request's photo.

Enforcement is the server's. A stale or hostile client cannot post without a
photo, cannot claim another sender's staged row, and cannot pass off an
`attachment` as the required `item_photo`.

**Retries do not duplicate.** `idempotency_key` identifies the *file*, not the
attempt, scoped to the uploader by a partial unique index. A phone that times
out mid-upload retries with the same key and gets back the row the first
attempt may already have written.

### 4. Storage, and the 8F-A credential mistake guarded rather than remembered

Item photos go to **`S3_BUCKET_PARCEL`** — the private media bucket Django's
own credential owns, the same one that already holds flight proof and dispute
evidence. Emphatically **not** `S3_BUCKET_KYC`: that bucket belongs to the Go
KYC service's key, and pointing Django at it is exactly what made every
deployed flight-proof upload answer 500 before 8F-A. A test asserts the bucket
the code chose, because that is the part a future edit could get wrong
silently. No new bucket was created and no KYC storage setting was touched.

**Access policy.** The bucket is private and object keys never leave the
server. `GET /api/parcels/<id>/media/<media_id>/url` issues a signed URL that
expires in five minutes (`PARCEL_MEDIA_URL_TTL_SECONDS`), to:

- the sender, always;
- staff, for support and trust review;
- the addressee of a targeted request, and nobody else on one;
- any authenticated user once the request has actually been published — that
  is the audience the photo exists for.

A request still `awaiting_deposit` has never been published, so its photo stays
with its sender. The request payload gained `item_photo_media_id` and a
`purpose` on each media row; it still carries no bucket, no key and no URL.

**Validation** is the same on both sides: JPEG, PNG or WebP, 10 MiB ceiling.
The server parses the real header with Pillow rather than believing the
declared content type, and rejects decompression bombs. The client resizes to a
2048-point long edge at quality 88 before sending, so a 6 MB camera original
does not cross a mobile uplink at full size.

**Unclaimed photos** — a sender who uploads and then abandons the form — are
reclaimed by `manage.py purge_staged_parcel_media`, default 48 hours. Nothing
depends on it running; an unclaimed row is inert and invisible to everyone but
its uploader.

### 5. The parcel step, re-read as a whole

Order now follows what the sender is holding and what a traveller will look at:
item photo, title, description, category, weight, optional dimensions, declared
value, fragile, optional handling notes. Optionality is *stated* — `Size ·
Optional`, `Handling notes · Optional` — rather than discovered by pressing
Next and seeing what happens. The 8F-A unit alignment is untouched: `kg` and
`€` still sit on the digits, and a test asserts it.

The request detail screen now *shows* the item photo instead of counting it.
The old comment there — "the media list carries an id, a content type and a
byte count and no URL, so the photos can be counted but not shown" — was true
until this phase; a required photograph nobody can look at would not be a
requirement worth having.

### Files changed

**Backend**

| File | What |
|---|---|
| `apps/parcels/models.py` | `ParcelMedia` gains `uploaded_by`, `purpose`, `idempotency_key`, a nullable `parcel`, an ownership check constraint and a partial unique index; `DeliveryRequest.clean` drops the required-dimensions rule for an all-or-none one |
| `apps/parcels/serializers.py` | dimensions optional; `item_photo_media_id` required; `purpose` and `item_photo_media_id` exposed on reads |
| `apps/parcels/views.py` | `ParcelItemPhotoStageView`, `ParcelMediaUrlView`, `may_view_parcel_media`, shared image validation/storage helpers with structured codes, and photo consumption inside the create transaction |
| `apps/parcels/urls.py` | `POST /api/parcels/media`, `GET /api/parcels/<id>/media/<mid>/url` |
| `apps/parcels/management/commands/purge_staged_parcel_media.py` | reclaims unclaimed staged photos |
| `apps/matching/pricing.py` | absent dimensions → zero volumetric weight instead of `PricingError` |
| `apps/matching/compatibility.py` | dimensions removed from `pricing_inputs_complete` |
| `apps/matching/discovery.py` | dimension `isnull` filters removed |
| `config/settings/base.py` | `PARCEL_MEDIA_URL_TTL_SECONDS`, `PARCEL_STAGED_MEDIA_TTL_HOURS` — two additive lines, nothing else |

**Mobile**

| File | What |
|---|---|
| `features/requests/request_create_screen.dart` | rewritten validation: no `Form`/`FormState`, per-step problems, supersede-on-edit, scroll+focus+announce, guarded forward navigation, the item-photo section |
| `features/requests/request_detail_screen.dart` | shows the item photo through a signed URL |
| `design/components/forms.dart` | `FieldErrorMap.without`/`touchesAny`; `AppAmountField` takes a `focusNode` |
| `data/repositories.dart` | `stageItemPhoto`, `photoUrl`, required `itemPhotoMediaId` on the draft |
| `domain/delivery_request.dart` | `ParcelMediaPurpose`, `itemPhotoMediaId` |
| `app/app_state.dart` | `parcelPhotoUrlProvider` |
| `core/api/error_codes.dart` | the five parcel-photo codes |
| `l10n/app_{en,fr,ar}.arb` | 24 new keys, all three locales |

### Migration

One, `parcels.0009_phase8fb_staged_parcel_media`, additive: three defaulted
columns on `parcels_media`, `parcel` made nullable, one index and two
constraints. Existing rows satisfy the ownership constraint through `parcel`.
No backfill, no table rewrite. **Committed and tested, not deployed** — this
phase deliberately leaves Railway on the current release.

Dimensions needed no migration: the columns were already nullable and the
`parcels_delivery_dimensions` check constraint already permitted an all-NULL
set.

### Verification

**Local gates.** Django **1198 passed / 34 skipped** on PostgreSQL 16
(`--ds=config.settings.test_pg`), `ruff check .` clean, `manage.py
makemigrations --check` clean, `manage.py check` clean. Flutter **377 passed**,
`dart format --set-exit-if-changed` clean, `flutter analyze --fatal-infos`
clean.

The SQL schema contract was re-exported with `pg_dump` 16.13 — the version CI
installs and the one that produced the committed dump. The bundled pgserver
client is 16.2 and predates the `\restrict` guard lines, so dumping with it
would have deleted two lines the drift gate normalises rather than expects to
find missing.

**Commits**

| SHA | What |
|---|---|
| `8eb692a` | Dimensions optional end to end, the validation rebuild, the required item photo |
| `e37c622` | A client-refused photo is answered when it is refused, not at the next step |

**CI** run `33818676341` on `8eb692a`: **success**, all six jobs — Flutter,
Django, Go build/vet/unit, Go integration (real Redis), Schema drift,
Production config + static web. Run `33818969261` on `e37c622`: **success**,
the same six.

**No deployment, and no artifact.** Railway stays on `v1.0.0-rc.3+fb49e60`;
the migration is committed and tested but not applied to any hosted
environment. No APK, AAB or Android workflow run was produced — the next
artifact is built once the remaining 8F phases pass, which is the whole point
of batching them.

### Findings that remain open

- **MAJOR, for 8F-C — KYC admin evidence.** Unchanged and untouched here; see
  the blocker list below.
- **MINOR — a commercial consequence of optional dimensions.** A sender who
  omits them on a large, light parcel is priced on weight alone. That is the
  intended reading of the rule and the traveller still sees the weight, the
  description and now a photograph, but it is a real (small) exposure worth
  revisiting if abuse appears.
- **MINOR — `purge_staged_parcel_media` is not scheduled.** Uploaded-but-never-
  posted photos accumulate until something runs it. Nothing depends on it: an
  unclaimed row is inert and invisible to everyone but its uploader.
- **MINOR — a staged photo cannot be read back.** `ParcelMediaUrlView` requires
  the media to belong to a request, so a photo that has been uploaded but not
  yet posted has no read route. The client renders the local file, so nothing
  is missing today; a future "resume a draft" feature would need one.
- **MINOR** — `ruff format` cleanliness across roughly thirty pre-existing
  files, still deliberately untaken. `ruff check` is clean.

### Deliberately not done

- **KYC admin evidence remains broken and remains open for 8F-C.** Django
  presigns `S3_BUCKET_KYC` with a credential that has no grant on it, so a
  reviewer gets a broken evidence link. Untouched here by instruction, and no
  KYC storage setting was reconfigured while building parcel media.
- **No payment work.** Stripe and Chargily settings, credentials and code paths
  are untouched; no checkout was created and no payment executed.
- **No APK, no Android workflow, no AAB.** The next artifact is built once the
  remaining 8F phases pass.
- **No Railway deployment.** Backend changes were validated locally against
  PostgreSQL; the consolidated deployment comes later.
- **No request editor.** DeliveryRequest editing does not exist in V1, so there
  is no path by which a sender can delete the only photo and leave an invalid
  active request. The `item_photo` purpose and the create-time consumption are
  what a future editor will have to respect.

## Phase 8F-C — KYC admin evidence, and the payment rails (2026-09-04)

Three device-QA findings. Two of them turned out to share a shape: a fact that
was true on the server, invisible in the thing an operator or a payer was
actually looking at, and therefore impossible to act on.

### 1. KYC evidence: a broken image, by construction

Phase 8F-A established the root cause and was scoped away from fixing it. The
reason nobody caught it earlier is the interesting part.

`admin_panel.console_views.kyc_evidence` presigned `settings.S3_BUCKET_KYC`
with Django's generic `S3_*` credential. On the deployed environment that
bucket belongs to the **Go KYC service's** key, and Django's key is refused on
it.

**Presigning does not fail.** `generate_presigned_url` is a local HMAC over the
request it describes; it never contacts the object store, and it will happily
sign a request for a bucket the credential has no grant on. The URL that came
back was well-formed. The denial happened later, in the reviewer's browser, as
an image that did not load — which looks exactly like a submission with no
document attached. There was no error anywhere to find: `readyz` was green, the
settings validation was green, the console said storage was configured.

#### Proved against the deployed buckets

A synthetic passport submission was uploaded through the real public path
(`POST /api/kyc/submit`, `submission_id 3`, HTTP 201), then the object was
fetched two ways — the same presign-and-GET the console performs:

| Signed with | Result |
|---|---|
| Django's `S3_*` | **HTTP 403 AccessDenied**, 325 bytes of XML — what a browser renders as a broken image |
| The KYC service's `KYC_S3_*` | **HTTP 200, `image/png`, 7,868 bytes**, SHA-256 identical to the bytes uploaded |

`ListObjectsV2` on the same bucket answers 403 for the first key and 200 for the
second. No key, key fragment or signed URL was printed, logged or committed at
any point.

#### The repair

Storage is addressed by **logical class** rather than by bucket name, and each
class names both its bucket and the credential profile that owns it:

| Class | Bucket setting | Credential |
|---|---|---|
| `media` / `parcel` | `S3_BUCKET_PARCEL` | `S3_*` — Django's own |
| `proof` | `S3_BUCKET_PROOF` | `S3_*` |
| `dispute` | `S3_BUCKET_DISPUTE` | `S3_*` |
| `kyc` | `S3_BUCKET_KYC` | `KYC_S3_*` |

`KYC_S3_*` is **not a new secret**. `backend/railway/start.py` already maps
`KYC_S3_ENDPOINT_URL/REGION/ACCESS_KEY/SECRET_KEY/USE_PATH_STYLE` onto the KYC
child process's own `S3_*`; Django now reads the same pair from the same
environment. Where a deployment does not set them — local, compose, CI — the
KYC class falls back to the generic credential, which is correct there because
one key owns every bucket.

The KYC bucket stays private. No object key, bucket name or permanent URL
reaches any surface, `view_kyc`/`view_evidence` are unchanged, and every open is
still audited.

`S3_BUCKET_DISPUTE` also stopped defaulting to `S3_BUCKET_KYC`. That default was
latent rather than live — the deployment sets the variable — but it was one
unset variable away from reproducing the same denial on a dispute.

#### Reachability is now a separate question from signing

The review screen `HEAD`s each object with the owning credential **before** it
renders anything, turning one indistinguishable symptom into two sentences:

- *No evidence file was attached to this submission* — nothing was submitted.
- *Evidence is temporarily unavailable* — something was submitted and the store
  could not be reached, with a request reference for engineering.

Neither names a bucket, an object key, an access key or a provider error; those
go to the log under the same reference. Verified by rendering the console from
the preview database, whose object store is deliberately a closed port: the KYC
screen shows the notice and two *Try again* cards instead of broken images, and
Approve/Reject remain fully functional.

The same check runs on the flight-proof page, and a historical proof resolves
through the bucket its own row recorded rather than through today's default.

#### Health that can see a KYC failure

`manage.py check_object_storage` and **System & operations** now probe each
storage class with the credential that owns it and report per class. One
combined verdict was worse than none: the media bucket answering was allowed to
read as "storage is fine" while KYC evidence had been unreadable throughout.
Probes use a fail-fast client (4s, bounded attempts) behind a 60-second cache,
so an unreachable store is reported promptly rather than hanging the page
reporting it.

### 2. "Stripe is showing an option to pay in DZD"

The server was never capable of that. `_resolve_amounts` takes its currency from
`gateway.payment_currency` and nowhere else, `CheckoutCreateSerializer` refuses a
request that so much as names `currency`, and each adapter refuses the wrong
currency at its own door. There is no code path to a Stripe dinar charge.

What the owner saw was a *screen*, and the screen was genuinely misleading.
Rendered exactly as shipped:

```
How would you like to pay?
  ( ) Card       Visa, Mastercard and others, in euros
  ( ) Chargily   Algerian cards, charged in dinars
  [ Pay €37.50 ]
```

One question, two rows, **no figure on either row**, and a single button naming
a euro amount underneath both. Currency therefore reads as a property of the
screen rather than of the rail: the first row is "the card way", the second is
"the dinar way", and the button is what you pay either way. Worse, selecting
Chargily left the button reading **Pay €37.50** for a rail that debits dinars.

The server's fault was one of omission. It published which currency each rail
settles in and never what each rail would charge, so the client had nothing
truthful to put on the row.

#### The repair

Every payable surface — order detail, posting deposit, deal balance, guest link
— now serves a rail list where each row carries:

| Field | |
|---|---|
| `settlement_currency` | what this rail settles in |
| `settlement_amount_minor` + `_exponent` | what this rail will charge |
| `canonical_amount_eur_cents` | the one EUR obligation behind it |
| `eur_dzd_rate`, `rate_is_indicative` | dinar rails only; today's rate, not a binding one |
| `unavailable_reason` | machine code, never a sentence |

One `settlement_amounts()` computes both the preview and the amount the provider
is actually charged, so the figure shown and the figure taken cannot drift.

The screen now reads:

```
How would you like to pay?
  (•) Stripe                                    €3.00
      Visa, Mastercard and other cards
  ( ) Chargily                                  840 DA
      Algerian cards — CIB and Edahabia
      Equivalent to €3.00 · €1 = 280.000000 DA
      The rate is locked when you start the payment.
  [ Pay €3.00 with Stripe ]
```

Rails are named as providers rather than as payment types — two rows called
"Card" and "Chargily" invite exactly the misreading that happened. Each row
carries its own charge in its own currency. The button names the rail *and* the
amount that rail will take. There is no currency control, because there is no
currency to choose.

A rail that cannot take *this particular* amount — a dinar total under
Chargily's floor — comes back unavailable with `amount_below_provider_minimum`
rather than being offered and failing at the tap.

**Two bugs were caught in this work by its own tests and fixed.** The chooser
initially rendered the standalone rail catalogue, which by design carries no
amounts, so on a device the tiles would have shown no figures at all — the
original defect, reintroduced one layer up. The order's rows now win, and the
fake catalogue endpoint in the tests strips the amount fields exactly as the
server does, so the same mistake fails the suite. Separately, a rail selected
before a failed checkout could stay selected after the list refreshed without
it; selection is now resolved against the rails usable at render time.

### 3. Chargily's "not your fault, try again in a moment" was a 401

Captured against the live deployment before any repair:

```
POST /api/payments/orders/<ref>/checkout  {"provider":"chargily"}
→ HTTP 503  {"code":"provider_error","detail":"Unauthenticated."}
```

*Unauthenticated.* is Chargily's own word. The deployed configuration was:

| | |
|---|---|
| `CHARGILY_SECRET_KEY` | `test_sk_…` → **test** |
| `CHARGILY_API_BASE` | `https://pay.chargily.net/api/v2` → **live** |

A test key presented to the live API. Chargily rejected it, the adapter raised
the catch-all `ProviderError`, the view returned `provider_error`, and Flutter
had no case for that code — so the payer got the generic snackbar for a
configuration fault that no retry could fix.

Both halves are closed:

- A `401`/`403` from **either** provider raises `ProviderNotConfigured`, not a
  transient error. The HTTP status, the derived credential mode and the API-base
  environment are logged; the key is not.
- A definite 4xx rejection raises `ProviderCheckoutRejected`
  (`provider_checkout_failed`), so "we could not start this payment" is
  distinguishable from "try again".
- `configuration_problem()` refuses the checkout **before** the request is made
  whenever a rail's credentials and API base disagree about which environment
  they name.

#### A rail whose environment is unknown does not transact

The owner had enabled Chargily while its mode read *Credential environment could
not be identified*. `is_configured()` was true, so `resolve_gateway_for_checkout`
allowed it, and the console called it **Enabled / Ready for new checkouts** —
the deployed `/api/payments/providers` duly answered `"chargily": {"available":
true}`.

That state is now distinct and refused. `availability()` reports
`provider_configuration_invalid`, the console reads **Enabled, but unavailable**
(deliberately not *Disabled*, which would send an operator to a switch that is
not the problem), and the app shows the rail greyed as **Not ready yet** —
listed rather than silently removed, and not tappable.

`get_gateway()` deliberately does **not** enforce this. Webhooks, reconciliation
and refunds for money that already exists have to keep working while an operator
repairs a setting; refusing those would strand real payments rather than prevent
a bad checkout.

#### The configuration repair

The key's mode was positively identifiable from its documented prefix, so the
API base was the half that was wrong. `CHARGILY_API_BASE` on Railway was
corrected to `https://pay.chargily.net/test/api/v2`. **The secret key was not
rotated, not replaced and not read** — only its `test_sk_` prefix was
classified, which is what `credential_mode()` has always done.

### 4. The FX snapshot, observed on the deployment

The failed pre-repair Chargily attempt is itself the evidence. Against a €3.00
posting deposit at the active rate of 280 DZD/EUR (business settings version 7):

```
attempt 4  chargily  failed  DZD  840   ← 300 cents × 280/100, frozen on the attempt
attempt 5  stripe    expired EUR  300   ← canonical, unchanged
```

The canonical obligation stayed 300 EUR cents throughout; the dinar figure is a
settlement representation frozen onto its own attempt. A later change to the
admin rate moves the *preview* a new screen would show and does not move an
attempt that already exists — asserted directly in
`test_phase8fc_provider_currency.py`.

### 5. Stripe mode and webhook, observed on the deployment

- **Mode: TEST**, and not from reading a key. A real checkout created on the
  deployment returned a session id beginning `cs_test_`, and the hosted page is
  a Stripe test-mode page. `credential_mode()` independently derives `test` from
  the `sk_test_` prefix.
- **The webhook endpoint is configured and working.** Railway's HTTP log shows
  `POST /api/payments/webhooks/stripe 200 82ms`, and the corresponding attempt
  moved to `expired` with `failure_code: expired`. Signature verification passed
  and the event was applied — a real, verified provider event on the deployment,
  not a fixture.

### Three more defects, found by verifying rather than by reading

All three were found on the deployment, doing the verification this phase
called for, and none would have been found any other way.

#### A corrupt image was a 500, on every endpoint that takes one

Staging an item photo returned `HTTP 500` with Django's default error page. The
file was a PNG with a valid signature and header and a corrupt `IDAT` chunk —
the shape a photo cut short by a flaky mobile upload arrives in.

`image_bytes_match_extension` enumerated the exception types Pillow was expected
to raise and missed one: a structurally broken PNG makes `verify()` raise
**`SyntaxError`**, a builtin rather than an image error, so it was never going
to appear in a list of image exceptions. It escaped as an unhandled exception.

Every image endpoint shares that validator — parcel item photo, parcel media,
flight proof, dispute evidence — so all four answered a bad upload with a server
error. Any decoder failure is now `False`: the question the function answers is
a yes/no about untrusted bytes, and enumerating what a decoder may throw on
hostile input is a losing game.

Before, on `v1.0.0-rc.4+b587d6f`: `POST /api/parcels/media` → **500**, HTML.
After, on `v1.0.0-rc.5+4742701`: **415**
`{"code":"parcel_photo_media_type_unsupported","detail":"File content is not a
valid image of the declared type."}`

#### "Stripe is showing an option to pay in DZD" is Stripe's own page

Opening the deployed Stripe checkout settled it. Stripe's hosted page rendered:

```
Choose currency
  [ DZD 482.45 ]   [ €3.00 ]
  1 EUR = 160.8167 DZD (includes 4% conversion fee)
```

That is **Adaptive Pricing**, a setting on the Stripe account, not anything
ShipTrip renders. Stripe picks the presentment currency from the payer's
location, sets the rate itself, and adds a 2–4% conversion fee charged to the
customer.

Settlement stays in the integration currency, so the Checkout Session, the
PaymentIntent, the webhook, the attempt and the ledger were all still EUR and
all still correct. Nothing about the money was wrong. What was wrong is the
product rule: DZD is meant to exist only as a Chargily or manual settlement
representation, at a rate this server controls and snapshots onto the attempt so
it can be reproduced during a dispute. A Stripe-set rate carrying Stripe's own
customer fee is none of those things — and it put two very different dinar
prices for one €3.00 obligation in front of the same sender: 482 DA on Stripe
against 840 DA on Chargily at the admin rate.

Every session now sends `adaptive_pricing[enabled]=false`, asserted per session
rather than left to the Dashboard toggle, because a product invariant should not
depend on a switch in someone else's console. After the fix the same checkout
renders `ShipTrip posting deposit / €3.00` with no currency control at all.

This is worth separating from the Flutter work. The client repair was still
needed and still correct — the rails genuinely carried no amounts, and the
button genuinely promised euros for a dinar rail. But the *literal* thing the
owner saw was one layer further out than any ShipTrip code.

#### The page a provider returns the payer to did not exist

Completing the test payment: the checkout succeeded, the webhook landed, the
order settled — and the browser landed on a bare Django **"Not Found"**.
`_checkout_urls` has always built
`<PAYMENTS_PUBLIC_BASE_URL>/pay/<reference>/return` for success and failure on
both rails, and nothing has ever served it.

In the app that is untidy rather than broken: the payer switches back and the
checkout section polls the order, which is the design. For a guest paying a
shared link with no app, it is the entire end of the payment.

There is now a page there. It answers the same way whatever `?result=` claims,
because the redirect is a request the payer's own machine made and the only
thing that moves money here is a signature-verified webhook — announcing
"Payment successful" would be announcing something the page does not know, on
the screen where being wrong costs most. It reads the reference only to route,
so it discloses no amount, no party and no status. English, French and Arabic on
one page, because a guest arriving from a shared link has no locale we know.

### Phase 8F-C release, deployment and verification

**Release** `v1.0.0-rc.5+4742701`, then `v1.0.0-rc.6+c767ca8` for the
return page.

Two deployments rather than one, because the second and third defects above
were found *by* the first deployment. That is the intended shape of a
verification phase: the E2E is not a formality after the work, it is part of
the work.

#### Railway

| | |
|---|---|
| Project / service | `shiptripis` / `shiptrip`, production |
| Deployment 1 | `5e17b0b1-ebec-4c79-b784-0291aecb8963` — `v1.0.0-rc.4+b587d6f` |
| Deployment 2 | `d5005f2d-39f9-4e45-92b4-0a5c2954b949` — `v1.0.0-rc.5+4742701` |
| Migrations | `parcels.0009_phase8fb_staged_parcel_media` applied (the 8F-B one; 8F-C adds none) |
| `/readyz` | 200, `database` / `migrations` / `rate_limit_cache` all `ok` |

Variables changed, and nothing else: `RELEASE_ID`, and
`CHARGILY_API_BASE` corrected from the live base to
`https://pay.chargily.net/test/api/v2`. No secret was read, rotated, printed or
committed.

The repo-root `.dockerignore` gained `**/.venv` and `**/venv`. `railway.json`
builds from the repo root, so `backend/monolith/.dockerignore` never applied and
the upload was carrying ~400 MB and roughly 25k host-built Windows files into an
image that installs its own Linux dependencies.

#### KYC evidence, against the deployed bucket

A synthetic passport submission uploaded through the real public path —
`POST /api/kyc/submit`, **HTTP 201**, `submission_id 3` — then the stored object
fetched two ways. This is exactly the presign-and-GET the admin console does:

| Signed with | Result |
|---|---|
| Django's `S3_*` | **403 AccessDenied**, 325 bytes of XML — what a browser renders as a broken image |
| The KYC service's `KYC_S3_*` | **200, `image/png`, 7,868 bytes**, SHA-256 identical to the bytes uploaded |

`ListObjectsV2` on the same bucket answers 403 for the first credential and 200
for the second. That is the MAJOR closed, on the deployment's own storage.

**Still an owner action:** opening the console page itself needs an
authenticated staff session, which this work has no way to obtain. What the
owner should see at **Verification → KYC review → a pending submission** is the
document and the selfie rendered inline, each with *View evidence, full size*,
and **Approve** / **Reject** working. If the store is ever unreachable they
should see *Evidence is temporarily unavailable* with a request reference —
never a broken image, and never a bucket name or a provider error.

#### The payment rails, on the deployed release

`GET /api/parcels/<id>/posting-deposit` for a €3.00 obligation:

```
stripe    available  EUR  settlement 300 (exp 2)   canonical 300 EUR cents
chargily  available  DZD  settlement 840 (exp 0)   canonical 300 EUR cents
                          eur_dzd_rate 280, settings version 7,
                          rate_is_indicative true
mock      unavailable      provider_not_configured
```

One canonical obligation, two rails, each stating what it will charge in the
currency it settles in. That is the whole client repair, served by the server.

#### Stripe, end to end in test mode

| Step | Result |
|---|---|
| Mode | **TEST** — `sk_test_` prefix, and the session came back `cs_test_…` |
| Checkout | 201, €3.00 EUR, `fx_rate_micros` null |
| Hosted page | `ShipTrip posting deposit / €3.00`, no currency control (after the Adaptive Pricing fix) |
| Payment | Stripe's published test card in Sandbox. **No real money exists in test mode.** |
| Webhook | `POST /api/payments/webhooks/stripe 200 137ms` |
| Order | `paid`, paid 300, outstanding **0**, `paid_at 14:06:53` |
| Attempt | `succeeded`, EUR 300, `succeeded_at 14:06:53` — same instant as the webhook |
| Downstream | delivery request `awaiting_deposit` → **`open`**, item photo attached |
| After settlement | the rail list disappears — nothing outstanding, nothing offered |

#### Chargily, end to end in test mode

| Step | Result |
|---|---|
| Mode | **TEST**, and confirmed by Chargily itself: `GET /test/api/v2/balance` → 200, `"livemode": false` |
| Before the repair | `POST …/checkout` → **503** `{"code":"provider_error","detail":"Unauthenticated."}` |
| Cause, isolated | the same key answers **401** on the live base and **200** on the test base |
| Checkout | 201, canonical 300 EUR cents, settlement **840 DZD**, `fx_rate_micros 280000000` frozen on the attempt |
| Hosted page | `pay.chargily.dz/test/…`, Test-mode badge, merchant "Shiptrip test", **840.00 دج**, CIB / Edahabia / Chargily App |
| Failure path | the page's test-only **Fail** control — no payment instrument entered |
| Webhook | `POST /api/payments/webhooks/chargily 200 127ms`, signature verified with the API-secret fallback (`CHARGILY_WEBHOOK_SECRET` is legitimately blank) |
| Attempt | `failed`, `failure_code: failed`, DZD 840, rate 280 |
| Order | still `pending`, outstanding 300 — a failed attempt moves no canonical money |
| Payer's view | *عملية دفع فاشلة* (payment failed), with a return link to our `failure_url` |

**No Chargily paid-path E2E.** Completing it needs CIB/Edahabia test card
details, and entering payment instrument data is not something this work does.
The `checkout.paid` branch is covered by the local suite; the deployed
verification covers creation, the frozen snapshot, the real hosted page, the
failure path and a real signature-verified webhook.

#### One open attempt, and the supersede rule

Opening the Chargily checkout while a Stripe attempt was live cancelled the
Stripe one with `failure_code: superseded`, on the deployment. The
one-open-attempt-per-order invariant, observed rather than asserted.

#### Guest payer

A guest link issued by the owner, then the anonymous surface read with **no
Authorization header at all**: amount €3.00 EUR, description, expiry, and
**only Stripe** — Chargily is filtered out because it reports
`supports_guest_payment: false`. Stripe's row carries its own settlement
preview. No counterparty information of any kind.

#### Not reachable from here

- **Refunds and the manual Chargily settlement** need a staff session. Covered
  by the local suite; not exercised on the deployment.
- **Duplicate-event idempotency on the deployment** needs a provider-side
  resend. `apply_provider_event` inserts `(provider, provider_event_id)` first
  and the local suite covers the duplicate and the redrive.
- **The admin console page itself**, as above.

### Files changed

**Backend**

| File | What |
|---|---|
| `apps/core/storage.py` | logical storage classes, per-class credentials, `readable`/`probe`, fail-fast probe client, corrupt-image fix |
| `apps/core/management/commands/check_object_storage.py` | probes each class with its owning credential |
| `apps/admin_panel/console_views.py` | KYC/proof evidence reachability, humanised unavailability, storage rows, provider readiness wording |
| `apps/admin_panel/health.py` | per-class storage health, cached |
| `apps/finance/providers/base.py` | `ProviderConfigurationInvalid`, `ProviderCheckoutRejected`, `configuration_problem` |
| `apps/finance/providers/__init__.py` | `available` gate includes configuration validity; checkout refuses an unidentifiable environment |
| `apps/finance/providers/chargily.py` | `configuration_problem`, 401/403 as configuration, definite 4xx as checkout-rejected |
| `apps/finance/providers/stripe.py` | same error mapping, and `adaptive_pricing[enabled]=false` on every session |
| `apps/finance/services.py` | `settlement_amounts`, `provider_options`, per-rail preview |
| `apps/finance/views.py` | one helper serves every payable order's rails |
| `apps/disputes/services.py`, `apps/parcels/views.py`, `apps/trips/views.py` | bucket chosen through `storage_for` |
| `config/settings/base.py` | `KYC_S3_*`; `S3_BUCKET_DISPUTE` no longer defaults to the KYC bucket |
| `config/urls.py`, `templates/payments/return.html` | the hosted-checkout return page |
| `templates/admin/console/{system,verification_detail}.html` | evidence stores panel, evidence availability |

**Mobile**

| File | What |
|---|---|
| `domain/payment.dart` | `ProviderOption` carries settlement amount, canonical equivalent, rate |
| `features/requests/checkout_section.dart` | per-rail amounts, rail-named pay button, order's rails win, selection resolved against usable rails |
| `features/guest/guest_pay_screen.dart` | per-rail amount on the tile and the button |
| `core/api/error_codes.dart` | `provider_configuration_invalid`, `provider_checkout_failed` |
| `l10n/app_{en,fr,ar}.arb` | 12 new keys, all three locales |

**Migrations:** none. The only migration deployed in this phase is 8F-B's
`parcels.0009_phase8fb_staged_parcel_media`.

### Verification

**Local gates.** Django **1248 passed / 34 skipped** on PostgreSQL 16
(`--ds=config.settings.test_pg`), `ruff check .` clean, `makemigrations
--check` clean, `manage.py check` clean, production `check --deploy` clean.
Flutter **399 passed**, `dart format --set-exit-if-changed` clean, `flutter
analyze --fatal-infos` clean. Finance concurrency, locking, invariants and
recovery run separately as well: **93 passed**, so the Phase 8D-F lock order
is unchanged.

**CI** run `33882334872` on `c767ca8`: **success**, all six jobs — Flutter,
Django, Go build/vet/unit, Go integration (real Redis), Schema drift,
Production config + static web.

### Findings that remain open

- **MAJOR, owner action — the Chargily FX rate is 280 DZD/EUR.** That is what
  business settings version 7 holds, and every Chargily charge is computed and
  frozen from it. Stripe quotes the mid-market rate at about 161. A €3.00
  obligation is therefore 840 DA on Chargily against roughly 482 DA of market
  value. If 280 is a deliberate parallel-market rate, nothing here is broken
  and this line is a note. If it was entered as a placeholder, every Chargily
  payer is being overcharged by about 74% and it should be corrected before
  anyone real pays. The code cannot tell the two apart, which is why it is
  here rather than in a test.
- **MAJOR, owner action — the admin KYC console page has not been opened.**
  The underlying operation is proved (200, byte-identical, with the owning
  credential) and the page is proved against the preview database, but opening
  the real console needs an authenticated staff session this work has no way
  to obtain. See the checklist above.
- **MINOR — Stripe payout/transfer capability** is still unapproved, so every
  traveller payout falls to the audited manual queue.
- **MINOR — no Chargily paid-path E2E**, for the reason given above.
- **MINOR — synthetic data on the private deployment.** Phase 8F-C left
  several `phase8fc-…@shiptrip-test.invalid` accounts, one KYC submission, four
  delivery requests and their payment orders, including one genuinely paid
  €3.00 test-mode posting deposit. They are evidence; nothing real depends on
  them.
- **MINOR** — `ruff format` cleanliness across roughly thirty pre-existing
  files, still deliberately untaken. `ruff check` is clean.

### Deliberately not done

- **No APK, no AAB, no Android workflow run.** The consolidated artifact comes
  after 8F-D, which is the point of batching. **Note that the deployed backend
  has moved twice since the last APK**: since 8F-B a delivery request requires
  an item photo, so the `v1.0.0-rc.3+fb49e60` build on the owner's device can
  no longer post one. That is expected in this private pre-launch environment;
  wait for the consolidated build before more parcel testing on the device.
- **No push notifications.** Phase 8F-D is not started.
- **No transactional email work.** `EMAIL_ENABLED` is still false and no email
  setting was touched.
- **No change to the Phase 8D-F financial locking.** `financial_locks`, the
  canonical lock order, the `NO KEY UPDATE` strategy and the refund and
  reconciliation locking are untouched, and the concurrency regression is green.
- **No live-money payment of any kind.** Both rails are TEST, verified from the
  providers themselves, and every transaction in this phase was test-mode.

## External dependencies/blockers

- **Resolved in Phase 8F-C, recorded here because the entries above it were
  stale.** The owner has since configured both rails on the private
  deployment, and 8F-C verified each fact rather than assuming it:
  - **Stripe** — secret key and webhook signing secret are present and the key
    is **TEST** (`sk_test_`, corroborated by a live checkout returning a
    `cs_test_` session). The webhook endpoint is configured and reaching the
    deployment: Railway's HTTP log shows `POST
    /api/payments/webhooks/stripe 200`, and the referenced attempt moved state,
    so signature verification passes and events are applied.
  - **Chargily** — merchant key present and **TEST**, confirmed by Chargily
    itself (`GET /test/api/v2/balance` → 200, `"livemode": false`). The active
    `chargily.eur_dzd_rate_micros` is a real owner-set 280 DZD/EUR at business
    settings version 7, not the seeded placeholder.
  - `PAYMENTS_PUBLIC_BASE_URL` is set, and `run_finance_worker` has been in the
    process topology since the combined launcher (`backend/railway/start.py`
    spawns `finance-jobs`).
- **Stripe payout/transfer capability approval** remains outstanding; until the
  connected account reports transfers and payouts live, every traveller payout
  falls to the audited manual queue. No country heuristic releases money.
- Sender.net account credentials, verified sending domain, SPF/DKIM/DMARC DNS,
  support/from addresses, and final public/deep-link origin; the generic SMTP
  adapter and durable message contracts exist, but these external settings are
  not configured
- map provider
- Apple/Google developer accounts
- legal review before public launch
- authorized Railway SSH access for production data reconciliation
- reviewed airport-coordinate source for a later compatibility backfill
- production route/directions provider credentials and adapter selection
- Railway PostGIS template/environment and migration rehearsal for scaled spatial search

Agents should update this file as work progresses, but it must not become a replacement for the actual specification.

## Phase 8F-D — real phone push notifications

**Status:** implemented and regression-green; intentionally inactive until the
owner supplies matching Firebase mobile/Admin configuration and completes the
single consolidated Android build and physical-device check.

- The existing Django event → Redis pub/sub → Go notification WebSocket path
  remains authoritative. Eligible events are additionally projected after
  commit to the existing `notif:fcm` stream with the same event ID. The Go
  worker keeps its two-second WebSocket receipt grace period, `XREADGROUP`,
  `XAUTOCLAIM`, bounded retries, Firebase Admin multicast, and durable Django
  feedback path.
- `PushDevice` models a random app installation, supports multiple devices per
  account, enforces unique token fingerprints, rotates/rebinds tokens in place,
  disables the current installation on best-effort logout, cascades on account
  deletion, and has a 180-day pruning command. Raw tokens are absent from API
  responses, admin display, audit text, and logs. Delivery feedback includes
  the token fingerprint so a delayed invalid result cannot disable a rotated
  token.
- Authenticated device upsert/unregister and server-side message/marketplace
  preference APIs are live in code. Essential lifecycle/security pushes have
  no misleading opt-out. Display/data are localized from the authoritative
  EN/FR/AR communication language and exclude codes, exact private locations,
  KYC/dispute evidence, provider IDs, payment secrets, and message content.
- Flutter initializes Firebase only from a complete public client tuple,
  handles token refresh, login/logout reconciliation, foreground/background/
  terminated delivery and protected taps, and keeps the Django inbox/unread
  count authoritative. Permission is requested contextually from Profile →
  Notifications. Android has four normal-importance channels: Messages,
  Deliveries, Account, and Payments. The iOS-shaped code exists, but APNs,
  Xcode capabilities, signing, and hardware verification remain owner gates.
- Admin health distinguishes disabled, incomplete, configured, heartbeat-ready,
  and degraded/backlogged states without exposing credentials. Railway remains
  safely at `FCM_ENABLED=false`: no Admin credential/project configuration or
  physical test token was available, so no deploy or Firebase E2E was attempted.
- The future manual Android workflow accepts the four public Firebase client
  values from repository Actions Variables and fails on a partial tuple. It was
  edited but not triggered; no APK or AAB was built.

**Verification:** focused Django push/core checks **30 passed**; full PostgreSQL
16 regression **1263 passed / 34 skipped** (previous baseline 1248/34); Ruff,
migration drift, and Django system check clean. Go `go test ./...` and `go vet
./...` pass; the Windows host cannot run `-race` because CGO has no compiler,
so the required race gate remains in Linux CI. Flutter format and
`flutter analyze --fatal-infos` are clean and the full suite is **407 passed**
(previous baseline 399). The notification settings UI detector reported no
issues. Schema SQL was regenerated from a fresh migrated PostgreSQL database;
sqlc generation remains an intentional no-op because all query directories are
empty.

## Phase 8F-D — Firebase and Railway activation (infrastructure only)

**Status:** server-side push is live in Railway production. Physical-device
receipt remains unproven and is a Phase 8F-E step.

**There is no separate Railway notification service, and there should not be
one.** Railway `shiptripis` / `production` holds exactly two services,
`shiptrip` and `Postgres`. The root `railway.json` selects the combined
`backend/railway/Dockerfile`, whose launcher already runs `cmd/notification`
as a child alongside Django, gRPC, the durable workers, chat, KYC, email and
Caddy, on that container's loopback Redis. A split-out notification service
would have no shared Redis to consume `notif:fcm` from, so activation was
configuration on the existing service rather than new infrastructure.

- **Credential transport.** Railway has no secret-file primitive, so
  `backend/railway/start.py` now decodes `FCM_CREDENTIALS_JSON_BASE64` from the
  platform secret store into `FCM_CREDENTIALS_PATH`
  (`/tmp/shiptrip/firebase-admin.json`, mode `0600`) before the first child is
  spawned, then removes the encoded value from the environment so no child
  inherits the payload. A credential whose `project_id` disagrees with
  `FCM_PROJECT_ID` refuses the boot rather than arming push against the wrong
  Firebase project. The JSON is not in Git, the image, or any mobile build, and
  `.gitignore` now refuses Admin-shaped filenames as a second line of defence.
- **Firebase validation.** The Admin service account authenticates to
  `shiptrip-7c28f` and FCM v1 `messages:send` accepted the request and rejected
  only a deliberately invalid token, so the API is enabled and authorized.
  Firebase reports one Android app, `1:196052669620:android:1567a4b5dc3e40509fb3e1`,
  package `com.shiptrip.shiptrip` — matching `mobile/android/app/build.gradle.kts`
  and the backend project ID.
- **Mobile wiring is unchanged by design.** `ShipTripFirebaseOptions` builds
  `FirebaseOptions` from Dart defines and no `com.google.gms` Gradle plugin is
  applied, so `google-services.json` is not required and was deliberately not
  added. The four public client identifiers are now repository Actions
  Variables (`FIREBASE_API_KEY`, `FIREBASE_PROJECT_ID`,
  `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_ANDROID_APP_ID`), which
  `android-release.yml` already reads and already refuses as a partial tuple.
- **Release.** `5af7285` on green CI, deployed as `020f6bf6` (release
  `v1.0.0-rc.6+c767ca8` env) and then `ba2d8aec` carrying
  `RELEASE_ID=v1.0.0-rc.7+5af7285` and `FCM_ENABLED=true`.
  `notifications.0005_notificationpreference_pushdevice` applied on the first
  of the two. `/healthz` and `/readyz` report the new release with database,
  migrations and rate-limit cache `ok`; the geography catalogue is at the
  shipped digest.
- **Worker.** The launcher logged the credential install for project
  `shiptrip-7c28f`, and the Go worker logged `fcm firebase sender ready`,
  `fcm consumer enabled` and `fcm consumer started` on stream `notif:fcm`,
  group `notif-fcm-workers`, consumer `notif-fcm-1`. Firebase Admin
  initialisation is therefore proven against the real credential.

**Not proven, and deliberately not attempted.** `PushDevice` was created by
this deployment's migration, so no real device token exists and no
Django → stream → Firebase end-to-end test was run. The heartbeat key
`fcm:worker:active` lives in the container's loopback Redis, so confirming it
needs the authenticated `/api/admin/health/deep` read; the worker start is
evidence that the heartbeat loop is running, not a substitute for that read.
No APK or AAB was built and Phase 8F-E was not started.

## Phase 8F-E — final integration, consolidated deployment, one profile APK

**Status:** integration audit complete, all gates green, and the consolidated
8F-A/B/C/D + Firebase release deployed and built as one private profile APK.
Physical-device push receipt is still unproven and remains the owner's step.

### The audit found no integration defect in the device-QA fixes

Each of the four preceding phases was re-read against current repository truth
rather than against its own report, and the seams *between* them — which is
where a consolidated release actually breaks — were checked directly.

- **Journey.** `apps/trips/transport_rules.py` derives leg availability from
  declared road networks, so `DZ`↔`FR` refuses DRIVE, `DZ`↔`DZ` allows it, and
  `FR`/`ES`/`DE` stay one continental network; an undeclared country fails
  closed. The rule is enforced in both the create serializer and
  `_validate_leg_sequence`, so editing a route cannot bypass what creating one
  refuses. Flight proof writes through `storage_for("proof")` — the Django-owned
  generic credential, not the KYC one.
- **Parcel.** Dimensions are optional but all-or-none, weight stays required,
  and the item photo is required and re-authorized server-side: the staged
  media must belong to the authenticated sender and must not already belong to
  another request.
- **KYC.** `kyc_evidence` needs both the `view_kyc` capability and the
  `view_evidence` permission, records an admin action, and answers with a
  short-lived presigned redirect under `Cache-Control: no-store` and
  `Referrer-Policy: no-referrer`. The detail page sends the template a
  previewable/available flag per slot and never an object key or URL.
- **Payments.** Stripe stays EUR-only with `adaptive_pricing[enabled]=false`
  asserted on every session; Chargily keeps the EUR canonical amount with a
  frozen DZD settlement snapshot. Both remain TEST and no live-money
  transaction was performed.
- **Push.** The `_SAFE_DATA_FIELDS` allowlist, the `pushLocation` routing table
  and `app/router.dart` agree: every destination a push can name
  (`/chat/thread/:matchId`, `/disputes/:id`, `/deals/:id`, `/journeys/:id`,
  `/requests/:id`, `/matches/:id`, `/kyc`, `/profile/payouts`,
  `/notifications`) is a real route, and a tap while signed out goes to
  sign-in with a `next` the router re-validates. `flight_proof.status_changed`
  carries `journey_id`, so the 8F-A screen is reachable from the 8F-D push.
  Logout unregisters the installation through `installation_id` on
  `/api/auth/sign-out`, best-effort, without trapping an offline user.
  Publication short-circuits when a target has no active device, so zero
  `PushDevice` rows is a safe steady state rather than a stream of rejected
  entries.

### The one change made

`android-release.yml` now says, in the run log, whether the Firebase client
tuple is complete. All-four-absent is a legitimate state — push stays
unavailable and the rest of the app works — and it was indistinguishable from
a complete tuple everywhere else in the job, which is exactly how a push-dead
APK gets handed to a tester as a push build. The line prints the public client
identifiers (project, sender, Android app id, and the API key's prefix and
length); the Admin service-account credential is never in this workflow.

### Gates

Full PostgreSQL 16 regression, Ruff, `makemigrations --check` and schema drift
are green with no unintended migration; the matching and finance concurrency
suites pass unweakened. Go `gofmt`/`go vet`/`go test` and the real-Redis
integration tier pass, with `-race` covered in Linux CI because the Windows
host has no CGO compiler. Flutter `dart format`, `flutter analyze
--fatal-infos` and the full suite are clean.

A local `gofmt -l` on this Windows workstation lists files because
`core.autocrlf=true` gives the worktree CRLF endings; the repository stores LF
and Linux CI's `gofmt` gate is clean. It is a checkout artefact, not a
formatting debt.

### Still not proven, and deliberately not faked

Physical phone receipt cannot exist before the owner installs this APK, logs
in and grants notification permission. Server-side readiness — Firebase Admin
sender, FCM consumer, stream and consumer group — is proven from the container
logs; the heartbeat key and per-class storage probe live behind the
authenticated `/api/admin/health/deep` read, which needs an operator login this
session does not hold.

### Release, deployment and artifact

- **Final SHA** `3655cfced65a130b92076483d1c678d086b9663c`. CI run `33928418394`
  green on all six required jobs: Django 1268 passed / 34 skipped, Flutter 407
  passed, Go unit `-race`, Go integration on real Redis 286 passed / 0 skipped,
  schema drift, production config + static web 37 passed. Locally the same
  PostgreSQL suite reports **1268 passed / 34 skipped**, the matching and
  finance concurrency files **57 passed**, Ruff and `makemigrations --check`
  clean, Flutter 407 with `dart format` and `flutter analyze --fatal-infos`
  clean, and Go `vet`/`test` clean.
- **Release** `v1.0.0-rc.8+3655cfc`, deployed to Railway `shiptripis` /
  `production` / `shiptrip` as **`97f63745-798d-4155-a070-399479fd11db`** on the
  existing combined topology. No standalone notification service was created.
  Migrations reported `No migrations to apply` — `notifications.0005` had
  already landed on the previous deployment — and `/healthz` and `/readyz`
  answer 200 with database, migrations and rate-limit cache `ok`. The launcher
  logged the Admin credential install for `shiptrip-7c28f`, and the worker
  logged `fcm firebase sender ready`, `fcm consumer enabled` and `fcm consumer
  started`; `email consumer disabled (EMAIL_ENABLED=false)` is unchanged.
- **Android** workflow run `33929410697` on the same SHA, `build_type=profile`,
  `apk_architecture=arm64`,
  `api_base_url=https://shiptrip-production.up.railway.app`. The release and
  debug steps were skipped, so there is exactly one artifact and no AAB.
- **Artifact** `shiptrip-v1.0.0-rc.8-3655cfc-profile-arm64`, APK
  `shiptrip-v1.0.0-rc.8-3655cfc-profile-arm64.apk`, **35,783,603 bytes
  (34.13 MiB)**, SHA-256
  `384d43235a44e670e1800c58c9aeb870f34cd4523e426a08fc468d765d9652e3` —
  recomputed locally and matching the runner's `SHA256SUMS.txt`.
- **Proved profile, not debug or release, from the artifact itself**: AOT
  `lib/arm64-v8a/libapp.so` and `libvmservice_snapshot.so` present;
  `kernel_blob.bin` and `libVkLayer_khronos_validation.so` absent. ARM64
  targeting held: 25.90 MiB of code under `arm64-v8a` against 0.10 / 0.06 MiB
  JNI shims for `x86_64` / `armeabi-v7a`.
- **Firebase reached the binary, not just the workflow.** The metadata step
  logged `Firebase client configuration: complete`, and all four public client
  identifiers — project `shiptrip-7c28f`, sender `196052669620`, Android app
  `1:196052669620:android:1567a4b5dc3e40509fb3e1` and the API key — are present
  inside the Dart AOT snapshot, alongside
  `https://shiptrip-production.up.railway.app` and without the `10.0.2.2`
  development default. The manifest carries `POST_NOTIFICATIONS`, the Firebase
  messaging service/receiver stack and the default notification channel id,
  under `applicationId` `com.shiptrip.shiptrip` — the package the Firebase
  Android app is registered to. An eleven-pattern secret scan over every entry
  in the APK found nothing.
- **Signer, and why the old build must go first.** The APK is signed v2 only
  with `CN=Android Debug, O=Android, C=US` — the runner's auto-generated debug
  key — certificate SHA-256
  `aca365b701c203c42de2afefbfded7fa9bceba5abdd247d58d550367d9cea2a9`. That is a
  different certificate from every previous QA build, so Android refuses an
  in-place update with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. Uninstall the
  previously installed ShipTrip QA build before installing this one. Signing
  policy was not changed to avoid that.

### Owner-verifiable items this session could not read

`/api/admin/health/deep` and the console's **System & operations** page need an
operator login. They are the supported reads for the FCM worker heartbeat
(`fcm:worker:active`, a 45-second TTL key in the container's loopback Redis),
the stream/consumer-group lag and pending counts, the active-device count, the
per-class storage probe (parcel, proof, dispute, KYC, each with its own
credential), and the Stripe/Chargily `credential_mode`. No synthetic QA records
were removed, because reading or deleting production rows needs database access
this session does not hold; the previously noted synthetic travelers and draft
journeys remain, recorded as MINOR.

**Physical phone receipt: pending owner installation.** No `PushDevice` row can
exist until this APK is installed and a signed-in user grants notification
permission, so no Django → stream → Firebase → handset test was run and none is
claimed.

## Phase 8F-F1 — Boost economics and delivery-deposit guidance

Phase 8F-F1 is implemented. The former fixed-price, visibility-only Boost
purchase is now a sender-selected EUR amount (minimum €5) with server-owned,
versioned economics. The active default allocates 75% to the Traveler and 25%
to ShipTrip; administrators may publish a new allocation from 50.01% through
99.99% Traveler share with a reason and confirmation. Every purchase snapshots
the settings version and split. Traveler allocation is rounded down to the
minor unit and ShipTrip receives the exact remainder.

Boost remains subordinate to compatibility: package weight affects ordering
only after a candidate has passed the normal match filters, and paying more
does not multiply that weight. The preview and purchase endpoints both compute
the exact Traveler bonus, ShipTrip revenue, duration and visibility server-side;
purchase locks and revalidates the previewed settings revision. Acceptance
binds eligible paid Boosts to the canonical Deal and snapshots their economics.
Funding recognizes the Traveler bonus and ShipTrip Boost revenue in balanced,
auditable ledger entries; payout is base reward plus Boost bonus. Cancellation,
expiry and refund paths lock orders deterministically, unwind unbound Boosts,
and preserve the snapshotted amounts for funded settlement and disputes.

The existing delivery-deposit rule remains authoritative: 10% of the suggested
sender total, clamped to €3–€7. The API reconstructs the frozen quote after an
order exists. The app presents ShipTrip's suggested sender total first, then
the recommended/minimum guidance and the deposit due. It does not invent a
sender-selected deposit while the backend contract remains fixed-amount.

New migrations are `core.0009_seed_boost_economics`,
`boosts.0002_remove_boostpurchase_boosts_price_positive_and_more`,
`deals.0007_dealtermssnapshot_boost_amount_minor_and_more`, and
`finance.0007_alter_ledgertransaction_kind`. Django remains schema authority;
the PostgreSQL contract dump was regenerated and a normalized repeat dump was
identical. No Go or gRPC contract changed.

Local release gates after the implementation: PostgreSQL 16 Django suite
**1277 passed / 34 skipped**, including matching, finance concurrency and lock
ordering; production-safety/static checks **37 passed**; Ruff,
`makemigrations --check`, Django system check and schema drift clean; Go vet,
test and build clean. Flutter format and analysis are clean, with the final
full suite at **418 passed**.

No deployment or APK/AAB build was performed for Phase 8F-F1.

## Phase 8F-F2 — nearby airport recommendations for location search

Phase 8F-F2 is implemented locally. The shared geography endpoint previously
matched only each result's own canonical/alternate text, so Jijel appeared to
work because `Jijel Ferhat Abbas Airport` contains the query while `Houari
Boumediene Airport` contains neither Alger nor Algiers. The existing explicit
airport/locality mapping was already imported and used for matching identity,
but it was not used for search discovery.

`GET /api/geography/places` now ranks the best direct locality first, enriches
airport-capable searches from active `SERVED` mappings, and uses a bounded
100 km Haversine fallback only for matched localities with reviewed coordinates
and no served association. Expansion is capped at eight equal-rank locality
seeds and three airports. The fallback scans only active selectable airport
rows (31–49 with the mobile country filter), not the 56k-place catalogue.
Results include safe `search_relation`, `search_context` and optional distance
metadata. The Flutter shared picker renders localized “Serves …” / “Near …”
context while retaining its airport glyph, Airport label, LTR IATA badge,
cancellation generation, RTL behavior and canonical selected ID; duplicate API
rows are defensively collapsed by ID.

The reviewed mapping schema now supports explicit `served_locality_aliases`;
ALG contributes the source-backed/reviewed English `Algiers` name to Alger
Centre. The manifest therefore moves from 3,833 to 3,834 alternate names with a
new pinned digest, while airport identities and associations remain unchanged.
There is no migration. Journey create/edit (including its
airport-only flight correction) and DeliveryRequest origin/destination both
already use this one picker/repository, so they receive the same behavior.
Canonical-locality equality in matching is untouched; proximity is never
stored or consulted by compatibility.

Local release gates are green: PostgreSQL 16 Django **1285 passed / 34 skipped**
(including matching and finance concurrency), Ruff, `makemigrations --check`
and Django system check; the geography normalizer unit suite is **4 passed** and
the reviewed manifest/digest gates pass. Flutter format and
`flutter analyze --fatal-infos` are clean, the focused shared-picker plus
Journey/DeliveryRequest integration run is **86 passed**, and the full Flutter
suite is **422 passed**. No deployment or APK/AAB build was performed. Phases
8F-F3, F4, F5 and F6 were not started.

## Phase 8F-F3 — role-aware offer and Deal money perspective

Phase 8F-F3 is implemented. Every changed offer, counter-offer, Deal card,
Deal detail and payment surface now derives its money perspective from the
authenticated account ID and the server-provided Sender and Traveler party
IDs. The selected dashboard role, route history and locally inferred
ownership do not participate. A dual-role account therefore receives the
perspective of its actual party in that Match or Deal.

Sender surfaces remain payer-oriented: the negotiated Traveler reward,
ShipTrip fee and authoritative Sender total lead to “You pay”. Traveler
surfaces are earnings-oriented: offers and counters lead with “You receive”;
accepted Deals show the base reward, authoritative Boost bonus and
authoritative total received; and the payment projection is a read-only
earnings status with no checkout control. Offer-history labels and acceptance
confirmation are also party-aware. Action visibility remains exclusively
server-owned through `allowed_actions`.

The Flutter domain layer selects between the existing server amounts without
performing fee, total or Boost arithmetic. No backend contract, migration,
schema dump or Go/sqlc regeneration was needed: Match and Deal payloads already
provide party IDs, offer reward/fee/Sender total fields, Deal Boost splits and
role-projected actions. Sender-first negotiation remains unchanged; V1 has no
Traveler-initiated offer path, only Traveler counter-offers.

English, French and Arabic strings cover the new payer/earnings vocabulary,
including Arabic RTL. Local gates are green: PostgreSQL 16 focused
offer/matching/locking, Deal reservation and Boost economics **70 passed**;
Flutter focused role/Boost/localization/guest/layout regressions **105 passed**;
`dart format` and `flutter analyze --fatal-infos` are clean; the UI quality
detector reports no findings; and the full Flutter suite is **433 passed**. No
deployment or APK/AAB build was performed. Phases 8F-F4, F5 and F6 were not
started.

## Phase 8F-F4 — real-time chat and live application state

Phase 8F-F4 implements a shared session-bound live refresh path using the
existing Riverpod providers. Flutter now opens both Go WebSocket endpoints;
safe entity IDs from WebSocket and foreground FCM events invalidate affected
HTTP resources. Duplicate event IDs and bursts coalesce. Resume/reconnect
reconciles the current route, mounted collections and unread count, with no
global reload of unrelated details or chat histories.

The chat defect combined an absent chat socket subscription, no live listener
on the open conversation, and a send path that discarded the returned message
before reloading the oldest history page. Chat now keeps an immediate pending
bubble, merges the authoritative ACK by server ID, preserves failed sends for
explicit retry and fetches missed messages with bounded ID cursors. Eligibility
refreshes with lifecycle changes; older history and unread acknowledgements
follow the same authoritative API. Account changes dispose chat state and stale
session callbacks cannot revive an older account. Live HTTP queries use distinct
account keys so neither loading nor error states retain a previous account's
data, including direct provider values outside the shared loading widget.

Lifecycle staleness also came from notifications only refreshing the inbox and
chat list, an unmounted resume refresher, and missing publications in the V1
negotiation and several delayed transition paths. Proposal/counter/accept,
pending cancellation/expiry, pickup, delivery-code availability, delivery,
completion, disputes and payouts now carry the affected resource identities.
Competing negotiations receive only their own IDs. The neutral `deal.updated`
event supplies in-app refreshes without a new OS push. Money, compatibility,
code privacy, the 30-minute code delay and 48-hour payout hold remain governed
by the existing backend services.

Migration `chat.0002_chat_message_cursor_index` adds `(match_id, id)` for bounded
history reads, concurrently on PostgreSQL. The schema contract was regenerated;
the migration reverses/reapplies cleanly and the normalized repeat dump is
identical. There are no SQL query files to generate into sqlc repositories and
no gRPC interface change.

Local backend validation: full PostgreSQL suite **1,300 passed, 34 skipped**
(the existing retired legacy cases); focused live-publication and chat suite
**29 passed**, including concurrent sends. Django checks, migration-state
checks, Ruff, Go build, vet and default tests passed. Real Redis integration,
Go race tests and generated-contract drift run in the required Linux CI gate.
Flutter validation after the final runtime edit: **50 focused F4 tests passed**,
**483 tests passed** in the full suite, formatting clean and
`flutter analyze --fatal-infos` clean. Tests exercise mounted chat, pickup,
Deal, negotiation, payment and dispute screens, resume/reconnect, and delayed
account-switch, token-refresh, replay and logout races. Root review reworked
the initial loading-widget-only account isolation into account-keyed caches
and corrected chat cursor/commit ordering and server-authorized code visibility.

No APK/AAB build or deployment is part of F4. F5 notification-permission UX and
safety-period wording, and F6, remain outside this phase.

## Phase 8F-F5 — notification permission and post-pickup protection UX

Phase 8F-F5 is implemented. Profile > Notifications now separates the
operating-system permission from account-level notification preferences and
requests permission only after the user's explicit action. Android runtime
denials that remain requestable can retry the prompt; permanent denial, older
Android notification blocking and iOS denial route to system settings. The
screen refreshes after returning, keeps the app and in-app inbox usable when
denied, preserves the non-optional essential category, and distinguishes
incomplete Firebase configuration, initialization failure and device-token
registration failure. Registration continues to use the existing authenticated
installation API and can be retried without another permission prompt.

The confusing post-pickup delivery CTA came from Deal timeline visibility
being inferred from `picked_up` instead of the server's handover permissions.
Deal, pickup and delivery screens now show the authoritative
`delivery_code_available_at` safety wait with Sender/Traveler-specific EN, FR
and AR copy. Countdown expiry and the existing live availability event only
refetch; `can_reveal_delivery_code` and `can_submit_delivery_code` remain the
sole action gates. Delivery confirmation shows the server's protection/payout
window, and completed Deals retain no handover CTA. Delivery-code privacy,
the 30-minute delay and the 48-hour payout hold are unchanged.

No backend contract, migration, schema dump, Go/sqlc artifact, APK/AAB build or
deployment was required. Flutter formatting and `flutter analyze --fatal-infos`
are clean, the focused F5/F4 regression run is **27 passed**, the complete
Flutter suite is **495 passed**, and the UI quality detector reports no
findings. F6 remains outside this phase.

## Phase 8F-F6 — final consolidation, production deployment and one profile APK

**Status:** F1–F5 validated as one release candidate, one integration regression
found and fixed, `v1.0.0-rc.9+b3bad99` deployed to production, and exactly one
private profile ARM64 APK built. Physical phone push receipt remains the
owner's step and is not claimed here.

### The audit found one real integration defect

Each phase was re-read against current repository truth, and the seams between
them checked directly. F1 (11 checks), F2 (4), F3 (4), F4 (9) and F5 (14) all
hold at HEAD. One defect was genuine and is fixed in `b3bad99`.

- **Offer pushes opened the wrong screen.** F4 began publishing
  `offer.created` / `offer.updated` through `match_resources`, which carries
  `journey_id` beside `match_id` so the traveler's journey can be invalidated
  live. Both channels are in `_PUSH_SPECS` and `journey_id` is an allowlisted
  FCM data field, so the identifier reached `pushLocation`, whose generic
  ladder answers `journey_id` before `match_id`. A sender tapping "New offer"
  landed on the traveler's journey — which `apps/trips/views.py` serves only
  while ACTIVE and past its verification gates, so the tap frequently ended on
  an error screen. `pushLocation` now routes `offer.*` to its match explicitly,
  beside the existing `chat.message.new` case; `offer.accepted` is left to the
  `deal_id` branch above it, because once a Deal exists the Deal is
  authoritative. The payload is unchanged — `journey_id` is doing real work for
  live invalidation and was not the bug. The regression test uses the real
  production payload rather than the previous partial fixture.

### Reported, deliberately not changed in F6

- **MAJOR — proximity airports from another canonical city.** The documented
  100 km fallback offers any selectable airport near the matched city: a
  "Jijel" search returns QSF (Ain Arnat, which serves Setif) labelled only
  "Near Jijel", and `search_distance_km` is serialized but never rendered.
  Choosing it silently sets the matching locality to Setif. This is the
  documented F2 rule (`docs/GEOGRAPHY_CATALOGUE.md`), so correcting it is a
  product and UX change and belongs to a later phase, not to a consolidation
  release.
- **Catalogue truth correction.** GJL does not serve Jijel (it serves Taher,
  14.1 km) and ORN does not serve Oran (Es Senia, 3.0 km); both appear only as
  proximity hints, which confer no compatibility. ALG, CZL, CDG/ORY, BCN, FRA
  and HHN are genuine served links.
- Six MINOR F5 observations (traveler dead-end between buffer close and code
  release, a stale `handover/services.py` docstring, no unregister on OS
  permission revocation, English-only OS channel names, no notification icon
  drawable) and four MINOR F4 observations (`deal.updated` writing a bodyless
  inbox row, chat send without an idempotency key, socket teardown on
  transient `inactive`, no mid-life socket-drop test) are recorded for Codex.

### Rollback constraint introduced by this release

`boosts.0002` renames `price_eur_cents` to `amount_eur_cents`. Once applied, an
application-only rollback to `v1.0.0-rc.8+3655cfc` breaks every
`BoostPurchase` query, so recovery from this release is a forward fix under
rule 3 of `ROLLBACK_RUNBOOK.md`, not an image rollback. The other four
migrations are additive or self-reversing.

### Gates

CI run `34059675676` on `b3bad99` is green on all six required jobs: Django
**1300 passed / 34 skipped**, Flutter **496 passed** with `dart format` and
`flutter analyze --fatal-infos` clean, Go unit `-race`, Go integration on real
Redis **287 passed / 0 skipped**, schema drift, and production config + static
web **37 passed**. Locally the same PostgreSQL suite reports **1300 passed / 34
skipped**, the focused F1–F5 tier **205 passed**, the matching and finance
concurrency files **189 passed / 24 skipped** unweakened, Ruff and
`makemigrations --check` clean.

A first local concurrency run reported 31 failures. The cause was two pytest
processes sharing one embedded cluster — `database "shiptrip_test" is being
accessed by other users` — not the code; run serially the tier is clean. As in
8F-E, local `gofmt -l` lists files only because `core.autocrlf` gives this
Windows worktree CRLF endings; the repository stores LF and Linux CI is clean.

### Release, deployment and artifact

- **Final SHA** `b3bad9959ba6bad0a2b4c737d782442d46e9bc93`.
- **Release** `v1.0.0-rc.9+b3bad99`, deployed to Railway `shiptripis` /
  `production` / `shiptrip` as **`e47adbe9-0b54-4d11-a602-a644c2620a9b`** on the
  existing combined topology. No service was created and no managed Redis was
  added. Exactly the five predicted migrations applied in dependency order —
  `finance.0007`, `core.0009`, `boosts.0002`, `chat.0002` (the concurrent
  keyset index) and `deals.0007`. `/healthz` and `/readyz` answer 200 with
  database, migrations and rate-limit cache `ok`; EN/FR/AR routes answer 200
  with CSP, HSTS, `X-Frame-Options: DENY` and nosniff present.
- **Workers.** The launcher installed the Admin credential for
  `shiptrip-7c28f`, and the worker logged `fcm firebase sender ready`, `fcm
  consumer enabled` and `fcm consumer started`. Chat, KYC, gRPC, the
  reservation releaser and the finance worker all started;
  `email consumer disabled (EMAIL_ENABLED=false)` is unchanged. Payment
  configuration was read only: Stripe TEST/EUR with
  `adaptive_pricing[enabled]=false`, Chargily TEST against the test API base
  with DZD settlement. No live-money transaction was performed.
- **Android** workflow run `34060573670` on the same SHA, `build_type=profile`,
  `apk_architecture=arm64`,
  `api_base_url=https://shiptrip-production.up.railway.app`. The release and
  debug steps were skipped, so there is exactly one artifact and no AAB.
- **Artifact** `shiptrip-v1.0.0-rc.9-b3bad99-profile-arm64`, APK
  `shiptrip-v1.0.0-rc.9-b3bad99-profile-arm64.apk`, **36,062,547 bytes
  (34.39 MiB)**, SHA-256
  `420617486c3bda6d9faf8d99dd19bc3f81aebb4dad4a9611ecaafdd4e992a490` —
  recomputed locally and matching the runner's `SHA256SUMS.txt`.
- **Proved profile from the artifact itself**: AOT `lib/arm64-v8a/libapp.so`
  and `libvmservice_snapshot.so` present, `kernel_blob.bin` and
  `libVkLayer_khronos_validation.so` absent. ARM64 targeting held: 26.15 MiB
  under `arm64-v8a` against 0.10 / 0.06 MiB JNI shims for `x86_64` /
  `armeabi-v7a`.
- **Build inputs reached the binary.** The metadata step logged `Firebase
  client configuration: complete`, and all four public client identifiers plus
  `https://shiptrip-production.up.railway.app` are present in the Dart AOT
  snapshot, with no `10.0.2.2` development default. The manifest carries
  `POST_NOTIFICATIONS`, the Firebase messaging service/receiver/background
  stack, `com.google.firebase.MESSAGING_EVENT` and the `deliveries` default
  channel under `com.shiptrip.shiptrip`. A thirteen-pattern secret scan over
  all 477 entries matched no credential; the only hits were long hex runs in
  `classes.dex` and `libflutter.so`, which are cryptographic constant and byte
  lookup tables.
- **Signer, and why the old build must go first.** Signed v2 only with
  `CN=Android Debug, O=Android` — the runner's auto-generated debug key —
  certificate SHA-256
  `dec4b5419daad79c73996f633c7bba458f520164d1520246cdf3647648188065`. That
  differs from the 8F-E build's `aca365b7...`, so Android refuses an in-place
  update with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. Uninstall the previously
  installed ShipTrip QA build before installing this one. Signing policy was
  not changed to avoid that.

### Owner-verifiable items this session could not read

`/api/admin/health/deep` answers 401 without an operator login, so the FCM
worker heartbeat (`fcm:worker:active`), stream lag and pending counts, the
active-device count, the per-class storage probe (parcel, proof, dispute, KYC)
and the Stripe/Chargily `credential_mode` were not read. The worker start lines
prove Firebase Admin initialisation against the real credential; they are not a
substitute for those reads, and no storage probe result is claimed.

**Physical phone push receipt: pending owner QA.** No `PushDevice` row can
exist until this APK is installed and a signed-in user grants notification
permission, so no Django to stream to Firebase to handset test was run and none
is claimed. This remains a private pre-launch candidate; public launch gates are
unchanged.

## Phase 8F-G1 — finance operations reliability (complete)

The authenticated production review on release `v1.0.0-rc.9+b3bad99` found
**29** terminal `outbound_message` ScheduledJobs, not payment-dispatch jobs.
Every row had the same safe cause, `transactional email is disabled`: the
intentional kill switch returned `disabled`, the finance adapter converted that
expected gate into a generic failure, and repeated six-hour retries exhausted
the budget. The corresponding 29 durable messages had never attempted SMTP.
Twenty-eight recipients were unambiguously QA data (`t@t.com`, `send@t.com`, or
the reserved `.invalid` domain); one delivery-code message used a non-synthetic
recipient and remains a real durable obligation. The observed range was 1–7
September 2026; 28 jobs had 10/10 attempts and one had 12/12.

The Overview's **4 failed or unapplied payments** were four TEST Chargily
attempts, not unapplied captures: two unauthenticated checkout failures for a
cancelled test order, one for a pending synthetic order, and one
provider-declared failed checkout for another synthetic order. No provider
reference or evidence of received money existed for the first three; none of
the four had `is_unapplied=True`. They remain payment history but are not
action-required finance incidents under the corrected definition.

G1 adds classified deferred/retryable/permanent execution, bounded backoff,
first-failure dead-lettering for permanent input/configuration defects,
last-attempt/error-category fields, and worker self-healing when authoritative
state already satisfies a failed job. Expected timing and disabled-email gates
no longer consume attempts. Resolution metadata is additive and constrained;
job/payment rows retain their original financial/execution outcome.

The data migration matches only the proven disabled-email signature. It retains
all 29 job rows and attempt counts, cancels and dismisses the 28 synthetic
message obligations with a recorded reason, and re-arms the one non-synthetic
obligation under deferred semantics. Unrelated failures are untouched. No
PaymentAttempt, PaymentOrder, provider event, ledger transaction, refund,
payout, audit row, or reconciliation evidence is deleted.

Task-focused admin actions now provide audited, confirmed single/bulk retry and
resolution, safe related-object links and error categories, actionable versus
retrying/deferred/history counts, and reconciliation-only payment recovery.
Support has no recovery permission. Dismissing an email job atomically cancels
its pending message while retaining both rows. Raw Django ScheduledJob records
are read-only. A conservative ScheduledJob pruning command is dry-run by
default, has a 90-day default/30-day floor, and limits execution to old
succeeded or already-resolved rows.

Implementation SHA `8eb1fa1ed3c0facafc004ec7831f4f657545eec6` passed the
required GitHub Actions run
[`34130678932`](https://github.com/is-bo/shiptripis/actions/runs/34130678932):
all six jobs succeeded, including Django's PostgreSQL suite (**1,313 passed, 34
skipped**), Ruff, migration checks, production/static configuration, real-Redis
Go integration, PostgreSQL schema drift, and Go build/vet/unit race checks. The
local full SQLite-compatible suite completed with **1,265 passed, 81 skipped**
and the single explicitly PostgreSQL-only test deselected. The focused G1/admin
slice passed **85** tests and the final targeted follow-up passed **15**. The
operations preview exporter rendered all **41** pages successfully.

Production deployment `0f77ea87-79c7-472e-956b-c5d56452f55b` completed on
release `v1.0.0-rc.10+8eb1fa1`; `finance.0008` applied successfully. `/healthz`
returned HTTP 200/`ok`, and `/readyz` returned HTTP 200/`ready` with database,
migrations, and rate-limit cache checks healthy. Authenticated post-deploy admin
verification found **0** payments needing finance review and **0** background
jobs needing attention. The system page reported **13 pending**, **6 retrying**,
**1 deferred**, and **28 resolved-history** jobs. The resolved-history view
contained the 28 retained synthetic disabled-email jobs, while the real
delivery-code message remained pending at 0/12 transport attempts and its same
job remained deferred at 12/12 without consuming another attempt. All **11**
PaymentAttempt rows remained visible as history.

No financial or audit history was physically removed, and the pruning command
was not executed. Stripe and Chargily remain in TEST mode; email remains
intentionally disabled. No external payment/refund/payout call was made, no
mobile code changed, no APK/AAB was built, and G2 visual polish was not started.

## Phase 8F-G2 — admin visual polish, clickability and airport search refinement

Starting SHA `18e8f4c809cf97c76e627322719bc0b9ab9b5f87`. Two bounded
workstreams: the operations console's visual and interaction quality, and one
correction to the F2 airport recommendation rule. No admin information
architecture, navigation, filter, workflow, role or action changed.

### The reported problem

On the KYC queue the record opened only from the applicant's name. The rest of
the row looked identical to that one word and did nothing, which took the owner
time to discover. The same shape existed on nine other queues, and on Payments
and Background jobs the only target was a small **Review** link at the far right
of a wide row.

### Whole-row and whole-card activation

A list row now declares its record on the cell that already carries the link
(`text_cell(..., opens_row=True)`). `_table` turns that into `data-row-link` on
the `<tr>` and `data-row-primary` on the anchor, and refuses a row that declares
two — an ambiguous click surface is worse than none. A single delegated listener
in `shiptrip/console.js` activates the surface; there is no per-page script.

The anchor is unchanged. It is still a real `<a href>`, so Tab and Enter, the
context menu, middle-click, "open in new tab" and every screen reader work
exactly as before, with or without JavaScript. Only the pointer surface is new.

Nested controls keep their own behaviour: the bulk-select checkbox, secondary
links such as a job's related object, buttons, selects and labels are all
excluded, as is a click that ends a text selection. Ctrl/Cmd and middle click
open a new tab; Shift and Alt are left to the browser.

Openable: Users, KYC review, Flight proofs, Journeys, Deals, Disputes,
Payments, Refunds, Payouts, Background jobs, the identity panel on
journey/verification detail, and the KYC history on a person. Deliberately not
openable: Delivery requests, Ledger, Transactional email, Audit log and Staff,
because none has a detail page and a surface there would promise a page that
does not exist.

Affordances are a pinned trailing chevron column, a pointer cursor, a hover
tint, and the row's primary link lifting to terracotta and underlining. The
chevron column is `position: sticky` so it survives the horizontal scroll a
dense table needs at laptop widths.

Payments and Background jobs have no identity column to hang a link on, and
carried a trailing **Action** column holding the word *Review*. Post-deploy
verification on production caught what that cost: with the chevron column and
one-line timestamps added, the payments table passed the viewport, and the
first thing to leave the screen was the row's own primary target — hidden
underneath the pinned mark. Those two queues now put the link *in* the pinned
cell (`open_cell`, lifted out of the row's columns by `_table`), which removes
a redundant column, keeps the target permanently visible, and leaves every data
column intact. The link's visible label is the chevron, so its accessible name
carries the record. Keyboard focus draws an inset ring around
the whole row, scoped with `:has([data-row-primary]:focus-visible)` and guarded
by `@supports` — focusing the bulk checkbox must not promise that Enter opens
the record, and a browser without `:has` keeps the anchor's ordinary ring.
Generic **Review** links carry an accessible name that also states the record.

### Typography

Before: a local-only serif stack (`Iowan Old Style` / `Palatino Linotype`, in
practice Palatino or Georgia) for titles and the platform UI font for
everything else, with sizes declared per rule.

After: the product's own faces, self-hosted. **Fraunces** carries page titles
and the few identity marks; **DM Sans** carries everything read as data.
References keep the platform monospace stack, because the repository's
JetBrains Mono subset holds only digits, capitals, space and a hyphen — a
provider reference set in it would render half from the subset and half from
the system. Both faces are the existing `tools/web/build_fonts.py` subsets,
mirrored into the app's static directory by that same script; they are not
borrowed from Caddy's `/assets` route, which does not exist under `runserver`
or in the review dumps. Both are preloaded, and hashed static collection
rewrites their `url()` references correctly.

Size, leading and tracking are now declared once as roles — page title, section
title, card title, lead value, body, table cell, metadata, micro label, eyebrow
— rather than re-tuned per rule. Timestamps became their own cell kind: one
line, tabular figures, so a column of times lines up instead of wrapping to
`04 Sep 2026,` / `12:22`.

### Tables, cards, forms, buttons, status, navigation

Table headers sit on a stronger ground with more contrast; row height, cell
padding and secondary-line leading were retuned. Money stays right-aligned
under agreeing headers; references stay monospace; horizontal scrolling is
retained and no column was hidden.

Cards keep their restrained borders and single elevation step. The System
page's five cards no longer leave one alone on the last row — Finance queues
spans both columns — and the job/email counters became a fixed three-column
grid so six counters read as two rows of three rather than five and a widow.

Form controls are now sized to what they hold: a percentage is 11rem, not the
full 1300px card width. Labels gained contrast and weight, help text gained a
measure and leading, and the bulk-action confirmation renders as a proper
checkbox row rather than a bare label followed by an orphaned box.

Buttons have four levels — primary, quiet, confirming, destructive — and no
screen has two primaries. Background jobs' **Actionable failures** and
**Resolved history** are two view switches, so both are quiet and the current
one is marked with `aria-current`; **Retry now** leads its detail page and
**Resolve or dismiss** follows it. The primary button ground became a token per
theme, because the shell colour used for it was darker than the card in dark
mode and the button disappeared into it.

Status treatment is unchanged in meaning: every state is still a word plus a
mark, never colour alone. Navigation structure, sections and ordering are
untouched; only its type, the signed-in strip (no longer uppercase 300-weight
11px) and the overflow scrollbar tint changed. The sign-in screen, previously
the one stock-Django surface, became a proper card with console fields and one
full-width primary action.

### Themes, responsiveness, verification

Both themes were reviewed on every major screen. Contrast was measured
programmatically over the rendered pages: 2,107 text nodes across 20 screens in
light and 1,309 across 12 in dark, with no WCAG AA failure. Dark mode remains a
warm ShipTrip interpretation rather than pure black. Desktop, 1024px and 860px
were checked: cards stack, tables scroll inside their own card with the chevron
still pinned, and the console remains desktop-first.

`tools/preview/dump_console_pages.py` rendered all **41** screens; the row-link
distribution in the dump matches the intended list exactly.

### Airport search

Rule before: direct match, then explicitly served airports, then up to three
proximity airports within 100 km in the same country, labelled `Near {place}`.

Rule after: direct match, then explicitly served airports, then **at most one**
nearest airport within 100 km in the same country, and only for matched
localities with no served association. The cap (`NEARBY_AIRPORT_FALLBACK_LIMIT`)
applies to the whole response, not per seed, so a prefix matching four unmapped
towns still yields one airport. Same-country filtering and the 100 km cutoff are
unchanged; the query stays bounded to active selectable airports in the matched
countries, with no new index and no migration.

The label no longer borrows the wording of a commercial relationship. A served
airport still reads `Serves Alger`; a proximity result reads
`Nearby airport · 14 km` (`Aéroport à proximité · 14 km`, `مطار قريب · 14 كم`),
rounded to whole kilometres with a floor of 1. `locationAirportNearPlace` is
retained as the fallback when the server sends no distance.

Fixing the cap surfaced a latent crash in the F2 sort key: candidates were
sorted as `(distance, name, airport_id, Place)`, and two towns equidistant from
one airport made Python compare two model instances and raise. The key now ends
in the seed's id.

Proximity remains search discovery only. `resolve_matching_locality`,
`matching_locality`, `available_for_matching` and all marketplace compatibility
are untouched, and a test asserts that a nearby airport does not become
equivalent to the town it was shown beside.

### Verification

Focused suites on Python 3.12: admin panel, core and locations **232 passed**;
the new `test_phase8fg2_console_rows.py` **12 passed**; geography **57 passed**.
Flutter shared-picker and canonical-location contract **44 passed**, including
three new proximity-label tests and the updated Arabic RTL one. Ruff clean,
`flutter analyze --fatal-infos` clean, Django system check clean, and hashed
`collectstatic` succeeds with the font URLs rewritten and gzip variants written.

G1 behaviour is preserved: actionable versus retrying/deferred/resolved
counters, safe Retry, Resolve, Dismiss, the history filters, bulk limits, audit,
pruning behaviour and unapplied-payment recovery rules are unchanged and
covered by tests. No payment semantics changed, email remains disabled, and no
APK/AAB was built.

## Phase 8F-G3 — provider reconciliation queue review (2026-09-07)

Operations-only review on `v1.0.0-rc.12+94aad9b`; no application code,
migration, release, CI run or deployment was needed. Authenticated production
admin reads and Railway configuration/logs supplied the evidence.

| Attempt / job | Evidence and classification | Audited action |
|---|---|---|
| 2 / 7 | Historical TEST Chargily authentication rejection, order 1, EUR 4.38. No session/payment reference, success timestamp or associated webhook. Stripe attempt 9 subsequently paid this order; refund 1 returned the full EUR 4.38 and the order is cancelled. Superseded. | Superseded; retained 25/32 attempts. |
| 3 / 10 | Same historical rejection and order as attempt 2; same later Stripe payment and full refund. Superseded. | Superseded; retained 25/32 attempts. |
| 4 / 18 | Historical TEST Chargily authentication rejection, order 2, EUR 3.00, explicitly synthetic phase8fc `.invalid` account. No session/payment reference, success timestamp or associated webhook. Later Stripe attempt 5 expired; order remains pending with zero paid/refunded. Permanently unrecoverable synthetic QA attempt. | Dismissed; retained 23/32 attempts. |

All three retain the provider's `Unauthenticated` rejection. Together with
their dates and the recorded 8F-C investigation, this identifies the old test
credential/live endpoint mismatch, not an expired checkout or provider 404.
The retained rejection supports checkout creation being refused; no independent
provider dashboard enumeration was performed and no provider object was fetched
without an identifier. None of these three attempts has capture evidence. All
nine retained provider-event records were checked for attempt associations.

Before G1 the missing-session path raised generic `JobFailed` and consumed
bounded retries. Current code raises `PermanentJobError` and stops immediately.
Live records were already terminal with no next attempt; a G2-release log
confirms job 18 terminated at 23 attempts with `provider_session_unknown`.
The earlier counts were historical retries, not a remaining recurrence bug.
No retry, attempt reset or provider recovery call was performed.

At 17:20 UTC the existing confirmed admin resolution endpoint archived jobs
7, 10 and 18 under the authenticated operator, recording three
`scheduled_job.resolved` audit entries with individual reasons. Read-back
verified the original error category, last attempt and attempt count remained
unchanged, and all three rows remain searchable in resolved history. Background
jobs needing attention changed **3 to 0**; resolved history **28 to 31**.
Payments needing finance review and refunds needing action remain **0**.
All **11 PaymentAttempts**, **9 provider events**, the existing refund and
payout remain present; financial and audit history was not deleted.

Payout **1**, Deal **1**, traveler **2** (QA account `t@t.com`), is a
**EUR 60.00 manual-settlement TEST QA obligation**. Delivery was confirmed
2026-09-05 at 15:23 UTC; the full 48-hour protection window ended 2026-09-07
at 15:23 UTC. The Deal is completed with no dispute and its balance paid by
Stripe TEST attempt 11. The payout remains **eligible**, unpaid, without a
provider payout ID or transfer reference. The existing payout admin action
only records a transfer that actually happened; there is no appropriate G1
job-dismissal action for this eligible financial obligation. It was left
unchanged. Overview therefore retains **1** payout action item, identified
here as QA state. No payout, payment, charge retry or refund was initiated.

Local and origin G1 branch tips both equalled
`8eb1fa1ed3c0facafc004ec7831f4f657545eec6`; ancestry checks against their
respective main branches passed. Both G1 branches were deleted. Local and
origin now contain only `main`, at
`94aad9be50960f47cc73b47033a704effc4101b8`; unrelated upstream branches were
untouched.

Production health/readiness returned HTTP 200 (`ok` / `ready`) with database,
migrations and rate-limit cache healthy. Stripe and Chargily remain TEST,
Chargily uses its test API endpoint, and `EMAIL_ENABLED=false` agrees with
the admin's disabled-email status. No G3 blocker or major finance finding
remains. Existing operational warnings remain: routing provider unavailable
with fallback, and the KYC limiter's single-replica local-mode warning. The
eligible QA payout remains a known minor source of Overview noise.

## Phase 8F-H0 — payout architecture and Finance control plane (2026-09-07)

Architecture only. The durable decision record is
[`PHASE8F_H0_PAYOUT_FINANCE_ARCHITECTURE.md`](PHASE8F_H0_PAYOUT_FINANCE_ARCHITECTURE.md).
It covers all 36 requested areas, grounded in current Django/Flutter finance,
ledger, lifecycle, storage, role and notification code, official Stripe/Chargily
documentation, and read-only Railway/provider API observations.

The selected EUR design is Stripe Connect with v1 controller properties,
Stripe-hosted onboarding/Express Dashboard, separate platform transfers and
application-initiated standard bank payouts. Payout routing and DZD business FX
freeze at funding. DZD settlement requires a versioned reviewed CCP/RIP profile,
private evidence, a single operator instruction and receipt-backed confirmation.
Existing Payout, ScheduledJob, provider-event and ledger foundations are extended;
incomplete setup remains an owed, blocked obligation rather than a lost payout.

The report specifies source reservations, unknown-result recovery, late bank
returns, dispute/refund races, current-liability versus period-flow metrics,
earned/deferred revenue, precise permissions, dormant email events, migration
backfill rules, API/env/webhook checklists, and H1–H8 implementation gates.

Read-only inspection confirmed France Stripe TEST, no connected accounts,
checkout-only TEST webhook, latest checkout Adaptive Pricing disabled, and
platform charge/payout capability flags false. Chargily TEST authentication and
balance retrieval succeeded. EUR-only payouts funded through Chargily remain a
specific external capability gate: EU platform top-ups are documented as private
preview, so the architecture does not assume production support or borrow other
travelers' money. Algeria is not assumed eligible for self-serve EUR Connect.

No implementation, migration, provider mutation, configuration change or
deployment was performed. `EMAIL_ENABLED=false` remains unchanged. Existing G3
history and QA payout were preserved. The report also records an intermediate
TEST-secret output handling incident and a separate operator rotation follow-up;
no secret is included in repository documentation.

## Phase 8F-H1 — dormant payout foundations (2026-09-08)

Implemented the H0 payout schema, immutable destination versions and funding
snapshots, integer EUR/DZD FX projections, source-allocation primitives,
amount/instruction revisions, local attempts/provider-operation intents,
independent holds, provider-dispute/event contracts, encrypted DZD profiles,
scoped KYC legal-name attestation and fresh AND capability checks. The existing
Payout and TravelerPayoutMethod remain authoritative. All six new feature flags
default false; no external payout execution or Connect integration is enabled.

Developer contracts, migration details and H2 prerequisites are in
[`PHASE8F_H1_PAYOUT_FOUNDATIONS.md`](PHASE8F_H1_PAYOUT_FOUNDATIONS.md).
Existing uncommitted G3/H0 documentation was preserved from starting main
`94aad9be50960f47cc73b47033a704effc4101b8`.

Local validation:

- Full PostgreSQL backend run: **1,365 passed, 34 skipped**; skips are explicitly
  retired legacy Trip/DZD matching contracts. This run preceded final review edits.
- After final domain edits, finance/disputes/Boost/admin/KYC PostgreSQL suite:
  **603 passed, zero skipped**, including H1, finance concurrency/lock order and
  populated reverse/reapply migration tests.
- Ruff clean; Django checks clean; `makemigrations --check` reports no changes.
- Fresh disposable PostgreSQL forward migration and capability-seed matrix
  verified; schema exported with pg_dump 16.13. No existing schema object removed.
  sqlc query directories remain empty, so generation is explicitly skipped.
- Integer conversion includes **€60 × 260 = 15,600 DZD**, one-cent/fractional
  ceilings, large integers, bool/float refusal, immutable FX and missing-FX debt.

Review fixes preserve readiness across preference toggles, retain amount-revision
ledger/actor references and protection timing, cancel stale prepared intents,
protect raw SQL snapshot/request/account identity, and quarantine unpaid legacy
instructions without changing paid history. Unknown legacy FX/identity/evidence
is not fabricated. The legacy inventory command is read-only.

No Stripe/Chargily operation, Connect object, email, deployment, APK/AAB,
provider/Railway mutation or storage provisioning occurred. Read-only Railway
inspection showed no repository source on the application service, so the
authorized GitHub integration does not trigger deployment. H2 requires separate
authorization, exposed Stripe TEST-key rotation before external testing, TEST
platform/country/bank verification, pinned v1 API/controller contracts and
appropriate TEST webhook setup. H3/H4 money execution remains outside H1.

GitHub CI and final branch integration are reported in the delivery record;
production remains the existing rc.12 release until a separately authorized deploy.

## Phase 8F-H2 — Stripe Connect TEST onboarding and readiness (2026-09-08)

Implemented the H0-selected Stripe Connect onboarding and readiness layer on top
of H1's dormant domain. Starting local main and origin/main were
`2a6aff4fd3c2514023cc324056c5818dd092decd`.

A Traveler can now enable EUR, declare an eligible account country, have the
server create or safely reuse one connected account, open Stripe-hosted
onboarding, return, and see an authoritative readiness state that refreshes from
connected-account webhooks. **No Transfer, bank Payout, reversal or cancellation
exists anywhere in this phase**, and a test asserts the Connect adapter's own
source contains no such path.

What landed:

- `apps/finance/providers/stripe_connect.py` — a separate, thin Connect adapter
  pinning its own `Stripe-Version` (`2026-03-25.dahlia`), asserting the platform
  account before any mutation, capturing Stripe request ids, and projecting an
  Account into safe codes and booleans only. The Checkout adapter and its API
  version are untouched.
- `apps/finance/payout_accounts.py` — the single readiness authority plus
  idempotent account provisioning, ambiguous-create recovery, hosted-link
  issuance, the signed return state and the safe mobile projection.
- `apps/finance/payout_account_api.py` — owner-scoped onboarding, refresh and
  Express Dashboard endpoints, and the two server-owned hosted return routes.
- `apps/finance/connect_webhooks.py` — a dedicated
  `POST /api/payments/webhooks/stripe-connect` with its own signing secret, its
  own scope and an explicit five-event allowlist. Readiness always comes from a
  fresh account retrieve, never from the payload.
- `config/settings/connect.py` — boot-time configuration validation, called from
  the production profile. With the flags off it asserts only the FR/DE/ES country
  ceiling and that the two payout-execution flags are false, so existing
  production boots unchanged and needs no new secret.
- One read-only Finance console page, **Finance → Payout accounts**, gated on
  `view_finance_summary`. No bank data, because none is stored.
- `backend/railway/start.py` now strips the Stripe and Chargily secrets, and the
  new Connect webhook secret, from the Go and gateway child environments.

Developer contract, provider-documentation verification, the deliberate H0
deviation on method-version immutability, and the exact owner actions external
TEST needs are in
[`PHASE8F_H2_STRIPE_CONNECT_ONBOARDING.md`](PHASE8F_H2_STRIPE_CONNECT_ONBOARDING.md).

Verified against current Stripe documentation on 8 September 2026: H0's
controller properties, hosted onboarding, Express login links, transfers-only
capability, connected-account webhook scope, the five event names and the pinned
`2026-03-25.dahlia` version are all current and compatible. Two notes recorded
rather than silently absorbed: Stripe's manual-payout guide now leads with the
Balance Settings API while explicitly permitting continued use of Accounts v1
`settings.payouts`, which is what H0 chose and H2 implements; and Dahlia's one
Connect breaking change adds risk requirements to the Capability object, which
H2 does not read.

Local validation:

- Full PostgreSQL backend run: **1,560 passed, 34 skipped** (skips are the
  explicitly retired legacy Trip/DZD matching contracts).
- H2 suites: **185 passed** across adapter, account/readiness/onboarding,
  webhook and deployment tiers; finance plus admin on SQLite **670 passed,
  42 skipped**.
- Ruff clean; Django system checks clean; `makemigrations --check` reports no
  changes.
- Migration `finance/0019_phase8fh2_connect_projections` is purely additive
  (six safe projection columns on `StripePayoutAccount`, two provenance columns
  and one index on `PaymentProviderEvent`). Forward, reverse and reapply
  rehearsed on a disposable PostgreSQL database. No H1 migration was rewritten
  and no schema object removed. `backend/contracts/sql/schema.sql` regenerated;
  the diff is exactly those nine additions.

Feature flags remain `STRIPE_CONNECT_ENABLED=false`,
`STRIPE_CONNECT_PAYOUTS_ENABLED=false`,
`STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED=false`,
`PAYOUT_PROFILES_ENABLED=false`. `STRIPE_CONNECT_ALLOWED_COUNTRIES` ships empty
and **no country is claimed as validated** — FR is the first to prove.

No Stripe or Chargily operation, Connect object, connected account, Account Link,
email, deployment, APK/AAB, provider or Railway mutation occurred. The exposed
Stripe TEST secret key recorded in H0 has **not** been rotated: that needs Stripe
Dashboard authentication and is an owner action, listed with exact steps in the
H2 document. External TEST onboarding, the connected-accounts webhook
destination and the TEST Railway variables all wait on it. Production remains the
existing rc.12 release until a separately authorized deploy.

## Phase 8F-H2.6 — Traveler onboarding cleanup and business-profile prefill (2026-09-08)

Full write-up: `docs/PHASE8F_H26_CONNECT_BUSINESS_PROFILE.md`.

Stripe-hosted onboarding asked Traveler 14 for a **business website**. A ShipTrip
Traveler is an individual carrying parcels for other people's deliveries; they
have no website and no business, so the question had no truthful answer. It was
not a ShipTrip screen — it was `business_profile.url`, a real Stripe requirement
that ShipTrip had left for the Traveler to answer.

Verified against the TEST platform rather than inferred. A probe connected
account created with the adapter's exact parameters (FR, EUR,
`business_type=individual`, `transfers` requested, `card_payments` unrequested,
Express, `requirement_collection=stripe`) reproduced Traveler 14's recorded
pre-onboarding requirement list exactly, including `business_profile.url`.
`business_profile.mcc` was **not** required — that belongs to `card_payments`,
which ShipTrip never requests.

Stripe's documented remedy is to prefill `business_profile.product_description`
when the account holder has no URL. Proven on the probe: setting the description
alone removed `business_profile.url` from `currently_due`, `past_due` and
`eventually_due`, and a second probe created *with* the description never had the
requirement at all. No URL was sent in either case.

One further provider fact shaped the change: for a `requirement_collection=stripe`
account, once the first Account Link exists, business-profile writes return 200
and are silently discarded, and the field vanishes from the retrieved Account.
Prefill is therefore a creation-time decision or it is nothing — which is also
why Traveler 14's existing account cannot be backfilled and was left untouched.

Two files changed, 88 added lines, no migration, no new endpoint, no new setting:

- `providers/stripe_connect.py` — `create_account` accepts `product_description`
  and sends `business_profile[product_description]`. There is no `url` parameter
  anywhere in the module, and a test asserts the string `business_profile[url]`
  does not appear in its source. Non-text or oversized input is refused, never
  truncated. No MCC is sent.
- `payout_accounts.py` — `TRAVELER_PRODUCT_DESCRIPTION` is a finance-domain
  constant passed on the single `create_account` call site, which is also the
  idempotent replay path. It is part of the creation fingerprint, so amending the
  sentence is correctly treated as a different request rather than a replay.

The sentence: *"Independent traveler providing parcel transportation services
through the ShipTrip marketplace and receiving compensation after completed
deliveries."* Every clause is something ShipTrip can assert from its own records.
It never calls the Traveler a retailer, merchant, logistics company, card-payment
business or an owner of ShipTrip.

Unchanged: `business_type=individual`, `transfers` requested, `card_payments`
unrequested, controller hash, FR-only allowlist, EUR default, manual payout
schedule, and `evaluate_readiness` byte-for-byte. Prefilling a business profile
is not evidence that money can move. No business-profile value is persisted,
projected, logged or audited; `ConnectedAccountSnapshot` still carries none.

ShipTrip copy was audited and already correct — no "create your business",
"register your company", "set up your store" or "start accepting payments"
language exists in the API, hosted-return page or mobile strings. No copy change
was needed and none was made. Mobile still has no Stripe onboarding entry point,
which remains the separately tracked H2.5 product gap.

Verified on the deployed release `v1.0.0-rc.15+e00c6b7`, deployment
`21b0fbb0-6bb9-43f7-88b0-c929d5d1516b` SUCCESS, `/healthz` and `/readyz` 200,
migrations `ok`. A fresh synthetic FR Traveler (user `37`) was created through the
real ShipTrip API, not by hand in the Stripe Dashboard. Its connected account's
requirements contain no `business_profile.url` in `currently_due`,
`eventually_due` or `past_due`; everything else matches Traveler 14's recorded
list exactly.

The hosted TEST flow was opened and inspected rather than inferred. Its Business
details step now contains exactly one field — Product description — pre-filled
with ShipTrip's sentence, and no website field anywhere. Stripe's own test phone
and test code affordances were used; no CAPTCHA was solved or bypassed, no
identity or bank data was entered, and onboarding was left incomplete, so no
readiness is claimed for the fresh account beyond `setup_required` /
`transfers_inactive`.

One correction to the original write-up: the Traveler *does* see the description.
Stripe calls `product_description` "internal-only", which means never shown to
end customers, but hosted onboarding renders it as an editable pre-filled answer
the account holder confirms. The code comment and phase document were corrected.

Regression on the deployed release: Traveler 14 unchanged and still `ready`; the
fresh account is `individual`, transfers-only with `card_payments` absent,
expected controller, FR/EUR, manual schedule, and correctly **not** ready; both
natural connected events arrived verified, scoped and applied, and a signed
duplicate replay returned `200 duplicate` twice with no new rows;
`business_profile.url` and `product_description` in the request body are refused
`400 "Unexpected payout profile fields."`; DZ returns `400
payout_country_unsupported` with the DZD manual alternative; unauthenticated
onboarding returns `401`. EUR 3 TEST Checkout remains paid exactly once with two
balanced ledger entries. No Transfer, connected-account Payout, reversal,
cancellation, Chargily money operation or LIVE mutation; the EUR 60 QA payout
remains `blocked` and unpaid; email disabled.

Two TEST QA probe accounts (`acct_1UDWlx3VljT9k3Z7`, `acct_1UDWmc441t5Pa3jV`) were
created directly against the Stripe TEST API to establish the requirement
contract before any code was written. They are labelled
`shiptrip_qa=h26_contract_probe_retained_test_qa` and retained. Belonging to no
ShipTrip Traveler, their natural events were stored as `ignored /
unknown_connected_account` — live evidence that an unbound account cannot affect
local state.

## Phase 8F-H3 — automatic EUR payout execution and recovery (2026-09-09)

Implementation complete and locally verified. Full developer notes:
[H3 EUR payout execution](PHASE8F_H3_EUR_PAYOUT_EXECUTION.md). Starting `main`
was `b3a71307da9644f3d0a6205b7a6e8682b3385175`, release `v1.0.0-rc.16+b3a7130`.

H3 builds the rail that actually pays a Traveler in EUR, automatically. There is
no admin "Pay" button on it: a payout goes out because delivery was confirmed,
the 48-hour protection window closed, every hold was clear and a worker did the
arithmetic — or it does not, and the reason is a machine code an operator reads.

Stripe's current documentation was re-verified before any execution code was
written. Every H0 selection stands: `source_transaction` takes a **charge** id
and not a PaymentIntent; a transfer against an unsettled charge succeeds but its
funds only become available in the destination when the source charge settles;
connected balances are read with `Stripe-Account`; payout statuses are `pending`,
`in_transit`, `paid`, `failed`, `canceled`, and a payout that shows `paid` can
later become `failed` on a genuine bank return; a payout can be cancelled only
while `pending`; idempotency keys are retained for *at least* 24 hours; the
FR/EUR minimum payout is 1 EUR. Every subscribed event name exists verbatim,
including `payout.canceled` with one `l`.

Execution is three transactions, and the seam between the second and third is the
design. **Reserve** writes immutable funding allocations, an attempt and one
provider operation per source slice, all `prepared`, under the Deal lifecycle
aggregate — fully revocable. **Commit** is a short guarded transition to
`dispatch_committed` immediately before the first byte leaves; after it the
amount is treated as externally exposed even though no request has been made,
because a crash there is indistinguishable from a lost answer. **Send** happens
with no lock held, and a timeout becomes `unknown`, never "failed, safe to resend
with a new key".

Two external operations, not one. A platform Transfer moves ShipTrip's EUR into
the Traveler's connected account and discharges nothing; a connected-account bank
Payout moves that balance to their bank. The traveler payable goes down only when
Stripe reports `paid`. A failed bank payout is retried as a bank payout — the
Transfer is never created again, because its money is already at the connected
account. New ledger accounts `connect_funds` and `payout_in_transit` hold those
two intermediate positions, and every posting carries the payout and the Deal so
each Deal's sub-ledger still sums to zero.

An unknown result has three routes and no fourth: replay the byte-identical
request under the same key inside 23 hours; past that, one bounded search by the
payout's own opaque transfer group or by the operation reference in the connected
account; otherwise block for Finance with the reservation intact. A fresh POST is
never issued because a retry window expired.

Money rules that are enforced rather than documented. The Transfer amount, the
bank payout amount and the canonical obligation are the same number — no Stripe
fee, Connect cost or bank charge is deducted anywhere. `request_refund` subtracts
live payout reservations from a capture's spendable amount under the same lock the
dispatch path takes, so a refund and a payout racing for the same cents produce
one winner and one explicit refusal. `settlement.read_deal_money` now counts
externally committed exposure and not only `paid`, because a Transfer Stripe has
accepted has left the platform balance even though nobody has been paid. An award
below Stripe's 1 EUR minimum is `blocked/payout_below_minimum`, checked *before*
the Transfer so the money is not stranded one step further from the Traveler;
never rounded up, never forfeited, never marked paid. A failed bank payout does
not retry itself either: the failure sets a block reason that stops both the
worker and the sweeper, and only an operator's audited retry clears it, because
a closed account or a wrong holder name is not something another attempt fixes. Same-account accumulation is
modelled in the schema and deliberately deferred rather than faked.

Webhooks add `payout.*` and `balance.available` on the connected endpoint and
`transfer.created`, `transfer.reversed`, `balance.available`, `refund.*` and
`charge.dispute.*` on the platform endpoint. No event is trusted on arrival:
every handler re-reads the authoritative object in the correct account scope, and
the write is guarded on an observation timestamp so a slow old `GET` cannot
regress a newer one. A refund ShipTrip did not raise opens a hold and creates no
second refund. A provider dispute records a `ProviderDispute` and holds the Deal;
a **won** close clears that dispute's own hold and nothing else. A bank payout on
a tracked account that ShipTrip did not create quarantines the account.

Races were proven against real PostgreSQL with real threads, asserting external
effects from the provider's own call log rather than local row counts: two
workers produce exactly one Transfer and exactly one bank payout; refund versus
dispatch never over-commits a capture; a dispute before dispatch sends nothing
and a dispute after commitment freezes the next stage while recording the
committed exposure instead of denying it; a hold arriving between the two stages
stops the bank payout; a worker killed after the commitment recovers the same
operation once its lease expires, still one Transfer; two simultaneous bank
retries produce one new disbursement. Database guards refuse a second committed
attempt, an over-allocated disbursement, an edited funding release, a repointed
operation link and a swapped provider payout id.

Two defects were found and fixed before merge. A lock-order inversion between
the webhook path and the HTTP-response path took the disbursement and its payouts
in opposite orders — a deadlock waiting for traffic — and the observation path now
takes the Deal lifecycle and Payout locks first, in the canonical order; the H3
execution modules were also added to the `test_phase8df_lock_order` AST gate. And
PostgreSQL found one SQLite had accepted silently: the
payout row lock was `select_related`-ing its nullable destination version, so
PostgreSQL refused `FOR NO KEY UPDATE` on the nullable side of an outer join.
Fixed by naming the lock target explicitly, which is also more honest — only the
Payout row needs locking.

The Finance payout detail page gains a Stripe panel (canonical obligation, masked
account, readiness, committed exposure, source allocations and their charge
references, external operations, bank payouts, holds, full timeline) and three
state-safe recovery actions: re-read Stripe state, retry the bank payout only,
and hold for Finance review. There is no Mark paid, no reset, no force, and no
amount or destination edit.

`STRIPE_CONNECT_PAYOUTS_ENABLED` is no longer refused at boot, but is still
refused without `STRIPE_CONNECT_ENABLED` and still refused in `live` mode — live
payout execution is a separate later gate. H0 requires it *and* the versioned
`payments.payout.auto_stripe_enabled` business authorisation; either one off and
nothing dispatches. `STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED`,
`PAYOUT_DZD_EXECUTION_ENABLED`, `FINANCE_DASHBOARD_ENABLED` and `EMAIL_ENABLED`
are unchanged and false.

Migrations `finance/0020_phase8fh3_execution` (additive models, columns, ledger
accounts and job kinds) and `finance/0021_phase8fh3_guards` (write-boundary
triggers) rewrite no data and make no provider call.

### H3 TEST verification (2026-09-09)

Deployed `v1.0.0-rc.17+1d86cb3`, deployment `2eb9b372-d756-477a-bc6b-5099a18d5044`
SUCCESS, `/healthz` and `/readyz` 200, migrations `ok`. Merged as a fast-forward
of the CI-green SHA; all six required jobs passed including schema drift.

Webhook events were added after the deploy, never before: the connected
destination now carries 11 events and the platform destination 16, both on
`2026-03-25.dahlia`, all five original payment events retained, no wildcard.
Both authorisations were enabled — the deployment flag and business settings v9.

Three controlled Deals were built for synthetic Traveler 14 through the real
services and paid with real Stripe TEST Checkout. The historical EUR 60 QA
payout `1` was not reused and remains `blocked / legacy_instruction_required`,
unpaid, with no provider reference.

The gate was proven before it was passed: with both switches on, a ready
account and the money captured, the payout still refused with
`payout_not_eligible` and zero external operations. Only then was the stored
protection deadline moved into the past — a database fixture, no endpoint added.

Two payouts completed end to end, driven entirely by the deployed worker with no
admin action. Payout 2: charge `ch_3UDl9N…` → transfer `tr_3UDl9N…` → bank
payout `po_1UDlHl…`. Payout 3: `ch_3UDlGS…` → `tr_3UDlGS…` → `po_1UDlOG…`.
Stripe's own payout object reports `status: paid`, EUR 6000, `method: standard`,
`automatic: false`, `livemode: false`, with metadata carrying only ShipTrip's
opaque references.

The checkout rail had stored only the PaymentIntent — `provider_charge_id` was
empty — so the charge resolution H3 exists for was genuinely exercised. After
each transfer the ledger read `connect_funds 6000` with `traveler_payable −6000`:
money out of the platform, Traveler still owed in full. The payable reached zero
only on Stripe's `paid`. Payout 2's transfer was made against an unsettled
charge, so the bank stage deferred on `connected_balance_pending` with its retry
budget untouched rather than paying a bank from unsettled money.

Eight `payout.*` events arrived and every one converged on `bank_payout_paid`
with one ledger effect each and zero failed events; `transfer.created` and
`balance.available` were ingested on both scopes. Exactly one Transfer exists
per payout, counted on Stripe's own objects. Each Deal's ledger nets zero and
the Traveler received the full EUR 60.00 with no provider cost deducted. Nine
durable payout notifications were enqueued, all pending, none dispatched, none
containing a provider identifier. The Finance console renders the Stripe panel,
references, masked account and timeline for Finance and returns 403 for Support,
with no "Mark payout paid" control.

A live bank-payout failure could not be produced. Adding Stripe's FR
`account_closed` test IBAN was refused `403 oauth_not_supported` using the
platform's own credential, because a platform may not manage the external
account of a Stripe-collected controller account — the architecture working as
H0 and H2 specified. The failure and recovery paths are therefore proven by
provider-adapter fault injection against real PostgreSQL, and that distinction
is stated rather than blurred.

Payout 4 ended the run `processing` with its transfer accepted and its bank
payout waiting on connected-account availability — the deferral behaving
correctly, carried by the sweeper. Non-Stripe funding, DZD execution, the
Finance dashboard and email all remain false; Chargily remains TEST; no LIVE
money operation occurred.

### H3.1 security recovery (2026-09-09)

Deployed `v1.0.0-rc.18+a6ce45b`, deployment `78cbb827-f2c6-4de6-9702-36e86155faa4`
SUCCESS, `/healthz` and `/readyz` 200, 124 migrations with none pending. CI green
on the deployed SHA across all six required jobs.

One repository change was needed, and it was found by trying to verify rather than
by reading. Stripe echoes `client_reference_id` back verbatim and anything able to
open a Checkout Session on the account chooses it; `_match_attempt` handed that
free text straight to a `UUIDField` lookup. A non-UUID value raised
`ValidationError` out of the webhook view, which answered 500 and asked Stripe to
redeliver the same event forever — an H3.1 credential probe had left exactly such
an event redelivering into a 500 since 17:22 UTC. The reference is now read as a
UUID or as nothing. A regression test at the endpoint level fails without the
guard and passes with it; the finance suite is green at 767 passed.

Rotated and independently verified this pass: the Stripe **Connect** webhook
signing secret (rolled with immediate expiry, endpoint `we_1UDSGx…` keeping its
id, URL, `2026-03-25.dahlia`, connected-accounts scope and all 11 events), the
**PostgreSQL** role password, and the **Firebase Admin** private key
(`f75c68b1…` → `e576510343…` on the same service account).

The webhook proofs are deliveries, not inspections. The platform endpoint took a
genuine redelivery: Stripe's `pending_webhooks` went 1 → 0, the event stored
`signature_verified=True`, and a second redelivery left exactly one row with only
the attempt counter moving. The Connect endpoint took a brand-new connected-account
event raised by writing and then removing one benign metadata key — no money
touched — which arrived `sig_verified=True`, `mode=test`, scoped to
`acct_1UDSCo…`, and applied as `readiness_refreshed`; its redelivery was a no-op.
Zero failed or retryable connect events.

The database was rotated by changing the role password itself, not only the
variable: `PGPASSWORD` and `POSTGRES_PASSWORD` are the two literals on the
Postgres service and both `DATABASE_URL`s followed them as references, so the
reference graph was preserved rather than flattened. `/readyz` reports
`database: ok` and a deliberately wrong password is refused with
`password authentication failed`, so password auth is genuinely enforced.

Storage was verified, not re-rotated. Each credential wrote, read and deleted its
own synthetic object and was refused 403 on the other bucket, in both directions.
No probe residue remained. Payout crypto is `k2` only — `k1` is absent from the
deployed keyring, the fingerprint key is distinct from every data key, AAD binding
is enforced, and normalisation still collapses spacing and Arabic-Indic digits to
one fingerprint. Zero encrypted rows exist, so "existing data still readable" is
true only vacuously and is recorded that way.

One Gitleaks scan reproduced the same 10 candidates: all `generic-api-key`
heuristics — synthetic test literals, CI placeholders against `.invalid` hosts, a
bucket *variable name* in a retired `render.yaml`, and UUIDs inside committed
Claude session transcripts. No provider rule fired. Decisively, every currently
active secret was searched for across all 2,266 blobs in full history and the
working tree: zero occurrences.

Financial state is unchanged by the recovery. Payout 1 stays
`blocked / legacy_instruction_required` and unpaid; payouts 2 and 3 remain `paid`;
payout 4 remains `processing`, its transfer accepted and its bank stage still
deferring on `connected_balance_pending` with its retry budget untouched at 0/32 —
Stripe reports the connected balance as 0 available and 6000 pending, which is
exactly the condition the deferral names. Stripe's own objects hold three
Transfers and two bank Payouts with no duplicates, and the only refund predates
this work by four days. The ledger nets to zero across 21 transactions.

Two items could not be completed and are not reported as if they were. The
Chargily TEST secret is still the compromised one: regeneration requires the
account password in a confirmation dialog. The old Firebase key `f75c68b1…` is
still active: revoking it needs a Google Cloud Terms-of-Service acceptance that
belongs to the account owner. Both need the owner, and H4 should not begin until
they are done.


## Phase 8F-H4 — DZD manual payout core (2026-09-09)

Implementation and PostgreSQL verification completed on
`codex/phase8fh4-dzd-manual`, starting at `98e72a926d41c3766782a3870c173fd19d0cee19`.
The H0/H1-compatible encrypted CCP/RIP profile, private cheque/receipt evidence,
Finance review/reveal, claimed manual instruction and evidence-backed settlement
are implemented. Detailed contracts and limits are in
[H4 manual DZD payout](PHASE8F_H4_DZD_MANUAL_PAYOUT.md).

The synthetic EUR 60 / rate 260 case settles exactly 15,600 DZD with a balanced
ledger. The consolidated focused run passed 75 tests on PostgreSQL, including four
manual races; a separate 9-test run covered targeted H3 EUR regressions and
manual races. Schema drift, migration-state checks and lint passed.

Railway refused a new payout bucket because of its quota. The owner explicitly
authorized sharing/renaming an existing bucket. The KYC bucket label is now
`shiptrip-private-evidence`; its physical name, endpoint, credentials and existing
objects are unchanged. Explicit payout storage variables use that private bucket
with separate account-document and transfer-receipt prefixes and H1 encryption.
Execution remains off outside isolated tests. The complete local finance release
suite passed **793 tests** (270 warnings, 644.41 seconds). GitHub Actions run
34402704364 could not start jobs because of the account billing/monthly limit;
the owner explicitly authorized local verification and a direct main update.
Cloud CI is unavailable, not passed. Implementation commit: `dc0f872ef283f0c805692c7e1ed6cd9a08e2b360`.
Deployment and controlled deployed verification follow this release gate; their
final identifiers/results are recorded in the H4 release report.


## Phase 8F-H4.1 — DZD payout Finance/Admin UX (2026-09-10)

Presentation-only pass over the H4 manual DZD rail, starting at
`6d8b8146fbf0913cd0d93b9d4cb1a7c6bce0b7d2`. No financial logic, model, migration,
permission or provider path changed. Contracts and the full list of decisions are
in [H4.1 DZD payout Finance/Admin UX](PHASE8F_H41_DZD_PAYOUT_FINANCE_UX.md).

A new read-only presenter in `admin_panel` now owns how this rail reads, so the H4
API projection is no longer shared with the console. The detail screen leads with
the exact DZD figure to send beside the canonical EUR obligation and the frozen
rate, masks the destination until an explicit audited reveal with per-field copy,
keeps the Traveler's crossed cheque and Finance's transfer receipt as separate
documents under their approved FR/AR/EN wording, serves either through a new
payout-scoped audited evidence route, states the operator's five steps in order,
distinguishes Processing / Transfer sent / Paid, and names every blocker before the
action it would refuse. The payouts queue gained the payout reference, the rail, the
DZD settlement figure and a "Waiting on" column. There is still no "Mark paid" on
this rail, and the legacy one-click form is now additionally refused for any DZD
payout.

Eleven new console tests plus the existing H4 suite passed on PostgreSQL. Visual QA
covered all seven required states in both themes and at 375px against real fixtures
with synthetic data; three defects found there were fixed.

Local release gate on the implementation SHA `16d4e3afabf474a9033d687c5ef811fc1c3dff0d`:
**866 tests passed** across `apps/finance` and `apps/admin_panel` on PostgreSQL in
764.31 seconds, the 37-test deployment-safety suite passed, `ruff check` was clean, and
`manage.py check --deploy --fail-level WARNING` under the production profile reported no
issues. The commit touches no migration, no `schema.sql`, no Go and no Dart, so the
schema-drift, Go and Flutter gates cover surfaces this change does not reach.
`tools/check_static_web.py` and the Caddy config validation were not run locally.

GitHub Actions run 34419653591 was dispatched once; all six jobs ended in about two
seconds with no steps executed and no retrievable logs — the account billing/monthly
limit, the same block as H4. It was not retried. The owner explicitly authorized the
local gate and a direct main update. Cloud CI is unavailable, not passed.

Deployed to Railway `shiptripis` / `shiptrip` as deployment
`61d0e95e-507c-4f86-92ce-24f457126a17`, release `v1.0.0-rc.20+16d4e3a`. `/healthz` and
`/readyz` both return 200 with database, migrations and rate-limit cache `ok`, so there
are no pending migrations. Stripe stays TEST, Chargily stays TEST, `EMAIL_ENABLED`,
`PAYOUT_DZD_EXECUTION_ENABLED` and `FINANCE_DASHBOARD_ENABLED` all remain false. The
deployed console serves the new stylesheet and `payout.js`, and the new payout-evidence
route redirects an anonymous request to the login page rather than serving a document.

Two verification limits are recorded rather than glossed. Interactive QA of the deployed
Finance console was not performed: it needs an operator credential to be typed into the
login form, which this workflow does not do, so the deployed evidence is the artifact and
route checks above and the substantive UI evidence is the local pass against real
PostgreSQL fixtures. Row-level financial regression on the deployed database was likewise
not re-read: Postgres is reachable only on Railway's private network, and exposing it
through a public TCP proxy was not justified for a release that changes no financial code,
no migration and no provider path.

## Phase 8F-H5 — Finance control plane core (2026-09-10)

Implemented on `codex/phase8fh5-finance-control-plane`, starting from
`21c5c861c8936150e5473737684b3896bbf54932`. The versioned metric definitions,
read-only PostgreSQL snapshot, reconciliation and bounded safe drilldowns are
documented in [the H5 contract](PHASE8F_H5_FINANCE_CONTROL_PLANE.md).
The minimal JSON consumer route is `/admin/finance/control-plane/`, protected
by the existing fresh Finance/Super summary capability and
`FINANCE_DASHBOARD_ENABLED`; the deployment flag remains false.

Funding counts applied capture ledger entries once, including deposits and
Boost, and subtracts finalized applied refunds once for net cash-flow volume.
Traveler payable includes pre-delivery, protection, released, blocked/held and
externally committed obligations. Connected assets and bank transit remain
separate from paid historical discharge; late returns restore liability while
preserving the earlier paid movement. Manual DZD uses each frozen instruction.
The EUR 60 / rate 260 case remains exactly 15,600 DZD through every H4 stage.

H0's proposed dedicated revenue accounts were not implemented in H1–H4. H5
therefore projects the existing platform-share ledger through evidenced clean
completion/final settlement, with later corrections on their own dates. Funding
alone never becomes recognized revenue. Earned category splits, provider costs
and provider-reported cash balances are explicitly unavailable, not guessed.
One historical metadata gap is explicitly classified in the read model:
unapplied-capture refund ledger rows marked legacy_unknown can be attributed
when their refund and capture agree on a known mode; integrity reports that
fallback as a warning and no stored financial record is changed.

The consolidated isolated H5 PostgreSQL run passed **20 tests**, including
ledger/state/refund reconciliation, F1 Boost, duplicate funding, Stripe stages,
late returns, manual DZD stages, mode/date/provider/rail/state/hold/reference
filters, Finance/Super permission boundaries, and bounded drilldowns. An
EXPLAIN ANALYZE regression used the existing `fin_ledger_deal_idx`; no additive
index was justified. Final response checks additionally exercise explicit
integer JSON serialization. There are no model, migration, schema/sqlc, shared
accounting-writer, provider-adapter, UI or mobile changes. No provider money
operation was performed. H5.1 and H6 are not started.

The release follows the owner's local-gate/direct-main policy if the one
required CI dispatch remains billing-blocked. Exact implementation/main SHA,
deployment ID, health/config and internal read-only snapshot evidence are
reported in the H5 completion record; cloud CI is never represented as passed
when jobs execute zero steps.

### H5.01 — Historical funding provenance reconciliation

Continuation from `2804a1bf1240be7bb0baec79f3d51b785b415b85`: the deployed
EUR 82.38 gap came from attempts 8–11, classified by H1 migration 0012 while
their immutable ledger retained migration 0010's unknown-mode default.
Stored signature-verified applied events independently prove TEST for each;
attempt 10 is Chargily and the others Stripe. No provider reads were needed.

H5 now derives only unambiguously linked historical customer-payment modes
from matching signed event evidence and the agreeing classified attempt.
Snapshot funding and per-capture reconciliation share this rule. Verified
provenance is disclosed explicitly; missing/conflicting evidence remains
unknown and gaps remain visible. No historical rows, amounts, accounts,
timestamps, allocations, schema or current accounting writers are changed.

Targeted verification covers proven funding, unrelated/unsigned/missing/
conflicting/wrong-order/ambiguous evidence, LIVE isolation and no ledger
mutation, alongside affected H5 funding/deposit/Boost/refund/Stripe-return/DZD
regressions. Release test, CI and deployed snapshot outcomes are recorded in
the H5.01 completion report. H5.1 and H6 remain unstarted.

The consolidated targeted PostgreSQL gate passed 13 tests (15 deselected) in
166.47 seconds; Ruff and diff whitespace checks passed. No full finance suite
was run locally and no schema/sqlc regeneration was required.

The first public-repository CI executed: five jobs passed; Django reported
1731 passed, 34 skipped and 11 failures in older H4.1/staticfiles and storage
fixtures. With the owner's explicit authorization for one further dispatch,
test-only corrections supply non-manifest static storage for console rendering
and include the dedicated payout credential in the storage fixture/contract.
All 11 affected tests passed locally (the nine console tests required a fresh
test database after earlier transaction tests flushed seed data). No runtime
storage behavior or financial code changed for this CI repair.

### H5.02 — new Railway cutover and deployed H5 acceptance

Operational continuation only; no source or configuration change was required.
The reviewed main SHA `c8c60a7dcc3e7e538f96e924bc08b4e4a3337015` is now
deployed to the new Railway workspace `medshipdev's Projects`, project
`shiptripis` `d7aeffbc-05b0-4c62-86a6-43e8fc99de88`, environment production
`e83d6196-1d8d-47a2-b210-dc391f7b6aaa`, existing `shiptrip` service, as
deployment `6238018b-a9a3-4aac-87a9-7c4b4f02750f` and release
`v1.0.0-rc.22+c8c60a7`. The migrated deployment `9fcf3947` on
`2804a1bf1240be7bb0baec79f3d51b785b415b85` was replaced. Deployment is a
directory upload; all 517 deployed monolith Python files hash byte-identical to
the reviewed worktree, so the running source is `c8c60a7` and not a label.
`/healthz` and `/readyz` return 200 with database, migrations and rate-limit
cache ok, zero pending migrations, and gunicorn, Caddy, loopback Redis, the
reservation releaser, the finance worker, the KYC gRPC listener and the four Go
workers all running.

The two active Stripe TEST endpoints were edited in place, so their IDs, API
version `2026-03-25.dahlia`, TEST mode, scope and signing secrets are
unchanged and the Railway secrets stay valid. Platform
`we_1UAYk83aixfgmaTzEQr2WKS0` keeps its 16 events and Connect
`we_1UDSGx3aixfgmaTzPxCXmtOB` its 11 and its `ca_` application; only the URLs
moved to `https://shiptrip-production-f7f7.up.railway.app`. The superseded
Connect endpoint `we_1UDN0J3aixfgmaTzAPfIXgX0` remains disabled. Four
historical TEST events were redelivered — platform `balance.available` and
`checkout.session.completed`, connected-account `account.updated` and
`payout.paid` — all HTTP 200 at the new origin, all `signature_verified`, all
correct `endpoint_scope` and `provider_mode=test`. The three previously
delivered events kept their original `received_at` and single stored row, so
replay created no second row and no duplicate ledger effect. Chargily was not
touched.

One deployed H5 snapshot (`h5.v1`, `mode=test`, 2026-09-01..2026-09-11)
returns `integrity = ok` with every comparison at EUR 0.00 and zero row
mismatches: applied funding 385.38 = 385.38, traveler liability 60.00 = 60.00,
finalized refunds 0.00 = 0.00, paid settlements 180.00 = 180.00, platform
recognition partition 60.00 = 60.00, zero unbalanced transactions, no warnings
and no data issues. The EUR 82.38 discrepancy is gone: attempts 8, 9, 10 and 11
(300, 438, 663 and 6837 cents) are reported as TEST from
`derived_from_authoritative_payment_attempt` provenance over exactly their
eight ledger legs. Their stored rows are unchanged — amount, provider,
PaymentAttempt and PaymentOrder identity, accounts, signs, timestamps and
refund state are as before, and every capture transaction still stores
`provider_mode = legacy_unknown`. Only the read model derives the mode.

Existing payouts were read only and none was progressed by hand: payout 1
blocked manual, payouts 2 and 3 paid by Stripe transfer, payout 4 processing
with the H3 worker deferring `payout_execute` on `connected_balance_pending`,
payout 5 the manual DZD 15,600 instruction. No Stripe charge, Checkout,
Transfer, connected-account Payout, refund, reversal, cancellation, Chargily
operation, manual DZD transfer or LIVE operation was performed.

Origin configuration is coherent on the new host: allowed hosts, CSRF, CORS,
frontend and payments base URL, the Connect return and refresh URLs and the
`/pay/<reference>/return` pattern all resolve to
`https://shiptrip-production-f7f7.up.railway.app`. Stripe and Chargily remain
TEST, email disabled, `FINANCE_DASHBOARD_ENABLED` false, DZD execution false
and non-Stripe EUR funding false. The mobile client holds no origin: `API_BASE_URL`
is a required `--dart-define` and the WebSocket base is derived from it, so no
repository change was needed for the cutover and future builds simply pass the
new origin.

Split-brain assessment is class A. The old origin
`https://shiptrip-production.up.railway.app` returns Railway's edge
`Application not found`, the migrated database's write frontier across all 52
populated models is `2026-09-09T22:58:07Z` — nothing at all was written on
2026-09-10 — and the only provider event in the post-backup window was the
informational `balance.available` of 2026-09-11T01:15Z, now applied in the new
environment with no ledger effect. The old Railway account is not reachable
from the new login, so its database was not queried directly; this is inference
from the dead origin, the complete Stripe event history and the write frontier.
Nothing was deleted and the old project remains for the owner to disable.

One finding remains, MINOR and by design. H5.01 derives provenance for historical
`customer_payment` legs only, so the EUR 4.38 succeeded refund of attempt 9 keeps
`provider_mode = legacy_unknown` and stays in the legacy bucket while its capture
is now reported as TEST. Each mode bucket is independently balanced (test 46
entries, legacy 7, live 0, all summing to zero, covering all 53 entries), so no
reconciliation mismatch arises, but the TEST view shows EUR 385.38 gross funded
with EUR 0.00 refunds and carries no marker. The existing
`legacy_refund_ledger_mode_attributed_from_agreeing_refund_and_capture` warning
cannot fire in this configuration because it compares attributed against derived
entry counts, which are both 8. H5.1 and H6 remain unstarted.

### H5.1 — Finance control-plane dashboard and operator UX

Two read-only HTML pages over the H5 control plane, and the words a Finance
operator reads them in. No accounting was added: every amount, count, bucket,
stage and verdict on screen is a value `apps/finance/control_plane` returned,
and `apps/admin_panel/finance_dashboard.py` performs no arithmetic on money
beyond formatting integer cents and frozen minor units. The H5 JSON endpoint is
unchanged. Full detail is in `docs/PHASE8F_H51_FINANCE_DASHBOARD_UX.md`.

`/admin/finance/dashboard/` renders one bounded snapshot;
`/admin/finance/dashboard/rows/` renders the contributing rows of one metric.
Both are GET-only, `no-store`, and gated on the fresh `view_finance_summary`
capability — Finance and Super allowed, Support, Ops and Trust denied with 403.
The capability is checked before `FINANCE_DASHBOARD_ENABLED`, which answers 404
when false and also removes the navigation entry, so the console never
advertises a destination that would 404.

The page opens on three named amounts rather than a grid of equal tiles —
money processed, ShipTrip earned, owed to Travelers — because funded volume and
platform revenue are routinely read as one figure. Below that: funded volume,
recognised and pending platform earnings, outstanding Traveler liability with
its eleven exclusive buckets and its rail/funding split, where that money
currently sits, the Stripe EUR and manual DZD rails as separate lifecycles,
refunds, ShipTrip and provider disputes and Finance holds counted separately,
posting deposits, per-provider exposure, and the reconciliation verdict. Every
figure H5 exposes as a row query links to its drilldown, carrying the current
scope; rail stages drill with `metric=payout_operations` plus that group's rail
and operation.

Transfer to a connected account and a bank payout stay six distinct Stripe
stages and are never collapsed. Dinar figures are the sum of the stored frozen
instructions, never a conversion of the euro column, and euros and dinars are
never added; a group with a missing stored amount reads Partial with its
missing count. Provider balances render as "Provider-reported balance
unavailable" and provider costs as "Not available", never as `€0`; a null from
H5 becomes Partial or Not available in muted words, never `€0.00`. The
reconciliation verdict sits above every amount, and a mismatch is disclosed
without disabling the page or the application.

H5 publishes no residual count of legacy/unknown rows per environment, so the
legacy disclosure is standing and generic — the refunds section states that the
totals cover the selected environment only and links to the
`mode=legacy_unknown` cohort — rather than inventing a number or hard-coding
attempt 9 or EUR 4.38. That gap is recorded as a limitation for the H5 backend.

Invalid filters, rejected date ranges, backend timeouts, empty drilldowns, idle
rails, unauthorised roles and the disabled flag all have their own answered
state; none exposes a traceback and the 400 page leaves no stale figure on
screen. One snapshot per request, no per-KPI call, no polling and no auto
refresh. Light and dark verified, desktop through 375px verified, no
click-only div, no two filter options sharing a label.

27 new tests in `apps/finance/tests/test_phase8fh51_finance_dashboard.py` cover
role access, the flag, read-only behaviour, snapshot-sourced figures, frozen
dinars, partial and unavailable values, both integrity states, filter
forwarding and five invalid filter shapes, drilldown pagination and bounds,
sensitive-field absence, the legacy disclosure, and request behaviour. H5's own
28 tests and the 56 console/admin tests were re-run unchanged and pass. No
accounting code changed, so the H3/H4 financial suites were not re-run.

Deployed QA found one presentation defect and it was fixed before sign-off. The
operational rail cohort includes settled awards, and H5 still annotates those
with an exclusive liability bucket and an `exposed` flag; both describe an
obligation a paid payout no longer has, so a drilldown row read "Stage: Paid"
and "Liability bucket: Processing or externally committed" at the same time.
The bucket and that marker are now withheld on `payout_operations` only, where
the stage is authoritative, and both remain on every liability drilldown. The
backend was not changed. Test count is 28.

## Phase J1.2 — Finance payout approval, route reliability and API performance (2026-09-15)

Starting main `b193cc0`, branch `claude/j12-finance-route-performance`. Closes
the three foundation problems left open by the J1.1 device acceptance. Full
detail in `docs/PHASE_J12_FINANCE_ROUTE_PERFORMANCE.md`.

**DZD payout approval.** The decision has existed since H4; what was missing was
every surface around it. Every existing screen starts from a `Payout`, so a
Traveler who submitted a CCP account and a crossed cheque without a funded
delivery appeared in no queue and no count; only `approve` was reachable from
the console; and the identity attestation that `review_profile` requires had no
console route at all, so even that one control would have refused. New:
`admin_console:payout-reviews` with four buckets (waiting / correction requested
/ rejected / approved), a detail page carrying the identity context and name
comparison, masked bank data with H4.1's audited five-minute reveal, the crossed
cheque through a route scoped to its own profile, an append-only decision
history, and Approve / Needs correction / Reject. Finance can assign an identity
review to a Trust reviewer from the same page. The Finance Overview carries a
persistent *Payout methods awaiting review — N* item under Needs attention that
opens the queue in one click, at a cost of one indexed query.

`review_profile` gained an explicit `decision` argument over the three
`PayoutProfileReview` statuses it already writes; `approve=True/False` is
retained unchanged for the H4 API. No second state machine, no migration, no
change to `approved_profile`, to any gate, or to payout accounting. A refused
profile now leaves a distinct safe reason — `profile_correction_required` versus
`profile_rejected` — so the Traveler's card says whether to resubmit or to use a
different account, in all three languages, with no reviewer note.

**Funded route.** The server was already correct. A canonical CDG → ALG → Jijel
journey was funded through the real mock rail and `GET /api/deals/<id>` returned
`basis=funded_snapshot` with ordered legs, named stops, modes and times, and the
withheld set intact — the first evidence of the I1A contract over canonical
geography rather than legacy `Location` rows. The Deals the owner was opening
carry `arrival_snapshot["route"] == []` from the I1A backfill, so `funded_route`
correctly returns `None` and J1.1's "route wasn't recorded" notice is the right
and final answer for them. No route is fabricated.

**Find Travelers route — a real client defect, fixed.** A covered leg carries
two endpoint key pairs and only one is populated; every V1 journey is canonical,
so `origin`/`destination` are null on every leg and `origin_place`/
`destination_place` hold the data. The client read only the first pair, and
`AppLocation` could not parse a canonical place summary at all, so the
journey-level fallback was empty too — hence a route line of unlabelled dots.
`AppLocation.fromPlaceJson` plus fallbacks on `CoveredLeg`, `CandidateJourney`
and `CandidateRequest`. No server change. The J4/J5 redesign is not started.

**Latency.** Measured both from Railway HTTP logs on the deployed TEST runtime
and from local query counts. No app endpoint is slow: 1–16 queries each, 5–170 ms
in production, flat as data grows, no N+1. Candidate discovery is 5 queries at
1, 10 and 40 candidates. Infrastructure shows no pressure (0.0069 vCPU average,
0.65 GB, no restarts). Railway's p95/p99 of 8.7 s and 110 s are entirely
long-lived `/ws/chat` and `/ws/notifications` connections, not slow responses.
The only genuinely slow server surface is the Finance control plane at 85–100
queries and 4–6 s per page, which is operator-only and by design.

What the owner experienced is client-side: one foreground fired the same six
endpoints three times within two seconds (resume, chat socket connect and
notification socket connect each reconcile every mounted collection), and a
stalled read could hold a screen for three 20-second attempts plus backoff.
Fixed without raising any timeout: a catch-up now settles for five seconds and
only re-fires resources the previous one did not cover, and a read carries a
30-second total budget across its retries. A cancelled request no longer renders
as a server fault, and the timeout sentence says the screen kept its data.

**Verification.** 14 backend Finance tests, 11 backend route/read-cost tests, 17
mobile tests; the full mobile suite passes at 561. Browser QA ran the real
console against real PostgreSQL rows with five synthetic profiles and covered
the attention count, the queue, the detail, all three decisions, the audited
reveal, the cheque, the identity assignment, the Ops refusal and a 465px
viewport; one presentation defect was found and fixed there.

**Handed to the backend — Requires Astra backend phase.** The Finance control
plane's 85–100 queries per page come from re-evaluating the same deeply
correlated payout base for every metric. Making it fast means materialising that
base once per snapshot, which is a restructuring of financially authoritative
reporting and was out of this phase's ownership.

**J1.2 release.** CI run 34986331440: all six jobs SUCCESS at
`54cee3af23495c2955d48c06609d482dbad53f64`. Main fast-forwarded to that commit
and the phase branch deleted. Deployment `77e1f07a-5dd5-412e-b9e9-ede261adb189`,
release `v1.0.0-rc.32+54cee3a`, SUCCESS from a clean `git archive` of the exact
reviewed SHA. `/healthz` and `/readyz` both 200 with that release, database,
migrations and rate-limit cache all `ok`, every child process started and the
new review route gated behind the login page. No migration and no schema change
shipped. Stripe TEST, Chargily TEST, `PAYOUT_DZD_EXECUTION_ENABLED` false and
`EMAIL_ENABLED` false, all unchanged; `RELEASE_ID` was the only variable
touched. The deployed H5 read-only snapshot was **not** run — it needs an
operator session this environment does not have — and is recorded as not run
rather than assumed; the local finance suite (1041 tests, including the H5
control plane and its reconciliation gates) and CI's Django job both passed on
this exact code.

## Phase J6 — Final UX, device and end-to-end acceptance review (2026-09-16)

Starting main `3d7be28`, branch `claude/j6-final-ux-review`. One hard pass over
the product as it renders rather than as the phase reports describe it. Full
detail in `docs/PHASE_J6_FINAL_UX_REVIEW.md`.

No physical device and no emulator exist on this workstation, so the device pass
ran as a rendered-pixel harness: the real widget tree and theme with the four
bundled variable fonts and the Material icon font loaded into `flutter test`,
each screen pumped at a real viewport and written out as a PNG through
`matchesGoldenFile --update-goldens`, then read as an image. 320×640, 390×844,
411×869, landscape, 1.6× text scale, and EN/FR/AR. The harness is deliberately
not committed — it pins an absolute Windows path to the SDK icon font and golden
PNGs do not survive a Linux runner — but it is three small files and the phase
doc says how to rebuild it.

**The blocker it found, which no assertion could.** Material's
`arrow_forward_rounded`, `arrow_back_rounded` and both chevrons carry
`matchTextDirection`, so Flutter already mirrors them under RTL. Ten call sites
also flipped the constant by hand. Two mirrors cancel: in Arabic every route
arrow and every row chevron pointed back the way it came, and a Paris → Algiers
trip read `Algiers → Paris` on the Sender's main discovery screen. Every existing
RTL test asserted *which constant was named* — and the constant was right — so
the bug was invisible to the suite. Both arrow tests now assert the rendered
direction, and a source guard fails if the hand flip returns.

**Boost and propose were the other cluster.** The Boost breakdown card made four
false statements about money on one screen: it was headed "Remaining balance at
delivery", labelled the Boost alone "Traveler receives", called Boost plus its fee
the "Total sender cost", and closed with the deposit screen's paid-in-full notice.
The platform fee was computed in the client on a hard-coded 2500 bps fallback; a
saved Boost now takes the server's own `economics` split and an unsaved one is
projected from the published rate and labelled an estimate. Over-maximum was
refused with an "offer at least" string and a hard-coded `€100.00`. History
printed `sender_increased` and friends verbatim.

The propose sheet pre-filled the *recommended* reward rather than the reward the
sender had already chosen, so a sender who posted at €30.00 and tapped Send offer
raised their own reward by five euro without being told. It also labelled the base
reward as though it were the whole reward, could address the wrong parcel via
`?? target.journeyId`, and left the trip sheet mounted underneath, so returning
from the negotiation screen landed on a live "Make an offer" for a Traveler the
sender had just proposed to.

**Smaller but real.** The payment receipt rendered hard-coded `Guest`/`Self` in
every locale and a hard-coded `→` that reversed the route in Arabic. The guest
payer sheet labelled the amount still owed "Paid", carried two hard-coded English
error strings, and polled every three seconds indefinitely — it now subscribes to
the `payment.*` live update it was already entitled to and keeps a backing-off
poll as the fallback. The trip sheet listed "Identity verified" under "Why this
trip fits" and showed less schedule than the card that opened it. Find Travelers
renamed an unknown `route_fit` "Compatible route", told a sender their request was
"closed" on an unparseable reason, put "Continue" on a button that opens a payment,
and announced the page title once per card to a screen reader. Deliveries headed
live negotiations "Offer history" and called creating a whole journey "Add a leg".
A custom deposit outside the server's bounds had no inline validation.

**English shipped both spellings of its own core noun** — 63 strings said
"traveller", 13 said "traveler", and one Boost card used both three lines apart.
Standardised on Traveler/travelers.

**Backend.** One operator-facing change only: the payout review queue and detail
printed `compare_names`' raw classification, so a row read "name
review_alias_spelling". A `NAME_COMPARISON` map now says the sentence and keeps
the code beside it, matching what `METHOD_REASON` already did. No accounting,
payout-routing, Deal-lifecycle or H5 reporting code was touched.

**One MAJOR was reported rather than fixed.** `Offer` carries
`traveler_reward_minor` and `sender_total_minor` and no Boost at all — `grep -n
boost` over `apps/matching/serializers.py` and `public_contract.py` returns
nothing. So with a EUR 30.00 base and a EUR 5.00 Boost, the negotiation screen
tells a Traveler deciding whether to accept "You receive EUR 30.00" when they
will be paid EUR 35.00, and tells the Sender they pay EUR 37.50 when the Boost
and its commission are still to land. Closing it means adding Boost to the offer
money projection, which is the financial contract and out of this phase's
ownership; computing base + Boost in Dart would be the client-derived financial
truth the same brief forbids. Requires an Astra/Codex backend phase. The Deal
screen already gets this right from `DealPaymentState.travelerBoostBonus`; the
gap is specifically the pre-Deal negotiation.

The guest-sheet backoff introduced a bug of its own, caught before the build: the
timer re-armed unconditionally and cancelling a timer inside its own callback
does nothing, so a settled order kept being read every twenty seconds and
`onSettled` — which invalidates providers — fired on every one. A `_settled` flag
ends the loop and a test pumps eight ceiling intervals past settlement.

**Totals.** 1 BLOCKER and 19 MAJOR found and fixed, 1 MAJOR handed to the backend; 16 MINOR found, 7 fixed and 9
deferred with reasons. 637 mobile tests pass (618 before, +19 in
`test/phase_j6_ux_acceptance_test.dart`), `flutter analyze --fatal-infos` clean,
`dart format` clean, `l10n_untranslated.json` empty. Backend: 62 admin-console and
16 J1.2 finance tests pass. Stripe TEST, Chargily TEST,
`PAYOUT_DZD_EXECUTION_ENABLED` false, no LIVE, no real money, no Railway
deployment.

**J6 release.** Branch CI run `35057276153` green on
`31e89ac`; main fast-forwarded to `d49a384` and CI run `35059817489` green on that
exact SHA, all six jobs. Phase branch deleted locally and remotely. No Railway
deployment: J6 changed mobile code plus three presentation labels on one operator
template, and those ship with whatever deployment comes next — the deployed TEST
runtime is unchanged at `v1.0.0-rc.35+9614db6`.

QA APK `shiptrip-v1.0.0-build.1-d49a384-profile-arm64.apk` from build run
`35059844722`, SHA-256
`f34cd4c252b8d8abdc9e91a6e8c6f23083a3ebcc4a4f8b4c9c128ea0cd299a5c` (CI's own
`SHA256SUMS.txt`, recomputed after download and matching), 36,589,313 bytes,
profile/arm64, built against
`https://shiptrip-production-f7f7.up.railway.app`. `release_id` was left unset so
the label defaults from the pubspec, as J5 did — labelling a mobile-only build
`rc.36` would imply a backend release that does not exist.

Not covered, and recorded as limitations rather than inferred: no physical device
or emulator, and no deployed Finance console operator session — that needs a login
this environment does not hold, so those surfaces were reviewed as source and
J1.2's browser QA remains the last real operator pass over them.

## Phase J6.1 — Offer Boost financial projection (2026-09-16)

Starting main `a94cb97`, branch `claude/j61-offer-boost-projection`. Closes the one
MAJOR J6 handed to the backend. Full detail in
`docs/PHASE_J61_OFFER_BOOST_PROJECTION.md`.

**Root cause.** An `Offer` freezes the base economics and nothing else; the Boost
lives on the request and was priced into `DealTermsSnapshot` only inside
acceptance. So a Traveler deciding on a €30.00 base with a €5.00 Boost read "You
receive €30.00", and the Sender read "You pay €37.50" when they owe €43.75. Behind
it sat a silent race: acceptance froze the request's *current* Boost, so a sender
edit between a Traveler's read and their accept changed the committed number with
nothing to notice it.

**The offer now publishes its Boost economics, under the Deal's own names.**
`boost_amount_minor`, `boost_traveler_bonus_minor`, `boost_platform_fee_minor`,
`traveler_total_minor`, `sender_total_with_boost_minor`, `boost_economics_version`
and `boost_terms_status`. `traveler_reward_minor` and `sender_total_minor` keep
their meaning — the base. A pending offer is `provisional`: the numbers are what
accepting it now would commit, computed by building the unsaved
`DealTermsSnapshot` acceptance writes and reading its own properties, so there is
no second economics model. An accepted offer is `frozen` and reads its Deal's
terms, never the request. A closed or legacy offer is `unavailable` and invents
nothing. The Boost still freezes at acceptance and only there, as J2 defined.

**Acceptance commits only what the acceptor confirmed.** `POST
/api/offers/<id>/accept` takes the totals the user was shown; under the existing
request lock, acceptance resolves the terms before the Deal exists and refuses
with 409 `offer_economics_changed` on any difference, committing nothing. An offer
carrying a Boost with no total confirmed refuses with
`offer_economics_confirmation_required`, so a pre-J6.1 client cannot accept a
number it rendered wrongly; with no Boost it still accepts as before.
`resolve_committed_boost` is the extracted, behaviour-identical decision between a
retired paid package and a J2 Boost, now shared by acceptance and projection.

**Mobile.** The Traveler's hero is the total, with base and Boost beneath it and a
one-line note that the total locks at acceptance; a zero-Boost offer renders
exactly as before. The Sender reads the Deal screen's lines in the Deal screen's
order. The dialog and the request carry the same totals; a refused race refreshes
and says the amounts changed. Counter, history and the J5 propose sheet stop
calling a base reward the whole reward, and the propose sheet's Boost total shows
only while it describes the offer being sent. Six strings in EN/FR/AR.

**Not changed.** Ledger, revenue recognition, funding totals, payout liability,
refunds, Boost commission policy, deposits, matching, notifications, Stripe and
Chargily configuration. No migration. Stripe TEST, Chargily TEST,
`PAYOUTS_DZD_EXECUTION_ENABLED` false, no LIVE, no real money.

**Remaining MINOR, recorded:** "ShipTrip boost share" is split-model wording on
the Deal, payment and offer screens; the J4 envelope total ignores a retired paid
package; a Boost edit does not push a live refresh to open negotiations (acceptance
still refuses, so it is never silent).

**Verification (local, before CI).** Full backend suite on embedded PostgreSQL:
2,111 passed, 34 skipped, 0 failed, including the 12 new J6.1 tests; the J2 Boost,
retired-package and H5 reconciliation regressions were re-run after the last edit
and pass (72). A mutation check removed the confirmation call from acceptance and
four race tests failed. `ruff` clean, `makemigrations --check` reports no changes.
Full mobile suite 653 passed (637 before, +16 in
`test/phase_j61_offer_boost_projection_test.dart`), `flutter analyze --fatal-infos`
clean, `dart format` clean, `l10n_untranslated.json` empty. The Traveler and Sender
offer screens were rendered to PNG in English and Arabic, Boost and zero Boost,
and read.

**J6.1 release.** Branch CI run `35095380115` green on
`31f8f40752ec5c235e026b0d49e40dc18d1e5132`, all six jobs; main fast-forwarded to
that exact SHA and pushed, local `main` equal to `origin/main`, phase branch
deleted locally and remotely. Push CI run `35097634293` green on the same SHA, all six jobs.

TEST Railway deployment `eae6f929-5208-4c78-ac49-4412ec8c84ea` **SUCCESS**, release
`v1.0.0-rc.36+31f8f40`, uploaded from a `git archive` of that SHA taken with
`core.autocrlf=false` so the upload carries the repository's exact bytes (the six
changed runtime files and the Dockerfile were byte-compared against their blobs).
This deployment also ships J6's three operator-template labels. `/healthz` 200 and
`/readyz` 200 on the new release, with database, migrations and rate-limit cache
`ok`; "No migrations to apply"; all ten processes started (Redis, Gunicorn, KYC
gRPC, reservation releaser, finance worker, Go chat, notification with FCM, KYC,
email — disabled by `EMAIL_ENABLED=false` — and the Caddy gateway). Unauthenticated
`POST /api/offers/1/accept` and `GET /api/matches` answer 401, with a 404 control.
Railway variables compared before and after: 116 each, only `RELEASE_ID` changed.
`PAYMENTS_ENVIRONMENT=test`, Stripe `sk_test_`, `STRIPE_CONNECT_EXPECTED_MODE=test`,
Chargily `/test/api/v2`, `PAYOUT_DZD_EXECUTION_ENABLED=false`,
`PAYMENTS_ALLOW_MOCK_PROVIDER=false`. The probes were unauthenticated reads; no row
was created or modified on the deployed database, no provider object was created,
no LIVE or real-money operation ran.

QA APK `shiptrip-v1.0.0-rc.36-31f8f40-profile-arm64.apk` from build run
`35097732112` on the same SHA, SHA-256
`7449764591225bc0ef70886e2e0a98433585c519ba99121ef02d9582d4669aca` (CI's
`SHA256SUMS.txt`, recomputed after download and matching), 36,589,313 bytes,
profile/arm64, built against `https://shiptrip-production-f7f7.up.railway.app`.
The byte size equals J6's APK — native libraries are page-aligned — so the build was
checked for content: `libapp.so` contains `offer_economics_changed`,
`sender_total_with_boost_minor`, `boost_terms_status` and the API origin. Uninstall
the J6 build first; profile APKs are signed with a per-run debug key.

## Phase J6.2 — Boost terminology cleanup and offer live refresh (2026-09-16)

Starting main `378e195`, branch `claude/j62-boost-copy-offer-refresh`. Closes two
of J6.1's three MINOR findings. Full detail in
`docs/PHASE_J62_BOOST_COPY_OFFER_REFRESH.md`.

**Terminology.** "ShipTrip boost share" was the retired split model's name for
money that, under J2, is a separate fee charged on top of a Boost the Traveler
receives in full. It is now **Boost fee / Frais Boost / رسوم التعزيز** on the offer,
Deal and payment screens (key `moneyPlatformBoostRevenue` renamed
`moneyBoostFee`), and on the Boost screen, whose cost card had been using the
delivery commission's name "ShipTrip fee" for the Boost's fee. French stopped
calling one product two things: "Bonus de mise en avant" → "Bonus Boost", and the
request's "Mettre en avant cette demande" button now matches the "Booster cette
demande" screen it opens. No stored text, audit row or payload was rewritten.

**Live refresh.** A Boost edit published nothing, so a Traveler with an offer open
kept the old figure until a refresh or a refused accept. `set_boost_intent` now
publishes `offer.economics_changed` on commit — identifiers only, one per pending
V1 offer on a pending match for that request, to its Traveler only. It is resolved
on arrival (no badge) and has no push spec (no FCM); the Go dispatcher relays it.
On the phone it maps to exactly the open offer and the Open offers list. The
negotiation screen registers for it only while its offer is `provisional`,
re-reads `GET /api/matches/<id>` and never computes a figure; if a visible figure
moved it shows "Offer updated. These are the latest amounts." as a live region.
Closed, accepted and historical offers do not listen. The J6.1 acceptance refusal
is unchanged and remains the guarantee. The offer heading became a full-width
`Wrap` after real-font renders showed a long French status crushing the title at
320 px and large text.

**Performance.** No polling, no global refresh. One event → at most one detail read
and one list read, coalesced and deduplicated by the existing `LiveUpdates`; the
bell, badge, requests, journeys, deals and payments are not touched; J1.2 catch-up
coalescing is unchanged.

**Not changed.** Offer and acceptance calculation, J2 Boost rules, financial
snapshots, commission, ledger, payouts, provider code, Deal lifecycle, J4 matching.
No migration. Stripe TEST, Chargily TEST, `PAYOUT_DZD_EXECUTION_ENABLED` false, no
LIVE, no real money.

**Deferred.** The J4 envelope total still ignores a retired paid package — no
authoritative historical field exists for a presentation-only fix.

**Found while searching, pre-existing, handed on.** (1) MAJOR, backend contract +
frontend: the request-creation price card with a Boost preset shows base + Boost
as "Traveler receives" but the base-only total as "Total sender cost" (€37.50 for
a €43.75 Deal); the draft quote publishes no Boost-inclusive sender total. Found by
code reading, not reproduced on a device. (2) MINOR, backend: the Go notification
dispatcher does not subscribe to the three `deal.arrival_*` channels, so those
reach open screens only by push or resume.

**Verification (local, before CI).** Full backend suite on embedded PostgreSQL:
2,116 passed, 34 skipped, 0 failed (J6.1's 2,111 plus the 5 new tests in
`apps/matching/tests/test_phase_j62_offer_economics_signal.py`), which includes the
unchanged J2 Boost, retired-package, J6.1 projection and H5 regression suites.
Go `build`, `vet` and `internal/notification` tests pass. `ruff` clean,
`makemigrations --check` no changes. Full mobile suite 674 passed (653 before, +21
in `test/phase_j62_boost_copy_offer_refresh_test.dart`), `flutter analyze
--fatal-infos` clean, `dart format` clean, `l10n_untranslated.json` empty.
Mutation checks: never subscribing fails six mobile tests; always subscribing fails
both closed-offer tests. Offer and Boost screens rendered to PNG with real fonts in
EN, FR and AR, including 320 px and 1.3× text, and read.

**J6.2 release.** Branch CI run `35109564146` green on
`1103ae3d595d9d7367c6748f94a57d72f58bd62b`, all six jobs; main fast-forwarded to
that exact SHA and pushed, local `main` equal to `origin/main`, phase branch
deleted locally and remotely. Push CI run `35113473606` green on the same SHA, all
six jobs.

TEST Railway deployment `90c75ccb-5cc1-41e3-b64d-e5737a3c0678` **SUCCESS**, release
`v1.0.0-rc.37+1103ae3`, uploaded from a `git archive` of that SHA taken with
`core.autocrlf=false`; the four changed runtime files and
`backend/railway/Dockerfile` were byte-compared against their blobs. `/healthz` 200
and `/readyz` 200 on the new release, with database, migrations and rate-limit cache
`ok`; "No migrations to apply"; all processes started and the notification service
logged "dispatcher subscribed" (Railway's log view does not show the channel list, so
the new subscription is evidenced by the deployed source, not by the log). One gRPC
`too_many_pings` GoAway line also appears on the J6.1 deployment and is not new.
Unauthenticated `GET /api/matches`, `/api/matches/1`, `/api/parcels/1/boost` and
`/api/notifications/unread-count` answer 401, with a 404 control. Railway variables
compared before and after: 116 each, only `RELEASE_ID` changed.
`PAYMENTS_ENVIRONMENT=test`, Stripe `sk_test_`, `STRIPE_CONNECT_EXPECTED_MODE=test`,
Chargily `/test/api/v2`, `PAYOUT_DZD_EXECUTION_ENABLED=false`,
`PAYMENTS_ALLOW_MOCK_PROVIDER=false`. The probes were unauthenticated reads; no row
was created or modified on the deployed database, no provider object was created,
no LIVE or real-money operation ran. The live signal itself was not exercised
against the deployed runtime: that needs two signed-in TEST accounts and a pending
offer, which this environment does not hold.

QA APK `shiptrip-v1.0.0-rc.37-1103ae3-profile-arm64.apk` from build run
`35113520336` on the same SHA, SHA-256
`8e3a59fd121bc8da3ded5db5d3bf087c7b078541538065cca51ae34a9fea8f83` (CI's
`SHA256SUMS.txt`, recomputed after download and matching), 36,589,441 bytes,
profile/arm64, built against `https://shiptrip-production-f7f7.up.railway.app`.
`libapp.so` contains `offer.economics_changed`, "Frais Boost", "Offer updated. These
are the latest amounts.", the Arabic Boost fee and update line, and the API origin,
and no longer contains "ShipTrip boost share". Uninstall the J6.1 build first;
profile APKs are signed with a per-run debug key.

## Phase J6.3 — Request-creation Boost total projection (2026-09-17)

Starting main `256a110`, branch `claude/j63-request-boost-total`. Closes J6.2's
request-creation MAJOR. Full detail in `docs/PHASE_J63_REQUEST_BOOST_TOTAL.md`.

**Contract.** Both pricing endpoints (`POST /api/parcels/pricing-quote`,
`GET /api/parcels/<id>/pricing`) add `chosen_terms`: base reward, delivery fee, base
sender total, Boost, Boost bonus, Boost fee, `traveler_total_minor` and
`sender_total_with_boost_minor`, under the Offer/Deal-terms names, with
`terms_status` `provisional` (draft or editable request), `frozen` (read from the
Deal's terms once committed) or `unavailable`. The draft deposit block adds
`maximum_eur_cents` = the Boost-inclusive total. Additive; no field changed meaning.

**One computation.** `build_terms` (new, `offer_economics.py`) is the single place a
base and a resolved Boost become an unsaved `DealTermsSnapshot`; acceptance's
`commitment_terms`, the J6.1 Offer projection, the request quote
(`request_economics.py`, new) and `maximum_chosen_deposit` all use it and read the
model's own total properties. No new pricing arithmetic.

**Mobile.** The posting card prints `chosen_terms` in the Offer/Deal order (Base
delivery reward · Boost bonus · Traveler receives · ShipTrip fee · Boost fee · You
pay) — €43.75 for €30.00 + €5.00, three lines and €37.50 with no Boost. Quotes are
latest-wins (sequence guard + cancel), reward typing stays debounced, a prefilled
reward is priced once more, and figures that no longer match the form are dimmed
and announced as updating. The deposit screen's "Pay in full", custom ceiling and
remaining balance now use the server obligation instead of the recommended base
total; two parsers no longer read the recommendation clamp as a ceiling;
`PricingBoostQuote` reads the keys the server sends.

**Not changed.** Ledger, revenue recognition, Traveler liability, payouts, refunds,
provider payments, Deal/Offer freeze semantics, J4 envelope. No migration.

**Verification (local, before CI).** Backend 2,126 passed, 34 skipped, 0 failed (+10
in `apps/parcels/tests/test_phase_j63_request_boost_total.py`); `ruff` clean;
`makemigrations --check` no changes. Mobile 695 passed (+21 in
`test/phase_j63_request_boost_total_test.dart`); analyze, format and l10n clean.
Mutation checks bite on both sides. Card and deposit screen rendered with real fonts
in EN, FR (1.3× text) and AR (320 px) and read.

**Remaining MINOR.** Boost-screen unsaved fee estimate and deposit remaining balance
are still Dart-side derivations; the form's Back button wraps mid-word at 320 px AR
and 1.3× FR (pre-existing); J6.2's arrival-channel relay and J4 legacy-package total.

**J6.3 release.** Branch CI run `35175289521` green on
`2e97157608e13f542d21180e9420cfa5a886f7f7`, all six jobs; main fast-forwarded to
that exact SHA and pushed, local `main` equal to `origin/main`, phase branch deleted
locally and remotely. Push CI run `35177129064` on the same SHA: green, all six jobs.

TEST Railway deployment `f2ade4a2-7607-45b1-a400-0b617ad49e62` **SUCCESS**, release
`v1.0.0-rc.38+2e97157`, uploaded from a `git archive` of that SHA taken with
`core.autocrlf=false`; the four changed backend runtime files and
`backend/railway/Dockerfile` were hash-compared against their blobs and match.
`/healthz` 200 and `/readyz` 200 on the new release with database, migrations and
rate-limit cache `ok`; "No migrations to apply"; web, gRPC, reservation releaser,
finance jobs, chat, notification (dispatcher subscribed), KYC, email and gateway
all started. Unauthenticated `POST /api/parcels/pricing-quote`,
`GET /api/parcels/1/pricing` and `/api/parcels/1/posting-deposit` answer 401, with a
404 control. Only `RELEASE_ID` was set. `PAYMENTS_ENVIRONMENT=test`, Stripe
`sk_test_`, `STRIPE_CONNECT_EXPECTED_MODE=test`, Chargily `/test/api/v2`,
`PAYOUT_DZD_EXECUTION_ENABLED=false`. Probes were unauthenticated reads; nothing was
created on the deployed database or at a provider; no LIVE or real-money operation.
The new `chosen_terms` field was not exercised against the deployed runtime, which
needs a signed-in TEST account.

QA APK `shiptrip-v1.0.0-rc.38-2e97157-profile-arm64.apk` from build run
`35177376972` on the same SHA, SHA-256
`e7b2a4217d253c2a4621b9c74ee68fe30fbb2bd0eb22f9d8dd6f8c6f6eb90e04` (CI's
`SHA256SUMS.txt`, recomputed after download and matching), 36,589,441 bytes,
profile/arm64, built against `https://shiptrip-production-f7f7.up.railway.app`.
`libapp.so` contains `chosen_terms`, `sender_total_with_boost_minor`, "Your total for
this delivery", "Updating the price", the French deposit label and the API origin.
Uninstall the J6.2 build first; profile APKs are signed with a per-run debug key.

## J9.2 — Transaction, Money & Re-Entrancy Remediation (2026-09-19)

Implemented on `codex/j92-money-reentrancy` from
`74f0fcfde610542bc81b2c38528c924f3f2fab5d`. Independent Gemini verification
returned GREEN on `8c565b1f7060ca5f4fa5e384cebacefbd9698161`. Full detail is in
`docs/PHASE_J92_MONEY_REENTRANCY.md`.

The request quote now carries a complete local input identity and accepts a
response only when both its generation and inputs are current. EUR input is
parsed exactly from decimal text to integer cents and rejects more than two
decimal places. Offer Accept, guest Pay, Boost save, request/Journey creation,
dispute, rating, and deposit order boundaries reject re-entry. Boost controls
lock during save and refresh from server state. Journey creation rejects past
and exact-current departures with deterministic clock tests.

Codex targeted verification: 135 tests passed across new J9.2 and directly
affected modules; changed-file analyzer, formatter, localization generation and
diff checks pass. Gemini then reported 956 full-Flutter, 118 J9.2, 247 J7/J8, 23
J9.1 mobile, and 23 backend Admin/Journey tests passing. Full analyzer, formatter,
localization parity, adversarial reproduction, and the three prior J9.1 critical
regressions passed. No backend runtime code or migration changed.

Gemini independently confirmed the backend review: V1 Journey create and publish
accept a past first departure. Lifecycle calculation makes the resulting record
expired and undiscoverable, but direct API callers can still create invalid data.
This separate medium-severity backend integrity issue remains for a later scoped
backend remediation.

After J9.2 verification, all seven scoped mobile defects are closed. The
previously tracked J9 remainder is 0 CRITICAL, 3 MAJOR (`DEF-ADM-02`,
`DEF-ADM-03`, `DEF-MOB-13`) and 4 MINOR
(`DEF-MOB-04`, `DEF-MOB-10`, `DEF-MOB-11`, `DEF-MOB-12`), all assigned to J9.3.
The newly confirmed backend Journey integrity gap also remains open pending owner
classification. [PR #6 CI](https://github.com/is-bo/shiptripis/actions/runs/35471512891)
passed all 6 jobs on final branch head
`9265373aaed515c8a045eb63d52d880a12447bd3`: Flutter 956 passed and Django
2,231 passed with 34 skipped, alongside green Go race/Redis, Ruff, migrations,
schema drift, production/static, analyzer, and formatter gates. PR #6 merged to
`main` at `f86aa95574185bc9e187ff83708d2cb646ea51d5`. Railway deployment was not
required because no backend runtime or deployment code changed. No APK was built.
