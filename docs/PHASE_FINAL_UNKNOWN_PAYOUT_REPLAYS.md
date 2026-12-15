# Keep unknown payouts unknown after a credentials error

A payout whose transfer or bank payout result is unknown stays unknown when the retry hits a credentials or configuration error. Before this, a 401, 403, missing key or mode error during the retry was treated as Stripe refusing the payment, which could free the money and allow a second payout. Now only a definitive refusal from Stripe counts. Every other error keeps the operation unknown, keeps the money where it is, retries later, and puts the payout on a new staff work-list row, "Unresolved payout operations". That row is also in the staff alert emails and becomes urgent after 30 minutes.

PR #193 passed every check including Schema drift. Tests cover transfers and bank payouts with 401, 403, a missing key, mode and configuration errors, a platform mismatch and a refused preflight check. In each case there is no second payout and staff retry is refused, and a genuine refusal still works.
