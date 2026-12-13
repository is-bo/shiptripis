# Bound routine polling of confirmed bank settlements

Routine sweeps retire a verified paid bank payout and its accepted transfers after 180 days. Open work, signed unresolved reversals and late bank alerts remain covered. Payments and retention periods are unchanged.

PR #187 passed every check including Schema drift. Tests cover the exact cutoff, old unresolved work, late events on both rails and paging.
