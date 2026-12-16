# Require fresh email proof after repeated failed sign-ins and resets

At the account failure threshold, the original credential and a single-use mailbox code are both required. Resending invalidates queued copies. The phone keeps the original destination and supports English, French and Arabic. The staff work emails and both migrations from #185 are included.

PR #183 passed every check including Schema drift. The account limits tests cover the twentieth failure, reset replacement, expiry and replay. Mobile widget tests cover both flows. Staff alert and outbox tests passed together on a fresh database.
