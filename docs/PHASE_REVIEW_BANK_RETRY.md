# Sweep every payout and secure bank retries

Scan past the first page, preserve cumulative reversals, block automatic resubmission after bank rejection and require a separate authorized reviewer and audited reason.

PR #175 passed every check including Schema drift. 56 local execution tests passed, including test_higher_reversal_survives_observations_that_finish_out_of_order and test_a_definitive_bank_rejection_leaves_the_money_at_the_account. No live changes.
