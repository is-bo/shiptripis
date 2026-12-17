# Mobile UX redesign (stage 3, 2026-12-17)

Source: Ismail's plan of 2026-12-16 and the ChatGPT recommendation he liked
(`/mnt/project-files/ux-redesign/ismail-plan-and-chatgpt-ux-2026-12-16.md`). Guidance, not a spec:
"the best, close to its mockups, not pixel-perfect". Its section 19 phases are built in order, one
pull request each. The fixed price (PR #213) wins over the document wherever it talks about prices:
no counter-offer, no "propose another price", no deposit, no cash (section 11.4 is dropped).

Design tokens stay those of #190 (Fraunces headings, DM Sans UI, Noto Sans Arabic; navy, sand and
sun). Nothing about money, codes, matching or permissions changes: every screen reads the server.

## Decisions taken by the lead (Ismail asked for the work to continue without his go)

1. **Navigation: Home · My parcels · My trips · Messages.** The global sender/traveler switch is
   removed. Profile opens from the avatar in every tab header, beside the bell. This replaces the
   CLAUDE.md rule "Home, Deliveries, Chat and Profile" (updated in the same pull request). A
   traveler's trips and the parcels they carry stay together, inside My trips.
2. **One reading of a delivery.** `lib/features/common/next_step.dart` turns a Deal into the
   viewer's side (sending or carrying), a stage (awaiting confirmation, to collect, in possession,
   delivered, issue, closed) and at most one next action. Home, My parcels, the trip dashboard and the
   delivery screen all use it, so a delivery says the same thing wherever it is opened.
3. **List rows carry what a card needs.** The deal list adds `counterparty` (first name and photo,
   the existing `name_seen_by` rule), `parcel` (title, category, weight) and `open_issue`; the chat
   thread list adds `viewer_role`, `parcel` and the two cities. No per-row request in the app.
4. **My parcels** lists the sender's requests (one card per parcel from posting to completion) and
   opens the request screen before a traveler is booked and the delivery screen after. Active and
   History.
5. **My trips** lists journeys with their delivery counts; a trip opens as a dashboard for its owner:
   summary, travel progress card, then Deliveries · Offers · Trip details. Deliveries are grouped by
   stage and found by the deal's `journey_id`, never by matching names or dates.
6. **Handover screens return to the trip** after a collection or a delivery, so a traveler can do
   several in a row. Success screens say what happened and what the money is doing.
7. **Early arrival**: already removed in #207 ("I arrived early" and the sender's confirm/refuse are
   gone; "I boarded" opens 3 h before departure, "I landed" only after departure). Nothing to add.
8. **Find travelers keeps hiding trips that only fit after a route change** ("route fixed"), as the
   stage 2 handoff left it; the server keys stay until the admin console stage (no money impact).

## Phases

| Phase | Pull request | Content |
|---|---|---|
| 1 | Navigation and information architecture | tabs, Home, My parcels, My trips, list projections, shared next step and cards |
| 2 | Operational management | parcel workspace, trip dashboard, deliveries inside trips, return navigation |
| 3 | Offers and handovers | offer (ask/accept/decline), payment, recipient, pickup, delivery, success and error states |
| 4 | Supporting experiences | discovery, posting success, messages context, notifications wording, profile hub, problems |
| 5 | Quality | full suites, FR/EN/AR and RTL at 360 px, text scale, section 20 scenarios |

Each phase's pull request lists what it built and the screenshots (EN and AR at 360 px) under
`docs/screenshots/ux/`.

## Phase 1 record (PR #214)

- Server: `DealSummarySerializer` adds `counterparty {id, name, photo}`, `parcel {title, category,
  weight_kg}` (shared `apps/parcels/projection.py`, also used by the match payload) and `open_issue`
  (`Exists` annotations); chat thread rows add `viewer_role`, `parcel {title, category}`,
  `pickup_city`, `delivery_city` (`request_city` moved to `apps/locations/city_names.py`). Privacy
  walks for both viewers; list query counts unchanged.
