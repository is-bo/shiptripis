# Security launch blockers S1 to S6

- **Date:** 2026-12-03.
- **Source:** `docs/LAUNCH_BLOCKERS.md`, area Security (S1 to S6).
- **Branch:** `claude/project-thread-l3bb3a`, one pull request into `main`.
- **Status:** plan (this file becomes the phase record when the work is merged).

## Decisions taken (recommended answers, Ismail's call pending, 2026-12-03)

| Item | Decision |
|---|---|
| S1 | A staff account cannot sign in to the member app. Its member tokens stop working. Staff work only in the console (session plus second step). |
| S4 | ID photos, selfies, ticket photos and dispute media are deleted 90 days after the final decision. Account deletion removes the member's ID photos, selfie and ticket photos at once. Dispute media follows the 90-day rule (deletion is refused while a dispute is open). The decision rows stay. |
| S6 | Staff may never act on a case about their own account (no exception for the owner). Separate people per DZD payout step waits until there is more than one staff member. |

## Design, per item

### S1 · Staff powers only through the console

- Member routes treat a staff account exactly like a member who is not a party: every `is_staff` and
  `has_perm` branch on a member route goes. A service parameter `is_staff` stays only where the console
  calls it with `True`.
- Staff accounts cannot hold a member sign-in: `start_session` refuses a staff account
  (`staff_account`, 403), the member token authentication refuses a staff account, and becoming staff
  ends every member sign-in of the account.
- The candidate explanation (`/api/matches/explain`, `IsAdminUser`) moves to the staff API
  (`/api/admin/matches/explain`, `StaffAPIView`, `view_matches`).
- The legacy Django model grants (`disputes.view_dispute`, `disputes.view_dispute_evidence`,
  `disputes.resolve_dispute`, `deals.record_no_show`, `finance.settle_payout`) are removed from the
  role groups by a data migration. The legacy permission classes (`apps/core/permissions.py`) and the
  legacy admin routes they guarded, all shadowed by the `/api/admin` routes of `admin_panel`, are
  removed.

### S2 · ID photos are never overwritten or deleted after review

- Each upload request writes new object names: `<user>/<key>-<random>-<field>.<ext>`. Nothing is ever
  overwritten.
- Django scopes the idempotency key to the account: the same key from another account is refused.
- Django refuses a recording for an account that is inactive or banned, under the account lock.
- The Go handler deletes only the objects this request wrote, and only when Django's answer proves no
  submission refers to them: a definitive refusal, or an existing submission for the key that refers to
  other objects. An unclear failure (timeout, lost reply) keeps the objects.

### S3 · Supported Django, patched libraries, scanning in CI

- Django 5.2 LTS, Pillow, DRF and simplejwt on their current patched releases; the lock regenerated.
- The file type is checked from its first bytes before `Image.open`.
- CI gets `pip-audit` (on the production lock) and `govulncheck` jobs.

### S4 · Retention

- `media_deleted_at` on KYC submissions, ticket proofs and dispute evidence.
- A purge in the worker loop deletes the objects 90 days after the final decision, then stamps the
  row. Media of anyone who is a party to an open dispute is held.
- Account deletion deletes the member's ID photos, selfie and ticket photos, and closes a pending ID
  check as expired.
- Staff screens and the evidence link say the file was deleted. The public pages state the periods.

### S5 · Technical admin pages

- The technical model pages are for the owner (super admin) only.
- Direct `user_permissions` grant nothing; a data migration removes any that exist; the user form shows
  them read-only. The Group admin is unregistered.
- OAuth identities, password reset codes, parcel requests, matches and offers are read-only there.

### S6 · No decision on one's own case

- One guard, `refuse_own_subject(actor, *user_ids)` in `apps/admin_panel/permissions.py`, in: ID check
  and ticket review, dispute status and resolution, no-show, DZD payout profile review and identity
  attestation. A test for each.

## Progress (paused by Ismail, 2026-12-03 ~13:35 UTC)

Each part was coded by a DeepSeek worker in its own worktree and local branch (not pushed). None is
reviewed by the lead yet, none is merged into this branch.

| Part | Local branch, worktree | State |
|---|---|---|
| S1 | `sec/staff`, `.claude/worktrees/sec-staff`, commit `c1271e1a` | Done by the worker, 36 files. Worker report lost (its call timed out after 30 min); tests not yet re-run. |
| S2 | `sec/kyc`, `.claude/worktrees/sec-kyc`, commit `c7001197` | Done; worker reports Go tests and 13 Django tests passing. |
| S3 | `sec/deps`, `.claude/worktrees/sec-deps`, WIP commit `97249058` | Stopped mid-way: versions bumped (Django 5.2.20, Pillow 13.0.0, DRF 3.18.3, simplejwt 5.5.1 and a few others), lock regenerated, first-bytes check, two CI jobs. Not tested. Left: govulncheck run, Go bumps if flagged, Dockerfile Go image, Django 5.2 checks and tests. |
| S4 | `sec/retention`, `.claude/worktrees/sec-retention`, commit `92d80b81` | Done; worker reports 17 new tests and the related suites passing. schema.sql not regenerated yet (3 new columns). |
| S5, S6 | `sec/staff2`, `.claude/worktrees/sec-staff2`, commit `11f6c819` | Done; worker reports 14 new tests and the related suites passing. |

Next steps: finish S3; the lead reviews each branch (authorization, races, data loss); merge the five
branches here; regenerate schema.sql; push; CI green; second-pass review on the pull request; merge.

Environment: drive C: on Ismail's PC is full (57 MB free). Workers used `D:/tmp` for temp files, the
PostgreSQL test clusters and the Go caches. The S2 worker moved the Go module cache from
`C:\Users\URES\go\pkg\mod` to `D:\tmp\go-mod-cache`; set `GOMODCACHE=D:/tmp/go-mod-cache` when running Go.

## Not in this package (follow-ups)

- The same guard on other staff actions about a member (manual payout steps, refunds, holds, rating and
  chat moderation, cancellations, journey pause).
- French and Arabic versions of the privacy page (only English exists today).
