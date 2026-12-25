# Wassla Discovery and Professional Delivery Specification

Status: **locked by Ismail on 2026-11-10; four follow-up answers added on 2026-11-11; additions approved by
Ismail on 2026-11-12 (sections 16 to 20, and the no-show reports in section 12); scope narrowed by
Ismail on 2026-11-13 (professional transporters and courier handoff parked, see "Scope change of
2026-11-13" below).** Baseline: `feature/wassla-v3-baseline` at `dd7f820`.
Working branch: `feature/discovery-professional-delivery`.

This document is an addendum to `docs/SHIPTRIP_V1_SPEC.md`. Where the two differ, **this document wins
for the topics it covers**, because the owner explicitly overrode the V1 specification for them. Everything
this document does not mention stays exactly as the V1 specification says.

A rule in this document is a product decision. An agent must not reinterpret, extend or relax one. If a
rule turns out to be impossible or contradictory in the code, stop and report it to the orchestrator; do
not pick a different rule.

---

## Scope change of 2026-11-13

Ismail decided on 2026-11-13 that Wassla is for **fast delivery: urgent parcels, mostly on flights and
drives made the same day**. Three consequences, all his decisions:

1. **Professional transporters are not part of this build.** No business profile, no business
   document check, no Professional Mode, no Pro badge, no manifest dashboard, no ticket exemption.
   They are planned later, on a subdomain of their own.
2. **Custody history and courier handoff are not part of this build.** A parcel is delivered the way
   the V1 specification says: the traveler enters the recipient's delivery code.
3. **"Same day" is the target, not a rule.** The app refuses no trip for its length or its dates.
   Multi-stop routes stay. Sea legs stay as built, behind their switch, which stays off.

The complete text of what was parked (sections 7, 9 and 10, every rule elsewhere that mentioned them,
and their work packages) is kept in
`docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`. **Do not start any of it and do not leave
hooks for it.**
Section numbers are unchanged so that existing references stay valid; a parked section keeps its
heading and says where its text went.

Everything else in this document stands. One number changed for the new target: a proposal waits 6
hours for an answer instead of 48, and never past the pickup time (section 17.1).

The file names and the branch name still say "professional delivery". They are kept because merged
work refers to them.

## 1. What this adds

1. **Home discovery.** Senders see travelers, travelers see senders. Real compatible matches come first,
   then real published trips and open requests, then people who chose to be visible.
2. **Routes for everyone.** Every traveler can publish a multi-stop route
   with flight, road and sea legs, choose capacity per leg, set a price, and pick up and drop off at any
   stop.
3. **Professional transporters.** Parked on 2026-11-13. Not in this build.
4. **Custody and courier handoff.** Parked on 2026-11-13. Not in this build.
5. **Progress and reminders.** Travelers report "at the port", "departed", "arrived". The app asks them
   when they forget. Senders see it in tracking.
6. **Admin control.** One verification inbox, switches for the risky capabilities, pause, suspend and
   hide, all audited with a reason.

Added on 2026-11-12:

7. **Tracking number.** One friendly number per parcel, shown everywhere (section 16).
8. **Proposals that do not hang.** A response deadline with a reminder, and an alert to travelers whose
   trip fits a new parcel (section 17).
9. **No-show reports.** Either side can say "the other person did not come" (section 12).
10. **Reviews.** The comments behind a rating are readable, reportable and moderated (section 18).
11. **Admin security and exports.** Two-step sign-in for staff and finance exports (section 19).
12. **Admin AI helper.** Each admin can connect their own AI assistant to a briefing of their work, with
    their own authority and nothing more (section 20).

## 2. What this overrides in the V1 specification

| V1 specification | Replaced by |
| --- | --- |
| §6: no ferry or sea transport; an Algeria to non-Algeria leg must be FLIGHT | Section 5 below: a `SEA` mode exists for everyone, on admin-managed crossings, behind an admin switch |
| §6 and AGENTS.md: modes are FLIGHT and DRIVE; only flight legs need proof | Section 6: flight **and sea** legs need a ticket proof |
| §10: per-leg capacity is weight only, with a 200 kg ceiling per leg | Section 5.5: weight stays the main capacity; volume and parcel count are optional; the ceiling becomes a typo guard, not a policy cap |
| Home shows only the user's own activity | Section 4: Home also shows discovery |
| Brand note: Railway resources remain in place for compatibility | Hosting is the VPS. Railway deployment files and Railway-only code are removed on this branch (plan package L1A) |

Nothing else is overridden. In particular these stay untouched and every phase must prove it:

- EUR is canonical, in integer cents. DZD is only a Chargily or manual-settlement representation.
- The sender proposes first. Boost never bypasses compatibility.
- Exact locations stay hidden until the deal is funded.
- The traveler can never read the delivery code. It stays locked for 30 minutes after pickup.
- Only the traveler confirms delivery, by entering the recipient's code (V1 §17). The exception once
  planned for courier handoff was parked on 2026-11-13.
- Delivery protection is 48 hours. A dispute freezes the payout. The funded arrival floor still gates payout.
- The platform fee is added on top of the traveler's reward.
- Kaba / ProductRequest stays retired.
- Navigation is Home, Deliveries, Chat, Profile. Notifications live in the bell.
- Backend state is authoritative. The client never fakes payment, verification, delivery or payout.

## 3. Launch scope

- **Countries:** Algeria, France, Spain, Germany, United Kingdom, Portugal, Türkiye, United Arab Emirates, China, Qatar, Saudi Arabia, Canada, United States, Morocco and Tunisia (fifteen). The place catalogue already covers these fifteen.
  Stripe Connect payouts: France, Germany, Spain, Portugal, United Kingdom, United States, Canada; manual euro payouts by staff: UAE, Türkiye, China, Qatar, Saudi Arabia, Morocco, Tunisia; dinar payouts: Algeria.
- **Languages:** English, French, Arabic with right-to-left layout, on every new screen, email and web page.
- **Parked on 2026-11-13** (do not start them, do not leave hooks for them; their text is in
  `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`): professional transporters, the manifest
  dashboard, custody history, courier handoff.
- **Not in this build** (do not start them, do not leave hooks for them): courier company API
  integrations, fleet or vehicle management, recurring routes, business analytics, business logos or
  photo avatars, free-text public bios, insurance or customs document handling.

## 4. Home discovery

### 4.1 Three tiers, in this order

1. **Matches for you.** For a sender: for each of their open requests, the travelers who are really
   compatible, from the existing Find Travelers engine. For a traveler: for each of their active
   journeys, the requests that are really compatible, from the existing compatible-requests engine.
   No second matching implementation may exist. Discovery calls the same functions.
2. **Listings.** For a sender: published journeys ("Trips"). For a traveler: open requests ("Parcels
   looking for a traveler"). These are real, current, server-filtered rows.
3. **People.** Users who opted in to a public profile and who match the viewer's side: a sender sees
   travelers, a traveler sees senders.

A tier with nothing to show renders its designed empty state. It is never filled with fake, sample or
"suggested" data.

### 4.2 What a public card may contain

A card is built by an explicit allowlist serializer. Anything not listed is forbidden.

- **Trip card:** traveler first name and photo (section 21); ID-verified flag; rating and completed-delivery count; ordered stops at **locality level** with transport
  mode per leg, each stop named as a city (see the place-naming rule below); departure and arrival dates; remaining weight
  capacity as whole kilos (the smallest free weight on the legs still ahead, rounded down; owner decision of 2026-11-24,
  replacing the earlier band);
  listed price (per kg and minimum) when set.
- **Request card:** locality of pickup and delivery; item title, category and fragile flag; weight;
  ready window and deadline; offered reward; sender first name and photo (section 21). Nothing the existing
  compatible-requests contract does not already show a matched traveler, and never the recipient.
- **Profile card:** first name and photo (section 21); ID-verified flag; member since (month and year); rating and completed-delivery count; up to three "usual
  routes" the user chose, as locality pairs.

**Place naming (owner's rule, fix plan P2, 2026-11-24): cards show cities; detail pages show the catalogue place; the exact
location only after funding.** Every card and list row (trip, request and profile cards, Find Travelers cards and stops,
route alerts, "Matches for you", the compatible-request rows on a traveler's journey screen) names each place as a city in
every name field: the wilaya in Algeria (a commune without a wilaya parent names nothing), the commune elsewhere with the
German status suffix dropped and the Spanish article put first, and an airport as the city it serves. The one rule lives in
`apps/locations/city_names.py` (`city_name`, and `card_place` for a place summary on a list row); catalogue ids stay. Detail
pages (journey and request detail, the negotiation screen, the schedule-change view), the place picker, the owner's own
screens and the staff console keep the catalogue's `"<name> · <parent>"` label. Exact addresses and preferred map points stay
hidden until funding, unchanged.

Never on any public surface: last name, email, phone, exact address or coordinates, distance or detour
figures, recipient data, document data, payout data, another user's internal ids beyond the opaque id
needed to open the card.

### 4.3 Opt-in

- Public profiles are **off by default**. Home shows a one-time, dismissible card that previews exactly
  what would be visible and offers "Show my profile" and "Not now". It never blocks the screen.
- The choice lives in Profile, under "Public profile", and can be changed at any time. Turning it off
  removes the profile from discovery immediately.
- A published journey and an open request are listed because publishing them is their purpose. The
  publish and post screens say so in one line.

### 4.4 Actions from discovery

- From a trip card, a sender chooses one of their open requests, or creates a new one pre-filled with
  the route. The app then opens Find Travelers for that request with this journey in focus. If the
  server says the pair is incompatible, the screen states the server's reason. The sender still
  proposes first.
- From a request card, a traveler may tap **"I can carry this"** (kept by Ismail on 2026-11-11) when they have a journey the server
  confirms is compatible. This sends the sender one notification that opens Find Travelers with that
  traveler in focus. It is not an offer, carries no price and reserves nothing. Limits: one per journey
  and request pair, and a daily cap per traveler set in policy.
- From a profile card, a viewer may turn on a **route alert**: a notification when that person, or
  anyone, publishes a trip or posts a request on a chosen route. There is no direct message from a
  profile. Chat still begins only inside a match.

### 4.5 Admin

- Staff can hide a public profile with a reason. A hidden profile is invisible in discovery and the
  owner sees a neutral "not currently visible" state.
- Policy switches: listings on or off, profiles on or off.

## 5. Routes for everyone

### 5.1 Stops and legs

- A route is an ordered list of stops. Legs are the segments between consecutive stops. This is the
  existing `Journey` and `JourneyLeg` model.
- A sender's parcel may be picked up at any stop that accepts pickup and dropped off at any later stop
  that accepts drop-off. It uses capacity only on the legs it actually travels.
- Each stop may carry, all optional:
  - "accepts pickup" and "accepts drop-off" (both on by default; the first stop cannot be a drop-off
    and the last stop cannot be a pickup);
  - a handover time window, which must fit between arriving at and leaving that stop;
  - a short handover note, shown **only** to the sender of a funded deal that uses that stop.
- These are available to every traveler.

### 5.2 Modes

`FLIGHT`, `DRIVE`, `SEA`.

- `DRIVE`: allowed inside one road network (Algeria and Tunisia; France, Spain, Germany and
  Portugal; the United States and Canada; Saudi Arabia, Qatar and the United Arab Emirates); Great
  Britain, Türkiye, Morocco and China have none.
- `FLIGHT`: unchanged. Needs airport endpoints and a flight number.
- `SEA`: allowed only between two port cities joined by an **active sea crossing**, and only while the
  admin switch "Sea legs" is on. A sea leg has no flight number.

### 5.3 Sea crossings (the "ports")

- A sea crossing is an admin-managed row: origin port city, destination port city, active or not. Each
  direction is its own row.
- Port cities are ordinary catalogue localities. There is no new place type, so city-identity matching
  is unchanged.
- The initial list is seeded from the table in 5.3.1, which Ismail asked to be researched on
  2026-11-11. Each crossing is seeded in both directions.
- Staff can add, activate and deactivate crossings in the admin Geography area, with a reason, audited.
- Deactivating a crossing, or turning the switch off, blocks new journeys and new offers on journeys
  that use it. It never changes a funded deal.
- The "Sea legs" switch ships **off**. Turning it on is Ismail's decision. The legal and customs
  position for carrying parcels by sea has not been researched by this project.

#### 5.3.1 Initial crossings

Researched on 2026-11-11 from travel news and ferry booking listings for the 2026 summer and the
2026 to 2027 autumn and winter seasons. **The operators' own timetable pages were not opened**, so
this is a list of lines that are reported to run, not a schedule. A crossing only says "a ferry line
joins these two cities". The traveler's ticket, checked for each sea leg, is what proves a sailing.

Seeded **active**, most popular first:

| # | Crossing | Reported operators | Reported service |
| --- | --- | --- | --- |
| 1 | Marseille and Algiers | Algérie Ferries, Corsica Linea, Nouris Elbahr | Year-round; the most frequent line |
| 2 | Marseille and Béjaïa | Algérie Ferries, Corsica Linea | Mainly summer |
| 3 | Marseille and Skikda | Algérie Ferries, Corsica Linea | Summer, some autumn and winter |
| 4 | Marseille and Oran | Algérie Ferries, Nouris Elbahr | Summer, some autumn and winter |
| 5 | Marseille and Annaba | Algérie Ferries | Summer |
| 6 | Valencia and Mostaganem | Baleària | Year-round, up to 4 a week |
| 7 | Almería and Oran | Naviera Armas, Baleària | Year-round, up to 2 a week |
| 8 | Almería and Ghazaouet | Naviera Armas, Baleària | Year-round, up to 2 a week |
| 9 | Alicante and Algiers | Algérie Ferries, Nouris Elbahr | About 2 a month, more in summer |
| 10 | Valencia and Algiers | Baleària | Weekly |
| 11 | Valencia and Oran | Baleària | Weekly |
| 12 | Barcelona and Algiers | Baleària | Weekly |

Seeded **inactive**, because the evidence was a single source or the line is short-season. Staff can
activate one once it is confirmed: Sète and Algiers; Sète and Béjaïa; Sète and Oran; Sète and Skikda;
Sète and Annaba; Alicante and Oran; Barcelona and Oran.

Sources: ulysse.com (ferries Algeria summer 2026), observalgerie.com (Algérie Ferries autumn and
winter 2026 to 2027 bookings, and the Marseille summer line), algerie360.com (September 2026 sailing
changes), ferryhopper.com (Spain to Algeria routes). Lines and seasons change; the admin list is the
place to keep them current.

### 5.4 Distance and pricing for a sea leg

A sea leg's distance is the great-circle distance between the two port cities, the same method as a
flight leg. Pricing bands apply unchanged.

### 5.5 Capacity

- The traveler chooses capacity per leg. There is **no admin capacity cap**, for anyone.
- Weight in kg stays required and is the main capacity. Volume in litres and number of parcels are
  optional per leg.
- The 200 kg per-leg ceiling is replaced by a technical ceiling of 20,000 kg whose only job is to catch
  typos.
- Volume is enforced only when the leg declares a volume **and** the request has dimensions. When the
  leg declares a volume and the request has none, the match is allowed and shows a caveat.
- Parcel count is enforced when declared.
- Capacity is checked before an offer exists and again, under lock, when it is accepted. Overselling
  must stay impossible.

### 5.6 What the traveler accepts

A journey may refuse item categories and may refuse fragile items. The server enforces this in
matching. The default accepts everything the V1 safety rules allow.

### 5.7 Pause

A traveler can pause and resume their own active journey. Staff can pause any journey with a reason.
A paused journey is not discoverable and accepts no new offers. Funded deals continue normally.

## 6. Verification and proof

| | Every traveler |
| --- | --- |
| Identity | Existing ID check (KYC) |
| Flight leg | Ticket proof for each flight leg |
| Sea leg | Ticket or booking proof for each sea leg |
| Road leg | No proof |

- Nobody is exempt from a ticket proof. The exemption for verified professionals was parked on
  2026-11-13 with section 7.
- The single place that answers "is this leg's proof requirement satisfied" is one backend function.
  No other code may decide it by comparing a mode.

## 7. Professional transporters

**Parked on 2026-11-13. Not in this build.** The full text of this section (7.1 to 7.4) is in
`docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.

## 8. Pricing

- Every traveler **may** set a price on a journey: a price per kg and a
  minimum per parcel, in EUR. Both or neither.
- For a given request, the **listed price** is the largest of: price per kg times the request's
  chargeable weight (rounded up to a cent); the traveler's minimum per parcel; Wassla's own minimum
  for that match.
- Find Travelers shows the listed price. The sender's offer is pre-filled with it and can be sent in
  one tap.
- The price stays negotiable. The sender may offer less. The traveler accepts, declines or counters.
  The existing offer flow is unchanged.
- **Wassla's admin-controlled minimum always applies.** An offer below it is refused exactly as today.
- The fee is added on top exactly as today. The sender sees the full total before paying.
- A traveler may change the price of an active journey. It affects only offers created afterwards.
  Existing offers and deals keep their snapshot.
- A journey with no price behaves exactly as today.

## 9. Manifest dashboard (verified professionals)

**Parked on 2026-11-13. Not in this build.** The full text of this section is in
`docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.

## 10. Custody, courier handoff and final delivery

**Parked on 2026-11-13. Not in this build.** The full text of this section (10.1 to 10.4) is in
`docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.

What holds in this build: **final delivery is the V1 rule and nothing else.** The traveler enters the
recipient's delivery code. Nobody else can confirm a delivery, and nothing in sections 11 or 12 marks
a parcel delivered.

## 11. Progress updates and reminders

- For every traveler. Per leg: "departed" and "arrived"; for a sea leg also "at the port".
- A report is a traveler's statement. It appears in the sender's tracking for every funded parcel on
  that leg, labelled "reported by the traveler". It changes no deal status and moves no money.
- **Reminders.** When a leg that carries at least one funded parcel passes its planned departure with
  no "departed" report, the app asks "Did you depart from {city}?". Same for arrival. The traveler
  answers in one tap from the notification, the bell inbox or Home. "Not yet" asks again later. The
  number of repeats and the delays are admin settings, with a small default.
- Reminders always appear in the bell inbox and on Home. Closed-app push uses Firebase (Android) and
  APNs through Firebase (iOS), as today. Nothing else depends on Firebase.

## 12. Problems and route changes

- A traveler or sender can report a problem on a parcel: sender unavailable, traveler did not come,
  recipient unavailable, parcel does not match, parcel damaged, trip cancelled or delayed (a flight,
  a drive or a crossing), customs delay, other. The three courier kinds were parked on 2026-11-13.
- A problem is recorded, the other party is notified, and serious kinds go to staff. Reporting a
  problem never changes a deal's status. Money consequences come only through the existing dispute and
  cancellation rules.
- **No-show reports (added 2026-11-12).** From the agreed pickup time until the pickup is confirmed,
  the traveler can report "the sender did not come" (kind: sender unavailable) and the sender can
  report "the traveler did not come". The button is on the delivery screen and needs one tap and an
  optional note. The other person is notified at once and can answer in chat or report their own side.
  Both kinds go to staff at once. Staff decide; only staff record a no-show, through the existing
  no-show action with its existing money rule. A report alone refunds nothing, cancels nothing and
  marks nobody. One open no-show report per person per delivery.
- **Route changes.** A traveler may change the times of an active journey. Wassla lists the affected
  parcels, notifies their senders and keeps the original schedule on record. A change that would miss a
  parcel's deadline, or move its arrival by more than the policy threshold, needs the sender's
  agreement; a sender who does not agree may cancel, and that cancellation is treated as caused by the
  traveler under the existing cancellation rules (confirmed by Ismail on 2026-11-11). Adding or
  removing stops on an active journey is not part of this build.
  - "Moved" is measured against **what that sender last agreed to**, not against the schedule of the
    moment, so several small changes cannot add up to a large one unnoticed.
  - For a parcel **not yet collected**, a change that moves the time at its pickup stop by more than
    the same threshold, or to before the pickup time the two people agreed, also needs the sender's
    agreement.
  - For a parcel **already collected**, the sender can no longer cancel, so they are not asked: they
    are told at once, with the old and new times, and can report a problem or open a dispute as
    today. Such a parcel never holds a change back. The arrival agreed at funding stays the one that
    protects them.
  - A flight or sea leg whose times change has its ticket checked again, exactly as when a route is
    edited before publication: until staff approve it the trip takes no new proposals; funded
    deliveries continue.

## 13. Admin

- **One verification inbox** with two tabs and counters: ID, and Tickets (flight and sea). One review
  screen for both: approve, ask for more, reject with a reason. (The Professional tab was parked on
  2026-11-13.)
- **No per-corridor or per-capability approval.** No per-route approval.
- **Switches** (versioned settings, changed with a reason): sea legs; discovery listings; discovery
  profiles; reminder timings; the daily "I can carry this" cap; traveler price bounds. Sea legs ship
  **off** and are turned on by Ismail. Everything else ships on. The switches once planned for courier
  handoff and professional applications do not exist in this build.
- **Controls:** pause any journey; hide any public profile; activate or deactivate a sea crossing.
- **Visibility:** for any deal, the progress reports, problems and route changes.
- Every staff action writes an audit entry with actor, target, before, after and reason. Staff cannot
  edit a delivery or payment state except through the same guarded transitions the product uses.
- Added on 2026-11-12: search by tracking number on every list (section 16); a queue of reported
  reviews (section 18); two-step sign-in and finance exports (section 19); the AI helper (section 20).

## 14. Experience standard

Every new screen and page must have a designed state for: loading, empty, error with retry, offline,
validation, permission denied, and "feature switched off". Every one must work in English, French and
Arabic, right-to-left, on a small phone, with the keyboard open, and without overlapping the bottom
navigation or the system gesture area. Actions a traveler performs standing next to a vehicle need
large targets and as little typing as possible. Server-authored reasons are shown; the client never
invents one.

## 15. Glossary for agents

| Product word | In the code |
| --- | --- |
| Route, trip | `trips.Journey` with ordered `trips.JourneyLeg` |
| Stop | A leg endpoint; position 0 is the first leg's origin, position k is leg k-1's destination |
| Parcel, shipment, booking | `deals.Deal` (after acceptance); `parcels.DeliveryRequest` (before) |
| Ticket proof | `trips.JourneyLegProof` |
| ID check | `kyc.KycSubmission`, owned at runtime by the Go kyc service |
| Wassla minimum price | `PricingQuote.minimum_reward_eur_cents` from `apps/matching/pricing.py` |
| Fee | `calculate_offer_economics` in `apps/core/business_settings.py` |
| Switches and settings | `core.BusinessSettingsVersion.policy`, a new `marketplace` section |
| Delivery confirmation | `deals.lifecycle.apply_delivery_confirmed` |

---

# Additions approved on 2026-11-12

Sections 16 to 20 were approved by Ismail on 2026-11-12, after a review of the app against the
"cahier des charges" of 11 November 2026. They follow the same rule as the rest of this document: a
rule here is a product decision. Section numbers 1 to 15 are unchanged so that existing references
stay valid.

## 16. Tracking number

- Every delivery request gets **one tracking number when it is created**: `WSL-` followed by 8
  characters taken from `23456789ABCDEFGHJKMNPQRSTVWXYZ` (no 0, 1, I, L, O or U, so it can be read
  aloud and typed without mistakes). Example: `WSL-7K3M9QXD`. It is random, unique, never changed and
  never reused.
- It is the parcel's number for its whole life. The request, its proposals, the delivery, its
  payments, refunds, payout, disputes and problems all show the same
  number. A request that reopens after a cancelled delivery keeps its number.
- It **replaces the `ST-<id>` reference** in every email, page and screen. No other human-facing
  reference for a parcel exists. Payment references stay what they are.
- Who sees it: the sender from creation; the traveler once a proposal exists between them; the
  recipient in the delivery-code email; staff everywhere. It is **never on a
  public discovery card** and never on the page a relative pays from.
- It identifies; it never authorises. Knowing a number opens nothing. There is no public "track by
  number" page in this build.
- When someone types it (admin search), case, the `WSL` prefix and the hyphen are optional.

## 17. Proposals that do not hang

### 17.1 Response deadline and reminder

- Every proposal and every counter-proposal has a **response deadline**: the time it was sent plus a
  number of hours set in policy (**default 6**, changed from 48 on 2026-11-13 for urgent delivery), or
  **the time the traveler is due to collect the parcel on that trip, if that comes first**. A proposal
  never outlives the pickup it is about. Both people see "Answer by {day, time}".
- The person who must answer gets **one reminder** before the deadline (**default 1 hour before**,
  changed from 12). No reminder is sent when the whole delay is shorter than that.
- At the deadline an unanswered proposal **expires**. It can no longer be accepted, refused or
  countered. Both people are told. The sender is free to propose to someone else.
- Expiry is neutral: nothing was reserved, no money moves, and it leaves no mark on either person.
- The server refuses an answer from the deadline on, whether or not its timer has run yet.
- Switch: response deadline on or off, with the two delays. It ships on. Off means new proposals have
  no deadline; proposals that already have one keep it.

### 17.2 Alert when a parcel fits a trip

- When a request becomes open, Wassla finds the published trips that are **really compatible**, with
  the existing engine and no second one, and tells each of those travelers once: "A parcel fits your
  trip {from} to {to}".
- The notification opens the request's public preview with that trip in focus, where the traveler can
  tap "I can carry this" (section 4.4). **The sender still proposes first.** The alert is not an offer
  and reserves nothing.
- It carries only what the public request card shows (section 4.2).
- Limits, all in policy: at most 30 travelers per request, best ranked first; at most 5 such alerts per
  traveler per day; never twice for the same request and trip. It follows the traveler's "marketplace
  activity" notification choice.
- A traveler who would also receive a route alert (section 4.4) for the same request receives only
  this one.
- When a trip goes live, by hand or by itself after the last approval, its traveler is told how many
  open requests already fit it: one alert for all of them, once per trip, "3 parcels fit your trip"
  (Ismail, 2026-12-25). It opens the parcels that fit that trip. Direct fits only, and the same
  notification choice and switch.
- Switch: on or off. It ships on.

## 18. Reviews, reports and moderation

- Wherever a card shows a person's rating (section 4.2), the viewer can open that person's **reviews**:
  for each rating that is already revealed, the score, the tags, the comment, the month and year, and
  whether a sender or a traveler wrote it. The author's name is not shown.
- The blind rule is unchanged: a rating appears only once both sides have rated or the rating period
  has ended. Ratings are still never edited or deleted.
- Anyone signed in who can read a review may **report it once**, with a reason (offensive, contains
  personal information, not about this delivery, untrue, other) and an optional note. The rated person
  can report from "My ratings".
- Staff see reported reviews in a queue and decide, with a reason, audited:
  - **dismiss** the report;
  - **hide the comment**: the score and tags still count; the text is replaced by "Comment removed by
    Wassla";
  - **remove the rating**: it leaves every public average, count and list.
  A decision can be reversed by staff.
- The author is never told who reported. The reporter sees only "received" then "reviewed".
- The rated person still sees a removed rating in "My ratings", marked "Removed by Wassla, not
  counted".

## 19. Admin security and exports

### 19.1 Two-step sign-in for staff

- Every staff account signs in with its password **and a 6-digit code from an authenticator app**.
  There is no SMS or email code.
- The first sign-in after this ships forces enrolment: a QR code and the same key as text, a code to
  confirm, then 10 one-time recovery codes shown once.
- Until the second step is done in the current session, no console page, no technical admin page and
  no staff API answers.
- Five wrong codes lock the second step for 15 minutes. A code cannot be used twice.
- A Super Admin can reset another admin's second step, with a reason, audited; that admin enrols again
  at their next sign-in. A server command does it for the last Super Admin.
- A **fresh code** (entered in the last 10 minutes) is asked before: creating an AI helper key,
  changing a staff role, inviting staff or sending a new invitation link, opening or closing a staff
  account, resetting someone's second step.
- It cannot be switched off from the console. Only a server setting for local development relaxes it,
  and production refuses to start with that setting off.

### 19.2 Finance exports

- Finance can download, for a date range of at most 366 days: **Transactions** (one line per captured
  payment and one per refund), **Commissions** (one line per funded delivery: traveler reward, Wassla
  fee, sender total, refunds, fee kept) and **Payouts**.
- Amounts are the recorded ones, never recalculated: euros with two decimals and a currency column, and
  the dinar amount when the payment or payout used the Algerian rail.
- Each line carries the tracking number, the references, dates, statuses, whether the owner or a guest
  paid, and the people's internal ids and names. Never an email, a phone, an address, a bank detail or
  document data.
- A new permission, "export finance data", held by Finance and Super Admin. Every export is audited
  with its kind, range and number of lines.
- The format is CSV that opens correctly in Excel, with cells protected against spreadsheet formulas.

## 20. Admin AI helper

### 20.1 What it is

An admin can connect an AI assistant of their own (for example Claude Code or Antigravity) to
Wassla. The assistant reads a briefing of that admin's work, explains what needs doing and gives the
link to the console page for each item. It acts as that admin, with exactly that admin's rights at the
moment of each call: never more, and less where this section says so.

### 20.2 Keys

- Each admin has their own keys, created from the "AI helper" card on the console home page. A key is
  shown **once**; Wassla keeps only a scrambled form of it.
- **Read key:** expires **8 hours after it is created, even if it is in use**. The admin can create a
  new one at any time; that stops the previous one.
- **Change key:** created on demand, lasts **30 minutes**. The duration is a setting (5 to 60
  minutes).
- Creating either key needs a fresh two-step code (section 19.1).
- A key stops working at once when: it expires; the admin stops it; a new key of the same kind is
  created; the admin's account is deactivated or banned; the AI helper switch is turned off.
- Rights are read from the admin's role **on every call**. A role change applies to the next call.

### 20.3 What the helper can read

- The work list, queues and records the admin's role may open in the console.
- For each item: status, age, amounts, the tracking number and other references, the next step, and
  the console link.
- A person appears as first name, last initial and internal id, with a link to their console page.
- **Never sent to the helper, whatever the admin's role:** identity documents, tickets, business
  documents or any file or file link; document numbers; dates of birth; email addresses; phone numbers;
  exact addresses and coordinates; bank and payout details; pickup and delivery codes; any key, token
  or password; chat messages.
- Text written by users (a dispute description, a problem note, a parcel title, a review) is sent only
  on a record's detail, shortened, and always labelled as untrusted user text. It is never in the
  briefing.
- Work that needs eyes on a document (identity, ticket and payout-method reviews) is reported as a
  count with a link. The helper cannot decide it.

### 20.4 What the helper can change

- With a read key: nothing.
- With a change key, **directly**: add an internal note to a delivery, a dispute or a person;
  acknowledge a reported problem.
- With a change key, **prepared only**: the helper prepares the action; nothing happens until the admin
  opens the console, reads the summary and confirms. This covers: request a refund; change a dispute's
  status or resolve it; record a no-show; ban or unban a user; hide or show a public profile; pause or
  resume a journey; activate or deactivate a sea crossing; retry or
  resolve a background job; retry a payout; moderate a review.
- A prepared action is valid for 24 hours, is checked again when the admin confirms, and runs through
  the same guarded action as the console button, with the admin's rights at that moment.
- **Never through the helper, not even prepared:** staff accounts, roles and invitations; business
  settings and switches; AI helper keys; two-step settings; revealing bank details; any review that
  needs a document; the manual dinar payout steps.

### 20.5 The briefing

- One call returns the admin's work for now: each queue they may see, how many items wait, how long the
  oldest has waited, how urgent it is, what to do, and the console link. It also lists the queues that
  are clear, so "nothing to do" and "not checked" never look the same.
- The server decides the order and the urgency. The helper only words it.
- The console home page shows the same list, from the same code, for admins who use no AI.
- **How-to answers.** The helper can also ask Wassla "how does this admin do X?". Wassla answers with
  the tasks that admin's role allows, each as a few plain steps and the console link. The steps are
  written once on the server, so the assistant never makes up a procedure.

### 20.6 Safety and record

- Every change made or prepared through the helper is in the admin audit log as that admin, marked
  "via AI helper", with the key used.
- Every call is recorded (time, key, address, result) and kept 30 days. The admin sees their own
  recent calls on the AI helper page.
- A key is sent only in the request header, over HTTPS. Calls are rate limited per key.
- The helper's interface describes itself (what this admin may read and do, and the rules above), so
  the instructions given to the assistant stay short.

### 20.7 The skill

A short instruction file ("skill") tells the assistant how to use the helper. It must be simple enough
for a small, fast model to follow, and its answers simple enough that someone new to the console can
do the work. It never contains a key or a server address.

- The admin starts it by typing **`/wassla`** and pasting what the console's "Copy" button gives them:
  one line with the address and the key. That is the whole setup.
- **Nothing after the key:** the assistant gives the briefing.
- **Something after the key:** the assistant does that instead: answers "how do I ...?", explains one
  parcel, person or payment, or prepares a change.
- For the rest of the conversation the admin just asks; the key is not pasted again until it expires.
- Ismail asked for the skill to be drafted on 2026-11-12, before the helper exists. The draft is in
  `docs/admin-helper-skill/`. It is checked against the real helper, and proven, in the last package.

### 20.8 Switch

AI helper on or off, with the key durations, the validity of prepared actions and the rate limit. It
ships on. Turning it off stops every key at once.

## 21. Profile photos

Added by Ismail on 2026-11-24 after his phone test ("Is there no option for profile pictures? Add it."),
reversing plan decision 5.1b. Fix plan P3A (server) and P3B (app). The rule lives in
`apps/accounts/photos.py`.

### 21.1 The member's photo

- **Optional.** A member may add one photo, replace it and remove it, from Profile. Nobody is asked
  for one, and the ID-check selfie is never used as one. The picture at the top of Profile is the
  control (Ismail, 2026-12-02, N-01): tapping it offers taking a photo, choosing one, and, when there is
  a photo, viewing and removing it; there is no separate photo block.
- **Accepted:** JPEG, PNG or WebP, at most 10 MiB, its type read from the bytes. Anything else is
  refused with a stable code: `profile_photo_media_type_unsupported` (also a file that cannot be decoded
  or claims more than 40 million pixels), `profile_photo_too_large`, `profile_photo_missing`, and
  `profile_photo_storage_unavailable` when storage cannot take it. A banned or deactivated account
  cannot add one (`account_inactive`), and can always remove its photo.
- **The server never keeps the uploaded file.** It turns the picture upright from its orientation tag,
  crops the centred square, resizes it to 512 by 512 pixels and writes a new JPEG with no metadata: no
  location, camera, time, profile or comment. The upload is read in memory only, never written to disk.
  The image is stored privately, under a random name that never contains the member's id.
- **No staff check before it shows** (Ismail, 2026-11-24). A valid photo is visible at once.
- Replacing or removing a photo, or deleting the account, deletes the stored image. The delete is a
  durable background job that retries until storage confirms it, and never deletes an image a photo
  still uses.

### 21.2 Who sees it

- **Everyone who sees the person's first name**, people without an account included (Ismail,
  2026-11-24): trip, request and profile cards, the person page, the member's own profile preview, route
  alerts that follow a person, Find Travelers, "Matches for you", both parties of a proposal (the
  delivery screen reads its counterparty from the proposal), the journey detail and list, and chat:
  the chat list and the chat header show the other person's photo (`counterparty_photo` on
  `GET /api/chat/threads`). A blocked or closed thread keeps the photo, because it keeps the name; the
  "Blocked people" list shows none, and messages and chat events carry none (no signed address ever
  enters a message payload or a published event).
- Each of those carries `photo`: `{"url", "version"}` or null (`sender_photo` and `traveler_photo` on a
  proposal, `traveler_photo` on a journey). The address is signed when the page is read and expires after 30 minutes
  (`PROFILE_PHOTO_URL_TTL_SECONDS`); nothing caches it. The app caches the image by `version`, which
  changes with every upload.
- A photo of a banned, deactivated or deleted account is never shown.

### 21.3 Removal by Wassla

- Staff with the capability "moderate profile photos" (granted where ID review is: Trust /
  Verification and Super Admin) remove a photo from the console person page, with a reason. The member
  is shown that Wassla removed it and the reason (`GET /api/me`, `photo.state = "removed"`). Everyone
  else sees no photo. The removal writes the audit log with actor, person, before, after and reason.
- The member may add a different photo afterwards.
- **Races are decided by the version.** The removal names the photo the operator was shown. If the
  member replaced it in the meantime, nothing is removed and the operator looks again; a removal that
  lands first deletes the image, and a later upload is a new photo.
- The AI helper never carries a photo, and removing one is on its "never" list.
- There is no "report this photo" for now: the existing reports carry a chat message or a review only.
  A member can block a counterparty from the chat or write to support.

## 22. Partial matches and the sender's own parcel update (Ismail, 2026-12-01)

This section overrides sections 4.1 and 4.4 where they say "really compatible" and "confirms is
compatible", and replaces package M3 of the phone test 2 plan (browse-only other departures).

- **What is listed.** Find Travelers, "Matches for you" and a traveler's compatible requests list, after
  every direct fit, the trips that would fit if the sender changed their own parcel: the same route with
  other pickup dates or deadline, or another stop of the trip in the same country as the parcel's city
  (direction kept, closest first). Each is labelled with what would change. Every other check (capacity,
  verification, tickets, item, stop options, a stop whose handover time is over, pause) still hides the
  trip, and Boost bypasses nothing.
- **Who changes what.** The sender updates their own open parcel in one tap: the city, the ready window
  or the deadline the row names, then proposes as usual. The parcel stays the single source of truth.
  Payment, deposit, Boost amount, codes, tracking and payout are unchanged. The sender's pending
  proposals on that parcel are withdrawn, because they were made on the old route or dates.
- **What stays exact.** A proposal, a quote, an acceptance and a trip-fit alert need a direct fit.
- **"I can carry this"** may be sent on a direct fit or a partial match; the traveler is told the
  sender will need to change their parcel first.
- **Dates.** A trip fits when the parcel can be handed over while the traveler is at the pickup stop and
  inside the sender's ready window; a trip that leaves after "ready until" fits when the handover
  happens before it leaves.
- **The one distance shown** is the straight-line gap between the parcel's city and the trip's stop,
  two named catalogue cities, in whole kilometres. Section 4.2's ban on distance and detour figures
  still holds for everything else.

## 23. Negotiation and the traveler's payout currency (Ismail, 2026-12-01)

- **The sender still proposes first.** The traveler accepts, declines or proposes another price; a
  counter-offer carries a price only, never a message, another city or other dates.
- **A payout currency before a price is agreed.** While payout profiles are on, a traveler who has
  not chosen a payout currency cannot propose another price, and no offer can be accepted for them,
  by either side (`payout_preference_required`). Only the currency is asked for: bank details, the
  DZD profile and a Stripe account can come later. The sender's proposals are never refused for it.
- **Every refusal says what is wrong, who must act and how.** The traveler is sent to their payout
  methods; the sender is told their choices (another traveler, or cancel for a full deposit refund).
- **Left to the payments series:** separating agreement from payment readiness, Stripe Connect and
  payouts, and the future rule that a DZD deposit is kept by Wassla against its fee while a EUR
  traveler is paid in full, without the sender paying twice. Nothing may be added before then that
  blocks that rule; the agreed price stays in EUR and the deposit keeps its own currency and rate.

## 24. Deposits in another currency, leftovers and boosts (Ismail, 2026-12-02)

- **A deposit in another currency pays Wassla's fee.** When the sender's posting deposit was paid in
  a currency the traveler does not accept, the deal is still accepted. The deposit is credited only
  against Wassla's fee (the platform fee plus the boost fee), never against the traveler's price;
  the sender pays the rest on the traveler's rail and the traveler is paid in full. The original
  payment is never changed or relabelled.
- **The unused part of a deposit goes back to the sender**, in the currency it was paid, at the rate
  of that payment, once the deal is paid. Card refunds are automatic; dinar refunds wait in the
  staff refund queue (Chargily has no refund API). This also covers a same-currency deposit larger
  than the agreed total. No credit is kept for a later parcel and the fee is not raised for it.
- **The exchange rate stays the one staff set in the console**, frozen on each payment; a refund
  uses the rate of the payment it returns. Wassla never converts money between currencies.
- **Boost (updated 2026-12-18).** The sender prepays extra reward and commission in the
  posting currency. Section 30 describes increases, acceptance and refunds.
- **Euro payout setup can wait (Ismail, 2026-12-04).** Once the traveler chooses euros, either
  party can accept an offer and the sender can pay before the traveler connects Stripe. The
  payout waits for a ready account and the usual release checks. Dinar payouts need no Stripe account.

## 25. Documents, faster posting and trip times (Ismail, 2026-12-02)

- **Documents carry no weight, size or description.** The sender of documents enters none of them;
  the server refuses a weight (`documents_have_no_weight`) or a size (`documents_have_no_dimensions`)
  sent with documents. Wassla stores, prices and counts documents at the policy weight step (0.5 kg),
  the price any item up to 0.5 kg already had: no new pricing or capacity rule. The apps show
  "Documents" instead of a weight. The photo and the five safety declarations stay required.
- **Posting from a trip uses the searched part of the trip**, never dates taken from the trip. Quick
  chips (trip stops, recent cities, pickup and deadline periods) only fill editable fields and add no
  matching rule. Unfinished input is kept on the phone for the same account until it is posted or
  cleared.
- **A parcel is timed at its places** (2026-12-02): its pickup window is entered and shown on the
  pickup city's clock and its deadline on the delivery city's, on every screen and search card.
- **Trip legs are timed at their places.** Each departure, arrival and handover window is shown and
  entered in its own stop's time zone (per date, daylight saving included). A journey length is real
  elapsed time, so the arrival is the departure instant plus the length, read at the arrival stop.
  Transfer chips set the next departure after the previous arrival. A later leg that overlaps an
  earlier one is marked and only moved when the traveler taps "Recalculate from the arrival";
  publishing an overlapping journey stays refused.
- **Request times are unchanged:** pickup windows and deadlines stay on the phone's own clock.

## 26. Trip details and a compact Home (Ismail, 2026-12-02)

- **A trip reads as an itinerary.** Both trip sheets (a listing, and a Find Travelers row) show the
  traveler once in a compact panel, then a vertical line of stops: each city, its departure, arrival
  and transfer time on that city's own clock (the trip card and the Find Travelers route now carry
  each stop's `time_zone`, a city-level fact), the mode and length of each leg, and a date only where
  the local day changes. "Post a parcel for this route" stays pinned at the bottom of the listing
  sheet. When only part of the trip carries the parcel, that part is marked ("Your parcel boards
  here", "Your parcel gets off here") and the rest stays visible; a partial match also names the
  sender's own route.
- **Home has one primary action:** the pinned "Send a parcel" (or "Add a journey") button. Empty
  sections no longer repeat it. This replaces 4.1's "designed empty state" for **Matches for you**
  when the member has nothing posted: the section is then absent, because the member's own section
  already says nothing is posted. Trips (or parcels) leaving soon come before the member's own
  section and scroll sideways, one card and a peek of the next.

## 27. Payment recovery and unpaid parcels (Ismail, 2026-12-02)

- **A payer is never trapped on an open checkout.** A checkout link is always `https` (Chargily's
  `http` test link is upgraded on the server). The phone opens it in the browser app, then in an
  in-app browser tab, still the provider's own page. An open checkout is one card, "Your payment is
  waiting", with Continue payment, Start over and the other rails; after a failed open it says so
  and also offers "Copy payment link". **Start over** closes the old checkout at its provider first
  and opens a new one; a payment taken or settling through the old checkout is never replaced.
- **Boost is offered only after publication** (`open`), before the deadline and acceptance.
  An unpaid posting shows payment and cancellation actions. A pending Boost checkout leaves
  the paid amount, ranking and traveler offer unchanged until the server confirms payment.

## 28. Offer price buttons and repeat offers (Ismail, 2026-12-02)

- **Choosing a price never reloads the screen.** The minimum and recommended prices stay on screen
  while the sender adjusts; only the totals refresh, after a short pause, and an older answer never
  replaces a newer price. The buttons step €1 and repeat when held; the amount can be typed. The
  server checks the final amount.
- **One waiting offer per parcel and trip.** A sender who already has an offer waiting with a trip
  for this parcel sees "Offer sent" with the amount and "View offer", never a second "Make an offer".
  They may **raise** it: a strictly higher amount replaces the waiting offer (the old one is
  `superseded`) and the traveler is told once. Same or lower is refused.
- **After a decline, only a higher offer**, and at most two declines per parcel and trip; the trip is
  then shown as "Declined" with no button. When declining a sender's offer the traveler may tick "No
  more offers for this parcel", which closes it at once. Another trip or another parcel starts fresh.
  Counter-offers are unchanged ("Answer counter-offer").

## 29. "What's inside?", sizes and the price explanation (Ismail, 2026-12-02)

- **The description is optional for every category.** The sender states "What's inside?" (the title,
  required) and may add a note for the traveler. The five safety declarations and the prohibited-items
  rule are unchanged.
- **A box or electronics must state its size** (length, width and height, or a Small 30 × 20 × 15 cm /
  Medium 40 × 30 × 20 cm preset); the server refuses it without one (`dimensions_required`). Clothing and
  other give a size only when packed in a box; documents never do. This replaces the V1 rule that
  dimensions are optional for every parcel.
- **Volumetric divisor 6,000** (replacing the V1 specification's 5,000), a console setting. Pricing
  weight is the larger of the real weight and length × width × height ÷ divisor, rounded up to the
  weight step; it feeds Wassla's minimum and a traveler's per-kg price. **It never reduces a trip's
  capacity**, which counts the real weight only.
- **The price says why.** When the size decides the price, the sender and the traveler are told
  "Counts as 5 kg because of its size (actual weight 2 kg)". Before accepting, the traveler sees what is
  inside, the weight, the size, the fragile flag and the sender's note on the offer. Public cards are
  unchanged (section 4.2).

## 30. Fixed price, paid in full before posting (Ismail, 2026-12-16)

Overrides sections 8, 23, 24 (first two bullets), 27 (deposit wording) and 28 wherever they speak of
a negotiated price, a counter-offer, a raise, a traveler's listed price or a deposit.

- **One fixed price.** The traveler's reward is the formula's suggested price (section 8's
  recommended price, without a detour, since no trip is known at posting) for the parcel's own route,
  weight, size and dates. Wassla's fee goes on top. The sender sees the total before posting and
  cannot change it (what each side sees: section 32). The price is frozen on the posting payment: a later change
  to the commission or the formula never restates it.
- **Paid in full before posting, no deposit.** The request is published only once the whole amount is
  paid (card in euros, or dinars at the console rate, frozen per payment). When a traveler accepts,
  the deal is funded from the posting payment and all confirmed Boost payments.
- **Pay before Boost takes effect (Ismail, 2026-12-18).** After publishing, the sender can
  add or increase a Boost. The sender picks what they pay for it in all (section 32) and pays only
  the increase, on the posting rail at its frozen rate. The first paid Boost fixes the commission rate for increases. A paid Boost cannot
  be lowered, removed or cancelled separately. Only verified payment changes the ranking
  and traveler total. Acceptance credits that money once. Funded settlement rules still apply.
- **No negotiation.** The sender asks a traveler to carry the parcel at the fixed price; the traveler
  accepts or declines. Declining closes that parcel for that trip. There are no counter-offers, no
  raises and no traveler-listed prices; "I can carry this" stays a signal of interest.
- **A city can move within its country, at the same price.** After posting the sender may change
  dates and the deadline, and may move pickup or delivery to another city in the same country to fit
  a trip (a partial match); the price stays exactly what they paid, with no extra charge and no
  refund of any difference (Ismail, 2026-12-17); weight, size and countries never change (cancel and
  post again).
- **How far a city can move** (Ismail, 2026-12-23). A move is refused (`route_too_far`) when the
  formula's reward for the new cities is more than 25% above the reward the sender paid for a parcel
  inside one country, or more than 50% above for a parcel between two countries. The dates never count.
- **A banned traveler's payouts wait** (Ismail, 2026-12-23). Every payout not yet sent is held when the
  account is banned, until staff release it or restore the account.
- **A traveler is paid in the currency the sender paid.** A traveler can carry a paid parcel only if
  they accept that payout currency (`payment_currency_not_accepted` otherwise, shown before the
  sender asks). Section 24's fee-only credit for another currency is gone with the deposit.
- **Nobody by the deadline.** The sender is told and chooses: a new deadline (the request stays
  published and its paid Boost continues for free) or cancel for a full refund of the posting
  payment, every paid Boost and all fees. After 7 days without a choice the same refund starts
  automatically. Money already returned or reserved for refund is counted only once.
- **No cash option** (Ismail, 2026-12-16 19:17).

## 31. A different parcel at pickup (Ismail, 2026-12-24)

When the parcel is not the one in the sender's photo, the traveler refuses it or takes it anyway.

- **Take it anyway.** The traveler takes a new photo, says what changed (packaging, number of items,
  weight, another item) and agrees: "I looked inside. I agree to carry this parcel as it is in my
  photo, and I'm responsible for it until it's delivered." The sender must then confirm the new photo
  on their phone; until they do, the pickup code is neither shown nor accepted. From then on the new
  photo is the one that counts. Both photos, the agreement and the times are kept for a dispute.
- The price does not change.
- **It can only be refused** when it is forbidden, when Wassla must approve that kind of item first, or
  when it is more than 1 kg heavier than posted.
- **Refuse it.** The traveler gives a reason and a photo that only staff see. The delivery stays open:
  the sender can bring the right parcel, and the same pickup code works.
- **A proven refusal.** When staff see in the photo that the parcel was not the one posted, the
  delivery ends with the money of a late sender cancellation, however early it is: 25% of the base
  reward to the traveler (at most €15), Wassla keeps its fee, the sender gets the rest. If the
  traveler cancels first, the sender gets a full refund and the traveler is not paid.

## 32. Each side sees its own amount (Ismail, 2026-12-25)

- **The sender sees what they pay**, one total, and what comes back to them. Never Wassla's fee, its
  rate, or what the traveler is paid. When a cancellation or a refusal keeps part of the money, they
  see "You paid", "Not refunded" and "Back to you", without how the kept part is shared.
- **The traveler sees what they are paid.** Never the sender's total or Wassla's fee.
- The server leaves these amounts out of what it sends, so the app cannot show them
  (`apps/core/party_money.py`). The staff console keeps the whole split.
- **A Boost costs the amount the sender picks.** €5 picked is €5 paid: €4 goes to the traveler and
  €1 to Wassla, at the 25% rate. The minimum and maximum are set on the traveler's part.
- The Terms of Service keep the sentence that Wassla adds a fee: French law (consumer code,
  article D111-8) asks a marketplace to say so on a page anyone can open.
