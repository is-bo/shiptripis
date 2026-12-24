# Wassla L-Series Progress

The shared record for every agent working on `feature/discovery-professional-delivery`.
Rules for this file: `docs/WASSLA_DISCOVERY_PRO_PLAN.md` section 1.8. In short:

- **Read this file first**, the board and every handoff block above your package.
- **The board is edited only by the orchestrator**, on the integration branch.
- **Each agent fills in only its own handoff block**, inside its own pull request.
- Statuses: `not_started`, `in_progress`, `in_review`, `changes_requested`, `merged`, `blocked`, and
  `parked` (not part of this build; never picked up).

When Ismail says "start", the orchestrator follows plan section 1.0: resume anything unfinished,
otherwise take the first `not_started` package whose dependencies are all `merged`.

## Board

| Package | What | Model | Effort | Status | Branch | Pull request | Merge commit | Phase doc |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| L0 | Spec and plan | | | merged | | | see git log for `docs/WASSLA_DISCOVERY_PRO_PLAN.md` | |
| L1A | Backend cleanup, including Railway removal | Opus | high | merged | `claude/project-thread-po89ml` | #22 | `345849b` | `docs/PHASE_L1A_BACKEND_CLEANUP.md` |
| L1B | Mobile and docs cleanup | Sonnet | medium | merged | `claude/project-thread-y61pdg` | #23 | `ae412a3` | |
| L2A | Discovery backend and marketplace policy | Opus | high | merged | `claude/project-thread-jms2kh` | #24 | `46682bc` | `docs/PHASE_L2A_DISCOVERY_CONTRACT.md` |
| L2B | Discovery on Home (mobile) | Sonnet | high | merged | `claude/project-thread-qu26fd` | #25 | `c2e279f` | `docs/PHASE_L2B_DISCOVERY_HOME.md` |
| L3A | Routes for everyone, backend | Opus | xhigh | merged | `claude/project-thread-bl54yl` | #26 | `b10cda8` | `docs/PHASE_L3A_ROUTES_BACKEND.md` |
| L3B | Routes for everyone, mobile and admin screens | Sonnet | high | merged | `claude/project-thread-52tsvf` | #28 | `edb94d7` | `docs/PHASE_L3B_ROUTES_MOBILE_ADMIN.md` |
| L4A | Traveler pricing, backend | Opus | high | merged | `claude/project-thread-q374r4` | #29 | `5014497` | `docs/PHASE_L4A_TRAVELER_PRICING_BACKEND.md` |
| L4C | Housekeeping: test time limit and ferry distance cleanup | Opus | high | merged | `claude/project-thread-a448wo` | #30 | `c360dcf` | `docs/PHASE_L4C_HOUSEKEEPING.md` |
| L4B | Traveler pricing, mobile | Sonnet | medium | merged | `claude/project-thread-fyrhxt` | #31 | `c685db0` | `docs/PHASE_L4B_TRAVELER_PRICING_MOBILE.md` |
| L11A | Tracking number, backend | Opus | high | merged | `claude/project-thread-5otrp2` | #32 | `1021c89` | `docs/PHASE_L11A_TRACKING_NUMBER.md` |
| L11B | Tracking number, mobile | Sonnet | medium | merged | `claude/project-thread-14swqv` | #33 | `75640c0` | `docs/PHASE_L11B_TRACKING_NUMBER_MOBILE.md` |
| L5A | Progress updates and reminders, backend | Sonnet | medium | merged | `claude/project-thread-lsol7m` | #34 | `73d5169` | `docs/PHASE_L5A_PROGRESS_UPDATES_BACKEND.md` |
| L5B | Progress updates and reminders, mobile | Sonnet | medium | merged | `claude/project-thread-s4d2gr` | #35 | `c078060` | `docs/PHASE_L5B_PROGRESS_UPDATES_MOBILE.md` |
| L6A | Verification inbox (ID and Tickets) and removal of the parked switches | Opus | high | merged | `claude/project-thread-eqdiqe` | #36 | `a4f72db` | `docs/PHASE_L6A_VERIFICATION_INBOX.md` |
| L9A | Problems and route changes, backend | Opus | high | merged | `claude/project-thread-qpwihm` | #37 | `9ceb40e` | `docs/PHASE_L9A_PROBLEMS_ROUTE_CHANGES.md` |
| L9B | Problems and route changes, mobile | Sonnet | medium | merged | `claude/project-thread-18lfzs` | #38 | `b00260b` | `docs/PHASE_L9B_PROBLEMS_ROUTE_CHANGES_MOBILE.md` |
| L12A | Proposal deadline and trip-fit alerts, backend | Opus | high | merged | `claude/project-thread-ef7f2z` | #39 | `05ab258` | `docs/PHASE_L12A_PROPOSAL_DEADLINE_TRIP_FIT.md` |
| L12B | Proposal deadline and trip-fit alerts, mobile | Sonnet | medium | merged | `claude/project-thread-y6l5b8` | #40 | `8f81454` | `docs/PHASE_L12B_PROPOSAL_DEADLINE_MOBILE.md` |
| L13A | Reviews, reports and moderation, backend | Opus | high | merged | `claude/project-thread-aa9nb5` | #41 | `2624cdf` | `docs/PHASE_L13A_REVIEWS.md` |
| L13B | Reviews, mobile | Sonnet | medium | merged | `claude/project-thread-j3f6qz` | #42 | `c5ec718` | `docs/PHASE_L13B_REVIEWS_MOBILE.md` |
| L14 | Staff two-step sign-in and finance exports | Opus | high | merged | `claude/project-thread-udx9bx` | #43 | `15d5f9e` | `docs/PHASE_L14_ADMIN_SECURITY_EXPORTS.md` |
| L15 | AI helper: keys and read access | Opus | xhigh | merged | `claude/project-thread-jm20wy` | #44 | `db32121` | `docs/PHASE_L15_ADMIN_HELPER_READ.md` |
| L16 | AI helper: changes | Opus | xhigh | merged | `claude/project-thread-3u61hb` | #45 | `a3449e1` | `docs/PHASE_L16_ADMIN_HELPER_CHANGES.md` |
| L17 | AI helper skill | Sonnet | medium | merged | `claude/project-thread-iwy8i6` | #46 | `8b6a4fd` | `docs/PHASE_L17_ADMIN_HELPER_SKILL.md` |
| L18A | Loose ends before acceptance, backend (added 2026-11-15, plan 5.1f) | Opus | high | merged | `claude/project-thread-bh970p` | #47 | `7ad5f36` | `docs/PHASE_L18A_LOOSE_ENDS_BACKEND.md` |
| L18B | Loose ends before acceptance, mobile | Sonnet | medium | merged | `claude/project-thread-x6y8b6` | #48 | `1e8bb46` | `docs/PHASE_L18B_LOOSE_ENDS_MOBILE.md` |
| L10 | Final acceptance (runs last, after L18B) | Opus | high | merged | `claude/project-thread-0b81ct` | #49 | `464fe51` | `docs/PHASE_L10_FINAL_ACCEPTANCE.md` |
| L19 | Findings of final acceptance (added 2026-11-15, plan 5.1g) | Opus | high | merged | `claude/project-thread-gz2i0k` | #51 | `bfecca1` | `docs/PHASE_L19_ACCEPTANCE_FINDINGS.md` |

**Fixes after the phone tests (on `main` since 2026-11-16).** The 2026-11-24 fix plan (P-series)
and the phone test 2 plan (`docs/WASSLA_PHONE_TEST_2_PLAN.md`: G1, N1, N2, F1, F2, M1, M2, A1, M3).
Nothing below is deployed yet; the live server runs `5ee8cd2`. Second passes are by Astra 6.2.

| Package | What | Model | Effort | Status | Branch | Pull request | Merge commit | Phase doc |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P1 | Build log says whether Google sign-in is offered | Sonnet | medium | merged | `claude/p1-google-signin-build-state` | #60 | `9266f89` | `docs/PHASE_P1_GOOGLE_SIGNIN_BUILD_STATE.md` |
| P4 | Space left shows real kilos | Sonnet | medium | merged | `claude/p4-space-left-kilos` | #61 | `f1475a2` | `docs/PHASE_P4_SPACE_LEFT_KILOS.md` |
| P2 | Cards show cities, detail pages the catalogue place | Opus | high | merged | `claude/p2-public-city-names` | #62 | `5cb73b7` | `docs/PHASE_P2_PUBLIC_CITY_NAMES.md` |
| P3A | Profile photos, server side | Opus | high | merged | `claude/p3a-profile-photos` | #64 | `4d65629` | `docs/PHASE_P3A_PROFILE_PHOTOS.md` |
| P3C | Chat photos, server side | Sonnet | high | merged | `claude/p3c-chat-photos` | #65 | `f039f67` | `docs/PHASE_P3C_CHAT_PHOTOS.md` |
| P3B | Profile photos in the app | Opus (lead) and DeepSeek | high | merged | `claude/project-thread-lis0py` | #92 (supersedes #66) | `89475b0` | `docs/PHASE_P3B_PROFILE_PHOTOS_APP.md` |
| G1 | Guest checkout without a browser-session dependency | Opus | xhigh | merged | `claude/g1-guest-checkout-csrf` | #67 | `42499f4` | `docs/PHASE_G1_GUEST_CHECKOUT_CSRF.md` |
| M1 | Missing route stops get their own rejection reasons | Opus | xhigh | merged | `claude/m1-route-stop-reasons` | #68 | `da475ec` | `docs/PHASE_M1_ROUTE_STOP_REASONS.md` |
| F1 | Payout setup availability and actions, server | Opus | xhigh | merged | `claude/f1-payout-availability` | #69 | `96880bc` | `docs/PHASE_F1_PAYOUT_AVAILABILITY.md` |
| N1 | Ask for notifications once on first open | Sonnet | high | merged | `claude/n1-notification-first-open` | #71 | `df18e81` | `docs/PHASE_N1_NOTIFICATION_FIRST_OPEN.md` |
| N2 | Name the ticket decision in the bell | Sonnet | medium | merged | `claude/n2-ticket-decision-bell` | #70 | `ec24abc` | `docs/PHASE_N2_TICKET_DECISION_BELL.md` |
| F2 | Payout history and method setup on the phone (after F1, P3B) | Opus | high | merged | `codex/f2-payout-screens` | #83 | `055cd91` | `docs/PHASE_F2_PAYOUT_SCREENS.md` |
| M2 | Route and date failures explained on the phone (after M1, P3B) | Opus | high | merged | `claude/project-thread-3m2jy2` | #86 | `3eed2ac` | delivered by M4, `docs/PHASE_M4_MATCHING_FIXES.md` |
| A1 | Offer a route alert after an empty search and after posting | Sonnet | high | not_started | | | | |
| M3 | Other departure cities, browse only (after A1, M2) | Opus | high | parked | | | | replaced by M4 (owner decision of 2026-12-01: the sender updates their own parcel) |
| M4 | Matching fixes: pickup dates, partial matches, "I can carry this" | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-3m2jy2` | #86 | `3eed2ac` | `docs/PHASE_M4_MATCHING_FIXES.md` |
| O | Offer acceptance and price negotiation (O-01 to O-03; O-01 partly, rest in the payments series) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-g2k67t` | #88 | `bde60b0` | `docs/PHASE_O_SERIES_OFFERS.md` |
| P | Payments: switching method, deposits in another currency, payout account code (P-01 to P-07) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-vzmv4o` | #89 | `784136c` | `docs/PHASE_P_SERIES_PAYMENTS.md` |
| S/T | Parcel posting and trip creation: documents, faster posting, leg durations, transfers and time zones (S-01, S-02, T-01, T-02) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-ex9ycr` | #90 | `ac110c2` | `docs/PHASE_ST_SERIES_POSTING_AND_TRIPS.md` |
| UI | Interface polish: trip details itinerary, readable selected chips, edge-to-edge carousels, compact Home (UI-01 to UI-04) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-ph5nzq` | #91 | `4462986` | `docs/PHASE_UI_SERIES_INTERFACE.md` |
| PT | A parcel's times on its cities' clocks: pickup window, deadline and search cards | Opus (lead) and DeepSeek | max | merged | `claude/parcel-city-times` | #93 | `404808f` | `docs/PHASE_PT_PARCEL_CITY_TIMES.md` |
| PT-2 | A deal's times on its cities' clocks: deal route, handover windows, schedule changes | Opus (lead) and DeepSeek | max | merged | `claude/deal-city-times` | #94 | `78b91b9` | `docs/PHASE_PT_PARCEL_CITY_TIMES.md` |
| P2 | Payment recovery and unpaid parcels: Chargily checkout, Start over, Boost only once published (N-02, N-06) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-eqb2s0` | #95 | `28dff95` | `docs/PHASE_P2_PAYMENT_RECOVERY.md` |
| U2 | Profile photo managed from the Profile card's picture; push diagnosed as switched off on the server (N-01, N-10) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-h0g1au` | #96 | `35555af` | `docs/PHASE_U2_PROFILE_PHOTO_AND_PUSH.md` |
| O2 | A steady offer price (EUR 1 steps, hold to repeat, no reload) and one offer at a time per traveler: view, raise, higher after a decline (N-05, N-07) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-l9yv45` | #97 | `91f8667` | `docs/PHASE_O2_OFFER_PRICE_AND_REPEAT_OFFERS.md` |
| S2 | "What's inside?" instead of a required description; size asked for boxes and electronics (Small, Medium, Exact); divisor 6,000 on the console; the price explains a size-priced parcel; the offer shows what is inside and its size (N-03, N-04) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-3dho8e` | #98 | `1b130f2` | `docs/PHASE_S2_SIZES_AND_PRICING.md` |
| T2 | Which routes a trip carries (presets and per-pair ticks), the airport picker opening on the city's airports, and "biggest parcel I accept" on trips (N-08, N-09) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-80uago` | #99 | `438e0e6` | `docs/PHASE_T2_ROUTES_AIRPORTS_AND_SIZE.md` |
| Money | Launch blockers M1 to M7 (refunds read back, awards paid, payout after Stripe setup, two-currency split, no bank payout past a failed slice, crash recovery, failed provider reads) and the refund policy of 2026-12-03 | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-p14zi0` | #102 | `d971746` | `docs/PHASE_MONEY_LAUNCH_BLOCKERS.md` |
| Security | Launch blockers S1 to S6 (staff powers only through the console, ID photos never overwritten, Django 5.2 and patched libraries with scans in CI, media deleted after 90 days, technical admin for the owner only, no decision on one's own case) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-l3bb3a` | #103 | `f19ba61` | `docs/PHASE_SEC_SECURITY_BLOCKERS.md` |
| Bookings | Launch blockers B1 to B9 (a payment funds a deal only while it still can, deposits only while the parcel waits, the deposit refund waits for an unpaid deal, worker recovery after a database restart, alerts off the server, code lockout, nearby airports, admin route fields) | Opus (lead) and DeepSeek | max | merged | `claude/project-thread-gy30cc` | #106 | `946e81b` | `docs/PHASE_BOOKINGS_LAUNCH_BLOCKERS.md` |
| R4B | Euro payment before Stripe payout setup | Codex | | merged | `codex/euro-pay-before-setup` | #142 | `0ca9aee9` | `docs/PHASE_R4B_EURO_PAYOUT_SETUP.md` |
| R4D | Account verification and staff access | Codex | | merged | `codex/staff-access` | #143 | `15304667` | `docs/PHASE_R4D_STAFF_ACCESS.md` |
| R4C | Parcel and evidence privacy | Codex | | merged | `codex/parcel-privacy` | #144 | `2409c923` | `docs/PHASE_R4C_PARCEL_PRIVACY.md` |
| R4E | Recovery during service outages | Codex | | merged | `codex/server-resilience` | #147 | `38de5b89` | `docs/PHASE_R4E_SERVER_RESILIENCE.md` |
| R4H | Uploads, connection recovery, checkout and inbox | Codex | | merged | `codex/mobile-recovery` | #145 | `a3099bc3` | `docs/PHASE_R4H_MOBILE_RECOVERY.md` |
| R4F | Counteroffers and deadlines | Codex | | merged | `codex/offer-deadlines` | #148 | `0c865f7d` | `docs/PHASE_R4F_OFFER_DEADLINES.md` |
| R4J | Repository and workflow safeguards | Codex | | merged | `codex/repository-hygiene` | #150 | `510d1c38` | `docs/PHASE_R4J_REPOSITORY_HYGIENE.md` |
| R4I | Payout delay and exchange rate safeguards | Codex | | merged | `codex/console-guards` | #149 | `db7df889` | `docs/PHASE_R4I_CONSOLE_GUARDS.md` |
| R4L | Recipient email, route controls and payment messages | Codex | | merged | `codex/app-strings` | #154 | `ca588a26` | `docs/PHASE_R4L_RECIPIENT_AND_TRIP_CHOICES.md` |
| R4M | Back navigation from notifications | Codex | | merged | `codex/notification-back` | #152 | `3f7b4ee6` | `docs/PHASE_R4M_NOTIFICATION_BACK.md` |
| R4A | Staff refunds and dinar refund totals | Codex | | merged | `codex/staff-refunds` | #146 | `32fb06d5` | `docs/PHASE_R4A_STAFF_REFUNDS.md` |
| R4K | Parcel draft recovery and duplicate prevention | Codex | | merged | `codex/parcel-drafts` | #151 | `240519c1` | `docs/PHASE_R4K_PARCEL_DRAFTS.md` |
| R4G | Traveler confirmation after a Boost reduction | Codex | | merged | `codex/boost-confirmation` | #156 | `c34700a4` | `docs/PHASE_R4G_BOOST_CONFIRMATION.md` |
| R4N | Rescheduled pickup, ticket review and trip cancellation | Codex | | merged | `codex/schedule-safety` | #153 | `18eda6c6` | `docs/PHASE_R4N_SCHEDULE_SAFETY.md` |
| R4O | Replacement Stripe accounts and bank event ordering | Codex | | merged | `codex/payout-destination` | #155 | `722ebf30` | `docs/PHASE_R4O_PAYOUT_DESTINATION.md` |
| B3 | Refusal at pickup, incidents and parcel value claims without automatic money changes | Codex | | merged | `codex/parcel-incidents` | #157 | `e48b1ca2` | `docs/PHASE_B3_INCIDENTS.md` |
| B2 | Retention settings and automatic purge | Codex | | merged | `codex/case-retention` | #158 | `31b39b07` | `docs/PHASE_B2_RETENTION.md` |
| B1 | Plan staged account deletion with limited access for open cases | Codex | | merged | `codex/staged-deletion-plan` | #159 | `bd1d6dba` | `docs/PHASE_B1_STAGED_DELETION.md` |
| Review 1 | Staff refund identity and automatic returns | Codex | | merged | `codex/refund-request-identity` | #162 | `2db58f2d` | `docs/PHASE_REVIEW_REFUND_IDENTITY.md` |
| Review 2 | Apply the remaining deposit after a partial refund | Codex | | merged | `codex/deposit-remainder` | #163 | `8dd633b0` | `docs/PHASE_REVIEW_PARTIAL_DEPOSIT.md` |
| Review 3 | Reopen bank checks and protect unsettled cases | Codex | | merged | `codex/bank-wakes-retention` | #164 | `a2a3f280` | `docs/PHASE_REVIEW_BANK_WAKES.md` |
| Review 4 | Keep payout confirmations valid through routine checks | Codex | | merged | `codex/lasting-payout-confirmation` | #165 | `a51325bd` | `docs/PHASE_REVIEW_PAYOUT_CONFIRMATION.md` |
| Review 5 | Allow incident reports during and after disputes | Codex | | merged | `codex/incident-dispute-window` | #166 | `3b1b0366` | `docs/PHASE_REVIEW_INCIDENT_WINDOW.md` |
| Review 6 | Enforce the 90-day retention minimum | Codex | | merged | `codex/retention-minimum` | #167 | `ca70f88b` | `docs/PHASE_REVIEW_RETENTION_MINIMUM.md` |
| Review 7 | Keep card evidence through the chargeback window | Codex | | merged | `codex/card-evidence-window` | #168 | `6f1dd7e6` | `docs/PHASE_REVIEW_CARD_WINDOW.md` |
| Review 8 | Manage preservation orders in the console | Codex | | merged | `codex/preservation-orders` | #169 | `a24256c3` | `docs/PHASE_REVIEW_PRESERVATION_ORDERS.md` |
| Review 9 | Keep held files from blocking cleanup | Codex | | merged | `codex/fair-media-purge` | #170 | `f3268ff4` | `docs/PHASE_REVIEW_FAIR_PURGE.md` |
| Review 10 | Retain audited dinar payout details | Codex | | merged | `codex/dzd-retained-details` | #171 | `a2648403` | `docs/PHASE_REVIEW_DINAR_DETAILS.md` |
| Review 11 | Bound identity photo uploads and decoding | Codex | | merged | `codex/kyc-photo-size` | #172 | `b117a7ab` | `docs/PHASE_REVIEW_KYC_IMAGE_SIZE.md` |
| Review 12 | Freeze pickup at acceptance | Codex | | merged | `codex/accepted-pickup-time` | #173 | `16732330` | `docs/PHASE_REVIEW_PICKUP_TIME.md` |
| Review 13 | Keep one parcel draft open | Codex | | merged | `codex/single-parcel-form` | #174 | `5d2498d6` | `docs/PHASE_REVIEW_SINGLE_FORM.md` |
| Review 14 | Sweep every payout and secure bank retries | Codex | | merged | `codex/bank-retry-reconciliation` | #175 | `36bb994f` | `docs/PHASE_REVIEW_BANK_RETRY.md` |
| Review 15 | Verify Google identity again before deletion | Codex | | merged | `codex/google-deletion-proof` | #176 | `9afaa687` | `docs/PHASE_REVIEW_GOOGLE_PROOF.md` |
| Review 16 | Protect legitimate sign-ins and retire old staff sessions | Codex | | merged | `codex/account-access-and-returns` | #177 | `d031006e` | `docs/PHASE_REVIEW_ACCESS_AND_RETURNS.md` |
| Review 17 | Lock a dispute before accepting uploaded evidence | Codex | | merged | `codex/close-evidence-race` | #178 | `92d4a67a` | `docs/PHASE_REVIEW_DISPUTE_UPLOAD.md` |
| Review 18 | Protect evidence access during settings failures | Codex | | merged | `codex/staff-evidence-fallback` | #179 | `2206dd30` | `docs/PHASE_REVIEW_STAFF_EVIDENCE.md` |
| Review 19 | Keep recipient email ownership private | Codex | | merged | `codex/neutral-recipient-error` | #180 | `adb06323` | `docs/PHASE_REVIEW_RECIPIENT_PRIVACY.md` |
| Review 20 | Explain photo and retention rules in all three languages | Codex | | merged | `codex/retention-copy` | #181 | `c67ba2b3` | `docs/PHASE_REVIEW_RETENTION_COPY.md` |
| Review 21 | Specify restricted account access and unresolved cases | Codex | | merged | `codex/staged-deletion-boundaries` | #182 | `7eb5450e` | `docs/PHASE_REVIEW_DELETION_PLAN.md` |
| Final 1 | Require fresh email proof after repeated failed sign-ins and resets | Codex | | merged | `codex/sign-in-email-challenge` | #183 | `b76b1ba5` | `docs/PHASE_FINAL_EMAIL_CHALLENGE.md` |
| Final 2 | Require a stable request ID for every staff refund | Codex | | merged | `codex/require-refund-request-id` | #184 | `8155b091` | `docs/PHASE_FINAL_REFUND_REQUESTS.md` |
| Final 3 | Verify all 14 checks on the combined branch | Codex | | merged | `codex/combined-ci-check` | #186 | `7c56eb7c` | `docs/PHASE_FINAL_COMBINED_CI.md` |
| Final 4 | Bound routine polling of confirmed bank settlements | Codex | | merged | `codex/bound-settled-payout-sweep` | #187 | `72e248a7` | `docs/PHASE_FINAL_PAYOUT_SWEEP.md` |
| Final 5 | End chargeback protection after a loss | Codex | | merged | `codex/close-lost-chargebacks` | #188 | `aba67d89` | `docs/PHASE_FINAL_CHARGEBACK_CLOSURE.md` |
| Final 6 | Offer the incoming route in an existing parcel form | Codex | | merged | `codex/offer-existing-parcel-route` | #189 | `395f611b` | `docs/PHASE_FINAL_PARCEL_ROUTE.md` |
| Review A1 | Keep pending payout deadlines when the sweep runs | Claude | | merged | `codex/preserve-pending-payout-jobs` | #191 | `2b8af157` | `docs/PHASE_FINAL_PAYOUT_DEADLINES.md` |
| Review A5 | Recover the agreed pickup of older deals at funding | Claude | | merged | `codex/recover-agreed-pickup-at-funding` | #192 | `6e3c2285` | `docs/PHASE_FINAL_PICKUP_AT_FUNDING.md` |
| Review A7 | Refresh a replacement payout account before the traveler confirms | Claude | | merged | `codex/refresh-replacement-account` | #195 | `aaaeff72` | `docs/PHASE_FINAL_REPLACEMENT_REFRESH.md` |
| Review A4 | Release closed chargeback holds for retention and audited staff clearance | Claude | | merged | `codex/closed-dispute-holds` | #194 | `385ce6b4` | `docs/PHASE_FINAL_CLOSED_DISPUTE_HOLDS.md` |
| Review A2 | Keep unknown payouts unknown after a credentials error | Claude | | merged | `codex/keep-unknown-payout-replays` | #193 | `6d566afa` | `docs/PHASE_FINAL_UNKNOWN_PAYOUT_REPLAYS.md` |
| Review A3 | Surface bank payouts Stripe created but we could not bind | Claude | | merged | `codex/surface-bank-binding-failures` | #196 | `92641f59` | `docs/PHASE_FINAL_UNBOUND_BANK_PAYOUTS.md` |
| Review A6 | Apply the member no-show window to staff | Claude | | merged | `codex/enforce-staff-no-show-window` | #197 | `1c4b074d` | `docs/PHASE_FINAL_STAFF_NO_SHOW_WINDOW.md` |
| Review A8 | Merge the mobile design system with Bold Text intact | Claude | | merged | `ui/wassla-design-system` | #190 | `df1dcd88` | `docs/PHASE_FINAL_TYPOGRAPHY_WEIGHTS.md` |
| Review A9 | Release payout holds from the Stripe payout page and keep stuck payouts visible | Claude | | merged | `codex/review-followups` | #199 | `ebe8a137` | `docs/PHASE_REVIEW_A9_HOLDS_AND_NO_SHOW_NOTE.md` |

