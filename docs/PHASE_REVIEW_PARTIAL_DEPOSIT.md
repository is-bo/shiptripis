# Apply the remaining deposit after a partial refund

Ismail chose to use the remaining €3 of a €5 deposit after a €2 refund. A €20 delivery then costs the sender €17 at checkout. The existing currency and fee caps still apply. Expiry and cancellation refund unused money, including when a different refund is still pending.

PR #163 passed every check including Schema drift. PartialDepositTests covers matching, reserved amounts, expiry and cancellation. Local payment tests passed 99 cases and 15 focused checks. No live changes.
