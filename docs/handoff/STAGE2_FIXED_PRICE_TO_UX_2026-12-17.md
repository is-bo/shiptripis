# Stage 2 handoff: fixed price → mobile UX redesign a–f (2026-12-17)

Stage 2 of Ismail's ordered plan (countries + bugs → **fixed price** → mobile UX a–f → admin console
redesign → one deploy at the very end). Nothing is deployed and no app was built.

## What landed

PR #213 into `main`: the fixed price, server, console and app. Design and contracts:
[PHASE_FP_FIXED_PRICE.md](../PHASE_FP_FIXED_PRICE.md); rule text: spec addendum section 30 and the
CLAUDE.md invariant.

- **One price.** The server prices the parcel at posting (route, weight, size, dates); the sender
  sees reward, Wassla fee and total and cannot change them. Frozen on the posting payment order.
- **Full payment before posting.** Every new request starts `awaiting_deposit` ("Payment needed")
  with one order for the whole total; paying it publishes the request. At acceptance the deal is
  funded from it; only a Boost (added after publishing) can still be owed.
- **No negotiation.** The sender asks a traveler to carry the parcel at the fixed price; the
  traveler accepts or declines. No counter-offer, no raise, no traveler price per kg, no "Lowest
  price" sort. A decline closes that parcel for that trip.
- **Currency.** A traveler carries a paid parcel only if paid in its currency (card = euros,
  Chargily = dinars): `payment_currency_not_accepted` at propose and at acceptance.
- **Deadline passed.** The sender gets `parcel.deadline_passed` and a card on the request: "Extend
  the deadline" (dates sheet) or "Get a full refund". With no choice, a full refund after 7 days.
- **Route, weight and size fixed after posting, with one city exception.** After posting the sender
  may change the dates and deadline and move pickup or delivery to another city in the same country
  to fit a trip (a partial match), at the locked price: no extra charge and no refund of any
  difference (Ismail, 2026-12-17). Weight, size and countries never change (cancel and post again).

## For the UX stage (read before following the ChatGPT redesign doc)

`/mnt/project-files/ux-redesign/ismail-plan-and-chatgpt-ux-2026-12-16.md` was written before the
fixed price. Where it talks about prices, the fixed price wins:

- Section 7 "Review and starting offer" is now **Review and price**: there is no starting offer to
  explain, only the fixed reward, the fee and the total, then "Pay to publish". The post-creation
  flow it asks for (pay, then a "Your parcel is published" screen) still applies.
- Section 10 (offers and negotiations): **there is no counter-offer or "Propose another price"**.
  An offer screen has one decision: the traveler accepts or declines; the sender can withdraw. The
  "Accept price · €58" pattern still fits the traveler's button. Ignore 10.4 entirely.
- Home "Needs your attention" items to plan for: unpaid posting ("Pay to publish"), deadline passed
  ("Extend or refund"), a Boost left to pay after acceptance, an offer waiting for the traveler.
  Drop "Counter-offer received" / "Karim proposed a new price" (section 5.4 table, 4.3 example).
- Money shown on any screen comes from the server (`/api/parcels/<id>/pricing`: `price`,
  `chosen_terms`, `payment`, `deadline_passed`, `auto_refund_at`, `actions`). The app never adds
  numbers; follow `actions` (`can_pay`, `can_edit_boost`, `can_extend_deadline`, `can_cancel`).

Screens this stage built that the redesign will restyle: `posting_payment_screen.dart`,
`request_dates_sheet.dart`, the deadline-passed card and footer rules in
`request_detail_screen.dart`, the review step in `request_create_screen.dart`, the propose sheet in
`discovery_screen.dart`, `negotiation_screen.dart` (accept/decline only). Gate screenshots:
`docs/screenshots/fp/`.

Known rough edges left for the UX stage:

- The request status pill still says "Finding a traveler" while the deadline-passed card is shown.
- The traveler's offer header shows an empty route line when the match payload has no place labels.
- Find travelers: for a trip that only fits after a route change, the server suggests the new city
  (`parcel_update` with `pickup_place_id`/`delivery_place_id`, `update_parcel` available). Since
  Ismail's decision of 2026-12-17 a place may move to another city in the same country at the locked
  price, so the app should offer that update again instead of hiding it and showing "route fixed"
  (`parcelUpdateMovesRoute`).

## Decisions taken in this stage (recorded on PR #213)

- Ismail (2026-12-16): fixed amount, same formula, no negotiation, no deposit, full payment before
  posting; nobody by the deadline → extend or full refund; no cash option; boosts unchanged.
- Lead, decision cards still open for Ismail (built on the recommended option): the fixed reward is
  the formula's **suggested** price, not the bare minimum (one-line switch,
  `fixed_reward_eur_cents` in `apps/matching/posting_pricing.py`); only travelers paid in the
  sender's currency can carry a paid parcel.
- Lead: 7-day choice window after the deadline (`EXPIRED_REQUEST_CHOICE_WINDOW`); weight and
  countries cannot change after posting, while a city within the same country can (Ismail,
  2026-12-17).

## Behaviour worth knowing

- A deal is funded at acceptance, so its traveler sees the exact addresses from that moment
  (before, only after the sender paid the balance).
- A staff refund of part of a posting payment before acceptance leaves the request open; at
  acceptance the refunded part becomes a balance the sender pays.
- Finance dashboard and exports read a deal paid only by its posting payment in that payment's
  mode (test or live); the ledger infers it from the credited order.

## Left open (not blocking)

- Cleanup needing Ismail's approval: the unused columns and settings keys listed at the end of the
  phase record (journey price columns, `JourneyPriceChange`, counter-offer columns and statuses,
  deposit settings keys), and renaming the "deposit" identifiers that now mean the posting payment.
- Deploy notes from stage 1 still apply (Connect countries); migrations to run: finance 0044–0046, parcels 0018.
