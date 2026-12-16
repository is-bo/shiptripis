# Replacing a retired Stripe payout destination

This revision of Round 4 package O precedes implementation. Integrate the refund safeguards first. Exercise payment services only with fakes. Leave activation, credentials and provider accounts alone.

## What the traveler can approve

An existing, positive EUR Stripe transfer must have a frozen funding snapshot and an active instruction pointing at a retired account. An empty first setup follows the existing setup process. Dinar payouts keep their instruction. The new account must be different, active, ready on a fresh server check and attached to the current version of the same ready method, owner, platform and payment environment.

Offer a change only before external commitment. Eligible states are waiting for eligibility, eligible, blocked for setup or scheduled locally. Exclude held, frozen, failed, exposed, uncertain, processing, sent, cancelled and paid payouts. Check the same conditions under lock on confirmation and approval. Preserve the original release date and every independent block.

Use the existing public payout reference for the member detail and confirm-destination action. Return only the replacement version's public reference, a safe masked label and the expected payout state version. Never show a Stripe identifier or a short account number. Use localized wording and confirm the displayed account explicitly. Only the payout owner may submit. Repeated confirmation of the same version and payout state records one consent.

## What Finance can approve

Require both review and sensitive-view permissions, a current traveler confirmation, a reason and the existing own-case check. Bind approval to the exact confirmation. Re-read all facts on the server. Bind consent to both destinations, the traveler, the payout, its currency and amount. Reject stale confirmation after a material state change or a hold, even a cleared one. A routine daily recheck of the same retired account preserves the decision. Show the reviewer both masked accounts, the holder country, readiness, the last check and the confirmation time. Approval refreshes stale provider data, applies the observation under the account lock and validates the consent again under the payout locks. Keep an immutable amendment and audit the actor, reason and masked old and new destinations. Preserve the funding snapshot, amount, currency, exchange rate and funding sources.

Follow the aggregate lock order from payout execution, including orders and captures before payout. Lock the method and accounts deterministically and recheck membership. Retiring an account must recheck affected payouts after locking. Count only their current destination, falling back to the snapshot when there is no active version. Restart the transaction if the set changed instead of locking out of order.

Cancel only wholly local prepared attempts. Release every live slice once through payout_execution.release_allocation in that transaction. Never release a transferred slice or touch uncertain provider work. Prevent the old attempt from dispatching. Resume through normal eligibility checks or the existing settlement setup path for awards. Replace only a retired-account block. Re-arm durable checks even if an earlier job finished. Recompute available funding with refunds and reservations included. Never send money in the approval request. An old worker must recheck the payout version and active instruction before persisting a refusal. Block an unmatched funding allocation for review instead of assuming it belongs to the cancelled attempt.

## Bank updates

Use one monotonic transition check across callbacks, API responses and reconciliation. Validate platform, environment, payout and account identity, amount, currency and destination before side effects. Record signed event time and identity independently from retrieval time. Arrival is an estimate. A status fetched in response to an event can be newer than that event. Re-read when necessary and handle equal timestamps without treating event IDs as a clock.

No pending or in-transit update may undo paid. A returned payout stays returned. Require a verified provider failure and its matching reversal transaction before reversing a paid payout. If the return arrives first, check signed prior status or verified history. Keep ambiguous cases for reconciliation. Preserve the original payment time and post the compensating entry and notification once. Reverse only the bank allocation. Never repeat the transfer to the connected account. Ignore late acceptance, rejection and timeout responses when a verified callback has already settled the operation.

See Stripe's [payout fields](https://docs.stripe.com/api/payouts/object), [event data](https://docs.stripe.com/api/events/object) and [delivery ordering](https://docs.stripe.com/webhooks#event-ordering).

## Acceptance

Cover the two approvals end to end and prove the financial invariants above. Exercise stale and duplicate actions, missing consent, wrong party, insufficient permissions, wrong rail or environment, a new hold and an unready destination. Race retirement with funding, and approval with refund and dispatch. Verify prepared allocations are released once, including multiple slices. Test polls and callbacks in both orders, equal times, duplicates, missing return evidence, late replies on superseded disbursements, and no duplicate money or notifications.