- App: `next_step.dart` (one reading of a delivery), `RoleContext` and its storage removed, new
  Home (`home_screen.dart`), `MyParcelsScreen`, `MyTripsScreen`, `ParcelCard` and `TripCard`
  (`delivery_card.dart`), `ProfileAvatarButton`, tab badges split by side
  (`attentionBadgesProvider`). `DeliveriesScreen`, `DeliveryCard` and `JourneyCard` removed.
- `attentionProvider` also lists unpaid postings, passed deadlines, identity check needed, travel
  questions and open problems, ordered payments and handovers first, ratings last.
- Screenshots: `docs/screenshots/ux/home-*`, `parcels-*`, `trips-*`.

## Phase 2 record (operational management)

- Trip dashboard (`journey_detail_screen.dart`, owner view): summary (modes, status, stops, dates,
  booked / collected / delivered counts, expected earnings summed per currency from the server's
  traveler totals, EUR and DZD never added: `domain/money_totals.dart`), trip progress, then three
  tabs with badges: Deliveries (grouped by stage, issues first, stop filter on multi-stop trips,
  next action and Message on each card), Offers (asks waiting for the traveler first, then
  compatible parcels) and Trip details (route, tickets, edit, cancel). A draft trip shows its
  checklist first. The public view of a trip is unchanged.
- Parcel workspace (`request_detail_screen.dart`): `ParcelContextHeader`
  (`features/common/parcel_context.dart`, also used by the delivery screen and later phases) with
  "You're sending" / "You're carrying", then one status card with one action (pay, find travelers,
  extend or refund after the deadline), "Booked with {name}", the travelers approached with their
  answer deadline, then collapsible details, price breakdown and dates.
- Delivery screen (`deal_screen.dart`): context header, one next-step card from `next_step.dart`,
  the other person with Message (and their public profile when visible), route with "View trip"
  for the traveler, timeline, collapsible details / money / recipient / rating, and "Having a
  problem?" at the bottom for problem, dispute and cancel actions.
- Returns: posting payment returns to the parcel; deal payment goes straight to Add recipient, which
  returns to the delivery.
- Server: the deal detail carries the same `counterparty`, `parcel`, `pickup_city`,
  `delivery_city` and `open_issue` as the list row; `counterparty.public_profile_id` is published
  only while that profile is visible (one predicate, `apps/discovery/profiles.is_visible`, beside
  `visible_profiles()`), and is null when the `profiles_enabled` switch is off.
- The dense tracking-number line wraps under its label on narrow cards instead of fading the number.
- Screenshots: `docs/screenshots/ux/trip-*`, `parcel-open-*`, `delivery-sender-*`,
  `delivery-traveler-*`.
