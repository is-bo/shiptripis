# Wassla overview and glossary

Covers: What Wassla is, who uses it, the core product rules, one delivery told end to end with the money, a glossary of every status word an admin meets, what is not in the app, and how the technical pieces fit.
Related files: pricing.md, money.md (payments, refunds, payouts), deliveries.md (deal lifecycle, handover codes), problems-and-disputes.md, trips-and-matching.md (journeys, offers), accounts-and-verification.md, admin-console.md (console pages, roles), settings-and-helper.md, app-walkthrough.md, messages-and-notices.md

## What is Wassla?

- Wassla (older code and docs say "ShipTrip") is a peer-to-peer parcel delivery marketplace.
- A sender posts a parcel (a "delivery request"). A traveler who is already making a trip (a flight, or a drive) offers to carry it. Wassla handles matching, the fixed price, payment, a handover code, a protection period and the traveler's payout.
- The aim is fast, even same-day, delivery. "Same day" is a goal, not a rule: nothing in the app promises or enforces it. The sender sets a deadline and the app checks the traveler's arrival against it.
- V1 is delivery only. The market is EU to Algeria (and within each side). Platform entity is in France.
<!-- src: docs/SHIPTRIP_V1_SPEC.md header (hint only), backend/monolith/apps/trips/transport_rules.py -->

## Who are the actors?

| Actor | Who | Notes |
|---|---|---|
| Sender | A user who posts a parcel and pays | Needs an account. Email verification exists, but the code does not require a verified email before posting or paying. |
| Traveler | A user who posts a journey and carries parcels | Gets paid out. Can be asked for KYC (ID check) and flight proof. |
| Recipient | The person who receives the parcel | Needs NO account. Reached by email. Gives the delivery code to the traveler. |
| Guest payer | Someone other than the sender who pays through a shared link | No account. The link works for 3 days (259,200 s, a Settings value). The page speaks the reader's language. |
| Staff | Admins using the admin console | Five roles, below. |

Staff roles (slugs in brackets):
- Ops [`ops`]: requests, journeys, matches, deals, lifecycle, no-shows, disputes (manage, not resolve), boosts and ratings (view), provider health. Ops cannot open the users list.
- Support [`support`]: read-only on users, requests, journeys, deals, disputes, ratings, audit log; can handle cancellations.
- Finance [`finance`]: payments, refunds, payouts, reconciliation, exports, payout profiles and holds; can resolve disputes.
- Trust / Verification [`trust_verification`]: KYC, flight proofs, evidence, safety review, no-shows, payout identity, payout holds, managing disputes (not resolving), rating moderation, sensitive user data.
- Super Admin [`super_admin`]: every permission, including managing admins and settings.
<!-- src: backend/monolith/apps/admin_panel/permissions.py (fixed in code, not a setting), backend/monolith/apps/core/languages.py -->

## Which countries, languages and currencies?

- Countries: the app offers nineteen launch countries for pickup, delivery and journey stops: Algeria (DZ), France (FR), Spain (ES), Germany (DE), United Kingdom (GB), Portugal (PT), Türkiye (TR), United Arab Emirates (AE), China (CN), Qatar (QA), Saudi Arabia (SA), Canada (CA), United States (US), Morocco (MA), Tunisia (TN), Belgium (BE), the Netherlands (NL), Italy (IT) and Switzerland (CH). Stripe Connect payouts: France, Germany, Spain, Portugal, Belgium, the Netherlands, Italy, United Kingdom, United States, Canada; manual euro payouts by staff: UAE, Türkiye, China, Qatar, Saudi Arabia, Morocco, Tunisia, Switzerland; dinar payouts: Algeria. Road (drive) networks are declared for Algeria and Tunisia, for France, Spain, Germany, Portugal, Belgium, the Netherlands, Italy and Switzerland together, for the United States and Canada, and for Saudi Arabia, Qatar and the United Arab Emirates; Great Britain, Türkiye, Morocco and China have none. Signup asks for no country, so nobody is blocked at signup by country.
- Flights are allowed between any places; drives are only inside one declared road network.
- Languages: English (default), French, Arabic. The Flutter app supports all three, including right-to-left Arabic. Each user has a preferred language used for emails and messages. If a stored value is bad, English is used.
- Currencies: EUR is canonical. All marketplace money is stored as whole cents in EUR. Chargily (Algerian card / Edahabia payments) shows a DZD amount that the server converts from EUR. Seeded rate: 150 DZD per 1 EUR (setting `eur_dzd_rate_micros` = 150,000,000; an operator must keep it current). Minimum Chargily payment 75 DZD. Stripe is used for EUR card payments and EUR payouts.
- Old DZD rows exist from before V1 ("legacy DZD" offers and deals). They are history; new business is EUR.
<!-- src: apps/core/languages.py, apps/trips/transport_rules.py, apps/accounts/serializers.py (SignUpSerializer), mobile/lib/features/location/canonical_place_picker_screen.dart, apps/finance/policy.py, apps/core/migrations/0005_seed_phase3_payment_settings.py; settings: Payments > Chargily -->

