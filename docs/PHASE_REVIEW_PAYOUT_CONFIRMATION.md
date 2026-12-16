# Keep payout confirmations valid through routine checks

Unchanged daily checks preserve the traveler's approval. A changed destination, amount, currency, party or intervening hold invalidates it. Staff see masked details, country, readiness and confirmation time. Stale readiness is refreshed and rechecked under the financial locks. Old confirmations without the new digest require fresh consent.

PR #165 passed every check including Schema drift. The 137 passing local tests include test_daily_recheck_preserves_consent_and_approval_refreshes_readiness and test_approval_revalidates_after_readiness_refresh. No live changes.
