# Fixed price (FP, 2026-12-17)

## What and why

Owner decision (Ismail, 2026-12-16): **the sender pays a fixed amount**, computed by the same price
formula for every route, **with no negotiation and no deposit: the full amount is paid before the
request is posted.** If no traveler takes the parcel by its deadline, **the sender chooses: extend
the deadline, or a full refund (Wassla's fee included).** There is no cash option. The console-set
exchange rate stays locked per payment and the dinar rail stays hidden when
Chargily is off.

This replaces: the sender's chosen reward and its minimum/recommendation band, the posting deposit
(percentage, band, sender's own amount, the "pay after acceptance" timing mode), offers and
counter-offers with a price, raising a waiting offer, "only a higher offer after a decline", the
traveler's own route price (price per kg and minimum per parcel) and the "Lowest price" sort.

## The rules

### 1. One price, fixed at posting

- The traveler's reward is the formula's **suggested price at posting**: Wassla's minimum for the
  parcel's chargeable weight and straight-line route distance, times the recommendation multiplier
  (120%), plus the short-deadline amount, rounded up to €0.50 (`apps/matching/pricing.py`, unchanged).
  Wassla's fee is added on top at the commission rate. The sender pays reward + fee.
  *(Lead choice, pending Ismail's answer on the decision card: the suggested price, not the bare
  minimum. Switching is one line: `fixed_reward_eur_cents` in `apps/matching/posting_pricing.py`.)*
- The server computes it. A client never sends a reward. The price is frozen on the posting payment
  order (`terms_snapshot["posting_price"]`) at creation and is never recomputed: a later settings
  change, a deadline change or a boost never changes it.
- Every offer for the request carries exactly the frozen numbers (reward, commission rate, fee,
  total), recomputed from the posting order's own settings version and checked equal to the amount
  paid. There is no matched-route minimum any more: the traveler sees the fixed reward and accepts it
  or declines.
- After posting the sender may change the ready window and the deadline, and may move pickup or
  delivery to another city in the same country to fit a trip (a partial match). The price stays
  locked at what they paid: no extra charge and no refund of any difference (Ismail, 2026-12-17).
  Weight, size and countries never change (cancel and post again); none of these edits reprice.

### 2. Full payment before posting

- Creating a request always creates it unpublished (`awaiting_deposit`, shown as "Payment needed")
  with one posting payment order for the **full total** (`PaymentOrder.Purpose.POSTING_DEPOSIT`).
  Paying it publishes the request (unchanged mechanism). The sender cannot choose another amount.
- After publishing, the sender prepays each Boost increase and its incremental commission before
  the ranking or traveler reward changes. See [Paid Boost](PHASE_PAID_BOOST.md) (2026-12-18).
- At acceptance the posting payment and paid Boosts fund the deal. A separate shortfall, such as
  an earlier partial staff refund, can still leave a balance due.

### 3. Currency (pending Ismail's answer on the decision card)

- Lead choice: a request can only be carried by a traveler who can be paid in the currency the sender
  paid (card = euros: Stripe or manual euro payouts; Chargily = dinars: manual dinar payouts). A
  traveler with payout methods but none in that currency cannot be proposed to or accept
  (`payment_currency_not_accepted`); a traveler with no payout method yet is asked to choose one at
  acceptance (`payout_preference_required`, unchanged). The "deposit in another currency pays only
  Wassla's fee" rule of spec section 24 goes, because it would make the sender pay twice.

### 4. No negotiation

- The sender proposes first, at the fixed price, to one trip (`POST /api/matches/propose` without a
  reward). The traveler accepts or declines. There is no counter-offer and no raise.
- **A decline closes that parcel and trip.** The sender cannot propose to the same trip for the same
  parcel again; another trip or another parcel starts fresh. ("Only a higher offer, at most two
  declines" and "No more offers for this parcel" go, because the price cannot change.)
- One waiting offer per parcel and trip, the response deadline and reminder, "I can carry this", the
  boost-change confirmation of a pending offer (`offer_economics_changed`,
  `/api/offers/<id>/confirm-total`) are unchanged.

### 5. Nobody by the deadline: extend or full refund

- At the deadline of an open request with no deal, the sender is notified: "No traveler by your
  deadline. Extend it, or get a full refund." The request stays the sender's to decide for **7 days**
  (lead choice, `EXPIRED_REQUEST_CHOICE_WINDOW`); travelers cannot match it in the meantime because
  its deadline has passed.
- **Extend**: the sender sets a new deadline (and pickup window if needed) through the usual parcel
  update. The same paid price and Boost carry over for free. Pending proposals for the old dates
  are withdrawn (unchanged rule).
- **Full refund** returns the posting and Boost payments including all fees
  (unchanged cancel path; card refunds are automatic, dinar refunds wait in the staff refund queue).
- With no choice after 7 days the request expires and is refunded in full automatically (the
  existing expiry refund, moved from the deadline to the end of the choice window).

## Contracts

Money is in integer EUR cents except for explicit provider amounts in the payment currency.

### Posting price (`PostingPriceQuote.as_dict()`)

```json
{
  "currency": "EUR",
  "traveler_reward_eur_cents": 1650,
  "economics": {
    "traveler_reward_minor": 1650,
    "commission_rate_bps": 2500,
    "platform_fee_minor": 413,
    "sender_total_minor": 2063
  },
  "commission_rate_bps": 2500,
  "pricing_version": "...",
  "business_settings_version": 7,
  "actual_weight_kg": "3.00",
  "volumetric_weight_kg": "1.50",
  "chargeable_weight_kg": "3.0",
  "estimate_method": "posting_estimate:canonical_place_great_circle",
  "estimate_basis": "route_free_straight_line"
}
```

### Endpoints

| Endpoint | Change |
|---|---|
| `POST /api/parcels/pricing-quote` | Body: route, category, weight, size, `ready_window_end`, `deadline_at`. No `chosen_reward_eur_cents`, no `boost_eur_cents`. Answer: the posting price above. |
| `POST /api/parcels/delivery/v1` | No `sender_proposed_reward_eur_cents`, no `posting_deposit_eur_cents`. Always `awaiting_deposit`. Answer: the parcel, `posting_deposit` (the order summary: `public_reference`, `amount_eur_cents`, `status`, ...) and `pricing` (the posting price). |
| Parcel read payloads | `sender_proposed_reward_eur_cents` is renamed `traveler_reward_eur_cents` (the fixed reward). `total_offered_reward_eur_cents` unchanged. |
| `GET /api/parcels/<id>/pricing` (sender only) | `price` (the frozen posting price), `boost`, `chosen_terms` (reward + fee + boost + boost fee), `payment` (`public_reference`, `amount_eur_cents`, `paid_eur_cents`, `outstanding_eur_cents`, `order_status`, and the remaining refund in `refundable_eur_cents`, `refundable_amount_minor`, `refundable_currency` when known), `deadline_passed`, `auto_refund_at` (null unless the deadline passed), `actions` (`can_pay`, `can_edit_boost`, `can_extend_deadline`, `can_cancel`). No `minimum_*`, `recommended_*`, `chosen_*`, `deposit`. |
| `GET /api/parcels/<id>/posting-deposit` | `request_status`, `order` (summary, payment options, settlement), `price`. No `timing_mode`, `deposit_required`, `quote`. `POST` is removed. |
| `PATCH /api/parcels/<id>` | `ready_window_start`, `ready_window_end`, `deadline_at`, and `pickup_place_id` / `delivery_place_id` to another city in the same country (`route_country_changed` otherwise, `route_too_far` beyond the limit of addendum section 30); the price stays locked. This is also how a passed deadline is extended. |
| `POST /api/parcels/<id>/cancel` | Unchanged; on an open request it is the full refund. |
| `POST /api/matches/propose` | No `traveler_reward_eur_cents`. New refusal `payment_currency_not_accepted`. After a decline of this parcel by this trip: `traveler_declined`. |
| `POST /api/offers/<id>/counter`, `POST /api/offers/<id>/raise` | Removed. |
| `POST /api/offers/<id>/decline` | `no_more_offers` is gone (a decline always closes). |
| `POST /api/offers/<id>/accept` | New refusal `payment_currency_not_accepted`. |
| `GET /api/matches/find-travelers` | No `listed_price`, no `sort=price`. A trip that declined this parcel is marked declined, with no propose action. |
| `/api/journeys/<id>/pricing`, `/api/journeys/pricing-policy` | Removed, with the journey price fields in journey and listing payloads. |

### Notification

`parcel.deadline_passed` to the sender at the deadline, opening the request, with `auto_refund_at`.

## Also removed with the old rules

- Settlement's M4 path (`_foreign_credit_cents`, `_require_split_stays_payable`, the deposit-first
  refund share and the `settlement_split_not_fundable` refusal): it existed only for a deposit paid in
  another currency than the payout's, which acceptance now refuses. Refunds are taken from the
  balance first, then paid Boosts in reverse order and finally the posting payment.
- `apps/finance/money.py` `clamp` / `percentage_of` (only the deposit band used them), the provider
  `timing_mode` and the order's `deposit_credit_*` fields, the console's "Posting deposit" card and
  its four policy rows.
- App: the deposit screen and its presets, the reward stepper and band, the traveler price card and
  journey price step, the counter and raise sheets, "No more offers", the fee-only credit notices.

## Gate evidence

- Screenshots, 360 px, English and Arabic (`docs/screenshots/fp/`, regenerate with
  `flutter test --dart-define=FP_SCREENSHOTS=true test/fp_sender_fixed_price_test.dart
  test/phase8ff1_deposit_guidance_test.dart test/o2_repeat_offers_test.dart`): posting payment,
  deadline-passed choice, dates sheet, the traveler's accept/decline screen, the propose
  confirmation.
- Second pass on money, races, authorization and idempotency: on the pull request.

## Left for later (needs Ismail's approval for any column drop)

- Unused columns: `Journey.price_per_kg_eur_cents` and `min_price_eur_cents` (with their check
  constraint), the `JourneyPriceChange` table, `Offer.parent_offer` and the `countered` /
  `superseded` offer statuses (kept for old rows), `MatchEvent` kinds for counters.
- Unused settings keys: `payments.timing_mode`, `payments.posting_deposit.*` percent/band/chosen
  minimum, traveler pricing switch and maxima. They stay in old settings rows and are no longer read.
- Identifiers still say "deposit" (`POSTING_DEPOSIT`, `awaiting_deposit`, `/posting-deposit`,
  `DEPOSIT_EXPIRY_REFUND`, refund reasons `deposit_unused` / `deposit_expiry`): they now name the
  full posting payment. Renaming them (with their database values) is a separate cleanup.
