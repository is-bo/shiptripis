# Staged account deletion

Design only, 2026-12-12, not built. It waits for a legal answer on what must be kept and for Ismail's go.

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

- [Account service](../../backend/monolith/apps/accounts/deletion.py) checks the
  password, refuses staff accounts, rechecks blockers under lock, revokes Apple
  credentials when required and already erases eligible accounts. A blocked
  attempt currently records a request and returns a conflict.
- [AccountDeletionRequest](../../backend/monolith/apps/accounts/models.py)
  already has a reference, timestamps and a unique open request per user.
  A previous blocked attempt alone is insufficient consent to restrict access.
- [People](../../backend/monolith/apps/admin_panel/console_people.py) is the staff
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
   [lock order](../../backend/monolith/apps/core/financial_locks.py).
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

## Where the server will refuse new work

This section is a design for the next implementation. Add a shared
`require_unrestricted_member` guard in `apps/accounts/deletion.py`. Use the
confirmed restriction timestamp, never the presence of an unconfirmed request.
Keep the existing active, banned, verification and ownership checks. The
authenticated member gets HTTP 403 with `account_deletion_restricted` and a
link to their own status at `GET /api/me/deletion`. Other people and guest
links get the normal unavailable response without the deletion reason.

Run the guard on the request and again in the transaction that writes the
record. Derive the sender, traveler and order owner from locked records,
including on calls made by the other party. Check both parties before
creating a match or booking. Reuse `hold_active_member` at posting and
publication, and the locked users in `_lock_acceptance_eligibility` at
acceptance. Preserve the eligibility evidence before user lock order in
matching and the existing financial lock order. Lock multiple users by ID.
Confirmation takes the member lock and marks the restriction without locking
a journey or deal in reverse order. If a booking commits first it must appear
among the outstanding cases. If restriction commits first the new write fails.

All paths below start with `/api/`. Apply these rules to direct service calls
and retries too. Do not let a saved link, draft or replay create a new duty.

| Entry point | Server check before a write |
| --- | --- |
| `POST parcels/delivery/v1`, `POST parcels/media`, edits to `parcels/{id}` and new attachments | Guard `DeliveryV1CreateView`, staging and attachment views and `update_delivery_request`. Refuse new listings and edits that reopen them. |
| `POST journeys`, edits to `journeys/{id}`, `POST journeys/{id}/publish` and `/resume` | Guard journey creation, edits, `publish_journey`, `resume_own_journey` and staff resume. Keep necessary progress on existing deliveries separate. |
| `POST discovery/requests/{id}/interest`, `POST matches/propose` | Guard `discovery.interest.register_interest` and `matching.v1_services._create_sender_offer_locked`. Remove restricted listings from search and compatible results. |
| `POST offers/{id}/counter`, `/raise`, `/confirm-total` and `/accept` | Guard `_replace_pending_offer_locked`, `confirm_traveler_total` and `_accept_offer_locked` before reservations, new orders or notices. Allow withdrawal and decline under existing rules. |
| `PUT parcels/{id}/boost`, new posting deposits, `payments/orders/{reference}/guest-link` and `/checkout`, `payments/guest/{token}/checkout` | Guard `set_boost_intent`, `ensure_posting_deposit_order`, `create_guest_link` and `start_checkout`. Revoke unused guest access. Keep status reads and legitimate callbacks for money already in motion. Never republish a restricted listing on a late deposit callback. |

## Cases that cannot finish automatically

- **Apple sign-in**. Keep the account restricted if fresh authorization is
  unavailable or revocation fails. Show the blocked step, allow a verified
  retry from a supported device and offer support with the request reference.
  Route persistent failures to staff for identity and provider review.
  Support cannot waive proof or mark revocation successful by hand.
- **No usable payout destination**. Keep the obligation and the minimum
  contact and evidence needed to pay it. Allow only the existing verified
  correction and approval process. Give Finance the case for follow-up if
  the traveler cannot supply a destination. No timeout forfeits money,
  redirects a payout, issues a refund or marks a failed payout paid. Keep
  unresolved cases visible with a next review date and a responsible team.
- **Ban**. A ban still wins over limited access. Offer a separately verified
  support route for deletion and open obligations. Never lift the ban,
  restore a session or erase required enforcement records as a side effect
  of deletion. Keep the minimum permitted enforcement record separately.
- **Preservation**. Recheck active orders at confirmation, each cleanup and
  immediately before erasure. Freeze erasure of covered data until the last
  applicable order is lifted. A hold grants no access. Use the existing
  independent, reasoned, audited placement and release actions. Re-evaluate
  blockers after release without resetting the original retention clocks.
- **Open incidents**. Preserve linked ID photos of both parties even after
  the normal decision deadline or an account deletion request. Include
  incident checks in scheduled and post-erasure cleanup. Recheck at deletion
  time and resume normal expiry only after the last incident and hold close.
  For each case data category the later of the configured deadline and 180
  days after the last card payment applies. Keep evidence during an open
  card dispute or chargeback. These evidence rules do not add a waiting
  period for the member when erasure can safely proceed.

## Release tests and recovery

- Exercise every entry point above with a restricted caller and a restricted
  counterparty, including direct service calls and stale links. Assert no new
  match, capacity reservation, checkout, notification or profile exposure.
  Simulate unavailable Apple proof, an unreachable payee, a ban, overlapping
  preservation orders and a day-91 ID photo linked to an open incident.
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
