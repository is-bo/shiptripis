# Verify Google identity again before deletion

Google-only accounts require a recent signed token for the linked account. The server checks the linked subject again under lock.

PR #176 passed every check including Schema drift. 20 server and 24 widget tests passed, including test_google_only_deletion_requires_recent_proof_of_the_linked_subject. No live changes.
