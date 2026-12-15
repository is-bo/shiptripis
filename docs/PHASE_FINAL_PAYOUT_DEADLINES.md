# Keep pending payout deadlines when the sweep runs

The payout sweep now restores only missing or spent work. A pending reconciliation or execution job keeps its own deadline. Before this, every 30-second sweep pushed a five-minute bank confirmation check back again, so it never came due, and deliberate waits such as a pending connected balance were cut short. A failed job is revived once under a row lock, so two sweeps cannot both revive it. The shared scheduler is unchanged for its other callers. No money rule changed.

PR #191 (Astra's implementation, reviewed and completed by Claude) passed every check including Schema drift. Tests cover ten sweeps that leave a pending reconciliation due at five minutes and then run it, a one-hour execution wait kept with its attempts, and a failed job revived exactly once.
