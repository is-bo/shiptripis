# Protect legitimate sign-ins and retire old staff sessions

Credential failures consume the email failure budget. Reset delivery and per-code limits stay separate. A staff revocation also invalidates sessions saved late. Migration 0041 keeps existing return decisions closed as resolved without inventing evidence.

PR #177 passed every check including Schema drift. Coverage includes test_old_return_keeps_the_decision_without_inventing_evidence and test_staff_login_saved_after_disable_cannot_revive_on_restore. No live changes.
