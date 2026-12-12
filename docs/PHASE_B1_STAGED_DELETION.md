# B1 · Staged account deletion

Design only, 2026-12-12. No account behavior changes in this package.

## What a member can expect

The owner approved hiding the member and stopping new bookings as soon as a
verified deletion request is accepted. Give them a reference and show what
still needs their attention. They keep only the access needed to finish those
cases. Erase the account when obligations close. Do not add a 90-day waiting
period to account closure.

Keep delivery photos, chat, payment evidence and contacts separately for the
configured period, initially 90 days after the last related delivery, dispute,
refund or payout closes. An unresolved incident, moderation report or valid
preservation order protects its evidence. Keep decided ID and ticket photos
on the existing 90-day decision schedule and respect the existing earlier
post-erasure cleanup where no hold applies. Keep required accounting facts
separate. Never promise the removal of bank records, historical backups or
another person's own data.

## Existing boundaries

- [Account service](../backend/monolith/apps/accounts/deletion.py) checks the
  password, refuses staff accounts, rechecks blockers under lock, revokes Apple
  credentials when required and already erases eligible accounts. A blocked
  attempt currently records a request and returns a conflict.
- [AccountDeletionRequest](../backend/monolith/apps/accounts/models.py)
  already has a reference, timestamps and a unique open request per user.
  A previous blocked attempt alone is insufficient consent to restrict access.
- [People](../backend/monolith/apps/admin_panel/console_people.py) is the staff
  entry point. Reuse the existing Work list, permissions, audit log and worker.
  The public request form initiates verification. It cannot disable an account.

## Implementation order

1. **Verify and confirm.** Show effects and outstanding cases before a final
   explicit confirmation. Require fresh proof of identity through the existing
   account path, including social-only accounts. Exclude staff on the server.
   Lock the user, recheck identity, active status and eligibility, then record
   confirmation and restriction time on the single open request. Concurrent
   taps resolve to the same reference. Capture the verified completion channel.
   Return the same status through app and web. Never trust client blocker lists.
2. **Restrict immediately.** Use the confirmed request as the server authority.
   Invalidate unrestricted sessions and caches, including Go access and live
   sockets. Check restriction at sign-in, refresh and each protected operation.
   Hide profiles, public listings and route alerts. Remove optional profile
   data, photos and nonessential notifications. Stop new offers, acceptance,
   bookings, publication, guest links and promotion. Recheck under the same
   locks on in-flight writes. A stale URL, saved draft or second device must
   have no more access than a fresh session.
3. **Keep a small set of actions.** Permit verified sign-in, recovery, request
   status, help and only the member's own outstanding cases. Recheck party,
   case, state and deadline for each read, write, file and notification.
   Keep essential handover, delivery codes, issue reporting, dispute evidence,
   refund status and payout correction available. Restrict chat to the relevant
   thread while necessary. Use existing quoted close/cancellation paths for
   unfulfilled listings and deposits. Never auto-cancel a funded booking, pay
   a claim or waive a fee because of a deletion request. Provider callbacks
   and settlement continue under the original terms.
4. **Resolve obligations.** Reuse the account blocker queries and extend them
   for active offers, incidents, moderation, provider disputes, unapplied or
   held payments, pending operations and unresolved refunds. Treat failed
   manual work as open. Separate a hold requiring a member's action from
   evidence preservation alone. Keep evidence under access control when
   the member is no longer needed. Recompute on case changes and by a bounded
   periodic retry, including after a restart. Preserve the documented
   [lock order](../backend/monolith/apps/core/financial_locks.py).
5. **Finish once.** Recheck under lock, reserve finalization and stop further
   restricted writes. Revoke provider grants outside the transaction with a
   durable retry record. Request fresh Apple authorization on the restricted
   screen when needed. Never retain an authorization code or revoke the
   member's only way to finish an open case. On provider failure show a
   retryable step, keep restrictions and do not mark complete. Recheck all
   blockers after the call. Reuse the erasure routine and complete the
   request atomically. Revoke residual sessions, devices, tokens, links
   and private access. Use one reliable completion notice keyed by request,
   separate from mail cancelled during erasure. Scrub its address on dispatch
   or final handling. Do not include case details in the notice.
6. **Give staff visibility.** Show confirmed, limited access, action needed,
   finishing or complete with reference, dates, blockers, next retry and
   permitted actions. Restrict contact and evidence to their existing roles.
   Require a reason and audit every reveal, retry and change. No bypass of
   holds or money decisions, self-review, or exposure through the helper.
   Use the same status wording in English, French and Arabic.

## Release tests and recovery

- Cover immediate erasure and each blocker independently, then a combined
  pickup, dispute, refund and payout. Close them in different orders.
  Confirm immediate disappearance and continued access only to relevant work.
- Race confirmation with booking, payment, a second request, a new dispute
  and finalization. Retry after worker interruption, provider failure,
  delayed callbacks and failed mail. Prove one completion and unchanged money.
- Check password and social sign-in, stale tokens, push, sockets, guest links,
  already issued signed URLs through expiry, exports, staff without privileges
  and the two separate clocks for account completion and evidence expiry.
- Before any future rollout, rehearse an isolated restore. Keep the restored
  copy offline, replay the restricted request and erasure journal from a
  separately protected source, reapply holds and expiry, then check object
  versions, indexes and caches before reopening access. A missing journal or
  unresolved mismatch blocks reopening. Verify provider and backup schedules
  independently. No server, provider or restore operation is part of this plan.
