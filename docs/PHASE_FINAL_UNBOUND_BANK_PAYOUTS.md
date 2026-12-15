# Surface bank payouts Stripe created but we could not bind

A bank payout that Stripe created but that does not match our records is now stopped and shown to staff instead of being retried forever without anyone seeing it. When Stripe answers for one of our bank payouts with a payout that fails the identity check, the payout gets one execution hold and its operation is marked unknown. It then appears on the "Unresolved payout operations" work-list row and in the staff alert emails. Stripe's id is still recorded only on a real match, no money is released, and no second bank payout can start. A legitimately newer answer still changes nothing.

PR #196 passed every check including Schema drift. Tests cover the answer arriving by response, search or event, repeated observations, a replay keeping its unknown time, and matching and late answers that must change nothing.
