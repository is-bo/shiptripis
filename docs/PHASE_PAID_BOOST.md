# Paid Boost before ranking (2026-12-18)

The sender can add extra reward to an open, paid request until acceptance or the deadline.
A payment order records the proposed increase. Only a verified capture changes the paid
amount, ranking weight and traveler total. Compatibility still runs before ranking.
A paid Boost cannot be reduced, removed, cancelled or refunded on its own.

## Price and checkout

The traveler earns the whole increase. The sender pays it plus the difference between
the new and previous fees. Each fee rounds up to a euro cent. The first paid Boost locks
the quoted commission rate for that request. At 25%, raising EUR 5.01 to EUR 5.02 costs
one cent because both fees are EUR 1.26. A provider may refuse such a small payment.
The previous Boost stays active and the sender can choose a larger increase.

- The sender reads `GET /api/parcels/<id>/boost` and sends the desired **total** as
  `boost_eur_cents` to `PUT` on that path. A repeated pending target returns the same order.
  An equal or lower paid target returns `boost_increase_required`.
- The response keeps `boost_eur_cents`, `economics` and ranking at their confirmed values.
  While editable, `pending_payment` can hold `public_reference`, the target `boost_eur_cents`,
  `increase_eur_cents`, incremental `platform_fee_eur_cents`, the debit `amount_eur_cents`,
  `payment_currency` and the proposed `traveler_total_eur_cents`.
- Use the order's provider quote for the actual payment amount. A `boost` order uses the posting
  payment provider, mode, currency and exchange rate. A browser return alone proves nothing.
- Sender pricing shows the gross posting payment and paid increases, including fees.
  On an unmatched request, `payment.refundable_amount_minor` and `refundable_currency` give
  the remaining refund in euro cents or whole dinars. `refundable_eur_cents` gives the
  accounting amount. All exclude refunds already paid or pending. Omit the amount from
  the screen if the server cannot quote it.

## Money and matching

The request lock serializes confirmation with acceptance, edits, cancellation and expiry.
An unverifiable payment waits for investigation. A verified success that can no longer apply
is recorded separately and refunded. Duplicate callbacks cannot add a second reward.
Open offers refresh after the payment commits. Acceptance checks the last displayed total.

Each applied capture remains a sender liability until acceptance. The balance order then
credits the posting payment and all paid increases. The ledger, payout sources and settlement
retain each payment reference. An earlier partial staff refund can leave a genuine shortfall.
If its reservation lapses, releasing the credit restores every paid source to the request.
Funded deals keep their cancellation, dispute and payout rules.

Extending the deadline keeps the paid Boost for free and closes the pending checkout.
Unmatched cancellation or expiry after the seven-day choice window refunds every remaining
posting and Boost payment, including fees, to its original source. Card refunds follow the
provider flow. Dinar refunds enter the staff queue.

## Verification

The focused tests in `apps/boosts/tests/test_paid_boost.py` cover incremental pricing,
DZD refunds, failed and late attempts, simultaneous captures, acceptance, cancellation,
expiry, payout allocation and ledger reconciliation. Related finance and matching tests
exercise real payment boundaries with simulated providers. The companion app is PR #227.
There are no new tables, settings, scheduled jobs or deployment steps.
