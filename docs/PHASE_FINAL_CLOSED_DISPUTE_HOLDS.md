# Release closed chargeback holds for retention and audited staff clearance

A chargeback's hold no longer keeps a closed case forever. When Stripe closes a dispute (won, lost or inquiry closed), the case becomes eligible for retention once the normal period has passed since the signed closing event, the same way for all three outcomes. The 180-day card minimum, other disputes, preservation orders and other holds still apply. Staff with the hold permission may clear a chargeback hold only after that dispute is closed, with a reason, never on their own case, and with an audit entry showing before and after. An open dispute's hold cannot be cleared, and nothing releases money automatically.

PR #194 passed every check including Schema drift. Tests go through the real signed webhook: created then closed lost, warning_closed and won; retention only after the period; staff refused before closure and audited after.
