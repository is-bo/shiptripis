# Staff work emails (2026-12-13)

Ismail asked for an email whenever something in the console needs him.

## What it does

`apps/admin_panel/staff_alerts.py` reads each staff member's existing work list
(`worklist.work_items`, the "What needs attention" page) and arms an email
through the durable outbox (`OutboundMessage.Kind.STAFF_ALERT`):

- **Urgent email** when an urgent work item has more rows than the last urgent
  email reported. "Urgent" is the work list's own rule (disputes, parcel
  problems, payments to review, refunds needing staff, stopped background jobs
  and provider configuration are always urgent; the others once their oldest
  row waited past the item's limit). At most one every 30 minutes; checked every
  5 minutes. Counts that go down lower the baseline, so work that returns is
  reported again.
- **Daily summary** of every raised item, once a day from 09:00 Africa/Algiers,
  skipped when nothing waits.

Recipients are active staff who can open the console; each sees only the items
their role sees. Each chooses Off, Urgent only, or Urgent and a daily summary
on the console overview (`StaffAlertSetting`, default the last). The email
carries queue names, counts, waiting times and a console link, nothing about a
member or a record.

The finance worker runs the check each round (`run_finance_worker`); a failure
there is logged and never stops the money jobs. Concurrent workers are safe:
each setting row is claimed with a skip-locked lock, and email keys are unique
per moment (urgent) or per day (summary).

## Not done

- Queue names in the email stay in English (they are the console's page names);
  the rest of the email follows the staff member's language.
- Choosing your own email setting is not written to the audit log: it acts on no
  one else.

## Checks

`apps/admin_panel/tests/test_staff_alerts.py` (13 tests), the notification
inventory tests (every kind translated, every literal in the catalogues),
`makemigrations --check`, ruff, and the re-exported `schema.sql`.
