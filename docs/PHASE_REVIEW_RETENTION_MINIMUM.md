# Enforce the 90-day retention minimum

Every configurable case period must be between 90 and 36,500 days inclusive. The console and server validate the same limits.

PR #167 passed every check including Schema drift. All six local settings tests passed, including test_all_periods_enforce_90_through_36500_days_on_every_write_path. No live changes.