**Before the console redesign (18–20 December 2026).** These changes merged into
`codex/wassla-next`. See the [release handoff](handoff/FINAL_PRE_REDESIGN_2026-12-20.md) for
pending approvals, migrations and app compatibility.

| Package | What | Model | Effort | Status | Branch | Pull request | Merge commit | Phase doc |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Member reset | Exclude staff from public password reset | Astra | | merged | `codex/member-reset` | #226 | `c92f5ccf` | [Member reset](PHASE_MEMBER_PASSWORD_RESET.md) |
| Boost app | Review and pay for a Boost or its increase before it applies | Astra + DeepSeek | | merged | `codex/boost-app` | #227 | `2e1ab903` | [Boost checkout](PHASE_BOOST_APP.md) |
| Paid Boost | Confirm payment before ranking and reward increases | Astra + DeepSeek Flash | max | merged | `codex/boost-server` | #228 | `77b143ab` | [Paid Boost](PHASE_PAID_BOOST.md) |
| Immediate staff alerts | Email staff when new cases reach their queues | Astra + DeepSeek Flash | max | merged | `codex/immediate-staff-alerts` | #229 | `34a215b2` | [Work emails](PHASE_IMMEDIATE_STAFF_ALERTS.md) |
| Parcel catalogue | Use the server catalogue for multi-product declarations and matching | Astra + DeepSeek Flash | max | merged | `codex/parcel-catalogue` | #230 | `35fe6a43` | [Catalogue](PHASE_PARCEL_CATALOGUE.md) |
| Parcel approval | Hold flagged paid parcels for staff review and refund rejections | Astra + DeepSeek | | merged | `codex/parcel-approval` | #231 | `7d1acc14` | [Paid review](PHASE_PAID_PARCEL_APPROVAL.md) |
| Parcel picker | Declare products, upload proof and show approval states in the app | | | merged | `codex/parcel-picker` | #232 | `1a7474e4` | [Picker](PHASE_PARCEL_PICKER.md) |
| Parcel proof and weights | Collect required proof before payment and count one envelope per parcel | Astra + DeepSeek Flash | | merged | `codex/parcel-proof-weights` | #233 | `9b0ecdb1` | [Proof and weight](PHASE_PARCEL_PROOF_WEIGHTS.md) |
| Setup prompts | Suggest usual routes, route alerts and traveler ID when relevant | | | merged | `codex/setup-prompts` | #234 | `ec22f541` | [Setup prompts](PHASE_SETUP_PROMPTS.md) |
| Catalogue console | Manage categories, destinations, proof, approval and weight rules | Astra + DeepSeek Flash | max | merged | `codex/catalogue-console` | #235 | `2a9417c1` | [Staff editor](PHASE_PARCEL_CATALOGUE_CONSOLE.md) |
| Product descriptions | Add optional private descriptions without changing quantity or line totals | Astra + DeepSeek Flash | max | merged | `codex/product-descriptions` | #237 | `bbb0f157` | [Descriptions](handoff/PRODUCT_DESCRIPTIONS.md) |
| Trip product preferences | Set category defaults and per-type exceptions on trips, checked at matching and final acceptance | Astra + DeepSeek Flash | max | merged | `codex/trip-product-preferences` | #238 | `8bf85674` | [Trip preferences](handoff/TRIP_PRODUCT_PREFERENCES.md) |
| Localized places | Refresh place names on active screens when the app language changes | Astra + DeepSeek Flash | max | merged | `codex/localized-place-labels` | #240 | `e806da76` | [Place refresh](handoff/LOCALIZED_PLACE_REFRESH.md) |
| Staff recovery | Recover staff passwords through the private console while retaining two-step sign-in | Astra + DeepSeek Flash | max | merged | `codex/staff-recovery` | #241 | `b549c06e` | [Staff recovery](handoff/STAFF_RECOVERY.md) |
| EUR bank PDF | Accept PDF bank evidence for manual euro payouts | Astra + DeepSeek Flash | max | merged | `codex/eur-bank-pdf` | #242 | `b38961b1` | [Bank PDF](handoff/EUR_BANK_PDF.md) |
| Route alert offers | Offer opt-in route alerts after publishing trips and paid parcels | Astra + DeepSeek Flash | max | merged | `codex/post-alerts` | #243 | `db8b5744` | [Route alerts](handoff/ROUTE_ALERT_OFFERS.md) |
| Unsent manual payouts | Correct unsent manual payouts and restore the amount owed to the traveler | Astra + DeepSeek Flash | max | merged | `codex/manual-unsent` | #244 | `094b94e0` | [Unsent payouts](handoff/UNSENT_MANUAL_PAYOUTS.md) |
| Unused server code | Remove five unused backend definitions and stabilize listing privacy fixtures | Astra + DeepSeek Flash | max | merged | `codex/safe-unused-server` | #245 | `65140087` | [Server cleanup](handoff/UNUSED_SERVER_CODE.md) |

**Staff console redesign on `codex/wassla-next`**

