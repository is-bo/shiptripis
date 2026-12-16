# Manage preservation orders in the console

Authorized staff can place and lift holds with a reason and a before-and-after audit record. Staff cannot act on their own cases. Active holds appear on member and delivery pages and protect accounts from deletion.

PR #169 passed every check including Schema drift. Local checks included test_place_and_lift_are_audited_and_visible_on_member_and_case_pages and test_preservation_orders_protect_the_whole_account_until_the_last_release. No live changes.
