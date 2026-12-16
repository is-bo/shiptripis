# Freeze pickup at acceptance

The signed delivery time comes from compatibility at acceptance. Cancellation and no-show gates share that time even if a trip changed while the proposal was pending.

PR #173 passed every check including Schema drift. 74 local tests passed including test_pending_trip_change_sets_both_cancellation_and_no_show_times. No live changes.
