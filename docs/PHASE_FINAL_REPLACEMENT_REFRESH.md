# Refresh a replacement payout account before the traveler confirms

A traveler can confirm a replacement payout account at any time after it is offered. Before this, the change disappeared from the traveler's screen and confirmation was refused once the new account's readiness was older than 15 minutes, because only staff approval refreshed it. Opening or confirming the change now refreshes a stale account the same way staff approval does: the Stripe call happens outside database locks, then the traveler, payout, destination, amount and state are checked again under lock. A failed refresh or any change in the meantime refuses the confirmation and changes nothing.

PR #195 passed every check including Schema drift. Tests cover a stale account refreshed then confirmed, no Stripe call while readiness is fresh, failed refreshes, a rebound or retired account, another account, a hold or an amount change during the refresh, and other users.