## What are the main product rules?

1. EUR is the canonical currency (cents). DZD is only a display conversion at Chargily.
2. The sender proposes first, at one fixed price computed by the server. A traveler cannot start a deal or name a price; the traveler accepts or declines, and a decline closes that parcel for that trip.
3. Boost cannot bypass compatibility. A boost is only extra reward; it never makes an incompatible parcel/journey pair match.
4. Exact locations stay hidden until the deal is funded. Before that, parties see only coarse places and distance bands.
5. The delivery code belongs to the recipient. The traveler cannot retrieve it. After pickup the code is created "buffered" and nobody can see it for 30 minutes (1,800 s, a Settings value, frozen on the deal at funding). Then it is released and the recipient is emailed.
6. Payout protection window is 48 hours (172,800 s, Settings: Payments > Payout) after delivery is confirmed.
7. A dispute freezes the payout while it is `open`, `awaiting_evidence` or `under_review`.
8. Backend state is the truth. The app never shows payment, verification, delivery or payout success on its own.
9. Sea legs exist in code but are switched off by default (`sea_legs_enabled` = false).
<!-- src: apps/core/phase4_policy.py, apps/handover/services.py, apps/finance/policy.py, apps/disputes/models.py, apps/core/marketplace_policy.py -->

## How does one delivery go, with the money?

A worked example. Sender in Paris wants a parcel carried to Algiers. A traveler flies Paris to Algiers.

