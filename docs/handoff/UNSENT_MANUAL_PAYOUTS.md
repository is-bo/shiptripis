# Correcting an unsent manual payout · 20 December 2026

Open a manual EUR or DZD payout under **Finance → Payouts**. **Cancel unsent payout**
applies to a transfer recorded as Processing, Sent or Paid only when the bank never
sent the money. First stop any instruction that could still execute. Verify the bank
record before attesting that no money left Wassla. The console cannot recall a transfer.

See the correction form with synthetic data at [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/manual-unsent/correction-390.png)
and [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/manual-unsent/correction-1440.png).

- A prepared claim still uses **Release the claim**. A committed instruction needs
  Finance or Super Admin, a fresh two-step verification, explicit confirmation and a
  written reason. The actor cannot be the sender or traveler. The helper cannot submit it.
- The server checks the operator, version, attempt, payment environment, allocations
  and settlement evidence under lock. It refuses Stripe payouts, holds and disputes.
  Inconsistent records need investigation. Never clear a hold solely to allow cancellation.
- The traveler remains owed the amount. Cancellation releases the attempt's funding
  reservations and returns the payout to Eligible. A paid mistake also needs a linked
  reversal of both original ledger entries. Receipts, events and the original posting stay
  in history. A later payment needs a new instruction and a separate posting.
- An exact retry adds no posting or audit. The traveler gets a status update if the
  payout had been recorded as Sent or Paid. No provider call or automatic payment occurs.

## Verification and release

Focused checks covered both currencies, replay and races, access revocation, stale
verification, holds, dispute freezes, ledger integrity, rollback, and a later payment.
The dashboard balances match before payment, after settlement, after correction and
after a fresh settlement. Missing evidence still triggers a discrepancy.

At the next separately approved deployment, apply the role grant in
`admin_panel.0014_cancel_manual_payouts`. Its reverse removes that grant from Finance
and Super Admin. No tables or columns change. Only simulated payments and local test
accounts were used. No live checks or changes were made.
