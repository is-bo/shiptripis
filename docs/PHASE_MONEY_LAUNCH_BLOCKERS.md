# Money launch blockers M1 to M7 and the refund policy of 2026-12-03

The seven Money items of `docs/LAUNCH_BLOCKERS.md`, plus the refund policy Ismail approved on
2026-12-03. Design notes: `docs/MONEY_BLOCKERS_PLAN.md`. Code drafted by DeepSeek workers at max effort
in four worktrees (refunds and events; awards and setup; refund policy and two-currency split; automatic
EUR payouts), each reviewed, corrected and integrated by the lead (Opus). Nothing is deployed by this
change and no switch is changed.

## M1: Stripe refunds are read back, never created twice

- A refund with a stored Stripe id is read back (GET) and never posted again. Only a refund with no id
  is posted, and only after looking for a refund an earlier, lost answer may have created: every refund
  carries `metadata[shiptrip_refund]`, and `StripeGateway.find_refund` lists the payment's refunds and
  matches that key (two matches raise, they are never guessed between).
- One mapping for every answer, from the worker or from a Stripe event: `apply_refund_observation`, under
  the payment order lock, then the refund lock. `succeeded` completes the refund; `failed` or `canceled`
  sends it back to pending for staff, and a refund that had already been counted as succeeded writes a
  ledger reversal (`refund_reversal:{id}:{n}`), so a later settlement is not double-counted; `pending`
  is read again in 5 minutes, then escalated. An answer that does not match the local refund (amount,
  currency or payment) is held for staff (`provider_refund_mismatch`).
- `PaymentRefund.provider_status` (migration `finance.0040`) stores Stripe's last word. Staff may settle
  a Stripe refund by hand only once Stripe said failed, canceled, rejected or unsupported, never while a
  provider call is in flight. Chargily refunds stay manual, as before.

## M2: traveler awards from a late cancellation or a dispute are paid

- One release gate for the Stripe and the manual DZD rail (`payout_execution.assert_release_gate`), one
  lookup of the balance payment (`_balance_order_for`).
- A settlement award on a closed deal is released by the same path as a delivery payout, and setup
  that finishes later re-arms it (`reevaluate_settlement_setup`).
- A refusal that only time or staff can lift (for example `payout_below_minimum`) is stored on the payout
  once and notified once; a hold or a dispute is never stored as a refusal, so lifting it frees the
  payout.

## M3: a EUR payout funded before Stripe setup is paid once setup is done

- The release gate re-reads the traveler's Stripe account each time instead of trusting the
  `payout_setup_required` flag written at funding time.
- The account turning ready runs `release_after_account_ready` after commit (the EUR twin of the DZD
  profile approval). A payout funded before any account existed binds the account first
  (`complete_initial_eur_setup`). A lost trigger is caught again at the end of the 48-hour window.

## M4 and the refund policy

Policy, as approved: a full refund on an early sender cancellation (more than 24 hours before), a
traveler cancellation or no-show, an unmatched request and a traveler-fault dispute. A late sender
cancellation (24 hours or less) pays the traveler 25 % of the base reward (Boost excluded), at most
EUR 15; Wassla keeps its fee and the rest goes back to the sender. A sender no-show settles like a late
cancellation. After pickup only a dispute moves money. Wassla absorbs card and Chargily fees on refunds:
every refund returns the full amount paid and no code deducts a provider fee.

- Business settings revision `core.0012` (pricing version `v1-refund-policy-2026-12-03`): compensation
  2,500 basis points, cap 1,500 cents, fee kept 10,000 basis points. One helper computes the late split
  (`deals.cancellation.late_sender_split`) for the quote and the cancellation itself.
- `record_no_show` for the sender now settles by default (the staff can still choose a full refund or
  "record only"); a traveler no-show stays a full refund.
- M4: on a deal paid in two currencies, a dispute split that lowers Wassla's fee returns the deposit's
  part above the new fee first, to the deposit, in its currency (`deposit_share`), and the split is
  checked against what each payment can still fund before any refund or liability is written
  (`settlement_split_not_fundable`). Ismail's decision of 2026-12-03.
- The staff assistant's knowledge files and the console wording follow the new policy.

## M5: no bank payout past a failed transfer slice

- The bank stage pays only what this payout's own accepted transfers cover, net of reversals; one failed
  slice stops it. A shortfall opens a durable hold (`transfer_coverage_short`), written outside the
  refused transaction so it survives.
- A rejected, accepted or observed slice settles the attempt through one helper
  (`_settle_transfer_slices`), whatever order the answers arrive in.

## M6: a crash between commit and the Stripe call neither strands nor duplicates a payout

- A `committed` transfer or bank instruction whose lease expired with no Stripe id becomes `unknown`
  (`_expire_stale_commitments`, under the deal, payout and operation locks); it is never claimed again
  (`_commit_dispatch` claims only `prepared`).
- `unknown` has one recovery policy for both stages: replay the same key within 23 hours, after that look
  the object up by `metadata.shiptrip_operation`, and leave it to staff if Stripe has none. Reconciliation
  does the same lookup, read-only.

## M7: a failed read from Stripe never marks an event done

- Refund, dispute, transfer and Connect bank-payout events always read the object back. A transport
  failure re-raises, so the event stays retryable; a definite refusal is recorded as ignored
  (`refund_retrieve_refused`, `dispute_retrieve_refused`, `transfer_retrieve_refused`,
  `payout_retrieve_refused`).
- Chargeback and external-refund holds are bound to the verified source, so two disputes on one deal hold
  and clear separately. The release check also sees holds on the credited deposit's capture.
- Transfer and Connect payout events with an unknown id are bound by their operation metadata before
  being classed as unexpected.

## Tests

New: `test_money_m1_m7_refunds_events.py`, `test_money_m2_m3_awards_setup.py`,
`test_money_m4_refund_policy.py`, `test_money_m5_m6_payout_execution.py`. They drive the real Stripe
gateway against a fake HTTP session that keeps Stripe's idempotency semantics, and drive payouts until
`paid`.

Rewritten to the new rules (none removed or weakened):

- `test_recovery.py`: its fake answered a reused refund key with a fresh success; it now answers pending,
  then a GET answers succeeded, which is what Stripe does.
- `test_phase4_protection.py`: the payout is held back by an account that is not ready
  (`payouts_enabled=False`), because the gate now re-reads the account instead of a stored flag.
- `test_h8a_guards.py`: the fake payout names its basis, which the shared gate reads.
- `test_phase4_cancellation.py`, `core/tests/test_business_settings.py`: late cancellation and no-show
  amounts follow the 2026-12-03 policy instead of the old fee split.

## Not done here (follow-ups)

- An award below Stripe's minimum (EUR 1) is held for staff (`payout_below_minimum`); there is no
  automatic way to pay it.
- A payout refused because the Stripe account was not ready is re-run when the account turns ready and at
  window end; a staff hold on the account lifted later has no automatic re-run.
- A Connect bank-payout event that names an operation but does not match it is logged without a hold
  (a mismatching transfer event does open one).
- A test/live mode mismatch on a traveler's Stripe account makes the end-of-window release fail with an
  error instead of a stored refusal.
- The no-show result field is still called `sender_refunded` when only part is refunded.

## Schema

Migration `finance.0040` adds `PaymentRefund.provider_status`; `core.0012` is data only.
`backend/contracts/sql/schema.sql` is regenerated.