| Package | What | Model | Effort | Status | Branch | Pull request | Merge commit | Phase doc |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Console 1 | 98 existing routes and 19 queues | Astra | high | merged | `codex/admin-console-audit` | [#247](https://github.com/is-bo/shiptripis/pull/247) | `a3584acf` | [Audit](PHASE_ADMIN_CONSOLE_1_AUDIT.md) |
| Console 2 | Sign-in, authenticator and password recovery | Astra + Luna | high | merged | `codex/admin-console-access` | [#248](https://github.com/is-bo/shiptripis/pull/248) | `71244d22` | [Access](PHASE_ADMIN_CONSOLE_2_ACCESS.md) |
| Console 3 | Overview, work email links and responsive navigation | Astra + Luna | high | merged | `codex/admin-console-shell` | [#249](https://github.com/is-bo/shiptripis/pull/249) | `b96268c1` | [Shell](PHASE_ADMIN_CONSOLE_3_SHELL.md) |
| Console 4 | Trips, deliveries, parcels and disruption by leg | Astra + Luna | high | merged | `codex/admin-console-operations` | [#250](https://github.com/is-bo/shiptripis/pull/250) | `baeef40c` | [Operations](PHASE_ADMIN_CONSOLE_4_OPERATIONS.md) |
| Console 5 | Problems, disputes, verification and moderation | Astra + Luna | high | merged | `codex/admin-console-support` | [#251](https://github.com/is-bo/shiptripis/pull/251) | `6721589d` | [Support](PHASE_ADMIN_CONSOLE_5_SUPPORT.md) |
| Console 6 | Registers, manual payouts, refunds and reconciliation | Astra + Luna | high | merged | `codex/admin-console-finance` | [#252](https://github.com/is-bo/shiptripis/pull/252) | `753506e8` | [Finance](PHASE_ADMIN_CONSOLE_6_FINANCE.md) |
| Console 7 | Profiles, administration, settings and search | Astra + Luna | high | merged | `codex/admin-console-people` | [#253](https://github.com/is-bo/shiptripis/pull/253) | `352bcbb5` | [People](PHASE_ADMIN_CONSOLE_7_PEOPLE.md) |
| Console 8 | Responsive fixes, access review and helper guidance | Astra + Luna | high | merged | `codex/admin-console-quality` | [#254](https://github.com/is-bo/shiptripis/pull/254) | `f1a641e3` | [Quality](PHASE_ADMIN_CONSOLE_8_QUALITY.md) |
| Review fixes | Eight fixes from the independent branch review | Claude | high, extra-high for permissions and parcel rules | in review | `claude/vibrant-ride-3pj072` | [#257](https://github.com/is-bo/shiptripis/pull/257) | | [Review fixes](PHASE_REVIEW_FIXES.md) |
| Audit fixes | Fixes from the branch audit and the design review, server data for the new screens | Opus + Helium | high, extra-high for money | in review | `claude/project-thread-05w6df` | [#260](https://github.com/is-bo/shiptripis/pull/260) | | [Audit fixes](PHASE_AUDIT_FIXES.md) |
| SC server | Wassla Support chat, photos in chat, staff pages | Opus + Helium | extra-high | merged | `claude/project-thread-mox5go` | [#263](https://github.com/is-bo/shiptripis/pull/263) | `405d8818` | [Support chat](PHASE_SC_SUPPORT_CHAT.md) |
| SC app | Wassla Support chat, photos and offline messages in the app | Opus + Helium + DeepSeek | high | merged | `claude/project-thread-mox5go` | [#264](https://github.com/is-bo/shiptripis/pull/264) | `b8f27c0c` | [Support chat](PHASE_SC_SUPPORT_CHAT.md) |
| AD | The staff console in its new design | Opus + Sonnet | high, extra-high for money and rights | merged | `claude/project-thread-upuavr` | [#266](https://github.com/is-bo/shiptripis/pull/266) | `e21d97a4` | [Admin console](PHASE_AD_ADMIN_CONSOLE_DESIGN.md) |
| AF | Six faults found in the staff console | Opus | extra-high | merged | `claude/project-thread-upuavr` | [#268](https://github.com/is-bo/shiptripis/pull/268) | `5c047bfb` | [Console fixes](PHASE_AF_ADMIN_CONSOLE_FIXES.md) |
| AG | Account deletion, small version | Opus | extra-high | merged | `claude/project-thread-h0qiwf` | [#271](https://github.com/is-bo/shiptripis/pull/271) | `7e8097f4` | [Account deletion](PHASE_AG_ACCOUNT_DELETION_SMALL.md) |
| UP | New version message and forced update | Opus | high | merged | `claude/project-thread-cnbkuy` | [#269](https://github.com/is-bo/shiptripis/pull/269) | `a68664f2` | [App update](PHASE_UP_APP_UPDATE.md) |
| SH | Hardening before the release | Opus | high, extra-high for money and rights | merged | `claude/project-thread-withqd` | [#275](https://github.com/is-bo/shiptripis/pull/275) | `eba6a77e` | [Hardening](PHASE_SH_HARDENING.md) |
| WH | The new home page of the public site | Opus | high | merged | `claude/project-thread-xh6ejw` | [#278](https://github.com/is-bo/shiptripis/pull/278) | `b14f9444` | [Web home](PHASE_WH_WEB_HOME.md) |
| PF | Faster and lighter: phone, web and server, with a stress test | Opus | extra-high | in_review | `claude/project-thread-fascer` | [#279](https://github.com/is-bo/shiptripis/pull/279) | | [Faster and lighter](PHASE_PF_PERFORMANCE.md) |

**Parked on 2026-11-13 (Ismail's decision, plan 5.1e).** Wassla now targets fast delivery: urgent
parcels, mostly on flights and drives made the same day. These packages are not part of this build and
are never picked up. Their full text is in `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.

| Package | What | Model | Effort | Status |
| --- | --- | --- | --- | --- |
| L6A, professional half | Professional profile, business document check, ticket exemption, Professional tab | Opus | high | parked |
| L6B | Professional Mode, mobile | Sonnet | medium | parked |
| L7A | Manifest, backend projections | Sonnet | medium | parked |
| L7B | Manifest dashboard, mobile | Sonnet | high | parked |
| L8A | Custody, courier handoff, recipient confirmation | Opus | xhigh | parked |
| L8B | Custody and handoff, mobile | Sonnet | high | parked |

**Order of the remaining work (plan section 3):** L6A, L9A, L9B, L12A, L12B, L13A, L13B, L14, L15,
L16, L17, L18A, L18B, and L10 last. These rows were changed by the plan thread on Ismail's instruction of
2026-11-13; the board is otherwise still edited only by the orchestrator.

**Added 2026-11-12 (approved by Ismail):** L11A to L17 above, and the no-show reports inside L9A and
L9B (spec 12, 16 to 20; plan 5.1b), then L4C and the new order (plan 5.1d). **The order of the
board table is the order of work, as in plan section 3.**

**Next package:** none. Every L-series package is merged (L19 last, 2026-11-16). Next step: hand Ismail the release report (plan L10 item 9: the report, the switches still off, the open decisions). After that, the work Ismail named in `HANDOFF.md` section 5 (the scan for unnecessary complexity, the repository cleanup, his other changes) starts only when he says.

**L16 judgment calls (for Ismail's end review):** the 22 calls in phase doc section 14. Found, not changed (console behaviour from before
L16): the console refund form, asked twice for the same payment and reason, answers with the refund
that exists whatever the amount; the helper refuses that case. The second review found three
should-fix issues (a lock-order deadlock between confirm and a key stop, a ban page left open doing
the opposite, a reused refund reason reporting money that never moved) and five minor ones, all fixed
with tests before merge; non-idempotent direct actions are a known limit. The first CI runs failed
every job in about 2 seconds with no runner (account fault); after Ismail's fix on 2026-11-15 all
eleven checks passed, Schema drift included.

**L15 judgment calls (accepted by the advisor on 2026-11-14, for Ismail's end review):** the seven
calls in phase doc section 11 (work item gate = console page gate, so Ops now sees background jobs;
switch-off stops every key for good; a two-step reset stops the admin's keys; the `person` record's
frozen fields; count and link only for document reviews, email and providers; `review_report` keyed
by the Rating id). **The severity thresholds are Ismail's to confirm:** tickets urgent after 2 h, ID
checks and payouts after 24 h, payout methods and payout identity after 48 h, reported reviews after
72 h, failed email always "today", disputes, problems, payments, refunds, jobs and providers always
urgent. The second review found three races and leaks (Accept header printing the admin's email, a
key surviving a reset, a key surviving a switch-off), all fixed before merge. First CI run: one
Flutter teardown race in `profile_passport_test.dart` (no mobile change); all eleven checks green on
the next push, Schema drift included.

**L14 judgment calls (accepted at the gate, for Ismail's end review):** the twelve calls listed in the
L14 handoff block below. The one that touches deployment: production refuses to start without the
payout keyring, because staff two-step keys are sealed with it. All eleven checks passed on the first
run, Schema drift included.

**L12B judgment calls (accepted at the gate, for Ismail's end review):** (1) no endpoint returns one request card, so Browse reads the public list on (up to 8 pages) to find the parcel a trip-fit alert names; `GET /api/discovery/requests/<id>` would be exact and is a backend change left to Codex if wanted; (2) the "no longer listed" notice also covers a trip named by a route alert, which used to miss silently; (3) the expired proposal screen hides the deadline line, because its notice says it. The gate's first CI run failed every job in about a second with no logs (a runner or account fault, not the code); after re-runs on 2026-11-14 all ten checks passed.

**L13A judgment calls (accepted at the gate, for Ismail's end review):** the six listed in the L13A handoff block below (own rating read as written; Find Travelers report context; dismissed vs actioned; direct hidden-to-removed; console and admin API show the countable rating; no member notified). The gate's second pass found one race and fixed it before the merge (`ef29f53`): a decision closes only the open reports it read under the row lock, so a report filed meanwhile stays open and the audit counts add up.

**Closed carry-overs (2026-11-13):** L6B was to add the Pro badge and business name to L4B's trip
cards; L6B is parked, so nothing is owed. L5A's note that route changes must call
`schedule_leg_reminders` is now written into L9A's text.

**L12A judgment calls (accepted at the gate, for Ismail's end review):** (1) withdraw and match cancel also refuse after the deadline, so expiry is the single ending; (2) one trip-fit alert per traveler per request (the better ranked trip), since the cap counts travelers; (3) trip-fit alerts also need the listings switch, because the alert opens the public preview; (4) the offer payload reads `expired` from the deadline on, before the job stores it; (5) the reminder and the trip-fit alert are push class `marketplace`; (6) the trip-fit push copy names no cities. The gate also updated L4A's console pricing test, which posted the marketplace form without the new fields.

**L9A judgment calls (accepted at the gate, for Ismail's end review):** (1) "earlier than the agreed pickup" counts only when the pickup moved earlier; (2) accepted but unfunded deals are classified and asked too; (3) problems reuse `view_disputes`/`manage_disputes`; (4) a repeat report returns the live one; (5) general reports from funding to `delivery_ready`; (6) a console no-show page for the existing action, and no second audit row on an API replay; (7) informed senders are told when the change applies. The advisor's answers (commit `2220b61`) are built as written. Known limit: the no-show window keeps the funded `agreed_pickup_at`.

**L11A judgment calls (accepted at the gate, for Ismail's end review):** (1) no guest payer email or page carries the tracking number, including the deposit receipt the plan mentions, because spec 16's list of who sees it leaves the guest out (spec wins over plan); (2) `GET /api/parcels/<id>` shows the number to the sender only, a traveler learns it from the proposal; (3) the console Payments and Payouts lists lead with the number, the payer or traveler moves to the second column; (4) background-job and technical-record pages keep record ids. The gate also fixed two console layout bugs that predate L11A: every list's search box was about 174 px wide instead of 340 px, and the deal heading lost its mono face.

**L6A judgment calls (accepted at the gate, for Ismail's end review):** (1) a different decision on an already-decided row is refused even when it stores the same status (reject against ask for a new upload), so a second reviewer is never told their choice was saved; (2) the waiting total shows on the Verification section tab and on its entry; (3) the admin API takes the same three decisions as the console; (4) the app's notification list keeps the generic "Account" row for both kinds of decision (it renders by channel), and the push and the email carry the difference, so no mobile change was needed.

**L5A judgment calls (accepted at the gate, for Ismail's end review):** (1) paused journeys still take progress reports and get reminders, because funded deals continue; (2) a report that a later report depends on cannot be retracted (`progress_has_followup`); (3) a late `departed` report re-arms the arrival question under its own job key; (4) no reminder for `at_port`; (5) a retraction sends a neutral `deal.updated` refresh, no push. L9A's route changes must call `schedule_leg_reminders` after re-timing legs.

**L11B judgment call (accepted at the gate, for Ismail's end review):** the posting-deposit screen does not show the tracking number, because the plan's list of screens leaves it out; `PaymentOrder.trackingNumber` is already read, so adding it is one line. Later mobile packages put `TrackingNumberView` (`mobile/lib/design/components/tracking.dart`) on their own parcel screens (rule 12).

**Closed carry-over (L4C, PR #30, `c360dcf`):** L3A's backup ferry distances are removed (seed port coordinates, staff-typed kilometres, `distance_km` on `create_crossing`); a test pinned every shipped crossing's distance, match and price before the removal and passes unchanged after it. A city without catalogue coordinates is refused as a port (`sea_crossing_coordinates_missing`).

**Closed carry-over (L4C):** the Django CI job is now four parallel shards (`Django — tests (shard K)`, 25-minute limit each); the check `Django — migrations + tests + lint` keeps its name and fails unless every shard passed and every collected test ran exactly once. Slowest shard about 13 minutes on three consecutive runs. When the slowest shard passes 15 minutes, refresh `backend/monolith/config/test_durations.json` from a green run's `django-shard-report-*` artifacts, then add a shard if needed (phase doc section 1).

**L4A judgment calls (accepted at the gate, not reviewed by Ismail):** (1) `listed_reward` takes `enabled=`, read from the quote's settings revision, so a scan adds no query; (2) the price stays editable while the journey is `in_progress`, because it still takes offers on later legs, and a test proves existing offers, deals, orders, ledger and payouts stay identical; (3) counter offers record `listed_price` too; (4) the price history is its own table `trips.JourneyPriceChange`, not `AdminAuditLog`, because the actor is the traveler; (5) clearing or re-sending the stored price is allowed with the switch off; (6) ties name the traveler's terms first; (7) a non-owner sees no `price` while the switch is off; (8) the console journey page shows the price and Django admin makes it read-only.

**Closed carry-over:** FR/ES city coordinates. Every French (34,875) and Spanish (8,132) catalogue city now has official coordinates, joined by INSEE and INE code (France: `geo.api.gouv.fr` town hall points; Spain: Eurostat GISCO LAU 2024 boundary centroids), with source digests in the manifest and the digest pin updated. `test_every_launch_country_city_has_coordinates` fails if any DZ, FR, ES or DE city lacks them, so the distance floor is a crash guard only. Merged in PR #27 (`0119c96`). The `PushRepository.unregisterDevice` carry-over is closed: L2B removed it.

## Handoff notes

One block per package, written by that package's agent in its pull request. Keep each block short and
factual. Use exactly these headings.

### Audit and design review fixes (2026-12-22)

- Contract as built — [Audit fixes](PHASE_AUDIT_FIXES.md).
- Left for a later package — console gaps that belong to the coming admin redesign.
- Switches added and their defaults — none. One new limit setting for photo reads, 120 a minute.
- Deviations from the plan — one pull request stacked on the three open ones, at Ismail's request.
- Tests — new and rewritten tests are listed in the pull request.
- Known limits — no real phone, live server or live Stripe account was used.

### Review fixes (2026-12-21)

- Contract as built — [Review fixes](PHASE_REVIEW_FIXES.md) covers declared values, quantity, trip
  category names, staff forms, product descriptions, dispute proof, branch images and release notes.
- Left for a later package — nothing.
- Switches added and their defaults — none. Staff turn on approval for Medicine at launch with the
  existing setting.
- Deviations from the plan — Ismail asked for one pull request into `codex/wassla-next`, his
  choice of workers for this round, and full suites in CI only.
- Tests — new and rewritten tests are listed in the pull request.
- Known limits — no real phone, screen reader or live server was used.

### Staff console redesign (2026-12-21)

- Contract as built — [eight merged phases](handoff/ADMIN_CONSOLE_REDESIGN_COMPLETE.md) covering
  private access, role-based queues, case work, finance, administration and read-only search.
- Left for a later package — separately approved release work and device checks.
- Switches added and their defaults — none. Proof and approval activation remain off pending
  compatible clients and explicit approval. Chargily DZD stays off at launch.
- Deviations from the plan — no change to the product scope. The owner selected `codex/wassla-next` for all phases.
- Tests — [33 scenarios, six demonstrations and responsive evidence](PHASE_ADMIN_CONSOLE_8_QUALITY.md).
  All implementation heads passed CI including Schema drift.
- Known limits — synthetic browser and PostgreSQL evidence only. Real devices, screen readers
  and the live environment remain unverified.

### Paid Boost server (2026-12-18)

- Contract as built — [Paid Boost](PHASE_PAID_BOOST.md) covers verified incremental payments,
  owner checkout, protected earnings, free extensions and refunds of every unmatched payment.
- Left for a later package — companion checkout and refund display are now merged in #227.
- Switches added and their defaults — none.
- Deviations from the plan — Ismail moved payment ahead of ranking on 2026-12-18.
- Tests — payment replay and races, provider amounts, matching, credit, payout and refunds.
- Known limits — provider minimums can prevent tiny increases. Dinar refunds require staff.

### Member password reset (2026-12-18)

- Contract as built — staff addresses follow the unknown-address path at both reset endpoints.
  [Phase record](PHASE_MEMBER_PASSWORD_RESET.md).
- Left for a later package — staff self-service recovery in the console.
- Switches added and their defaults — none.
- Deviations from the plan — separate defensive change in PR #226 into `codex/wassla-next`.
- Tests — six new cases cover staff requests, promotion, pending email and extra email proof.
- Known limits — a message already sent cannot be recalled. The app refuses its code for staff.

### Boost app (2026-12-18)

- Contract as built — the sender reviews the server's quote (increase plus fee) and pays before a
  Boost or increase applies, using the existing checkout. Confirmed with backend PR #228.
  [Phase record](PHASE_BOOST_APP.md) and [handoff](handoff/BOOST_APP_2026-12-18.md).
- Left for a later package — none here. Backend PR #228 has merged.
- Switches added and their defaults — none.
- Deviations from the plan — Ismail's decisions are payment before applying, increases only at
  delta plus fee, no separate lowering or removal, a free extension, a full unmatched refund
  including fees and Boost, and no Boost charge at acceptance. A blocked edit returns to the
  pending checkout, a mismatch refresh reloads order and Boost once, and malformed quotes are
  refused.
- Tests — `mobile/test/boost_payment_test.dart`, with focused cases for blocked edit, mismatched
  refresh and malformed quote.
- Known limits — screenshots live outside git
  (`boost-{new,increase,checkout,confirming,cancelled,failed,receipt}-{en,ar}-{light,dark}.png`).

### Mobile design system (2026-12-13)

- Contract as built — Flutter visual changes only. [Phase record](PHASE_MOBILE_DESIGN.md).
- Left for a later package — none. Owner review pending on PR #190.
- Switches added and their defaults — none.
- Deviations from the plan — Ismail requested `next-phase` and a review stop.
- Tests — five new checks for type, contrast and layout.
- Known limits — captures use Flutter widget tests and synthetic data.

### L1A. Backend cleanup, including Railway removal

- Contract as built (names that differ from the plan): no tombstones. Every removed route answers
  404, including the six paths the plan listed for 410. The Railway launcher is now `infra/vps/launcher.py` (`run()`, no `main()`), the internal
  gateway config `infra/vps/gateway.Caddyfile`, the Go entrypoint `backend/services/entrypoint.sh`.
  Legacy history admins use `apps/core/historical_admin.py` (view-only). Full list:
  `docs/WASSLA_L1_CLEANUP_INVENTORY.md`.
- Left for a later package: L1B removes the mobile `compatibleJourneys()` and `airports()`
  repository methods (no callers, routes now 404) and can drop the app's mapping of the six removed
  channel names (`trip.created`, `trip.updated`, `trip.cancelled`, `match.created`,
  `handover.confirmed`, `handover.code_issued`): Ismail confirmed there are no real users, so no
  stored inbox row carries them. It may also delete the client's handling of the retired refusal
  codes `legacy_matching_flow_retired`, `legacy_delivery_flow_retired`, `legacy_dzd_quote_retired`,
  `legacy_trip_flow_retired`, `legacy_trip_search_retired` and `legacy_payment_retired`: no server
  code sends them any more. Keep `product_request_retired`, `legacy_contract_not_supported` and
  `airport_filter_retired`: live server code still sends them.
  `journeys/search` and open-requests stay until L2B. Ismail answered the three open questions (no
  real users, no legacy data): `infra/vps/MIGRATION.md` is deleted. Legacy tables and the
  `schema_version` 1/2 branches stay because removing them needs a narrowing migration (rule 1.5.5);
  inventory section 3 lists them as a follow-up candidate.
- Switches added and their defaults: none. Removed: `SHIPTRIP_EMBEDDED_REDIS`,
  `PAYMENTS_MOCK_WEBHOOK_ENABLED`, `PAYMENTS_LEGACY_MUTATIONS_ENABLED` (no reader left).
- Deviations from the plan (what, why, approved by): branch is `claude/project-thread-po89ml`, not
  an `l/l1a-...` name, because the session's harness fixes the branch (not approved by Ismail; the
  PR target is still `feature/discovery-professional-delivery`). `apps/matching/views.py` cancel,
  decline and withdraw now lock with `select_for_update(no_key=True)` and the module joined the
  lock-order gate; the gate's stated reason for leaving it out was the legacy classes L1A deleted.
  Lock strength only, no result change; accepted by the orchestrator. The plan's 410 tombstone
  module was built and then removed: Ismail confirmed the app was never released and has no real
  users, and the orchestrator asked for 404 on all six paths. Legacy admins made
  view-only and the withdrawal "mark sent" action removed (plan: admin registrations for removed
  surfaces are in scope; the tables stay readable).
- Tests (before and after counts): Django 2,529 passed / 34 skipped (2,563) before;
  2,438 passed / 0 skipped after (138 IDs removed, of which 34 were skipped and 5 are renames; 13 added).
  Go 199 top-level tests before and after. VPS unit 29 before and after. Removed tests are listed in
  inventory section 1.10.
- Known limits: Flutter could not run in this environment (CI runs it; only two Dart test fixture
  strings changed). The VPS image build and all nine container integration groups passed locally.

### L1B. Mobile and docs cleanup

- Contract as built (names that differ from the plan): no contract change. Removed from the client:
  `compatibleJourneys()`, `airports()`, `Airport`, `uploadPhoto`, `cancelMatch`, `unreadActiveCount`,
  `retiredHistory`, the six removed channel names (including the `NotificationChannel` values
  `matchCreated`, `tripCreated`, `tripUpdated`, `tripCancelled`, `handoverConfirmed`), the six retired
  refusal codes, `wilayas.dart`, ~45 unused getters/helpers and 202 unused ARB keys (EN, AR, FR).
  The full list is `docs/WASSLA_L1_CLEANUP_INVENTORY.md` section 4.
- Left for a later package: `JourneyRepository.searchPage` and `RequestRepository`/`MatchingRepository`
  `openFeedPage` stay until L2B replaces them (plan). `PushRepository.unregisterDevice` has no caller;
  sign-out ought to unregister the push installation, so whichever package touches sign-out/push
  should wire it (not deleted on purpose). Later packages re-add ARB keys they need.
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): branch is the harness name
  `claude/project-thread-y61pdg`; PR targets `feature/discovery-professional-delivery`. Four test
  fixtures moved off removed channel/code names. Chat controller's write-only `_backgroundError` field
  was removed with its unused getter (the failure path still swallows the error, as before).
- Tests (before and after counts): Flutter 1,079 passed before, 1,083 after (4 added in
  `legacy_removal_test.dart`). `flutter analyze --fatal-infos` clean before and after. No golden
  file changed.
- Known limits: no screenshots taken (no visual change, and no widget touched). The unused-member
  sweep is name-based, so a member used only through dynamic access would be missed; analyze and the
  suite found none.

### L2A. Discovery backend and marketplace policy

- Contract as built (names that differ from the plan): `docs/PHASE_L2A_DISCOVERY_CONTRACT.md`.
  Usual routes are a child table `PublicProfileRoute` (max 3, position kept) rather than a field, so
  each end is a foreign key to a catalogue locality. The profile's public id is a uuid
  (`PublicProfile.public_id`). `role` on People is the viewer's role (a sender sees travelers). Place
  filters accept any place id, including an airport, and resolve it to its matching locality. The trip
  card's `free_weight_kg` (whole kilos, rounded down; it was a band until package P4) is the smallest
  free weight across the legs still ahead, and a journey with a full leg ahead is not listed. The fan-out uses a `ScheduledJob` kind
  `discovery_route_alerts` (choices-only migration `finance/0027`). `trust_signals(user_ids, side=)`
  replaces `traveler_trust_signals` in `apps/matching/find_travelers.py` (same J4 result for travelers).
- Left for a later package: L2B removes the mobile `searchPage`/`openFeedPage` callers of the two
  removed endpoints and the client's handling of `airport_filter_retired` (no server code sends it
  now), and maps `discovery.route_alert` and `discovery.traveler_interested`. L3A moves the
  "flight leg needs an approved ticket" check in `apps/discovery/listings.py:listable_journeys` into
  `proofs.py` (it then covers sea legs) and adds "not paused" to the listing and to
  `matches.traveler_matches`; if pause must re-notify alerts on resume, the job key needs a suffix.
  L4A adds the listed price to the trip card; L6A adds the pro badge and business name.
- Switches added and their defaults: the whole `marketplace` section of spec 2.1 (defaults in the
  contract, section 1); L2A reads `discovery.listings_enabled` (on), `discovery.profiles_enabled` (on)
  and `discovery.interest_daily_cap` (10).
- Deviations from the plan (what, why, approved by): branch is the harness name
  `claude/project-thread-jms2kh`; PR targets `feature/discovery-professional-delivery`. The interest
  cap is a rolling 24 hours and answers 429 (no calendar day is fair across Paris and Algiers). An
  opted-out or hidden member is absent from People, the person page and person alerts, while their
  published trips and requests stay in Listings (spec 4.3: the profile is opt-in, listings are not); a
  banned member is absent everywhere. Discovery reuses the `matching_discovery` throttle scope, so no
  new setting. Reported to the orchestrator with the PR; not reviewed by Ismail.
- Tests (before and after counts): Django 2,438 passed / 0 skipped before; 2,539 passed / 0 skipped
  after (13 removed with the two endpoints; 114 added: 113 in `apps/discovery/tests`, 1 in
  `apps/parcels`; the posting-deposit and J6.4 person-page tests gained assertions for the fan-out
  job and the Discovery tab). Go unchanged and green (`go test -race ./...`).
- Known limits: Matches costs 11 queries per group and has at most 3 groups (bounded, not flat in
  groups). No mobile change in this package, so nothing on Home uses these endpoints until L2B.

### L2B. Discovery on Home (mobile)

- Contract as built (names that differ from the plan): `docs/PHASE_L2B_DISCOVERY_HOME.md`. Routes
  `/discover/trips`, `/discover/requests`, `/discover/people[/:id]`, `/profile/public`,
  `/profile/alerts`; a Browse link takes `from`/`to` (a launch corridor), `alert` and `focus`. The
  traveler-interested push and inbox row open `/requests/<id>/discovery?journey=<jid>`. Domain models
  in `lib/domain/public_discovery.dart`, calls in `lib/data/discovery_repository.dart`, state in
  `lib/app/discovery_state.dart`. Removed: `searchPage`, `openFeedPage`, `JourneySearchPage`,
  `OpenRequestPage`, `discoveryPageSize`, the `airport_filter_retired` handling, and
  `PushRepository.unregisterDevice`.
- Left for a later package: L3B adds sea legs to the trip card (mode icons already come from the
  card's `legs`); L4B adds the listed price to the trip card and preview; L6B the pro badge and business
  name.
- Switches added and their defaults: none. Tier switches are read from the server's `state`.
- Deviations from the plan (what, why, approved by): carry-over `unregisterDevice` was removed rather
  than wired: sign-out already unregisters server-side, so a client call would be a second, failing
  path after the token is gone. Home pull-to-refresh now uses always-scrollable physics so it works on a
  quiet Home. Role-switcher label ellipsises (a 5.9px overflow at 360px). Profile rows with a value
  (language, appearance) share the row 3:2 and wrap instead of overflowing at 320dp and 1.6x text
  (existing code, fixed at the coordinator's request). Reported to the orchestrator
  with the PR; not reviewed by Ismail.
- Judgment calls: corridor chips are the six launch pairs between France, Spain, Germany and Algeria;
  the People row is unfiltered and titled by the viewer's role; previews are bottom sheets; an alert
  deep link resolves through the alerts list plus Browse focus (there is no single-item endpoint);
  focus on Find Travelers pages client-side and quotes for the server's reason; "I can carry this" is
  on a matched traveler card and its preview; a per-usual-route alert switch on the person page; the
  opt-in card hides silently if its read fails; sections follow the member's own content; "See all"
  reused instead of a new label; dates in Arabic use the app's existing formatter (Arabic-Indic digits
  in dates, Latin digits in counts and money), unchanged.
- Tests (before and after counts): Flutter 1,087 passed before, 1,303 after (`k6_discovery_paging_test`
  replaced; eight new `l2b_*` suites). Analyzer clean with `--fatal-infos`.
- Known limits: Home reads Matches at cold start (one request, in the 8-request budget); the trips,
  people and opt-in reads wait until scrolled near. Gate screenshots are rendered from the widget tree
  with the real fonts (EN and AR, 360px), not a device.

### L3A. Routes for everyone, backend

- Contract as built (names that differ from the plan): `docs/PHASE_L3A_ROUTES_BACKEND.md`.
  `SeaCrossing` also stores `distance_meters` (French and Spanish catalogue cities have no
  coordinates, so a great circle cannot be computed at match time); staff give it in km only when a
  city has no coordinates. A sea refusal carries `reason` and no `required_mode` (a road refusal is
  byte-identical to before). Stop refusals are `journey_stop_invalid` with a `reason`. Pause codes:
  `journey_paused_by_staff`, `journey_paused_by_owner`, `journey_not_pausable`,
  `journey_pause_reason_required`; a new offer on a paused journey is refused with `journey_paused`.
  The funded route serves the handover window and note as `route.handover_stops`. Outbox kind
  `leg_proof_status`, channel `leg_proof.status_changed`. The two L2A carry-overs are done: the ticket
  check in `listable_journeys` goes through `proofs.proof_gap_exists()`, and "not paused" is in
  `lifecycle.discoverable()`, which covers listings, both Matches roles, scans and journey detail.
- Left for a later package: L3B builds the console screens over `create_crossing`,
  `activate_crossing`, `deactivate_crossing`, `pause_journey` and `resume_journey`; moves the mobile
  `maxJourneyLegCapacityKg` to 20000; maps the new codes (`sea_*` reasons, `journey_stop_invalid`,
  pause codes, `journey_paused`, `sea_proof_not_approved`); and may rename the app's
  `flightProofStatusChanged` and `proofOnlyForFlight` identifiers (their wire values already moved).
  Audit action names `flight_proof.*` and the `review_flight_proofs` permission keep their names
  (stored in audit and role rows). L6A adds the professional exemption inside `proofs.py` only.
  **Closed after L3A (FR/ES coordinates follow-up):** the bundled catalogue now gives every French
  and Spanish city official coordinates keyed by INSEE and INE code (`geo.api.gouv.fr`, Eurostat
  GISCO LAU 2024), the digest pin is updated, and a release-data test fails if any launch-country
  city lacks coordinates. The floor stays only as a crash guard.
- Switches added and their defaults: none new. L3A reads `sea_legs_enabled` (off), defined in L2A.
- Deviations from the plan (what, why, approved by): branch is the harness name
  `claude/project-thread-bl54yl`; PR targets `feature/discovery-professional-delivery`. The seed file
  is `backend/monolith/apps/locations/data/sea_crossings.json`, not `tools/geography/`, because the
  VPS image ships only `backend/monolith` (the `catalogue` step now runs the seed). `available_modes`,
  `default_mode` and `flight_is_required` were removed rather than made place-aware: no production
  code called them, and `check_leg_mode` is the one rule. `sea_legs_available` covers every sea leg
  of the journey, not only the covered range: spec 5.3 says a deactivated crossing blocks new offers
  "on every journey that uses it", and the spec wins. Volume and parcel-slot failures answer the
  existing `capacity_exceeded`. No alias is kept for the renamed kind and channel (never in
  production). The staff pause reason is internal; the owner sees only `paused_by_staff`. A stop left
  at its defaults stores no row; refusing every category is refused. A pending offer stays pending
  while paused and cannot be accepted until resume; resuming does not re-send route alerts.
  Crossings are read, not locked, at acceptance (deactivation touches nothing else, so the read is
  serially equivalent). Permissions: crossings use `manage_settings`, staff pause `manage_journeys`.
  Pre-existing bug fixed: a road leg between catalogue cities without coordinates and without a stored
  distance crashed the scan; it now prices at the distance floor. Existing tests edited (listed in
  the PR): the version string, the renamed kind, channel and code, the 20,000 kg ceiling, and the two
  `available_modes`/`default_mode` tests rewritten onto `check_leg_mode`. Reported to the orchestrator
  with the PR; not reviewed by Ismail.
- Tests (before and after counts): Django 2,539 passed before; 2,615 passed after (77 added: 46 in
  `test_l3a_routes.py`, 25 in `test_l3a_matching.py`, 6 in `test_l3a_ticket_copy.py`; two
  `phase8fa` tests of the removed helpers became one). Go unchanged and green. `makemigrations --check` clean; `schema.sql` regenerated (additions only).
- Known limits: (closed since: French and Spanish road legs priced at the distance floor until the
  coordinates follow-up above.) Road distance everywhere is straight-line: no production route provider is configured.
  The console has no crossing or pause screen until L3B; staff use the service functions.

### L3B. Routes for everyone, mobile and admin screens

Detail: `docs/PHASE_L3B_ROUTES_MOBILE_ADMIN.md`.

- Contract as built (names that differ from the plan): no new endpoint; the app reads
  `GET /api/geography/sea-crossings`, `proof_required` and `proof_state`, `stops`,
  `refused_categories`, `accepts_fragile`, `pause`, per-leg `capacity_volume_l` and
  `capacity_parcels`, and a funded deal's `route.handover_stops`, and writes `stops`,
  `refused_categories`, `accepts_fragile` and the two capacity fields on create and edit (an edit
  always sends them, with explicit nulls for a limit that was removed), plus
  `POST /api/journeys/<id>/pause` and `/resume`. Console routes: `sea-crossing-new`,
  `sea-crossing-toggle`, `journey-pause`. `resolve_port(country, name)` moved into
  `apps.locations.sea_crossings` so the add form and the seed use one resolver. Mobile renames:
  `legProofStatusChanged`, `proofNotRequired`, `staleTicketInvalid`, `proofExplainerFlight`;
  `TransportMode.requiresProof` is deleted.
- Left for a later package: nothing from L3A is open on the app or console side. Booking reference for
  a ferry ticket is not stored anywhere (the queue shows the document kind where a flight shows its
  number); adding one is a backend change for L6A or later if wanted. There is no in-app link to
  support, so the staff-paused banner is text only. L6A adds the professional ticket exemption inside
  `proofs.py` and the proof screen already follows `proof_required`, so it needs no app change.
- Switches added and their defaults: none new. The console now exposes `sea_legs_enabled` (off) in
  Settings → Marketplace features, with a warning line.
- Deviations from the plan (what, why, approved by): all judgment calls, none reviewed by Ismail.
  (1) Ferry queue "reference" column shows the document kind: no booking-reference field exists.
  (2) Sea is never pre-selected; flight stays the derived default, so nobody boards a ferry by
  accident. (3) The traveler word is "Ferry", the console word is "Sea". (4) Ticket-proof URL paths,
  permission names and audit action names keep `flight_proof`: they live in stored rows and links.
  (5) The Sea legs switch lives in the existing Marketplace features form, not a new card.
  (6) The first stop shows only the pickup switch and the last only the drop-off switch, and the
  request never contradicts the server's normalisation. (7) The ferry mode colour is a plum that no
  status tone uses. (8) The ferry list has its own provider with retry off, so a failure shows the
  notice at once instead of loading for a minute. (9) `ApiException.intExtra` now unwraps a
  one-element list, and `stringExtra` is new: a refusal raised from a serializer wraps every value.
  (10) The "What you carry" section appears once two stops exist. (11) Ticket kinds on the proof
  screen stay ticket, boarding pass and booking for both modes; the server owns validation.
- Tests (before and after counts): Flutter 1,303 passed before; 1,353 after (50 added: 30 in
  `l3b_sea_route_model_test.dart`, 20 in `l3b_sea_screens_test.dart`; two existing tests updated for
  the new fixture fields and the 20,000 kg ceiling, one replaced for the deleted `requiresProof`).
  `flutter analyze --fatal-infos` clean. Django: 2,615 passed before (L3A); L3B adds 36 (34 in
  `apps/admin_panel/tests/test_l3b_console.py`, 2 in `apps/discovery/tests/test_marketplace_policy.py`);
  the full Django job in CI is green. `makemigrations --check` clean (no
  model change). Ruff check clean.
- Known limits: the console journey page shows stops and capacity but staff cannot edit them (by
  design: the traveler owns them). A route with a ferry leg cannot be priced differently from a flight
  until L4A. The French and Spanish coordinates carry-over above is untouched by this package.

### L4A. Traveler pricing, backend

Detail: `docs/PHASE_L4A_TRAVELER_PRICING_BACKEND.md`.

- Contract as built (names that differ from the plan): `Journey.price_per_kg_eur_cents` and
  `min_price_eur_cents` (CHECK `journey_price_complete`), new append-only `trips.JourneyPriceChange`
  as the journey's price audit trail. Rules in `apps/trips/pricing.py` (`check_price`,
  `apply_journey_price`, `traveler_pricing_policy`). `PATCH /api/journeys/<id>/pricing` takes both keys
  (nulls clear) and answers the journey; new `GET /api/journeys/pricing-policy` gives the editor the
  switch and ceilings. Journey payload and trip card: `price` = `{price_per_kg_eur_cents,
  min_price_eur_cents}` or null. Find Travelers: `economics.listed` = `{reward_eur_cents, economics,
  price_per_kg_eur_cents, min_price_eur_cents, basis}` or null; sort `listed_price`. Codes:
  `journey_price_invalid` (reasons `price_incomplete`, `price_per_kg_above_maximum` with
  `max_price_per_kg_eur_cents`, `min_price_above_maximum` with `max_min_price_eur_cents`),
  `traveler_pricing_disabled`, `journey_price_not_editable` (with `status`). Offer
  `terms_snapshot.listed_price` (block or null), not in the public terms snapshot.
- Left for a later package: L4B builds the app side (route editor and journey detail "Your price"
  reading `pricing-policy`, Find Travelers card and sort, pre-filled propose sheet from
  `economics.listed`, trip card line). A route edit (`PATCH /api/journeys/<id>`) must always send the
  two price fields, because leaving them out clears the price (whole-route rule, like stops). Route
  write refusals are list-wrapped by DRF like every route refusal; the pricing endpoint's are flat.
  `POST /api/matches/quote` and traveler-side compatible-requests rows carry no listed price.
- Switches added and their defaults: none new. L4A reads `marketplace.traveler_pricing`
  (`enabled` on, `max_price_per_kg_eur_cents` 10,000, `max_min_price_eur_cents` 50,000), defined in
  L2A, and adds them to the console's Marketplace features form. An unreadable revision reads as off.
- Deviations from the plan (what, why, approved by): all judgment calls, not reviewed by Ismail.
  (1) `listed_reward(journey, pricing_quote, *, enabled)`: the switch is passed in, read from the
  same settings revision as the quote, so a scan costs no query and never mixes revisions.
  (2) The price is also editable while the journey is `in_progress` (plan lists draft, pending
  verification and active): an in-progress journey still takes offers on later legs, so its price
  stays editable for exactly as long as it can be offered on. (3) The listed price is recorded on
  every V1 offer's snapshot, counters included, since both go through `_v1_offer_values`; amounts are
  untouched. (4) The audit trail is a dedicated table, not `AdminAuditLog`, because the actor is the
  traveler, not staff, and has no reason to give. (5) Clearing a price or re-sending the stored one
  is allowed with the switch off, so a route edit never fails on a price the traveler did not change.
  (6) On a tie the basis names the traveler's terms first. (7) A non-owner sees no `price` on journey
  detail while the switch is off; the owner always sees what they stored. (8) Console journey page
  gained a price card and Django admin makes the price read-only.
- Tests (before and after counts): Django 2,654 passed before (integration branch at `de7d538`); 2,703 passed after, 0 skipped. 49 added (26 in
  `apps/matching/tests/test_l4a_listed_price.py`, 23 in `apps/trips/tests/test_l4a_journey_price.py`).
  Two existing tests rewritten to the new contract: `test_phase_j4_find_travelers` economics key set
  (gains `listed`) and `test_marketplace_policy` form save (expects the `traveler_pricing` section).
  The finance suite passes with no edits. `makemigrations --check` clean; `schema.sql` regenerated
  (additions only).
- Known limits: a stored price above a ceiling that staff later lowered stays until the traveler
  changes it (ceilings are typo guards applied at write time). The listed price shown by Find
  Travelers is an unlocked read; the offer's snapshot is recomputed under the journey lock, so a
  price change between the two is recorded faithfully and never changes the amount the sender typed.

### L4C. Housekeeping: test time limit and ferry distance cleanup

Detail: `docs/PHASE_L4C_HOUSEKEEPING.md`.

- Contract as built (names that differ from the plan): CI's Django tests are four parallel jobs
  `django-shard` (`Django — tests (shard K)`, 25-minute limit each). The check name
  `Django — migrations + tests + lint` is kept; that job now only passes when every shard passed and
  `config/test_shards.py verify` proves every collected test file ran in exactly one shard. Split by
  whole file over `backend/monolith/config/test_durations.json`; pytest options `--shard=K/N` and
  `--shard-report=PATH` in the root `conftest.py`. Durations: see the phase doc. Ferry: a port in
  `sea_crossings.json` is `{country, name}` only; `create_crossing(actor, origin_locality_id,
  destination_locality_id, reason, active=False)` (no `distance_km`); a city without catalogue
  coordinates is refused with `sea_crossing_coordinates_missing` (codes
  `sea_crossing_distance_required` / `_invalid` and `MAX_CROSSING_DISTANCE_KM` are gone); the console
  form has no kilometres field.
- Left for a later package: nothing. **Every later package:** a new test file runs in a shard
  automatically (weighed as an average file). When the slowest shard passes 15 minutes, refresh
  `config/test_durations.json` from a green run's `django-shard-report-*` artifacts
  (`python config/test_shards.py merge DIR`), and add a matrix entry if that is not enough.
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): none. Sharding was possible without weakening
  anything, so the limit was not raised to 90 minutes. No column was left unused: `distance_meters`
  is still written (from catalogue coordinates only) and read; only the backup's inputs went.
- Tests (before and after counts): Django 2,703 passed before (integration branch at `e4c2530`);
  2,722 passed after, 0 skipped. Added 19 (4 pinned shipped-crossing tests, 14 shard tests,
  1 console test); 5 ferry tests rewritten to the new rule (listed in the phase doc).
- Known limits: the split is only as even as `test_durations.json` is current; `verify` keeps it
  complete whatever the balance. Lint and the migration check run in shard 1 only.

### L4B. Traveler pricing, mobile

Detail: `docs/PHASE_L4B_TRAVELER_PRICING_MOBILE.md`. Screenshots: `/mnt/project-files/l-series-screens/L4B/`.

- Contract as built (names that differ from the plan): none; the app reads L4A's contract as shipped
  (`Journey.price`, `TripCard.price`, `economics.listed`, `sort=listed_price`, `GET
  /api/journeys/pricing-policy`, `PATCH /api/journeys/<id>/pricing`). `JourneyRepository.update` always
  sends the two price fields (null included) because a left-out price is cleared.
- Left for a later package: nothing for L4B.
- Switches added and their defaults: none; reads `marketplace.traveler_pricing` through the policy
  endpoint. Off: price fields and the "Lowest price" sort are hidden, a stored price is re-sent
  unchanged by a route edit.
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail. (1) The
  different-amount field starts on the listed price and "Use suggested" is hidden when a listed price
  exists. (2) The sort pill shows only while pricing is on. (3) The trip preview sheet also shows the
  price. (4) The journey page edits the price on any journey that is not finished (server decides).
- Tests (before and after counts): Flutter 1,353 to 1,374 (+21, `l4b_traveler_pricing_test.dart`); two
  L3B tests answer the new policy route (no assertion changed). Django untouched.
- Known limits: the listed price is shown on the card and the propose sheet, not on the Find Travelers
  trip detail sheet.

### L5A. Progress updates and reminders, backend

Detail: `docs/PHASE_L5A_PROGRESS_UPDATES_BACKEND.md`.

- Contract as built (names that differ from the plan): model `trips.JourneyLegProgress` (migration
  `trips/0011`); `DealEvent` kinds `traveler_progress` and `traveler_progress_retracted`; `ScheduledJob`
  kind `leg_reminder`; channels `deal.progress_reported` and `journey.leg_reminder`. Routes:
  `GET /api/journeys/<id>/progress`, `POST /api/journeys/<id>/legs/<leg_id>/progress {kind}`,
  `POST /api/journeys/<id>/progress/<progress_id>/retract`, `GET /api/journeys/progress/pending`
  (`{results: [{journey_id, leg_id, kind, place_name, planned_at}]}`). Flat `{code, detail}` refusals:
  `progress_out_of_order`, `progress_too_early` (+`available_at`), `progress_kind_not_allowed`,
  `progress_retract_window_closed`, `progress_has_followup`, `journey_not_owned`, `journey_not_reportable`.
  A repeat report is a 200 with the existing row. Timeline payload keys: `source`
  (`traveler_reported`), `progress_id`, `progress_kind`, `leg_id`.
- Left for a later package: L5B (stepper, Home question, sheet from the notification, sender timeline
  lines). L9A's route changes must call `apps.trips.progress.schedule_leg_reminders(journey)` after
  re-timing legs (the old jobs no-op on a moved time, the new times need their own). A staff report
  (`source=staff`) is stored but has no endpoint yet.
- Switches added and their defaults: none; reads the existing `marketplace.reminders` section
  (on, 30 and 60 minutes, repeat after 180 minutes, 2 repeats).
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail. (1) Paused
  journeys still take reports and get reminders, because funded deals continue (spec 5.7). (2) Retracting
  a report that a later report depends on (`departed` under `arrived`, `arrived` under the next leg's
  `departed`) is refused (`progress_has_followup`). (3) A late `departed` report re-arms the arrival
  question under its own job key, because the first arrival job had already found "not yet departed" and
  stopped. (4) Reminders are keyed to departed and arrived only; `at_port` has no reminder.
  (5) A retraction sends a neutral `deal.updated` refresh to the sender, no push.
- Tests (before and after counts): Django 2,751 passed before; 2,795 after (+44, `test_l5a_progress.py`),
  0 skipped. The first full local run had 30 failures that were all HTTP 429 from my shell lacking CI's
  `DRF_*_THROTTLE_RATE` variables; those five files pass (102) with them set.
- Known limits: the pending-questions read runs one query per leg to check for a funded parcel (small
  per traveler); a "Not yet" answer is the repeat chain itself, there is no snooze state.

### L5B. Progress updates and reminders, mobile

Detail: `docs/PHASE_L5B_PROGRESS_UPDATES_MOBILE.md`. Screenshots: `l-series-screens/L5B/` (EN and AR).

- Contract as built (names that differ from the plan): no backend change. Reminder deep link is
  `/journeys/<id>?leg=<leg_id>&ask=<kind>`; new `LiveResource.progress` for Home's question; the sender's
  timeline lines come from the deal's existing `timeline` array (`traveler_progress`, minus any
  `traveler_progress_retracted` with the same `progress_id`).
- Left for a later package: nothing from this package. L9A's route changes still owe the
  `schedule_leg_reminders` call (see L5A).
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail. (1) "Not yet"
  hides the question for the app session only; there is no server snooze (L5A has none). (2) Timeline
  lines show on the sender's view only; the traveler has the stepper. (3) A reminder opens its sheet only
  if the server still offers that step, otherwise just the stepper. (4) Home reads the pending questions
  only when the traveler has a live journey (no extra request for senders).
- Tests (before and after counts): Flutter 1,399 passed before, 1,428 after (+29,
  `test/l5b_progress_test.dart`). Two older journey-detail tests gained a `/progress` route. Analyze
  `--fatal-infos` and format clean; all 10 CI checks green including Schema drift.
- Known limits: no connectivity detection; the offline message appears after a failed attempt, and the
  "Needs a connection" line is always shown under the button.

### L6A. Verification inbox and removal of the parked switches

Detail: `docs/PHASE_L6A_VERIFICATION_INBOX.md`. Screenshots: `l-series-screens/L6A/` (console EN; emails EN, FR, AR).

- Contract as built (names that differ from the plan): `apps/admin_panel/verification_inbox.py` owns
  "waiting" (`waiting_counts(request)`, once per request), the tabs, the landing URL and the decision
  values. New console route `verification` (`/admin/verification/`, landing redirect). Decision values
  `approved`, `resubmission_requested`, `rejected`, accepted by the console form, both review services
  and `POST /api/admin/kyc|flight-proofs/<id>/review`. Audit actions keep their names
  (`kyc.rejected`, `flight_proof.rejected`); the outcome is `metadata.outcome` on every decision. Both
  status channels and both email contexts carry `outcome`. Tab links are the queues filtered to
  `?status=pending`.
- Left for a later package: nothing owed. When L15's helper reports document reviews as a count
  (plan 2.11), it should read `verification_inbox.waiting(tab)` so its number matches the inbox.
- Switches added and their defaults: none. Removed: `marketplace.courier_handoff`,
  `marketplace.professional` (a revision naming either is refused on save).
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail. (1) A
  different decision on an already-decided row is refused even when it stores the same status, so a
  second reviewer is never told their choice was saved; the same decision replayed stays a silent
  success. (2) The navigation shows the total on the Verification section tab and on the entry.
  (3) "New upload requested" is shown on decided rows (queue, previous attempt, history, header), read
  from the audit entry, one query per page. (4) The admin API takes the three decisions too, so there
  is one rule. (5) The plan's "a search of `backend/` for `professional` and `courier_handoff` finds
  nothing" holds for code; the one remaining hit is the test the plan asks for, which saves a revision
  naming those two keys and expects the refusal. (6) Console labels renamed to the spec's words: overview
  items "ID checks to review" and "Tickets to review", breadcrumbs "Verification › ID|Tickets"; the
  technical Django-admin queue panel uses the same two labels.
- Tests (before and after counts): Django 2,795 collected before, 2,824 after (+28 in
  `test_l6a_verification_inbox.py`, +1 policy test; the two policy tests that read the removed sections
  lost those lines). Six existing assertions rewritten to the new labels or the email context's
  `outcome` (listed in the phase doc). `makemigrations --check` clean; ruff clean; no migration.
- Known limits: the app's notification list keeps one generic "Account" row for both decisions (it
  renders by channel); the push and email carry the difference. The console is English only.

### L6B, L7A, L7B, L8A, L8B. Parked

Parked on 2026-11-13, not part of this build. No handoff notes. Full text: `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.

### L9A. Problems and route changes, backend

Detail: `docs/PHASE_L9A_PROBLEMS_ROUTE_CHANGES.md`. Screenshots: `/mnt/project-files/l-series-screens/L9A/`.

- Contract as built (names that differ from the plan): `problems.ShipmentProblem` adds
  `reporter_role`, `escalated_at`, `acknowledged_by/at/reason`, `closed_at`, `closed_by_audit`;
  statuses `open|escalated|acknowledged|closed`. `GET|POST /api/deals/<id>/problems` (the read adds
  `no_show_kind`, `no_show_reason`, `no_show_available_at`, `reportable_kinds`). Console
  `disputes/problems/` and `marketplace/deals/<id>/no-show/`; `admin_panel.services.record_deal_no_show`
  is the one staff path (API and console). `trips.JourneyScheduleChange` adds `proposed_by`,
  `affected`, `applied_at`, `withdrawn_at`, `withdrawn_by`; the consent adds `reasons`
  (`deadline|shift|pickup`), `arrival_before/after`, `pickup_before/after`, `decided_at`; affected
  rows carry `informed` for collected parcels; the preview carries `notices` (`ticket_recheck`); the
  sender's view carries `informed`, `can_answer`, `actions`. Routes:
  `journeys/<id>/schedule-changes` (GET list, POST propose), `.../preview`, `.../<change>/withdraw`,
  `deals/<id>/schedule-change` (sender GET) and `.../accept|decline`. Channels
  `deal.problem_reported`, `journey.schedule_change_proposed|answered|applied|withdrawn`. Job kind
  `schedule_change_settle`. `CancellationQuote.caused_by`; `cancellation_reason`
  `declined_schedule_change`. `apps.trips.services.validate_leg_times` extracted from the sequence check.
- Left for a later package: L9B builds every app screen on this contract (problem report sheet and
  list with the no-show button driven by `can_report_no_show`/`no_show_reason`; the traveler's
  change-times flow using `preview` then propose, the waiting state and withdraw; the sender's
  accept/decline card from `GET /api/deals/<id>/schedule-change`; the cancellation confirmation reads
  `caused_by`). Push taps currently open Deliveries.
- Switches added and their defaults: none (uses the existing `marketplace.route_change.material_shift_minutes`, 360).
- Deviations from the plan (what, why, approved by): the advisor's answers of 2026-11-13 (commit
  `2220b61`) are built as written: baseline is what the sender last agreed to, the pickup side counts
  for parcels not collected, collected parcels are informed and never block, a re-timed ticket leg is
  re-checked on apply, the unreachable reminder branch is removed. Own calls, for Ismail's end
  review: (1) "earlier than the agreed pickup" counts only when the pickup moved earlier; (2) accepted
  but unfunded deals are classified and asked too; (3) problem capabilities reuse
  `view_disputes`/`manage_disputes`; (4) a repeat report returns the live one (200); (5) general
  reports are accepted from funding to `delivery_ready`; (6) a console no-show page was added (the
  existing action was API only) and the API path no longer writes a second audit row on a replay;
  (7) informed senders are told when the change applies; (8) a waiting change is withdrawn as
  `no_longer_valid` when the journey stops being live or progresses past the new times.
- Tests (before and after counts): Django 2,824 collected before, 2,895 after, all passing locally in 4 shards (+26 in
  `apps/problems/tests/test_l9a_problems.py`, +45 in `apps/trips/tests/test_l9a_schedule_changes.py`).
  No existing assertion changed. `makemigrations --check` clean, ruff clean, `schema.sql` re-exported
  (additions only), Go notification lockstep test passes.
- Known limits: `agreed_pickup_at` keeps its funded value after a change, so the no-show window
  still opens at the old pickup time; the console is English only.

### L9B. Problems and route changes, mobile

Detail: `docs/PHASE_L9B_PROBLEMS_ROUTE_CHANGES_MOBILE.md`. Screenshots: `/mnt/project-files/l-series-screens/L9B/`.

- Contract as built (names that differ from the plan): no backend change. New live-event channels are mapped
  (`deal.problem_reported`, `journey.schedule_change_*`); a `journey.schedule_change_proposed` push with a
  `deal_id` opens `/deals/<id>/schedule-change`. `CancellationQuote.causedBy` reads `caused_by`. Routes
  `/deals/:id/schedule-change` and `/journeys/:id/change-times`.
- Left for a later package: nothing from this package.
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): none. The optional reads (problems, schedule change)
  do not retry on failure and render nothing, so a failed side read never fails the delivery page.
- Tests (before and after counts): Flutter 1,428 before, 1,461 after (33 new). No Django or Go change.
- Known limits: the leg editor cannot tell departed or arrived legs; the server refuses and the screen says why.

### L11A. Tracking number, backend

Detail: `docs/PHASE_L11A_TRACKING_NUMBER.md`. Screenshots: `/mnt/project-files/l-series-screens/L11A/`.

- Contract as built (names that differ from the plan): `ParcelRequest.tracking_number` (`varchar(12)`,
  unique, `WSL-` plus 8 of `23456789ABCDEFGHJKMNPQRSTVWXYZ`), migrations `parcels/0011` to `0013`.
  `apps/parcels/tracking.py`: `generate`, `normalize`, `is_valid`, `for_request`, `for_deal`,
  `insert_with_new_number` (5 attempts, then `TrackingNumberUnavailable`). API key `tracking_number`
  on parcels (sender only), matches, offers, deals, the deal payment view, payment orders
  (`PaymentOrder.tracking_number`: a deposit or Boost names its request, a balance its deal),
  payouts (and the mobile `payout_status` block), disputes and the JSON admin lists. Email contexts
  carry `tracking_number`, shown as "Tracking number" / "Numéro de suivi" / "رقم التتبع". Finance
  `Scope.search_kind`; console search helper `apps/admin_panel/tracking_search.py`.
- Left for a later package: L11B shows the number in the app (read `tracking_number` from the
  payloads above; the request detail carries it for the sender only). Every later package that names
  a parcel uses `tracking.for_request` or `tracking.for_deal`, never a record id.
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail. (1) No
  guest payer email carries the number, including the deposit receipt the plan mentions: spec 16
  lists who sees it and keeps it off the guest's page, and an existing test already forbade the guest
  receipt from echoing deal context. (2) Console Payments and Payouts move the payer and traveler to
  the second column so the number leads. (3) Background-job and technical-record pages keep record
  ids. (4) Two console layout fixes found at the gate (the search box width on every list, the mono
  heading) are included.
- Tests (before and after counts): Django 2,722 passed before (integration branch at `6c00013`);
  2,751 passed after, 0 skipped. Added 29 (`test_l11a_tracking_number.py` 28,
  `test_l11a_tracking_migration.py` 1) plus new privacy assertions in four existing files; three
  finance tests, four notification tests and one person-page test rewritten to the new rule (listed
  in the phase doc). No list gained a query (table in the phase doc).
- Known limits: immutability is enforced in `ParcelRequest.save`, so a queryset `update()` could
  still change a number; nothing in the code does. Background-job pages name records by id.

### L11B. Tracking number, mobile

Detail: `docs/PHASE_L11B_TRACKING_NUMBER_MOBILE.md`. Screenshots: `/mnt/project-files/l-series-screens/L11B/`.

- Contract as built (names that differ from the plan): widget `TrackingNumberView(number, dense)` in `mobile/lib/design/components/tracking.dart`; `readTrackingNumber` in `domain/json.dart`; `trackingNumber` on `DeliveryRequest`, `Match`, `Offer`, `Deal`, `PaymentOrder`, `DealPaymentState`, `PayoutMobile`, `PayoutListItem`, `Dispute`. Strings `trackingNumberLabel`, `trackingNumberCopy`, `trackingNumberCopied`.
- Left for a later package: later mobile packages put the widget on their own parcel screens (rule 12). The posting-deposit screen does not show it yet (`PaymentOrder.trackingNumber` is read).
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): none. No screen printed a delivery id as a reference, so there was nothing to remove.
- Tests (before and after counts): Flutter 1,374 to 1,399.
- Known limits: the app trusts the server's decision on who sees the number; it never validates the format.

### L12A. Proposal deadline and trip-fit alerts, backend

Detail: `docs/PHASE_L12A_PROPOSAL_DEADLINE_TRIP_FIT.md`. Screenshots: `/mnt/project-files/l-series-screens/L12A/` (console EN).

- Contract as built (names that differ from the plan): `apps/matching/offer_deadlines.py`
  (`response_deadline`, `schedule_deadline_jobs`, `deadline_passed`, `effective_status`, the two
  handlers). Job kinds `offer_response_reminder`, `offer_expiry` (migration `finance/0030`), keys
  `<kind>:<offer id>:<expires_at>`, payload `{offer_id, expires_at}`. Refusal code `offer_expired`
  (409, with `expires_at`) on accept, counter, decline, withdraw and match cancel. Channels
  `offer.response_reminder` (`match_id`, `parcel_id`, `journey_id`, `offer_id`, `tracking_number`)
  and `discovery.request_fits_trip` (`request_id`, `journey_id`); expiry is `offer.updated` with
  `status: "expired"` to both. The plan's `awaiting` is the existing `awaiting_party`
  (`sender|traveler`, with `awaiting_user_id`); no second field. From the deadline on an offer
  payload reads `status: "expired"`, `allowed_actions: []`, `awaiting_party: null`. Trip-fit:
  `apps/discovery/trip_fit.py`, model `discovery.TripFitAlert` (migration `discovery/0002`), called
  by `handle_route_alert_fanout` for a request.
- Left for a later package: L12B maps the two new channels and the `offer.updated` expired status
  in the app (`domain/notification.dart`, `live_updates.dart`, `push_coordinator.dart`), renders
  "Answer by" / "Waiting for an answer until" from `expires_at` and `awaiting_party`, the expired
  state and the `offer_expired` refusal; the trip-fit push opens `/requests/<id>/discovery?journey=<jid>`.
- Switches added and their defaults: `marketplace.offers.response_deadline_enabled` (on),
  `response_hours` (6), `reminder_before_hours` (1, must be smaller than the delay, 0 for none);
  `marketplace.discovery.trip_fit_alerts_enabled` (on), `trip_fit_max_travelers` (30),
  `trip_fit_daily_cap` (5). All on the console's "Marketplace features" form.
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail.
  (1) Withdraw and match cancel also refuse after the deadline, so expiry is the single ending.
  (2) One trip-fit alert per traveler per request (the better ranked trip), since the cap counts
  travelers. (3) Trip-fit alerts also need the listings switch, because the alert opens the public
  preview. (4) The offer payload reads `expired` from the deadline on, before the job stores it.
  (5) The reminder and the trip-fit alert are push class `marketplace`, like the proposal itself.
  (6) The trip-fit push copy names no cities (ids only on a lock screen).
- Tests (before and after counts): Django 2,895 collected before, 2,941 after (+34
  `test_l12a_offer_deadlines.py`, +12 `test_l12a_trip_fit.py`), all passing locally in 4 shards.
  Rewritten to the new rule: `test_alerts.py::test_a_request_opening_notifies_request_watchers`
  (its watcher was the fitting traveler, who now gets the trip-fit alert instead), the two
  `test_marketplace_policy.py` form tests and `test_l4a_journey_price.py`'s console test (they post
  the new fields).
  `makemigrations --check` clean, ruff clean, `schema.sql` re-exported (additions only), Go
  `go test -race ./...` passes.
- Known limits: between the deadline and the expiry job (normally under a minute) the match still
  reads `pending` while its offer reads `expired`. Choosing whom to alert is a flat number of
  queries; each traveler told costs one inbox write (8 queries).

### L12B. Proposal deadline and trip-fit alerts, mobile

Detail: `docs/PHASE_L12B_PROPOSAL_DEADLINE_MOBILE.md`. Screenshots: `/mnt/project-files/l-series-screens/L12B/`.

- Contract as built (names that differ from the plan): widget `OfferDeadline` in
  `mobile/lib/features/offers/offer_deadline.dart`; `clockProvider` in `core/time/clock.dart` (the one clock
  for countdowns); `ApiErrorCode.offerExpired` (a stale-state code); channels `offerResponseReminder` and
  `discoveryRequestFitsTrip`; destination `OpenRequestFit(requestId, journeyId)`; Browse requests takes
  `carryJourneyId` (query `journey`) next to `focus`; `showRequestPreview(..., carryJourneyId:)`. Push for the
  trip-fit alert is `/discover/requests?focus=<request>&journey=<journey>`.
- Left for a later package: nothing owed. The reminder's bell row uses the generic proposal wording; an
  `offer.updated` with `status: expired` keeps the generic "Offer" bell row.
- Switches added and their defaults: none (both channels follow the existing marketplace push class).
- Deviations from the plan (what, why, approved by): judgment calls, not reviewed by Ismail. (1) No endpoint
  returns one request card, so Browse reads the public list on (up to 8 pages) to find the named parcel and
  says "no longer open" if it is not there; `GET /api/discovery/requests/<id>` would be exact and is a backend
  change left to Codex if wanted. (2) The same "no longer listed" notice now also covers a trip named by a
  route alert, which used to miss silently. (3) The expired proposal screen hides the deadline line, because
  the notice says it.
- Tests (before and after counts): Flutter 1,461 before, 1,493 after (32 new in
  `test/l12b_proposal_deadline_test.dart`). Test support gained an optional `now` on `containerFor`,
  `discoveryContainer` and `pumpDiscovery`. No Django or Go change.
- Known limits: the countdown is minutes, rounded up, and re-checks every 15 seconds in the last hour; at
  zero the screen re-reads, so for a moment the line says "The time to answer has passed" before the server's
  "expired" arrives. The match still reads pending until the expiry job runs (L12A's known limit).

### L13A. Reviews, reports and moderation, backend

Detail: `docs/PHASE_L13A_REVIEWS.md`. Screenshots: `/mnt/project-files/l-series-screens/L13A/` (console EN).

- Contract as built (names that differ from the plan): `apps/ratings/public.py` (`countable`,
  `public_reviews`, `reviews_visible_to`, `trip_reviews_access`), `apps/ratings/moderation.py`
  (`file_report`, `decide`), models `RatingReport` and `RatingModeration` (migration `ratings/0002`),
  capability `moderate_ratings` (`admin_panel/0006`). Endpoints as planned, plus a `rating` summary
  (the card's own `trust_signals` block) on both reviews payloads. The plan's `reported_by_me` is
  `my_report: null | "received" | "reviewed"`, one field, because spec 18 has the reporter see
  "received" then "reviewed". Report answers: `201`/`200` with `{rating_id, state, reported_at}`;
  `404 review_not_found` for every review the caller cannot read; `409 own_review`; `409
  review_removed` (ratee only). Decisions refuse a no-op with `moderation_unchanged`. Console routes
  `reviews` (`/admin/trust/reviews/`) and `review-detail`, in the Verification section.
- Left for a later package: L13B renders the Reviews screen from the two endpoints (from Find
  Travelers it passes `request`; the report body then carries `journey` and `request` too), the report
  sheet, `my_report`, and `moderation` on My ratings. Nothing else owed.
- Switches added and their defaults: none (the people endpoint follows `discovery.profiles_enabled`,
  the trip endpoint's public path `discovery.listings_enabled`).
- Deviations from the plan (what, why, approved by): trips endpoint access when listings are off was
  **settled by the advisor on 2026-11-14** (plan commit `f058265`) and is built as written. Judgment
  calls, not reviewed by Ismail: (1) the rated person keeps reading their own rating as written in My
  ratings and on the delivery; hiding a comment is about the public. (2) Reporting from Find
  Travelers while listings are off takes the same `journey` + `request` context as the trip endpoint,
  so the report rule and the read rule cannot differ. (3) Lifting a decision, or dismissing, closes
  open reports as `dismissed`; hiding or removing as `actioned`. (4) Staff may switch directly
  between hidden and removed. (5) The console person page and the admin user API now show the
  countable rating (it was every rating, blind ones included), and holders of `moderate_ratings` see
  the person's ratings tab. (6) No member is notified of a decision.
- Tests (before and after counts): Django 2,941 collected before, 2,990 after (+49 in
  `apps/ratings/tests/test_l13a_reviews.py`); the finance lock-order gate lists
  `apps/ratings/moderation.py`. `makemigrations --check` clean, ruff clean, `schema.sql` re-exported
  (additions only). No Go change.
- Known limits: the reviews of a trip reached through Find Travelers cost 13 queries (6 are the
  engine's single-pair verdict); the other two reads cost 7. The console is English only.

### L13B. Reviews, mobile

- Contract as built (names that differ from the plan): `docs/PHASE_L13B_REVIEWS_MOBILE.md`. Routes
  `reviews-person` (`/reviews/person/:id`) and `reviews-trip` (`/reviews/trip/:id?request=`); provider
  `reviewsFeedProvider(ReviewsSubject)`; `ReviewsPage`, `PublicReview`, `MyReport`, `ReviewReason`,
  `ReviewModeration` in `domain/reviews.dart`; `RatingRepository.report`,
  `DiscoveryRepository.reviews`. `PublicPerson.rating` is now the server's `{state, average, count}`
  (it was parsed as a number, so every card read "New"). `_PagedList` is now `PagedFeedList`.
- Left for a later package: nothing owed. L17 may read the same reviews through the admin API.
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): judgment calls for Ismail's end review: (1) the
  rating is a link only when the person has a score; "New" has nothing to open. (2) Cards from Home and
  Browse show the average only; the count appears with the link inside the preview or person page.
  (3) My ratings leaves removed ratings out of its average on the client, using the server's
  `moderation` mark. (4) The report context (`journey` + `request`) is sent only when the screen was
  opened with a request. (5) Reporting is not offered on a removed rating (the server would answer
  `review_removed`).
- Tests (before and after counts): Flutter 1,493 before, 1,521 after (27 in `l13b_reviews_test.dart`,
  1 in `phase_j5_find_travelers_test.dart`). Analyze and format clean. No backend change.
- Known limits: the Reviews screen reads `rating` from the first page only; a staff removal between
  two pages shows on the next pull to refresh. Screenshots in
  `/mnt/project-files/l-series-screens/L13B/` (names in the phase doc).

### L14. Staff two-step sign-in and finance exports

Detail: `docs/PHASE_L14_ADMIN_SECURITY_EXPORTS.md` (route inventory, columns, recovery procedure).
Screenshots: `/mnt/project-files/l-series-screens/L14/` (console EN, names in the phase doc).

- Contract as built (names that differ from the plan): `apps/admin_panel/two_step.py`
  (`two_step_satisfied`, `fresh_two_step`, `mark_verified`, `reset`, `end_sessions`), models
  `AdminTwoStep`, `AdminRecoveryCode` (`admin_panel/0007`, which also grants `export_finance`),
  `AdminTwoStepMiddleware`, `apps/admin_panel/staff_api.py` (`StaffAPIView`, `StaffSessionMixin`,
  `OPEN_STAFF_API_ROUTES = {"admin-invitation-accept"}`), `IsVerifiedStaff` for the payout views
  outside `HasAdminPermission`. Refusal codes `admin_two_step_required` and
  `admin_fresh_two_step_required` (role change API). Test helper
  `apps/admin_panel/tests/two_step_helpers.py` (`staff_login`, `verify_session`,
  `verified_session_value`). Exports: `apps/admin_panel/exports.py`, page
  `apps/admin_panel/console_exports.py`, route `finance-exports`, audit
  `finance.export_downloaded`.
- Callers of `/api/admin/` (listed per the plan): the data-scale probe and DEPLOYMENT_RUNBOOK step 8,
  both now through a verified console session. **How the probe does it:** `backend/loadtest/seed.py`
  writes the verification into the seeded console session in-process with
  `verified_session_value`; nothing outside the process can.
- Left for a later package: L15 adds the helper routes to `OPEN_STAFF_API_ROUTES` and calls
  `fresh_two_step` before creating a key. Cleanup candidate: the shadowed, unreachable duplicate staff
  routes in `apps/disputes/urls.py` (4) and `finance` `admin/payouts/<pk>/complete`.
- Switches added and their defaults: `ADMIN_TWO_STEP_REQUIRED` (true; production refuses false).
- Deviations from the plan (what, why, approved by): staff API session-only and gate placement
  **settled by the advisor on 2026-11-14** (plan commit `b3d7eed`), built as written. Judgment calls,
  not reviewed by Ismail: (1) the export page has a money choice (live, test, unknown), the
  dashboard's split, so live and test money never share a file; (2) refunds are positive amounts with
  a Type column (`payment`/`refund`); (3) a capture the order could not absorb is listed as
  `succeeded_unapplied`; (4) row dates: refund by request time, payout by creation time, commission by
  funding time; (5) the audit row is written before streaming and membership is capped at the export's
  start, so the count is the lines sent; (6) production refuses to start without a valid payout
  keyring, since enrolment seals with it (VPS environment doc and secrets example updated);
  (7) the formula guard leaves plain numbers such as `-12.50` alone so they stay summable;
  (8) wrong recovery codes count toward the same five-attempt lock; (9) the fresh-code detour does not
  replay the POST; (10) a server without the keyring shows a "not available" page at enrolment
  instead of an error; (11) recovery codes are 80-bit random and hashed with SHA-256 (no slow hash
  needed at that entropy); (12) nobody resets their own two-step, and only a Super Admin resets a
  Super Admin.
- Tests (before and after counts): Django 2,990 before, 3,046 after (+39 `test_l14_two_step.py`,
  +17 `test_l14_exports.py`); about 40 existing staff test files moved onto `staff_login`. ruff and
  `makemigrations --check` clean, `schema.sql` re-exported (two tables added, nothing else). New
  dependency `segno==1.6.6`. No Go or mobile change.
- Known limits: the verification lasts for the Django session (default two weeks); a local machine
  needs the keyring (or `ADMIN_TWO_STEP_REQUIRED=false`); a row committed by a transaction already
  open when an export starts can be in the file but not in its audit count; console English only.

### L15. AI helper: keys and read access

Detail: `docs/PHASE_L15_ADMIN_HELPER_READ.md` (contract, fields per type, curl, screenshots).
Screenshots: `/mnt/project-files/l-series-screens/L15/` (console EN and 390 px, keys redacted).

- Contract as built (names that differ from the plan): app `apps.admin_helper` (`0001`), models
  `AdminHelperKey` (adds `revoked_reason`) and `AdminHelperCall`; `keys.py` (`issue_key`,
  `resolve_key`, `stop_key`, `stop_all_keys`, `stop_keys_if_switched_off`), `policy.py`, `api.py`
  (`HelperKeyAuthentication`, `HelperKeyThrottle`, `HelperView`), `resources.py` (`REGISTRY`, 11
  types), `tasks.py` (38 tasks, `NO_TASK`), `calls.py`, `console.py`. Routes `admin-helper-guide`,
  `-briefing`, `-queue`, `-record`, `-search`, `-tasks`; console `ai-helper`, `ai-helper-create`,
  `ai-helper-stop`. Job kind `admin_helper_call_prune` (`finance/0031`). Work list:
  `apps/admin_panel/worklist.py` (`work_items`, `work_item`, `rows`, `visible`, `sees_providers`);
  `WorkItem.permission` is a tuple (the console page's gate). Audit actions `ai_helper.key_created`,
  `ai_helper.key_stopped`, `ai_helper.keys_stopped` (switch off, one row with the count);
  `admin.two_step_reset` gains `helper_keys_stopped`, and `two_step.reset` returns it.
- **Staff API open list:** the six helper route names (`HELPER_API_ROUTES` in
  `apps/admin_panel/staff_api.py`) were added to L14's `OPEN_STAFF_API_ROUTES`, which is now exactly
  `admin-invitation-accept` plus those six. Nothing else was added (tested in L14's and L15's suites).
- **For L16:** the review actions target the **Rating id** (`records/review_report/<rating id>`, the
  same id the console's review page uses). `issue_key` already takes `kind="change"` (`wslw_`,
  `change_key_minutes`); the card offers only the read key, and the change key button is not stubbed.
  `HelperView.http_method_names` is GET and HEAD; `guide.actions` is `[]`, `tasks[].action` is `null`
  and the guide's second rule says the key reads only: L16 makes these depend on the key's kind. New
  helper routes go into `HELPER_API_ROUTES` and the frozen route inventory of `test_l14_two_step.py`.
  The policy fields `change_key_minutes` and `prepared_action_valid_hours` and their form fields
  exist (hint "not offered yet").
- Switches added and their defaults: none outside the policy; `admin_helper.enabled` is `true`
  (ships ON).
- Deviations from the plan (what, why, approved by): the seven judgment calls of the phase doc
  section 11 were **accepted by the advisor on 2026-11-14** (plan commit `d4c562f`): work item gate =
  console page gate (Ops now sees the jobs item); switch off stops every key for good, in the
  activation's transaction, one audit row with the count; a two-step reset (console and server
  command) stops the admin's keys; the `person` record adds account state, member since (month and
  year) and activity counts, frozen by a test; count and link only for the four document reviews,
  email and providers; `review_report` keyed by the Rating id, bare links and search omissions for
  types the admin may not open. **For Ismail's end review: the severity thresholds** (tickets urgent
  after 2 h, ID checks and payouts after 24 h, payout methods and payout identity after 48 h, reported
  reviews after 72 h, email always today, the rest always urgent). Smaller calls (phase doc 8 to 15):
  digits search a person id first; helper pages gated like Overview; call log without query string;
  no key hint in the guide; the one-time line only in the POST's own response.
- Tests (before and after counts): Django 3,046 before, 3,123 after (+77 in
  `apps/admin_helper/tests/`: privacy walk, authority matrix, keys, API; the full local run passed at
  3,118 before the second review's fixes added five). Two L14 tests updated for
  `helper_keys_stopped` and the open list. ruff and `makemigrations --check` clean, `schema.sql`
  re-exported (the two helper tables and pg_dump's `\restrict` line, nothing else). No Go or mobile
  change.
- Second review (plan 1.6) found three races and leaks, all fixed in the PR: DRF's browsable page
  (it printed the admin's email) is never served and an odd `Accept` keeps the 401; a key created
  while a two-step reset runs is refused (the reset locks the admin row first, the creation checks
  its session still exists); a key created while the switch goes off is refused (the creation locks
  the active settings revision and reads the switch again).
- Known limits: the throttle counts per clock minute (up to twice the limit across a minute's edge);
  a call already past the key check finishes after a stop; refused keys leave no call row; `from` and `to` can be `null` when a place has no locality; console
  English only.

### L16. AI helper: changes

Detail: `docs/PHASE_L16_ADMIN_HELPER_CHANGES.md` (registry as built, never list, API, curl, audit).
Screenshots: `/mnt/project-files/l-series-screens/L16/` (console EN and 390 px, keys redacted).

- Contract as built (names that differ from the plan): registry `apps/admin_helper/actions.py`
  (`registry()`, 21 entries; each has `check` = the console form plus the page's "offered" rule,
  `basis`, `summary`, `details` and `run` = the console's own function; plan's `validate` is
  `check`), with `CONSOLE_POSTS`, `NEVER` and `NEVER_ON_PAGE`. `apps/admin_helper/prepared.py`
  (`take`, `prepare`, `confirm`, `reject`, `expire_for_keys`, `handle_expiry_job`, `waiting_for`,
  `look`). `PreparedAction` (`admin_helper/0002`) adds `basis`; `outcome` is `{code, message,
  reason}`. `AdminNote` (`admin_panel/0008`, table `admin_panel_note`). Job kind
  `admin_helper_action_expiry` (`finance/0032`). Shared console actions in
  `apps/admin_panel/staff_actions.py` (`add_note`, `set_account_ban`, `request_refund`,
  `set_dispute_status`, `resolve_dispute`, `retry_job`, `resolve_job`). Audit context
  `services.audit_via`. Routes: API `admin-helper-actions` (on `HELPER_API_ROUTES`, now seven names,
  and L14's frozen inventory); console `ai-helper-change`, `note-add`, `user-ban`. Error codes
  `admin_helper_change_key_required`, `admin_helper_action_invalid`, `_unknown`, `_not_offered`,
  `_already_waiting`, `_failed`. Audit actions `ai_helper.action_prepared`, `_rejected`, `_failed`,
  `admin_note.added`, `account.banned`, `account.restored`; key stop rows gain `changes_expired`.
  Work item `helper_changes` (count only, gate `view_dashboard`).
- **For L17:** the guide's `actions` list is per key (`code`, `mode`, `does`, `target_types`,
  `params` with `type` text/integer/choice, `reason_max_length`, `who_decides` for jobs); `rules`
  depend on the key kind. `tasks[].action` is now **`tasks[].actions`** (a list of codes, empty for a
  read key); tasks `ban_account` and `add_note` added (40 tasks). A prepared change answers `201
  {"status": "waiting", "id", "summary", "expires_at", "confirm_url", "repeat", "next_step"}`; a
  repeat answers `200` with `repeat: true`; other values for the same action and record answer `409
  admin_helper_action_already_waiting` with `id` and `confirm_url`. `GET actions?status=` lists the
  admin's own. The skill must say a prepared change is not done until the admin confirms it.
- Left for a later package: none.
- Switches added and their defaults: none new; the policy's `change_key_minutes` (30) and
  `prepared_action_valid_hours` (24), added in L15, are now used.
- Deviations from the plan (what, why, approved by): the advisor's answers of 2026-11-14 (plan commits
  `b94473e`, `5927e8a`): audited `set_account_ban` replacing the technical admin's bulk ban; basis and
  fresh dispute preview compared at confirm; repeat and 409; early key stops expire changes;
  console actions moved unchanged into `staff_actions.py`; audit context reset after each run;
  refund's typed reason in metadata; `problem.acknowledge` on `manage_disputes`. Smaller calls for
  Ismail's end review: phase doc section 14, items 1 to 22 (among them: a refused confirm marks the
  change failed and is audited, an expiry is not; a repeat answers 200; notes through the helper also
  need a reason; the never lists; waiting changes not repeated on the card).
- Tests (before and after counts): Django 3,123 before, 3,200 after (+78 in five L16 files, −1 in
  `test_admin_safety.py`, whose bulk-ban tests were rewritten because the action was removed). Also
  rewritten: two `test_l15_api.py` assertions (`helper_changes` queue, `tasks[].actions`), one
  `test_l15_keys.py` card test (both keys offered), L14's route inventory. ruff and
  `makemigrations --check` clean, `schema.sql` re-exported (two tables and their constraints).
- Second review (plan 1.6, phase doc section 13): three should-fix and six minor findings, all fixed
  in the PR with tests except one kept as a known limit: confirm and reject locked the key row
  (deadlock with a key stop), now `FOR UPDATE OF` the change only; a ban page left open could
  restore instead of ban, now it posts what it offered; a refund for a reason already used reported
  an amount that never moved, now refused; reject with the switch off, a replaced key's changes
  surviving a reset or switch-off, an early expiry job counted done, a finance refusal as a 500,
  and the refund basis read before its lock, all fixed. Kept: a retried `note.add` adds a second
  note. Found, not changed (console behaviour from before L16): the console refund form answers a
  repeated payment and reason with the existing refund.
- Known limits: a direct action is not idempotent (a retried note is added twice); a direct action
  already past the key check when its key is stopped finishes; a change whose record was deleted can
  only be rejected or expire; console English only.

### L17. AI helper skill

- Contract as built (names that differ from the plan): the skill source moved from
  `docs/admin-helper-skill/` to `backend/monolith/apps/admin_helper/skill/` (the image build excludes
  `docs/`): `SKILL.md` (139 lines), `knowledge/*.md` (14 notes files), generated `INSTRUCTIONS.txt`
  (`manage.py build_helper_instructions`, `--check`; a test fails when stale). Module
  `apps/admin_helper/skill.py`. Console routes `ai-helper-skill` (zip) and `ai-helper-instructions`
  (text) on the card ("Download the skill", "Copy the instructions"). The deal record of the helper
  API gains `payments` (links). Notes files must start with a title, `Covers:` and `Related files:`
  naming existing files and hold no `UNSURE:`; any later package that changes behaviour the notes
  describe should update the matching notes file.
- Left for a later package: L10 reruns the eleven proof conversations on the final build and
  re-checks the notes against the final code. Skills for other roles (Ismail: later).
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): scope widened to "answer any question about the
  app, for the Super Admin, with diagrams and the outsider's questions" and the knowledge lives in
  `knowledge/` beside the 140-line core (Ismail, 2026-11-14 and 2026-11-15); the source moved into the
  monolith; `http://localhost` accepted as an address on a test machine. Judgment calls: phase doc
  section 7, items 1 to 8, for Ismail's end review.
- Tests (before and after counts): Django 3,200 before; see the PR for the after count (+12 in
  `test_l17_skill.py`).
- Known limits: the notes describe the code at this commit and go stale as the app changes; the proof
  ran with Haiku through an agent harness, not Claude Code's `/wassla`; INSTRUCTIONS.txt is 385 KB. Code
  oddities the notes revealed (never-set statuses, a no-caller staff dispute path, a mobile "Recent
  rating" averaging bug, a stale handover-code caption) are in phase doc section 8 for Codex.

### L10. Final acceptance

Detail: `docs/PHASE_L10_FINAL_ACCEPTANCE.md`. Report for Ismail: `docs/WASSLA_L_SERIES_RELEASE_REPORT.md`.
Gallery: `/mnt/project-files/l-series-screens/gallery.html` (324 images; L2B, L3B and L10 taken here).

- Contract as built (names that differ from the plan): no product code. Tests only:
  `apps/core/tests/l10_world.py` (`AcceptanceWorld`, `carry()`) and four `test_l10_*.py` files.
- Left for a later package (findings for the coordinator, neither blocks a release):
  (1) the helper note `knowledge/architecture-and-diagrams.md:192` (and `INSTRUCTIONS.txt`) still
  mentions the staff dispute path L18A removed, though its conclusion is right;
  (2) in test or staging without payout profiles, a hand-settled payout lands in `legacy_unknown`
  while its funding is in test mode, so the dashboard splits the traveler's balance across two modes.
  Production cannot reach this.
- Switches added and their defaults: none. Still off: sea legs (plan 5.2).
- Deviations from the plan (what, why, approved by): the plan asks for the eight L17 conversations;
  all eleven were rerun, because L17 added three. No other deviation.
- Tests (before and after counts): Django 3,248 on the final build, then 3,270 with L10 (+22;
  baseline 2,529). Flutter 1,533 (baseline 1,083). Go race tests ok. ruff and
  `makemigrations --check` clean.
- Known limits: mock rail in test mode only; the design review is at widget-test level with the real
  fonts, not on a device; on a tablet every screen is the phone layout at full width (app-wide, no
  specification asks for more).

### L18A. Loose ends before acceptance, backend

- Contract as built (names that differ from the plan): as planned, plus the resend endpoint. Gate:
  `POST /api/parcels/delivery/v1` answers 403 `{"code": "email_verification_required", "detail": ...}`
  while `is_email_verified` is false, before validation. **For L18B's "send the code again":
  `POST /api/auth/verify-email/resend`** (signed in, scope `email_verify_resend` 5/hour, always 204,
  verified account sent nothing, otherwise old unused codes retired and a fresh one emailed).
  `GET /api/users/me/ratings/summary` (`ratings-mine-summary`) answers `{state, average, count}`, the
  public profile card's whole-person figure (all time, so the label is "Rating"); computed by the new
  `apps.ratings.public.rating_summaries`, which `trust_signals` now calls too. `GET /api/support`
  (`support-contact`, no authentication at all, scope `support_contact` 30/min) answers
  `{"email": EMAIL_SUPPORT_ADDR or null}`. Item 5: `apps.accounts.sessions.end_all_sessions(user)`
  (every refresh token blacklisted, every push device off through
  `apps.notifications.push.deactivate_all_push_devices`) runs on a Google claim of an unconfirmed
  account and on every completed password reset (which also confirms the email). Item 6: one
  permission class `apps.accounts.permissions.EmailVerifiedToWrite` on `DeliveryV1CreateView`,
  `ProfileView` and `ConnectView`: unsafe methods answer the same 403 `email_verification_required`.
  Table: phase doc section 6.
- Left for a later package: L18B (the app half); the knowledge notes' app-side lines marked "L18B".
  For L18B: check `me.is_email_verified` before the posting flow and before payout setup, and tell
  the member to use the newest code email after a resend; a refresh answered 401 after a Google
  claim or a reset means "sign in again". L10: `NUM_PROXIES` needs no change today (Caddy sets
  `X-Forwarded-For`, no published port); note it for a future CDN.
- Switches added and their defaults: none. Throttle settings `DRF_EMAIL_VERIFY_RESEND_THROTTLE_RATE`
  (5/hour) and `DRF_SUPPORT_CONTACT_THROTTLE_RATE` (30/min).
- Deviations from the plan (what, why, approved by): the resend endpoint (advisor, 2026-11-15, plan
  `54cbd9c`); the `payout_already_settled` branch kept and the tests that reached it through
  `as_admin` rewritten, two dropped (advisor, same day; each listed in phase doc section 7); Google
  sign-in on an existing unconfirmed account with the same email now claims it for the Google owner:
  password made unusable, refresh tokens revoked, verified (second review finding; judgment call 3),
  widened by the advisor into plan items 5 and 6 (docs `2f9d386`). Test helpers that set up a payout
  or post a parcel set `is_email_verified=True`, each listed in phase doc section 7.
- Tests (before and after counts): Django 3,212 before, 3,248 after (+36).
- Known limits: an access token already issued lives up to 300 seconds after a claim or a reset;
  whether staff may open a dispute is Ismail's open decision; the support address is Ismail's to set
  (null until then).

### L18B. Loose ends before acceptance, mobile

Phase doc: `docs/PHASE_L18B_LOOSE_ENDS_MOBILE.md`.

- Contract as built (names that differ from the plan): Profile reads `GET /api/users/me/ratings/summary`
  (`ownRatingSummaryProvider`) under the label "Rating"; one support action in
  `features/common/contact_support.dart` over `GET /api/support` (absent on `null` or a failed read);
  one handler `features/auth/email_gate.dart` for `email_verification_required` (posting a request,
  `PayoutMethodsScreen`, `DzdSetupScreen`); the verify-email screen resends through
  `POST /api/auth/verify-email/resend`; `/auth/verify-email` is open to signed-in members; the reset ends
  on sign-in; the welcome caption is "Handover code". The helper's knowledge notes and
  `INSTRUCTIONS.txt` were updated for the app as it now is.
- Left for a later package: nothing. L10 checks the whole.
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): no banner on the request form before posting (the
  403 handler and Profile's "Verify email" cover it; phase doc 7.1, for the advisor to confirm).
- Tests (before and after counts): Flutter 1,521 before, 1,533 after (+12). No backend test changed.
- Known limits: an older code email may still arrive after a resend (copy says use the newest).

### L19. Findings of final acceptance

Phase doc: `docs/PHASE_L19_ACCEPTANCE_FINDINGS.md`.

- Contract as built (names that differ from the plan): no API change. New
  `apps.finance.payout_snapshots.deal_funding_order(deal_id)`, the lookup `create_snapshot` ran inline,
  now shared by both payout paths; `ensure_payout_for_deal` (profiles off) sets `provider_mode` from
  `funding_attempt(...)`, `legacy_unknown` only with no capture. Helper notes: one sentence dropped,
  two console-only lines tightened, `INSTRUCTIONS.txt` regenerated.
- Left for a later package: `_funding_provider(order)` in `apps/finance/services.py` is close to
  `funding_attempt` but differs for an order funded only by a credited deposit; merging them would
  change a payout method result, so it is listed for the cleanup scan (HANDOFF 5.2).
- Switches added and their defaults: none.
- Deviations from the plan (what, why, approved by): two extra note lines tightened (they read as if a
  non-console staff path existed); the comment in L10's export test corrected, no assertion changed
  (phase doc section 4, judgment calls 1 and 3).
- Tests (before and after counts): Django 3,270 before, 3,274 after (+4: `test_l19_notes.py` 2,
  `test_l19_payout_mode.py` 2). No existing expectation changed.
- Known limits: none.

### Arabic MSA. Modern Standard Arabic copy (2026-11-24)

- The [phase record](PHASE_ARABIC_MSA.md) contains the vocabulary, screenshots and updated tests.
- The app, backend and public site use Modern Standard Arabic. Western digits, Algerian date
  formatting and left-to-right isolation of codes and tracking numbers still apply.
- Updated Arabic test expectations for payout labels, verification notices and the email footer.

### C1. Pay in the traveler's currency

Server work for [PR 82](https://github.com/is-bo/shiptripis/pull/82). Checkout, deposit credit
and verified capture share the currency rule. The payout freezes its eligible rail and source.
F2 reads the order-scoped choices, quotes and resume state. See
[the C1 phase record](PHASE_C1_TRAVELER_CURRENCY.md).

### O4. Private payout evidence on Backblaze B2

The payout writer checks the encrypted bytes against the storage key before a
signed upload. The [phase record](PHASE_O4_B2_PAYOUT_EVIDENCE.md) covers the
retry behavior and both evidence types. The O4 rehearsal remains pending.

### M4. Matching fixes: pickup dates, partial matches, "I can carry this"

Owner decision of 2026-12-01 (addendum section 22). Pickup dates follow the traveler's time at the
pickup stop; partial matches are listed after direct fits and the sender updates their own parcel to
fit one; "I can carry this" works on them. Delivers M2 and replaces M3. Five judgment calls and one
finding outside the package (sender cannot cancel a request reopened after an expired deal) are in the
[phase record](PHASE_M4_MATCHING_FIXES.md).

### O-series (O-01 to O-03). Offer acceptance and price negotiation

Owner decisions of 2026-12-01 (addendum section 23). Accept failed because the traveler had no payout
currency and the phone said only "Refresh". A traveler must now choose a payout currency before
proposing another price or being accepted; every payment refusal is a named notice for each side;
"Counter" is "Propose another price" and a too-low price is corrected in the sheet. O-01 is partly
fixed: four acceptance cases stay blocked until the payments series (card deposits while Stripe
Connect is off, among them), listed in the [phase record](PHASE_O_SERIES_OFFERS.md).

### P-series (P-01 to P-07). Payments: switching method, deposits in another currency

Owner decisions of 2026-12-02 (addendum section 24). Chargily worked on the server; the app hid the
other rails once a checkout was open ("Or pay another way" now). A deposit in a currency the traveler
does not accept pays Wassla's fee instead of blocking acceptance, and any unused deposit is refunded in
its own currency at funding. New code `payout_account_required`. Boosts unchanged (the brief's premise
was wrong). Stripe Connect needs no code: it waits on Ismail's Stripe platform profile, then server
steps with his OK. Details in the [phase record](PHASE_P_SERIES_PAYMENTS.md).

### S/T-series (S-01, S-02, T-01, T-02). Parcel posting and trip creation

Owner decisions of 2026-12-02 (addendum section 25). Documents need no weight, size or description
(stored and priced at the 0.5 kg step, no new pricing rule). Posting from a trip pre-fills the searched
part of it; chips for trip stops, recent cities and pickup and deadline periods; unfinished input is
kept. Trip legs get length and transfer chips, every time is shown at its stop's time zone (places now
carry `time_zone`), and an overlap is marked with "Recalculate from the arrival". Request times stay
on the phone's clock. Details in the [phase record](PHASE_ST_SERIES_POSTING_AND_TRIPS.md).

### UI-series (UI-01 to UI-04). Trip details, selected filters, carousels and Home

Owner request of 2026-12-02 (addendum section 26). Both trip sheets are a vertical itinerary with each
stop's times on its own city's clock (public trip stops now carry `time_zone`), the traveler shown
once and "Post a parcel for this route" pinned. Selected chips are white on navy (corridor chip and
the shared `ChoiceChip` theme fixed at their source). Home's sideways rows run to the screen edges,
trips leaving soon are a carousel above the member's own section, and empty sections no longer repeat
"Send a parcel". No business logic changed. Details in the [phase record](PHASE_UI_SERIES_INTERFACE.md).

### PT. A parcel's times on its cities' clocks

Follow-up from HANDOFF 0.8 (addendum section 25). A parcel's pickup window is entered and shown on
the pickup city's clock and its deadline on the delivery city's, in the posting form, the request
detail and every search card; trip cards date a departure on the first stop's clock. Places sent with
requests and cards now carry `time_zone`. No stored value, price or match changed. A deal's legs and
handover windows followed in PT-2 (deal route and schedule changes). Details in the
[phase record](PHASE_PT_PARCEL_CITY_TIMES.md).

### P2 (N-02, N-06). Payment recovery and unpaid parcels

Second-round findings of 2026-12-02 (addendum section 27). The Chargily failure came from the test
API's `http` checkout link, which the phone refused; Continue then handed back the same link until it
expired. The server now upgrades it to `https`, and a payer can Start over (`restart: true`, the old
checkout closed at its provider first). Boost is accepted only once a request is open, and an unpaid
request says so. A real Chargily payment on a phone waits on Ismail's deploy and build. Details in the
[phase record](PHASE_P2_PAYMENT_RECOVERY.md).

### U2 (N-01, N-10). Profile photo on the card, push diagnosis

Second-round findings of 2026-12-02. The photo is managed from the picture at the top of Profile (camera
badge, a sheet with only the actions that apply); the separate photo block is gone. Push was off on the
server (`FCM_ENABLED=false`) with everything else in place; Ismail switches it on with the final
round-2 deploy, then a phone test. Details in the [phase record](PHASE_U2_PROFILE_PHOTO_AND_PUSH.md).

### O2 (N-05, N-07). Offer price buttons, repeat offers

Second-round findings of 2026-12-02. The posting price buttons step €1, repeat on hold and no longer
hide the minimum and recommended prices or move the totals; one quote follows a pause. A sender has
one waiting offer per parcel and trip: the card says "Offer sent · €25", the sheet says "View offer",
and the sender can raise it (`POST /api/offers/<id>/raise`, the old offer `superseded`, one
notification). After a decline only a higher offer; two declines, or the traveler's "No more offers
for this parcel", close the trip to that parcel. No database change. Details in the
[phase record](PHASE_O2_OFFER_PRICE_AND_REPEAT_OFFERS.md).

### S2 (N-03, N-04). "What's inside?", sizes and the price explanation

Second-round findings of 2026-12-02 (addendum section 29). Posting asks "What's inside?" and no
description. A box or electronics must give its size (Small, Medium or exact); clothing and other only
when packed in a box. The volumetric divisor moves to 6,000 and is on the console; capacity still
counts the real weight. The posting step and the offer screen explain a size-based price, and the offer
shows the traveler what is inside, the size and the note. No schema change. Details in the
[phase record](PHASE_S2_SIZES_AND_PRICING.md).

### T2 (N-08, N-09). Routes a trip carries, the city's airports, the biggest parcel

A trip of three stops or more asks "Where can you carry parcels?" with presets and one tick per
pickup to drop-off pair (`Journey.excluded_routes`); matching refuses an excluded pair and partial
matches skip it. "Biggest parcel I accept" (Small, Medium, Any) is checked by
`item_accepted_by_traveler`. The airport picker opens on the chosen city's airports and a city with
one airport gets it at once. The per-stop pickup and drop-off switches and the litres field left the
app; their server columns stay until an approved cleanup. Migration `trips.0014`. Details in the
[phase record](PHASE_T2_ROUTES_AIRPORTS_AND_SIZE.md).

### Money launch blockers M1 to M7 and the refund policy

From `docs/LAUNCH_BLOCKERS.md`. Stripe refunds are read back by id or found by metadata, never posted
twice; late-cancellation and dispute awards reach `paid` on both rails; a EUR payout funded before
Stripe setup is released when the account turns ready. Refund policy: full refund except a late sender
cancellation or a sender no-show (25 % of the base reward to the traveler, at most EUR 15, Wassla keeps
its fee). Automatic EUR payouts never pay the bank past a failed slice and recover a crashed commit by
bounded replay then a metadata lookup; a failed provider read leaves the event retryable. Migrations
`finance.0040`, `core.0012`. Follow-ups (sub-EUR 1 awards wait for staff, and four smaller gaps) in the
[phase record](PHASE_MONEY_LAUNCH_BLOCKERS.md).

### Security launch blockers S1 to S6

From `docs/LAUNCH_BLOCKERS.md`. A staff account cannot sign in to the member app: its tokens and
refreshes are refused and becoming staff ends its member sign-ins; member routes treat staff like any
member who is not a party. ID photo uploads write new object names and Go deletes only its own
objects. Django 5.2.20, Pillow 13.0.0, SimpleJWT 5.5.1, `pip-audit` and `govulncheck` in CI. ID,
ticket and dispute media are deleted 90 days after the decision (held during an open dispute, at once
for a deleted account). The technical admin is for the super admin only; staff never decide their own
case. Migrations `admin_panel.0011`, `kyc.0003`, `trips.0015`, `disputes.0003`. Decisions taken on
the recommended answers, Ismail's call pending; follow-ups in the
[phase record](PHASE_SEC_SECURITY_BLOCKERS.md).

### Bookings launch blockers B1 to B9

From `docs/LAUNCH_BLOCKERS.md`. One rule (`funding_refusal`) decides under the deal's locks whether a
payment can fund a deal (deal awaiting payment, trip active, reservation unexpired, legs within
capacity); funding, capture and checkout ask it, and a refused payment is refunded as unapplied. A
deposit is taken only while the parcel awaits it; the deposit-expiry refund waits for an unpaid deal.
The finance worker and the KYC recorder recover from a database restart and the health check reads
the worker's heartbeat. `wacla-alert@` emails `ALERT_EMAIL_TO` through Sender.net and an "Uptime"
GitHub workflow watches `/readyz` once `UPTIME_URL` is set; both are off until Ismail switches them on.
Only the traveler's own wrong codes count toward the lockout; a nearby airport is never chosen as the
city's own; the technical admin cannot edit a trip's routes or biggest parcel. No migration. See the
[phase record](PHASE_BOOKINGS_LAUNCH_BLOCKERS.md).

### Play closed testing A1: Terms and 18+ record

Scope `docs/WASSLA_FINAL_DEVELOPMENT_SCOPE.md` A1. `User.terms_version` and append-only
`TermsAcceptance` (`accounts.0010`), `terms.CURRENT_VERSION = "2026-12-08"`; `POST /api/me/terms`;
`TermsAcceptedToWrite` (403 `terms_required`) on every new action; guest checkout needs the box.
App: box on sign-up and guest pay, `/auth/terms` held by the router's redirect. Operator details on
the legal pages are still empty (Ismail). See the [phase record](PHASE_A1_TERMS.md).
### Play closed testing A2: report and block on public surfaces

Scope `docs/WASSLA_FINAL_DEVELOPMENT_SCOPE.md` A2. `POST /api/discovery/reports` and `/blocks`;
discovery feeds and profiles leave out blocked members both ways; staff hide and show parcel
requests (`manage_requests`, audited); "Reported listings" queue (`review_safety`) and Work list row.
App menu on person, trip and request details; chat's report sheet shared. Migrations
`discovery.0003`, `parcels.0016`. See the [phase record](PHASE_A2_REPORT_BLOCK.md).

### Play closed testing A3: deletion request record

Scope `docs/WASSLA_FINAL_DEVELOPMENT_SCOPE.md` A3. A blocked deletion keeps one open
`AccountDeletionRequest` (reference, blockers) shown to the member with a copyable reference and to
staff on the person page, a People filter and the Work list (`view_users`); the successful deletion
completes it. Migration `accounts.0011`. See the [phase record](PHASE_A3_DELETION_REQUEST.md).

## Questions for Ismail

| Asked | Question | Answer |
| --- | --- | --- |
| 2026-11-11 | Which sea crossings? | Research the popular routes and add them. Done: spec 5.3.1. |
| 2026-11-11 | Remove Railway files? | Yes. They do not stay on this branch. In L1A. |
| 2026-11-11 | Is a declined schedule change a traveler-caused cancellation? | Yes. |
| 2026-11-11 | Keep "I can carry this"? | Yes. |
| 2026-11-12 | Which gaps against the cahier des charges should be built? | Tracking number; alert to travelers whose trip fits plus a reminder before a proposal expires; "the other person did not come"; reviews on profiles with report and hide; admin export and two-step sign-in. |
| 2026-11-12 | Before the unattended run: fix the test time limit first? Tracking number right after L4B? AI helper shipped off? One question must not stop everything? A legal package (terms, prohibited items)? Keep the screenshots? | Yes, yes, **no** (the helper ships on), yes, **no**, yes. Plan 5.1d. |
| 2026-11-12 | AI helper: may it read everything and act directly? | No documents, bank details, delivery codes or chat contents. Money, ban, role and settings actions are prepared and confirmed in the console. Read key expires 8 hours after creation even in use; change key 30 minutes. The skill is written last. |
| 2026-11-13 | Ismail stopped the build after L5B: Wassla is for fast delivery, mostly flights and drives made the same day. What changes? | Professional travelers are parked for a later subdomain, their plan kept in the repository. Courier handoff is parked too. Sea legs stay built and switched off. "Same day" is the target, not a rule in the app. A proposal waits 6 hours (or until the pickup time) with a reminder 1 hour before, instead of 48 and 12. Everything else stays. Plan 5.1e. |
| 2026-12-03 | Refund policy: what does the sender get back, and the traveler, when a booking ends without delivery? | Full refund on an early (more than 24 h) sender cancellation, a traveler cancellation or no-show, an unmatched request and a traveler-fault dispute. Late (24 h or less) sender cancellation or sender no-show: the traveler gets 25 % of the base reward (Boost excluded), at most EUR 15, Wassla keeps its fee, the rest goes back. After pickup, a dispute only. Wassla absorbs card and Chargily fees on refunds. Built in #102. |
| 2026-12-03 | Two-currency deal: does a dispute refund come from the deposit first, in its currency? | Yes. Awards below Stripe's EUR 1 minimum wait for staff. Built in #102. |

## Change log for the plan and spec

| Date | Change |
| --- | --- |
| 2026-11-10 | Spec and plan first written. |
| 2026-11-11 | Added effort per package, the start runbook (plan 1.0), this progress file (plan 1.8), the agent brief (plan 1.9), the researched sea crossings (spec 5.3.1), Railway removal in L1A, and Ismail's answers. |
| 2026-11-12 | Plan L3B: the staff-paused banner shows no reason, because L3A keeps the staff pause reason internal (the owner's payload carries only `paused_by_staff`). |
| 2026-11-12 | Added packages L11A to L17 and the no-show reports in L9A and L9B (spec 12 and 16 to 20; plan 2.10 to 2.12, section 3, 5.1b, 5.1c). L10 stays the last package and gains their acceptance checks. Correction recorded in plan 5.1b: proposals had no expiry at the baseline; L12A adds it. |
| 2026-11-12 | Skill drafted early at Ismail's request: `docs/admin-helper-skill/` (`/wassla` plus the pasted line; briefing by default; how-to answers). Spec 20.5 and 20.7 updated; L15 gained `GET tasks` and the one-line copy block; L17 now verifies and proves the draft instead of writing it. |
| 2026-11-12 | Before the unattended run (plan 5.1d): added L4C (CI time limit, ferry distance cleanup) to run first; moved L11A and L11B to right after L4B and added rule 1.5.12; added the advisor role (1.1) and "When a package is blocked" (1.0); gate screenshots are kept in `/mnt/project-files/l-series-screens/` and L10 builds a gallery (1.6). |
| 2026-11-13 | Scope narrowed to fast delivery (plan 5.1e, spec "Scope change of 2026-11-13"). Parked, with their complete text moved to `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`: the professional half of L6A, L6B, L7A, L7B, L8A, L8B; spec 7, 9, 10 and the professional column of spec 6. L6A is now the verification inbox with two tabs and removes the two unused policy sections. L9A's problems live in `apps.problems` and lose the courier kinds; it no longer depends on L8A. L12A's proposal deadline is 6 hours or the pickup time, reminder 1 hour. The helper's action table, the final acceptance scenarios, `CLAUDE.md`, `AGENTS.md` and the skill draft were aligned. The documents as they stood before: commit `50547be`. |
| 2026-11-13 | Advisor answers for L9A's schedule changes, written into spec 12 and plan L9A, L9B and 5.1e: the baseline for "moved" is what the sender last agreed to; the pickup side counts for parcels not yet collected; collected parcels are informed and never block; a re-timed ticket leg goes back to review on apply through the existing path; the unreachable `ACTIVE` reminder branch in `replace_journey_route` is removed. |
| 2026-11-13 | L9B merged (PR #38, `b00260b`): problem reports, no-show action and route changes on the app. No backend change. Next: L12A. |
| 2026-11-14 | L12A merged (PR #39, `05ab258`): proposal deadline (6 hours or the pickup time, reminder 1 hour before), expiry, `offer_expired` refusals and trip-fit alerts, with their console switches. Next: L12B. |
| 2026-11-14 | L12B merged (PR #40, `8f81454`): proposal deadline line and last-hour countdown, expired state with next step, reminder and trip-fit alert in the bell, push and live updates, parcel preview for the named trip. Next: L13A. |
| 2026-11-14 | Advisor answer for L13A, written into plan L13A and L13B: on the trip reviews endpoint the listings switch closes only the public path; the owner, a viewer with a shared match, and a Find Travelers viewer (who passes `?request=<id>`, checked with `explain_candidate`) still read the reviews, so no rating becomes a dead tap. |
| 2026-11-14 | L13A merged (PR #41, `2624cdf`): public reviews on person and trip, one `countable` rule for every average and count (incl. `trust_signals`), reports once per person, staff dismiss/hide/remove/lift with audited reasons, console "Reported reviews". Next: L13B. |
| 2026-11-14 | L13B merged (PR #42, `c5ec718`): Reviews screen from the rating on a person, a trip preview and a Find Travelers trip, report sheet, reported state, My ratings with removed and hidden marks. Also fixed person cards reading `rating` as a number (every card showed "New"). All ten checks green. Next: L14. |
| 2026-11-14 | Advisor answer for L14, written into plan L14, L15 and L10: the staff API becomes session-only behind the second step (the two callers found, a developer load probe and the runbook's health check, go through a verified console session); the gate is in `HasAdminPermission`, not on the path prefix, with a named list of open routes (`invitations/accept` now, the AI helper routes from L15); no outside way to mark a session verified. |
| 2026-11-14 | L14 merged (PR #43, `15d5f9e`): staff two-step sign-in (console, technical admin and staff API; the staff API is session-only, open list `invitations/accept`), fresh-code rule, reset, finance exports. Django 2,990 to 3,046 tests. Next: L15. |
| 2026-11-14 | Advisor answer for L15: its seven judgment calls stand. Written into plan 2.11: a person named inside a payload is still first name, last initial, id and link only; the `person` record adds only account state, "member since" (month and year) and activity counts. Also accepted: switching the helper off stops every key for good; a two-step reset stops that admin's keys; the severity thresholds as built, for Ismail's end review. |
| 2026-11-14 | L15 merged (PR #44, `db32121`): AI helper keys and read API (guide, briefing, queues, records, search, tasks), one work list with severity for the overview and the briefing, console card, page and settings form; helper routes on L14's open staff list. Django 3,046 to 3,123 tests. Next: L16. |
| 2026-11-14 | Advisor answers for L16 (part 1), written into plan L16: an audited `set_account_ban` service with console buttons replaces the unaudited bulk update (the plan had assumed a console ban action that did not exist); prepared actions store a basis and are refused at confirm when the target changed; a repeated identical prepare answers the waiting one, different parameters answer 409; a key stopped early expires its waiting actions; internal notes never reach the helper. |
| 2026-11-14 | Advisor answers for L16 (part 2), written into plan L16: inline console actions move into `apps/admin_panel/staff_actions.py` with no behaviour change; the "via AI helper" audit context is reset after each run; a dispute resolution is refused at confirm when the fresh settlement preview differs from the prepared one; the typed confirm reason is kept in audit metadata; `problem.acknowledge` needs `manage_disputes`. |
| 2026-11-15 | L16 merged (PR #45, `a3449e1`): change key, action registry (21 actions calling the console's own checks and functions), prepared changes confirmed only on the console, expiry job, internal notes, the audited account ban, and the never list over every console POST. Django 3,123 to 3,200 tests. Next: L17. |
| 2026-11-15 | The seven oddities L17 found (its phase doc, section 8), taken to the advisor at Ismail's request: plan 5.1f decides each. New packages L18A (Opus, high) and L18B (Sonnet, medium) run after L17 and before L10: remove the uncalled staff dispute paths, enforce the sender's email verification, serve the user's own rating from the server, a working support contact, the welcome caption. The three statuses nothing sets are left. L10 builds nothing itself. |
| 2026-11-15 | L17 merged (PR #46, `8b6a4fd`): one skill `wassla` for the Super Admin: a 139-line core plus 14 code-sourced notes files (any question about the app, structure with diagrams, outsider questions), generated pasted instructions with a stale test, "Download the skill" and "Copy the instructions" on the AI helper card, `payments` on the helper's deal record. Eleven proof conversations with the smallest model in the phase doc. All 11 checks green after a runner-fault re-run. Next: L18A. |
| 2026-11-15 | Advisor answers for L18A, written into its plan text: add `POST /api/auth/verify-email/resend` so the new email gate is never a dead end; keep the `payout_already_settled` branch of `open_dispute` and rewrite, not drop, the tests that reached it through the removed staff path. |
| 2026-11-15 | Advisor answers for L18A's review finding, written into plan L18A items 5 and 6, L18B item 4, L10 and 5.1f: the Google claim of an unconfirmed account stands and also switches off the account's push devices and replaces the profile fields; a completed password reset ends every session, switches off push devices and confirms the email, for every account; payout setup refuses `email_verification_required` until the email is confirmed (ID submission is not gated); `NUM_PROXIES` needs no change because the web server replaces `X-Forwarded-For` with the real peer address, and the release report carries a note for the day a CDN is put in front. |
| 2026-11-15 | L18A merged (PR #47, `7ad5f36`): staff dispute open/close paths nothing called removed; a sender and a payout setup write need a confirmed email (one `EmailVerifiedToWrite`), with `POST /api/auth/verify-email/resend`; one `end_all_sessions` on a Google claim of an unconfirmed account and on every password reset; own rating summary through the public card's rule; `GET /api/support`. No migration. Django 3,212 to 3,248 tests. All 11 checks green. Next: L18B. |
| 2026-11-15 | Advisor answer for L18B: no notice on the request form about an unconfirmed email. Plan L18B item 4 asks for the refusal handler and the Profile entry only; the form is never left, so what was typed stays, and with the sign-up screen now reachable most senders arrive confirmed. Opening `/auth/verify-email` to signed-in members is accepted as a fix. |
| 2026-11-15 | L18B merged (PR #48, `1e8bb46`): own rating from the server ("Rating"), welcome caption with no number, one "Contact support" action (absent without a server address), one handler for `email_verification_required` with "Send the code again", Profile "Verify email", reset ends on sign-in, `/auth/verify-email` open to signed-in members, helper notes updated. Flutter 1,521 to 1,533 tests. All 11 checks green. Next: L10. |
| 2026-11-15 | L10 merged (PR #49, `464fe51`): 22 acceptance tests in four files over one `AcceptanceWorld` (same-day flight, drive and sea runs, marketplace deadlines, alerts, no-show and reviews, staff two-step and exports reconciled with the dashboard, Google and reset claims, the switch matrix); the eleven L17 helper conversations rerun on the final build; release report `docs/WASSLA_L_SERIES_RELEASE_REPORT.md` and gallery in project files. No product code changed. Django 3,248 to 3,270 tests. The second pass tightened three tests (delivery code lock, payout after protection, ledger per account); shard 2 fixed by seeding settings and staff roles in the `TransactionTestCase`. All 11 checks green. Its two findings became L19 (advisor, plan 5.1g). Next: L19, paused by Ismail until he says. |
| 2026-11-15 | Handoff to another account, at Ismail's request (docs only): `HANDOFF.md` rewritten as the single starting point (state after L10, L19 paused, the next work, decisions, open items, working notes); `CLAUDE.md` rewritten for the current workflow and rules with no owner split, `AGENTS.md` points to it; the stale `.claude/MEMORY.md` and `.claude/memory/` removed; plan 1.1 ownership note updated. |
| 2026-11-16 | L19 merged (PR #51, `bfecca1`), started by Ismail: the stale staff-dispute sentence dropped from the helper notes (two console-only lines tightened, `INSTRUCTIONS.txt` regenerated, proof conversation answered "No"); a payout made without payout profiles takes its funding attempt's mode, so a deal funded in test is in `test` on the payout, ledger, dashboard and exports. No migration. Django 3,270 to 3,274 tests. All 11 checks green. Release report section 14: both findings closed. Next: hand Ismail the release report. |
