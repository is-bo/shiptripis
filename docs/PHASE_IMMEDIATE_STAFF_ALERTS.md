# Immediate staff work emails · 18 December 2026

On the console overview, **New work immediately, and a daily summary** emails staff when new
cases enter their work list. The finance worker checks on each pass, normally every 30 seconds,
before sweeping the email outbox. A new ID check or ticket qualifies even if the console marks
it for today. Dashboard urgency and the existing urgent email schedule stay unchanged.

Migration `admin_panel/0013_immediate_staff_alerts` upgrades the previous urgent-and-daily
default for superusers and the Super Admin group. The existing settings do not distinguish
that default from the same choice saved explicitly. Off and Urgent only are preserved.
Other roles keep their existing default and can opt in. The migration changes no SQL schema.

## Delivery

The worker groups new cases in one message per recipient per pass. It compares the cases still
waiting with the previous pass, so a replacement at the same count triggers a new email and
unchanged work does not. The separate daily summary covers the work still waiting from 09:00
Algeria time. Emails name the queues, counts and waiting times and link to the private console.

Each recipient's setting is locked while the worker compares the active case identifiers with
the last check and writes the new outbox entry. The identifiers live only in the setting for
as long as the cases are waiting. A second worker skips a busy setting. If enqueueing fails,
the database rolls back the comparison so the next pass can try again.

The console and helper still show the full work list. Email applies the queue permissions and
assignment rules, excludes the operator's own cases and ignores failures of staff alert emails
and their dispatch jobs. An ordinary failed email or job can still raise an alert.

The Django sender rechecks the staff account, current address, email choice and each queue's
visibility at delivery and on retries. It uses the existing email switch, activation window,
rate limit, send lock and retry schedule. The stream worker ignores staff alerts. Other email
types keep their original paths. A provider can accept a message before the worker records
success, so a crash in that window can still cause a duplicate delivery.

## Checks

On isolated PostgreSQL the forward and reverse migration preserved all five tested combinations
of owner, role, default and explicit opt-out. Django reported no further model changes.

The focused Django checks covered all 18 queues, role and assignment boundaries, simultaneous
new cases, same-count replacements, retries, changes to credentials and email choices, and
failures in the alert system itself. Two PostgreSQL connections confirmed that a second worker
skips a locked setting and cannot send the same message during delivery. A mocked finance
worker round picked up a new case and dispatched its alert in the same pass.

The Go email package passed unit tests and vet. Its PostgreSQL integration test confirmed
that the stream worker leaves all five Django-managed kinds untouched. All delivery tests
used local fixtures or doubles. No live delivery setting changed.