1. Traveler publishes a journey (legs, dates, optional stops). Publishing needs an approved identity check (KYC) and an approved ticket for every flight and ferry leg, so staff review those first (Verification pages). A published journey goes straight from `draft` to `active`.
2. Sender posts a delivery request. The server fixes one price: a traveler reward (say 16.50 EUR) plus Wassla's commission on top (25%, 2,500 bps, rounded up to a cent = 4.13 EUR), sender total 20.63 EUR. The sender sees price, fee and total before posting and cannot change them. The request starts `awaiting_deposit` ("Payment needed") and is not visible until the whole amount is paid.
3. Sender pays the full posting payment by Stripe (EUR) or Chargily (DZD shown, converted from EUR at a frozen rate). When the provider confirms it, the request becomes `open` and is published. The price is frozen on that payment.
4. Match and offer. Sender asks a traveler to carry the parcel at the fixed price. Offers wait for an answer for 6 hours by default (or until pickup time if sooner). The traveler accepts or declines; there is no counter-offer, and a decline closes that parcel for that trip.
5. Traveler accepts. A deal is created with the frozen terms (reward, fee, Boost, rates). The posting payment is credited to the deal; without a Boost the deal is funded at once. A Boost added after publishing is paid with its commission at acceptance, and the space is held for 1 hour by default (3,600 s, Settings: reservation payment grace). Exact locations unlock at funding.
6. Recipient details are set; deal becomes `pickup_ready`. Pickup cannot be confirmed before that. Sender gives the parcel to the traveler, who confirms pickup with the pickup code: `picked_up`, then at once `in_transit`. The delivery code is created `buffered`.
7. Travel: `in_transit`. The traveler can report leg progress (at the port, departed, arrived).
8. After the 30-minute buffer the delivery code is released; deal is `delivery_ready`. Recipient gives the code, traveler enters it: `delivery_confirmed`, then `protection_window`.
9. Either party can open a dispute from pickup until the 48-hour protection ends (staff cannot open one). If none is open at the end, the deal is `completed` and the payout becomes eligible. Traveler gets 16.50 EUR (plus any boost); Wassla keeps the 4.13 EUR fee.
10. Payout goes to the traveler by Stripe transfer (EUR), manual euro transfer, or a manual dinar settlement (CCP/RIP) that finance records. Automatic Stripe payout is off by default (`auto_stripe_enabled` false).
- Cancel or dispute paths: refund to the sender (full, partial or none), see the disputes and cancellation files.
- Nobody accepts by the deadline: the sender has 7 days to extend the deadline or cancel for a full refund (Wassla's fee included); with no choice the request expires and the posting payment is refunded in full automatically.
- Boost example: boost of 10.00 EUR, Boost commission 25% = 2.50 EUR (its own Settings value, seeded equal to the base 25%). Traveler gets the whole 10.00 EUR extra; sender pays 12.50 EUR extra.
<!-- src: apps/core/business_settings.py (fee = ceil(reward x bps / 10000)), apps/matching/posting_pricing.py, apps/matching/v1_services.py, apps/deals/lifecycle.py, apps/disputes/services.py (_assert_dispute_window_open), apps/trips/services.py (publish), apps/finance/services.py, apps/finance/jobs.py, apps/core/migrations/0004, 0006, 0010 -->

## Glossary: deal statuses (`Deal.status`)

| Code | Meaning |
|---|---|
| `offer_accepted` | Exists in the status list, but a new deal is created straight in `payment_required`. |
| `payment_required` | Waiting for the sender (or guest) to pay the balance. With the fixed price, only a Boost and its commission can be owed here. |
| `funded` | Provider confirmed the money. Exact locations unlocked. |
| `pickup_ready` | Recipient details are on file; ready for pickup. |
| `picked_up` | Traveler confirmed pickup with the pickup code. |
| `in_transit` | Parcel is travelling. |
| `delivery_ready` | Delivery code is released; waiting for the handover. |
| `delivery_confirmed` | Recipient code accepted; parcel delivered. |
| `protection_window` | 48-hour hold after delivery; disputes allowed; payout not yet eligible. |
| `completed` | Closed normally; payout may be released. |
| `cancelled` | Deal cancelled. |
| `expired` | Not paid or not progressed in time. |
| `payment_failed` | In the status list but never set by any code: a failed payment leaves the deal in `payment_required` so the sender can retry. |
| `disputed` | A dispute is active; money frozen. |
| `refunded` / `partially_refunded` | Money went back to the sender in full or in part. |

Other statuses:
- Delivery request: `awaiting_deposit`, `open`, `matched`, `in_transit`, `delivered`, `completed`, `cancelled`, `expired`.
- Match: `pending`, `accepted`, `in_transit`, `delivered`, `completed`, `cancelled`, `expired`.
- Offer: `pending`, `accepted`, `declined`, `withdrawn`, `expired`.
- Deal leg allocation (one slice of a deal per leg): `pending_payment`, `funded`, `in_transit`, `released`, `completed`, `cancelled`.
- Boost today is a plain extra reward amount on the request (smallest non-zero Boost 1.00 EUR, Settings: boost). It has no status, timer or expiry of its own; it is frozen into the deal when an offer is accepted.
- There is no paid boost and no visibility package to buy.
<!-- src: apps/deals/models.py, apps/parcels/models.py, apps/matching/models.py, apps/boosts/models.py (module docstring), apps/core/migrations/0010_seed_j2_boost_commission.py -->

## Glossary: journeys and legs

- Journey: the traveler's whole trip, made of ordered legs (at most 20). Statuses: `draft`, `pending_verification` (in the list, but current code never moves a journey into it), `active` (live), `in_progress`, `completed`, `cancelled`, `expired`.
- Leg: one hop of a journey. Mode: `FLIGHT`, `DRIVE` or `SEA` (sea is off by default; refusal wording "sea legs are not available at the moment").
- Leg progress report: `at_port`, `departed`, `arrived`, given by the traveler or staff. It moves no money and no deal status; it is copied to the deal timeline.
- Proof (flight proof): evidence a leg is real. Status `pending`, `approved`, `rejected`; resubmitting keeps history. Reviewed in the console at Verification > flight proofs.
- Schedule change: the traveler changes times. Statuses `pending_senders`, `applied`, `withdrawn`. Each sender answers `pending`, `accepted`, `declined`. Needed when the new arrival misses the deadline (`deadline`), moves the arrival by more than 360 minutes (`shift`), or moves the pickup (`pickup`). 360 min is a Settings value (marketplace > route change).
- Leg reminders: traveler nudged 30 min after planned departure, 60 min after planned arrival, repeat every 180 min, max 2 repeats (Settings: marketplace > reminders). Only for legs carrying a funded parcel.
<!-- src: apps/trips/models.py, apps/trips/services.py, apps/trips/progress.py, apps/core/marketplace_policy.py -->

## Glossary: money terms

| Term | Meaning |
|---|---|
| Payment order | One amount to collect. Purpose: `posting_deposit` (shown "Posting payment"; the whole fixed price paid before publishing), `deal_balance` (`boost` exists but is not used). Status: `pending`, `partially_paid`, `paid`, `refund_pending`, `partially_refunded`, `refunded`, `cancelled`. |
| Payment attempt | One try to pay an order at a provider. `created`, `checkout_pending`, `processing`, `succeeded`, `failed`, `expired`, `cancelled`. Checkout attempt lives 3600 s (Settings: Payments > Checkout). |
| Provider | Stripe (EUR cards), Chargily (Algerian cards / Edahabia, DZD). A mock provider exists for tests only and is forbidden in production. |
| Refund | Money back. Status `pending`, `processing`, `succeeded`, `failed`. Reasons: request expired unmatched, sender cancelled before acceptance, payment could not be applied, unused part of a posting payment returned, deal cancelled before funding, administrative, deal cancelled after funding, dispute resolution, verified no-show. |
| Ledger | Append-only money journal. Entry kinds: customer payment, posting payment credit (`deposit_credit`), deal funding, boost allocation, refund, payout, correction. |
| Payout | What the traveler receives. Statuses below. |
| Payout method | How a traveler is paid: Stripe connected account or manual settlement. Status `setup_required`, `pending_review`, `ready`, `needs_attention`, `unavailable`, `disabled`. |
| Hold | Money locked for a deal (sender's funds in escrow until release or refund). Also "payout hold" = finance blocks a payout manually. |
| Protection window | The 48 h after delivery confirmation before the payout can be released. |
| Reconciliation | Checking Wassla's records match what Stripe/Chargily say, and fixing differences. Runs as background jobs (provider reconcile, refund reconcile, payout reconcile). |
| Commission | Wassla fee charged on top of the reward (25% seeded, rounded up to a cent). |
| Posting payment | The whole fixed price paid before a request is published; credited to the deal when a traveler accepts; refunded in full, fee included, if the sender cancels before acceptance or the request expires unmatched. The purpose is still stored as `posting_deposit`. |
| Cancellation compensation | If the sender cancels within 24 h of pickup (86,400 s), traveler may get 25% (2500 bps) of the base reward capped at 15.00 EUR, and Wassla keeps its base fee (seeded Settings: cancellation). |

Payout statuses (`Payout.status`):
- `not_eligible`: protection window still open.
- `frozen`: an active dispute holds the money.
- `blocked`: blocked by finance or a failed check.
- `eligible`: window passed, no dispute, books reconcile.
- `scheduled`, `processing`: queued or in flight.
- `sent`: the transfer was made but is not yet settled. For a manual (DZD) payout, finance recorded the transfer with a receipt but did not yet attest it as completed. The traveler's app also shows "On the way" while a Stripe bank payout is in transit.
- `paid`: settled. For a manual payout, finance attested the transfer as completed and the payout was written to the ledger. A genuine bank return can still move `paid` to `failed`.
- `failed`, `cancelled`.
Payout method kinds: `stripe_transfer`, `manual`, `undecided`.
Stripe disbursement (the bank leg of a Stripe payout): `planned`, `committed`, `unknown`, `pending`, `in_transit`, `paid`, `failed`, `canceled`, `returned` (returned after paid).
<!-- src: apps/finance/models.py, apps/finance/payout_models.py, apps/finance/payout_manual.py (confirm), apps/finance/payout_domain.py, apps/finance/payout_mobile.py, apps/core/phase4_policy.py -->

## Glossary: disputes, problems, handover

- Dispute statuses: `open`, `awaiting_evidence`, `under_review`, `resolved`, `closed`. The first three freeze the payout.
- Dispute categories: `not_delivered`, `damaged`, `wrong_item`, `late`, `no_show`, `payment`, `other`.
- Dispute opened by: `sender`, `traveler` or `admin`.
- Dispute resolutions: `full_sender_refund`, `full_traveler_payout`, `partial_split` (fee mode "proportional").
- Evidence kinds: `text` and `photo`. Up to 20 items and 25 MiB each (26,214,400 bytes) by default (Settings: disputes).
- A shipment problem is a report on a delivery. It can be open, escalated, acknowledged or closed. No-shows, refusals, mismatches and parcel incidents go directly to staff. Parcel value claims and their outcomes are separate from financial decisions. See problems-and-disputes.md for the kinds and eligibility rules.
- No-show: one party did not turn up. Staff record who (`sender` or `traveler`); there is no automatic risk scoring. A verified traveler no-show refunds the sender in full by default (staff can override).
- Handover code: pickup code (sender to traveler) and delivery code (recipient to traveler). Length 8 (Crockford base32), 5 wrong tries lock it for 900 s, up to 3 lockouts, then it locks; also at most 12 tries per hour (Settings: handover). Only the sender can ask for a new code. Statuses: `buffered`, `active`, `used`, `locked`, `superseded` (replaced by a rotation), `cancelled`. Attempt results: `succeeded`, `mismatch`, `not_available`, `locked`, `rate_limited`, `not_authorized`, `wrong_state`.
- Ratings: reviews can be left for 14 days (1,209,600 s), comment up to 1000 chars; ratings are revealed by a background job.
<!-- src: apps/disputes/models.py, apps/problems/models.py, apps/problems/services.py (no_show_window), apps/deals/cancellation.py (record_no_show), apps/handover/models.py, apps/core/phase4_policy.py, apps/core/migrations/0006 -->

## Glossary: other terms

- Tracking number: a parcel id like `WSL-7K3M9QXD` ("WSL-" plus 8 characters; no 0, 1, I, L, O, U). Random, identifies a parcel, never grants access. Users may type it in any case, with or without "WSL-".
- Boost: the sender's extra reward on a request to attract a traveler, added after publishing. Traveler receives all of it; commission 25% is added on top. It never overrides compatibility.
- Compatibility: whether a parcel fits a journey (route, dates, weight, deadline). Stored as an immutable snapshot on the match.
- Fixed price: the traveler reward set once by the server from the parcel's route, weight, size and dates, plus Wassla's fee; paid in full before publishing and frozen on the posting payment.
- Business settings revision: the versioned Settings the admin console edits. Each posting payment and deal freezes the values it uses, so later changes do not affect it.
- Scheduled job (obligation): a durable background task (expiries, reminders, payout release, notifications). Statuses `pending`, `running`, `succeeded`, `failed`, `cancelled`.
- KYC: ID check for travelers. Document types `id_card`, `passport`, `driving_license`. Statuses `pending`, `approved`, `rejected`, `expired`.
- AI helper: the admin assistant. Calls are logged and pruned; prepared changes expire.
<!-- src: apps/parcels/tracking.py, apps/matching/posting_pricing.py, apps/kyc/models.py, apps/finance/models.py -->

## What is NOT in the app?

- Professional transporters and courier handoff: not in the app.
- Buying goods on behalf of a sender is outside the app's scope.
- Sea legs: coded but off by default.
- Dynamic surge pricing: none. The fixed price has only a fixed urgency add-on for tight deadlines (see the pricing file).
- Vehicle or transport proof for drive legs: none. Only flight and ferry legs need a ticket proof.
- Staff screen to read chat messages: none.

## How do the technical pieces fit?

- Repository layout: `backend/monolith` (Django), `backend/services` (Go), `mobile` (Flutter app), `web` (static landing site), `docs`, `infra`.
- Django monolith: the brain. Holds all rules, money, deals, admin console and the AI helper API. Source of truth is PostgreSQL.
- Go services: three small helpers (notifications, chat, KYC), plus an email worker. They listen to events Django publishes through Redis; if they are down, Django still works.
- Flutter app: iOS and Android, three languages. Main tabs: Home, Deliveries, Chat, Profile. Notifications live in the header bell. Travelers see My Trips and Carrying inside Deliveries.
- Landing site: static pages (home, terms, privacy, prohibited items, support) in en, fr, ar.
- Admin console: Django pages (overview, AI helper, users, verification (KYC, flight proofs), trust > reviews, requests, journeys, deals, disputes, problem reports, payments, refunds, payouts, ledger, finance dashboard, payouts hub, manual DZD, exceptions, exports, staff, settings, system (jobs, email, geography), audit log, two-step login).
<!-- src: ARCHITECTURE.md, apps/trips/transport_rules.py, apps/matching/pricing.py, backend/services/HANDOVER.md, backend/monolith/config/urls.py, apps/admin_panel/console_urls.py, mobile/lib/features, CLAUDE.md -->

## Not covered here

- Cancellation rules per deal state (see the deals and problems-and-disputes files).
- The full pricing formula for the Wassla minimum and distance bands (see the pricing file).
