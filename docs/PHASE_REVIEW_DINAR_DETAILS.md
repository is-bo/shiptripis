# Retain audited dinar payout details

Finance can reveal retained bank details independently of an expired cheque. A pending payout still protects the matching cheque when its latest review needs attention.

PR #171 passed every check including Schema drift. Coverage includes test_needs_attention_cheque_is_kept_while_payout_waits_on_the_method and the paid payout reveal in test_superseded_cheque_and_receipts_wait_for_settlement_and_both_parties. No live changes.
