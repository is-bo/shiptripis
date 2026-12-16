# Reopen bank checks and protect unsettled cases

Payout reconciliation, execution and account refresh can restart after completion on a verified event. A bank failure without reversal evidence stays pending reconciliation. The case remains protected until there is affirmative bank settlement evidence.

PR #164 passed every check including Schema drift. The bank event suite covers all three wakes, signed failures awaiting reversal proof and test_retention_needs_settled_active_bank_evidence_even_when_payout_says_paid. The local suites passed 46 and 14 tests. No live changes.
