# Protect evidence access during settings failures

Authorized reviewers keep access to existing evidence when retention settings break. Closed-case member links stay hidden. Deleted files remain unavailable.

PR #179 passed every check including Schema drift. 25 tests passed including test_open_incident_keeps_staff_access_when_retention_settings_break and test_broken_settings_hide_member_links_but_preserve_authorized_review. No live changes.