- Fixed price wording: a deal can still wait on a payment after acceptance only when the sender added
  a Boost (the parcel itself is paid before posting). Those deal states now say so ("Boost still to
  pay", "Pay for the Boost", "Waiting for the sender's Boost payment"); "Payment needed" / "Pay to
  publish" stays for the posting payment. The Home sample scenario uses a paid parcel waiting for its
  recipient instead of an unpaid deal.

## Phase 3 record (offers and handovers)

- Offer screen (`negotiation_screen.dart`), fixed price only: parcel header with the other person,
  one decision card per side and state. Traveler: "{name} asks you to carry this parcel", answer-by
  time, "You earn" (server amount), "Accept · Earn €X" and Decline (with confirmation). Sender:
  "Waiting for {name} to answer", "You paid" (or "You'll pay" while a Boost is still provisional),
  "How this adds up" folded, Withdraw request. Accepted, declined, expired and withdrawn states each
  say what happens next; history folded. No counter-offer anywhere.
- Payment screens: posting payment and deal (Boost) payment show total, already paid and left from
  the server, and explicit processing / failed / expired / refund states. Posting success is the
  "Your parcel is published" screen with Find travelers and View my parcel, shown only once the
  server reports the request open.
- Recipient: "Who receives the parcel?", saving returns to the delivery.
- Handovers (`pickup_screen.dart`, `delivery_screen.dart`): parcel header, the code hidden until
  tapped for the sender, actionable code errors (wrong code with attempts left, locked until a
  server time, too early), "Having a problem?" with the right problem actions, success states
  ("Collected", "Delivery confirmed" with payout timing) and "Back to my trip" for the traveler.

## Phase 4 record (supporting experiences)

- Messages: inbox rows carry the other person, side, parcel, route, preview, time, unread count and
  closed state, unread first, one row per parcel. A conversation has a folding parcel strip with the
  shared next step and View delivery; the menu has View delivery / offer, View profile, Report this
  person, Block, and Get help (the delivery help sheet). Chat rows publish `counterparty_profile_id`
  under the same visibility predicate and switch as the deal detail, and never for a blocked pair.
- Notifications: sentences built from loaded deals, matches and requests ("Karim reported a
  problem"), a second line with parcel and route, "Action needed" while the attention list still asks.
  Push titles and bodies (EN/FR/AR) carry no names, cities, amounts or codes.
- Profile hub: overview (identity, rating and review count, completed deliveries, public profile),
  Trust and identity, Money, Preferences, Help and account. Earnings: per currency (EUR and DZD never
  added), paid out, in protection, awaiting payout, held, and "Expected · Not yet earned" from live
  deals, each row with its tracking number. Public profile and review screens redesigned.
- Discovery: Find travelers shows the parcel header, candidate cards in a fixed order, and asking
  stays on the list with "Request sent · Waiting for {name} to answer by …"; the find-travelers
  request block carries the sender's own `title` and `category`. Browse cards add pickup timing.
- Trip posting: after saving, a publication checklist (details, identity, each ticket), Publish
  disabled until all are met, then "Your trip is published" with Find parcels / Manage my trip.
- Problems: one "Having a problem?" sheet (`showDeliveryHelp`) on the delivery, pickup and
  delivery-code screens and in the chat menu, grouped by what happened and limited to what the server
  allows (refusal at pickup included); the handover screens' separate problem button was removed.
  Reports confirm with the server status; disputes explain the payout freeze before opening, and the
  case page shows status, next steps, evidence and the real timeline.

## Phase 5 record (quality assurance)

- Usability scenarios (guidance §20) run as widget tests in `mobile/test/ux_scenarios_test.dart`, all
  17 of them, through the real screens and router; "sender receives a counter-offer" became "the
  sender's request is accepted or declined" (fixed price). Scenarios 1, 4, 8 and 16 also run in Arabic
  at 360x760 with 1.3x text. Real-user testing was skipped as instructed.
- Device, language and accessibility sweep in `mobile/test/ux_matrix_test.dart` (868 combinations):
  31 redesigned screens on 320x640, 360x760, 412x915 and 844x390 landscape, in EN/FR/AR, at 1.0 and
  1.3x text plus 2.0x on 360x760, with a 34 px bottom inset; no overflow, the primary action
  reachable above the navigation and system inset, RTL direction and single mirroring; Android and
  iOS tap-target, labelled tap-target and text-contrast guidelines on every screen in EN and AR.
- Fixes it found: the keyboard-dismiss wrapper no longer exposes whole screens as an unlabelled
  button; 48 px minimum for the tappable conversation title and Home Explore rows; the route-alert
  switch is labelled; the reviews chevron is mirrored once in Arabic; section-header actions, the
  payment rail row, the dispute header and earnings amounts wrap or scale at 2.0x text; the
  traveler's safety-lock card gets the same "Why the wait?" explainer as the sender's.
- Performance: the `k5_*` budget tests pass unchanged.
- Handoff for the admin console stage: `docs/handoff/STAGE3_MOBILE_UX_TO_ADMIN_CONSOLE_2026-12-17.md`.
