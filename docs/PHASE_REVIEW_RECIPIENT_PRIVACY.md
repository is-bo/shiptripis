# Keep recipient email ownership private

Recipient and handover errors no longer identify the owner of an address. The internal release job still blocks the same normalized match.

PR #180 passed every check including Schema drift. 52 server and 48 mobile checks passed, including test_sender_cannot_make_the_traveler_the_recipient. No live changes.
