# Stage 1 handoff: countries and phone-test bugs → fixed price (2026-12-16)

Stage 1 of Ismail's ordered plan (countries + bugs → fixed price → UX a–f, one deploy at the very end).
Nothing below is deployed and no app was built.

## What landed (PRs into `main`)

| PR | What |
|---|---|
| #209 | CI pulls test images through `mirror.gcr.io` (Docker Hub rate-limits GitHub runners). Production images unchanged. |
| #201 | Stripe payouts for Portugal (`CONNECT_COUNTRY_CEILING` FR, DE, ES, PT). |
| #202 | Stripe payouts in the bank's own currency for UK, US, Canada (GBP/USD/CAD). Ledger stays EUR cents; the bank amount is what actually arrived on the connected account. Finance migration 0044. [phase record](../PHASE_LC_STRIPE_LOCAL_CURRENCY.md) |
| #203 | All fifteen countries in the pickers; docs list them and their payout rail. Dinar payout choice follows Chargily (server rule, app follows it). |
| #204 | Sender sees the pickup code only after adding the recipient; app opens Add recipient right after paying; traveler sees why they wait. |
| #205 | Traveler-specific dispute reasons (`not_as_described` new) enforced by the server; payout-hold box only while a dispute is open. |
| #206 | Delivery cards show the route (city labels); "Pickup time passed" label (parcel stays visible and offerable). |
| #207 | "I arrived early" and the sender's confirm/refuse removed; "I boarded" opens 3 h before departure, "I landed" only after departure. |
| #208 | No self-notifications (actor excluded at the shared publish point), one payment notice per party, bell = unread notices on the Active inbox. |
| #210 | AE, TR, CN, QA, SA, MA, TN: traveler adds bank details + bank document, staff review, staff send EUR by bank transfer (Wassla pays the sending fee; the traveler's bank may charge to receive, the app says so). Finance migration 0045. [phase record](../PHASE_ME_MANUAL_EURO_PAYOUTS.md) |

## Decisions taken in this stage

- Ismail: manual euro payouts — Wassla pays the sending fee (SHA); the app tells the traveler their bank may take a receiving fee.
- Ismail: UK, US, Canada on Stripe in local currency now (not manual).
- Lead: `payments.payout.manual_eur_enabled` reads **on** when a revision never set it (no money moves on that rail without a staff review and a staff-sent transfer). Staff switch it off in Business settings with an audited revision.
- Lead: the bell counts unread notices still on the Active inbox, so tapping it always shows what it counted.

## For the fixed-price stage (next)

Ismail's rule (2026-12-16): the sender pays a **fixed amount** from the same price formula, fair to all; **no negotiation, no deposit; the full amount is paid before the request is posted.** If no traveler is found by the deadline, the sender chooses: extend the deadline or a full refund (fee included). No cash option.

What exists today and will change:
- Negotiation: offers and counter-offers (`apps/matching`, offer economics `apps/matching/offer_economics.py`), the traveler's listed price per kg and per-parcel minimum (L4A), Wassla's minimum, boosts.
- Posting deposit: `PaymentOrder.Purpose.POSTING_DEPOSIT` and `_publish_request_after_deposit` in `apps/finance/services.py`; the deal balance order (`DEAL_BALANCE`) funds the deal at acceptance.
- Cross-currency leftover deposit refunds (P-series decision of 2026-12-02) will no longer apply once there is no deposit.
- Payout rails do not change: Stripe (EUR, or GBP/USD/CAD for UK/US/CA), manual EUR, manual DZD. EUR integer cents stay canonical.

## Left open (not blocking)

- Deploy step list additions: add PT, GB, US, CA to `STRIPE_CONNECT_ALLOWED_COUNTRIES` and to the Stripe dashboard's Connect countries; run migrations finance 0044/0045.
- Cleanup needing Ismail's approval: `DealArrivalReport` table, `Deal.arrival_confirmed_at`, old early-arrival event kinds (no writer since #207).
- Phone checks to do on the next build: Back after opening a notification; the new Add recipient hop after paying; manual euro bank-details screen in Arabic at 360 px.
- The manual euro bank-document picker takes photos only (the server also accepts PDF).
