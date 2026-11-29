# C1 traveler currency

[Approved plan](handoff/astra/results/c1-plan.md) and [owner decisions](../HANDOFF.md).

## Funding and checkout

The traveler chooses a currency before any new deal funding, including a deposit-only deal.
Payout profiles switched off pauses deal funding. A posting deposit can be collected before
a traveler is selected. Applying it requires a compatible traveler and reserves only the
part of the deposit credited to the deal.

The sender can pay the reward, platform fee and Boost through one accepted rail. Stripe
collects EUR for Stripe Connect. Chargily collects DZD for manual DZD settlement. A credited
DZD deposit fixes the balance and award rate. A DZD balance without a deposit freezes its
first applicable capture rate. Both use server-side whole-dinar ceiling arithmetic.

Order reads and the checkout tap use the same payout preflight. The G1 checkout decision
still controls holds, recovery and provider-confirmed closure. Only the payer's own eligible
stored checkout can be resumed. The checkout write checks the traveler's current preference
under the payout-method set lock. It checks again before giving out a newly stored hosted
URL. Captures that arrive after a preference change are recorded and refunded on their
original rail when they can no longer be applied.

The order response always carries `providers`. Empty options include a safe reason.
`chargily_quote` follows the selectable rail list and uses the same rate. A guest sees
their existing amount and payment status with a generic unavailable reason when their rail
is missing. Existing links retain status and revocation. F2 consumes these fields on the phone.

## Frozen payout

The snapshot records the matched currency and source, and uses the `payout_routing_v2`
policy version. The same transaction carries the locked funding decision through ledger
posting and the deal's transition. Preference changes after funding leave the snapshot
stable. For DZD the reservation and receipt workflow rechecks the applicable Chargily
sources and original rate. EUR transfers preserve verified source-charge and mode checks.
Staff settlement needs the frozen instruction and receipt workflow.

Switching off Chargily intake hides new DZD and Both preferences. Previously accepted
payments still reconcile, and frozen instructions can continue through their own gates.
Delivery protection, disputes, holds and the funded arrival floor still apply. Protection
closeout records the Deal timeline event and notifies both parties once. A separate
eligibility entry requires an eligible payout. Repeating a zero award leaves a cancelled
payout and its ledger entries as recorded.

## Evidence

| Rule | Regression evidence |
| --- | --- |
| Owner and guest options, stale resume and authorized checkout | `test_phase8fc_provider_currency.py`, `test_checkout_gate.py`, `test_guest_payment.py`, `test_j7c_guest_link_ux.py` |
| Profiles off, wrong currency, late capture and payout replay | `TravelerCurrencyTests` and `test_phase8fh1_foundations.py` |
| Deposit rail mismatch, profiles off and frozen DZD balance | `test_posting_deposit.py` covers counter acceptance after the traveler restores consent, and unapplied captures with a different rate or mode. `test_j2_pricing_deposit_guest.py` covers the posting and guest entry points. |
| Locking and serial preference changes | `test_f1_payout_method_set_race.py`, `test_concurrency.py` |
| DZD reservation, receipt, review and replay | `test_phase8fh4_manual.py` and `test_payout_initial_setup_reconciliation.py` |
| EUR dispatch source and protection | `test_phase8fh3_execution.py`, `test_phase4_protection.py`, and `test_phase4_settlement_bounds.py` |
| Exposure after payout confirmation | The forced-second-dispute case proves refusal before every write. The ordinary second-dispute and excess-refund cases still pass. The H3 execution test preserves staff refunds within the unreserved amount after committing a transfer. |
| First red run | Against `24a2964`, the new direct Stripe case reached the provider, profiles-off orders advertised rails, and the incompatible capture funded the deal. The DZD option remained present before the switch gate. |

K7 measures payout-method setup for an empty profile and for a saved EUR declaration.
The active business settings lookup is the one C1 query for the Chargily switch. PostgreSQL
measured six statements for the empty profile and nine for the EUR declaration, including
F1's existing account and creation reads.

No database schema change.

## 360 px guest page

The existing unavailable state is rendered with the packaged fonts and mark. The two
representations contain neither a payment form nor a currency preference or guest identity.

- [English](screenshots/c1/guest-unavailable-en.png)
- [Arabic](screenshots/c1/guest-unavailable-ar.png)
