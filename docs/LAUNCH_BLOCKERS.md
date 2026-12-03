# Launch blockers: one list from the two December 2026 audits

- **Date:** 2026-12-03.
- **Checked against:** `main` at `db180720`. Its application code is identical to `2e70883`; only docs
  changed since.
- **Sources:**
  - the Claude independent audit of `2e70883` (project library, `audit/claude-independent-audit.md`),
    IDs `W01`…`W44`;
  - the Codex audit of `5cb0dbd` and its T2 follow-up (kept off the repository), IDs `SEC-`, `FIN-`,
    `BIZ-`, `PRIV-`, `OPS-` and `T2-`.
- **How it was checked:** between `5cb0dbd` and `main` the only application change is T2 (#99). T2 touched
  no money, staff or KYC code. The lead re-read every item below in the current source on 2026-12-03,
  and each defect is still there. This was a source check, not a test run. The Claude audit's
  reproduction tests lived in throw-away worktrees and are not in the repository.
- **What counts as a blocker:** every P1 in either audit, plus the items either audit says must be
  fixed before launch (W08, W09, W13, W15, W16, W18, W20, T2-01, T2-03). A smaller finding that sits in
  the same code is listed as a ride-along, so it is fixed in the same pull request. Other findings stay
  in the audits as follow-ups.
- **Today's exposure:** the production runtime forces test-mode payments and keeps payouts off
  (`infra/vps/runtime.py`). Nothing here can hurt a real user yet. All of it must be fixed before real
  money. M5 to M7 matter from the moment automatic EUR payouts (Stripe Connect) are switched on.

The list has 22 items in three areas that do not overlap. Each area can have its own lead, branch and
pull request.

| Area | Items | Scope |
|---|---|---|
| Money | M1 to M7 | refunds, payouts, settlement, recovery from provider failure |
| Security | S1 to S6 | sign-in, staff permissions, identity evidence, dependencies, retention |
| Bookings and integrity | B1 to B9 | trip funding, capacity, deposits, workers, alerts, delivery code, routes and airports, admin validation |

Paths below are relative to `backend/monolith/` unless they start with `backend/`, `mobile/`, `infra/`,
`web/` or `.github/`. Line numbers are approximate.

## Files more than one area touches

Different functions in the same file, so the work runs in parallel. Rebase on `main` before merging.

| File | Money | Security | Bookings and integrity |
|---|---|---|---|
| `apps/finance/services.py` | refund worker (~3379–3700), event classification (~2785–2805), fee-only deposit credit (~1118–1140) | none | deposit order (~852–1012), capture and funding (~3105–3180) |
| `apps/finance/jobs.py` | refund and payout handlers (~365–389, ~593–613) | none | deposit expiry refund (~120–140) |
| `apps/finance/views.py` | none | staff branches in `_owned_order` (~203), `PostingDepositView.get` (~497), `DealPaymentView` (~602, ~641) | `PostingDepositView.post` (~546–585) |
| `apps/disputes/services.py` | none (M2 stays in the payout files) | staff flag (~1010, ~1096), self-decision guard in `resolve_dispute` (~1288) | none |
| `apps/finance/payout_manual_profiles.py`, `apps/admin_panel/console_payout_reviews.py` | none | self-decision guard only (S6) | none |

`apps/finance/views.py` `PostingDepositView` is the one class two areas edit. Security changes only the
`is_staff` clause in `get`. Bookings changes `post`.

---

## Money

**Status (2026-12-03):** M1 to M7 are fixed by pull request #102, with Ismail's refund policy. See
`docs/PHASE_MONEY_LAUNCH_BLOCKERS.md`, which also lists the follow-ups.

### M1 · A Stripe refund that answers "pending" is never read back, and a retry after about 24 h creates a second refund

- **Sources:** W02 (P1), FIN-01-01 (P1).
- **Now:**
  - `_settle_refund_with_provider` POSTs the refund with the same key on every retry, even after
    `provider_refund_id` is stored.
  - `_handle_refund_event` returns `known_refund` (stored as ignored) for Wassla's own refunds, so
    `refund.updated` and `refund.failed` never update the row.
  - Stripe forgets an idempotency key after about 24 h. The next retry then creates a second refund.
  - A refund Stripe later fails stays shown as refunded.
  - Manual completion accepts a refund that is still processing.
- **Files:** `apps/finance/services.py` (`_settle_refund_with_provider` ~3379–3517, manual settlement
  ~3679), `apps/finance/payout_provider_events.py` (`_handle_refund_event` ~229),
  `apps/finance/providers/stripe.py` (refund ~483), `apps/finance/jobs.py` (refund reconcile ~365),
  `apps/finance/tests/test_recovery.py`. Its mock answers a reused key with a fresh success, which
  Stripe never does.
- **Done when:**
  - with a stored id, the worker GETs the refund and maps succeeded, failed and canceled;
  - it POSTs only when no id is stored;
  - events for Wassla's own refunds go through the same mapping, under the refund row lock;
  - manual completion waits for the provider outcome;
  - tests use Stripe's real key semantics: pending, then succeeded by event or by GET; succeeded, then
    failed; a replay after 24 h.

### M2 · Traveler awards from a late cancellation or a dispute are never paid

- **Sources:** W03, W04, W05 (each P1), FIN-01-03 (P1). Ride-along: W24 (P3).
- **Now:** three causes, one package.
  1. `_assert_dispatchable` (EUR) requires delivery confirmation and the protection deadline for every
     payout. An award on an undelivered deal (a late sender cancellation, or a dispute decided while the
     parcel is in carriage) is deferred forever. The DZD gate (`payout_manual._gate`) already exempts
     the settlement bases.
  2. `_resolve_charges` excludes cancelled balance orders, while `_lock_payout_aggregate` keeps them for
     settlement bases. Any settlement that refunded the sender ends in `balance_order_missing`.
  3. A settlement decided inside the 48 h window leaves the payout `not_eligible` (`settlement.py`
     ~733). When the window ends, the release gate's `_financial_state_is_clean` refuses because a
     refund exists. This happens on both rails. `reevaluate_settlement_setup` already makes the right
     checks, but it runs only after a DZD profile approval or the repair command.
  - W24: a `PayoutBlocked` becomes a job result string (`jobs.py` ~611) instead of a stored block. The
    sweeper re-runs it every cycle, and it never reaches the blocked queue. An award under the €1
    minimum has no way out.
- **Files:** `apps/finance/payout_execution.py` (`_assert_dispatchable` ~463–520,
  `_lock_payout_aggregate` ~415, `_resolve_charges` ~1176), `apps/finance/payout_release.py` (~66–92,
  ~185–220), `apps/finance/settlement.py` (~710–750), `apps/finance/payout_setup_reconciliation.py`
  (~182), `apps/finance/payout_manual.py` (`_gate` ~56–85), `apps/finance/jobs.py` (~593–613).
- **Done when:**
  - one payout-eligibility rule serves both rails, and one balance-order lookup is shared;
  - refusals are stored on the payout;
  - tests drive each case until the money leaves (`paid`), not only until the books balance: a late
    sender cancellation; a traveler award while in carriage; a partial split inside and after the
    window, with the refund pending and completed; both rails.

### M3 · A EUR payout funded before the traveler finished Stripe setup stays blocked after setup is done

- **Source:** W06 (P1). Claude audit only.
- **Now:**
  - funding stores `payout_setup_required` when the method is not ready (`payout_snapshots.py` ~261);
  - the release gate re-derives that block only for `method == "manual"` (`payout_release.py`
    ~255–280);
  - account sync never touches payouts (`payout_accounts.py` ~653–780);
  - the sweeper never re-arms a blocked payout whose `next_action_at` is empty (`payout_sweeper.py`
    ~158);
  - the app keeps saying setup is required (`payout_mobile.py` ~436).

  This is the usual first trip: the traveler accepts, finishes onboarding while carrying the parcel,
  delivers, and is never paid.
- **Done when:**
  - the release gate re-derives the block for `stripe_transfer` payouts from the bound account's
    readiness;
  - an account becoming ready triggers that re-evaluation (the EUR twin of
    `release_after_profile_approval`);
  - a test finishes onboarding after funding, and the payout reaches `paid`.
- **No product change:** this keeps today's flow. The alternative, refusing funding until the account
  is ready, would change the product and is not recommended.

### M4 · A partial dispute split on a mixed-currency deal can leave the traveler's award without money in its currency

- **Source:** FIN-01-11 (P1). Codex audit only. M2 does not fix it.
- **Now:**
  - a deposit paid in another currency is credited only to Wassla's fee (`services.py` ~1139);
  - the settlement refund (`settlement.py` ~505–545) takes money from the balance payment first, and
    releases the deposit credit only when the refund is bigger than the balance cash;
  - when the split lowers the fee below the foreign credit, the traveler's own-currency money is short;
  - the EUR planner (`payout_execution.py` ~312) and the DZD planner (`payout_manual.py` ~216) rightly
    refuse the foreign money, so the award cannot be paid.
- **Done when:**
  - under the settlement locks, the refund first returns the foreign credit above the revised fee to
    its original payment;
  - the sender refund, the remaining award and the fee are checked against the source plan before any
    refund or liability is written;
  - tests cover both currency directions, the exact fee boundary, and an unused-deposit refund already
    in flight.
- **Needs Ismail:** this changes which payment, and so which currency, the sender's refund comes from.

### M5 · The bank payout can go ahead after one transfer slice failed

- **Source:** FIN-01-05 (P1). Codex audit only. Automatic EUR payouts.
- **Now:**
  - the transfer loop continues after a definitive refusal (`payout_execution.py` ~821);
  - when the refusal is recorded first, `apply_transfer_rejected` (`payout_reconciliation.py` ~212)
    marks the attempt failed and opens no hold;
  - a later accepted slice ignores failed operations and promotes the attempt to accepted
    (`payout_reconciliation.py` ~293–304), again with no hold;
  - the bank stage then pays `attempt.amount_eur_cents` against the connected account's whole available
    balance (`payout_execution.py` ~1214–1232), with no check that this payout's own transfers cover it.
- **Done when:**
  - bank planning refuses until accepted, non-reversed transfers for this payout cover the amount;
  - an uncovered part opens a durable hold;
  - tests cover both result orders, an ambiguous result and a reversal, with an already-funded
    connected account, and assert that no bank operation is created.

### M6 · A worker crash between commit and the Stripe call can strand a payout or send it twice

- **Source:** FIN-01-06 (P1). Codex audit only. Automatic EUR payouts.
- **Now:**
  - both outbound stages mark the operation `committed`, with a lease, before calling Stripe
    (`payout_execution.py` ~765, ~1003);
  - only `unknown` rows go through the 23 h replay limit (`IDEMPOTENT_REPLAY_SECONDS`, ~89, ~842);
  - a `committed` transfer whose lease has expired is claimed again and re-POSTed with no age check
    (~740–770). Once Stripe has forgotten the key, that creates a second transfer;
  - a `committed` bank disbursement counts as live (`LIVE_STATUSES`, `payout_models.py` ~729), so bank
    planning neither sends nor recovers it (~926–931);
  - reconciliation skips rows that have no provider id (`payout_reconciliation.py` ~715–720).
- **Done when:**
  - an expired `committed` lease with no provider confirmation is treated as unknown, in both stages,
    through one bounded-replay policy plus a lookup by metadata;
  - tests stop the process before sending and after the provider accepted, within and beyond the
    replay age, with and without the webhook.

### M7 · A failed read from Stripe marks a refund, dispute or bank-payout event as done

- **Source:** FIN-01-07 (P1). Codex audit only.
- **Now:**
  - when the GET fails, the refund and dispute handlers return `refund_retrieve_failed:` or
    `dispute_retrieve_failed:` (`payout_provider_events.py` ~244, ~270) before any hold or dispute row
    is written;
  - the dispatcher stores every note that is not on its ignore list as APPLIED (`services.py`
    ~2785–2805), so the event is never retried;
  - the Connect bank-payout path does the same (`payout_provider_events.py` ~356,
    `connect_webhooks.py` ~279–293);
  - by contrast, a failed transfer read schedules reconciliation (~171).
- **Done when:**
  - a retryable provider error leaves the event for retry, on platform and Connect events alike;
  - chargeback and external-refund holds are bound to the verified source;
  - the release check includes credited deposit sources;
  - a test sends a signed event whose first read fails, and the retry reconciles it.

---

## Security

**Status (2026-12-03):** S1 to S6 are fixed by pull request #103, built on the recommended
answers below (Ismail's call pending). See `docs/PHASE_SEC_SECURITY_BLOCKERS.md`, which also lists
the follow-ups.

### S1 · Staff powers can be reached on member routes with only a password

- **Sources:** W07 (P1), SEC-06 (P1).
- **Now:** member routes use the member token, with no second step and no admin network rule. They grant
  staff authority from `is_staff` or `has_perm`:
  - `apps/disputes/views.py` (`_may_view_disputes` ~145, `_may_view_evidence` ~160; the dispute detail,
    evidence upload and evidence download ~221–290);
  - `apps/disputes/services.py` (~1010, ~1096);
  - `apps/finance/views.py` (`_owned_order` ~203, `PostingDepositView.get` ~497, `DealPaymentView`
    ~602, ~641);
  - `apps/parcels/views.py` ~740, `apps/ratings/views.py` ~153 (blind reviews),
    `apps/boosts/views.py` ~108;
  - `apps/matching/v1_views.py` `CandidateExplanationV1View` (`IsAdminUser`).

  The legacy Django permissions are seeded to every role
  (`apps/admin_panel/migrations/0002_seed_roles.py` ~130–149). The real staff routes use
  `StaffAPIView` (`apps/admin_panel/staff_api.py`).
- **Done when:**
  - member routes treat a staff account exactly like a member who is not a party;
  - staff work stays on the console and `/api/admin`;
  - the candidate explanation becomes a `StaffAPIView`;
  - a data migration drops the legacy grants;
  - there is one test per route with a staff token.
- **Optional, Ismail's call (cheap):** refuse member sign-in for staff accounts.

### S2 · ID photos can be overwritten or deleted after review

- **Sources:** W14 (P2), SEC-01 (P1). Ride-along: SEC-02 (P2).
- **Now:**
  - the Go KYC handler uploads to fixed keys `<uid>/<idem>-<field>.<ext>` (`handler.go` ~444) before it
    asks Django (~253);
  - the PutObject is unconditional (`backend/services/pkg/storage/s3.go` ~178);
  - `cleanupOrphans` (~393) deletes those keys when the recording fails;
  - for a repeated key, Django returns the existing submission whatever its status, and the key is not
    scoped to the user (`apps/kyc/grpc_server.py` ~88–92);
  - an approved decision can end up pointing at different or missing images;
  - SEC-02: the recorder checks only that the user id exists (~97), not that the account is active and
    not banned.
- **Files:** `backend/services/internal/kyc/handler.go`, `backend/services/pkg/storage/s3.go`,
  `apps/kyc/grpc_server.py`.
- **Done when:**
  - Django is asked first;
  - stored objects are never overwritten (`If-None-Match: *` or a random key part);
  - cleanup deletes only what this request created;
  - the key is scoped to the user;
  - the recorder refuses an inactive or banned account;
  - tests cover an identical retry, changed bytes, a lost reply, a failure mid-upload and a deactivated
    account.

### S3 · Unsupported Django and vulnerable libraries, and nothing scans them

- **Sources:** W20 (P2, "blocks launch for Django and Pillow"), SEC-05 (P1).
- **Now:**
  - Django 5.1.4 is out of security support;
  - Pillow 11.1.0 parses uploads before the format allowlist (`apps/core/storage.py` ~516,
    `apps/finance/payout_evidence.py` ~79);
  - DRF is 3.15.2 and simplejwt 5.3.1, the same pins as in `infra/vps/requirements.lock`;
  - CI has no `pip-audit` or `govulncheck`;
  - the VPS build pins Go 1.26.2.
- **Done when:**
  - Django is on 5.2 LTS, and Pillow, DRF and simplejwt are on their current patched releases;
  - the lock is regenerated;
  - the file type is checked from its first bytes before `Image.open`;
  - CI has `pip-audit` and `govulncheck` jobs;
  - the full Django suite on PostgreSQL, the migrations and Schema drift are green.
- **Optional ride-along:** take the test tools out of the production image (W44).

### S4 · ID documents, selfies, ticket proofs and dispute media are never deleted

- **Sources:** W18 (P2, "blocks launch in the EU"), PRIV-01-02 (P1).
- **Now:**
  - account deletion (`apps/accounts/deletion.py` ~218–258) touches nothing in KYC, ticket proofs or
    dispute evidence;
  - there is no purge job;
  - `web/privacy.html` and `web/delete-account.html` promise more than the code does.
- **Needs Ismail first:** how long to keep each kind of file.
- **Done when:**
  - a scheduled purge deletes the files after the approved period and keeps the decision rows;
  - account deletion erases what is eligible;
  - the ledger and the evidence of active disputes are kept on hold;
  - the public pages match, in English, French and Arabic.

### S5 · The technical admin pages allow unaudited writes, hidden permission grants and sign-in identity links

- **Sources:** W15 (P2, "blocks launch, cheap"). Ride-along: SEC-03 (P2).
- **Now:**
  - the user form edits `user_permissions` (`apps/accounts/admin.py` ~85–99; it is not read-only);
  - `OAuthIdentity` and `PasswordResetCode` can be added and changed (~128–140);
  - the Group admin is still registered;
  - `has_admin_permission` honours direct `user_permissions` (`apps/admin_panel/permissions.py`
    ~258–300);
  - a parcel's reward and sender, and the status of matches and offers, can be edited
    (`apps/parcels/admin.py` ~62–80, `apps/matching/admin.py` ~37–88);
  - none of these writes leaves an `AdminAuditLog` row;
  - SEC-03: the seed grants `view_dispute` to support, operations, finance and trust, and the technical
    admin site checks only that the account is active staff (`apps/admin_panel/admin_site.py`). The
    lower roles can therefore read raw dispute records there.
- **Done when:**
  - those models are read-only;
  - the Group admin is unregistered;
  - direct `user_permissions` are ignored for staff capabilities, and a check proves no staff user has
    any;
  - the technical model pages are for the owner only.
- **Related:** the trip-route gap in the same admin is B9.

### S6 · Staff can decide their own cases (a blocker once anyone besides Ismail has staff access)

- **Source:** W16 (P2).
- **Now:** these never compare the acting staff member with the person the decision is about: KYC and
  ticket-proof review (`apps/admin_panel/services.py` ~442–530), dispute resolution
  (`apps/disputes/services.py` ~1288–1356), no-show (`apps/deals/cancellation.py` ~514–572), DZD payout
  profiles (`apps/finance/payout_manual_profiles.py` ~102–195) and identity attestation
  (`apps/admin_panel/console_payout_reviews.py` ~491–525). A ban and a second-step reset already refuse
  the actor's own account.
- **Done when:** one shared guard, `refuse_own_subject(actor, *user_ids)`, is in those services, with a
  test for each.
- **Needs Ismail:** whether a DZD payout needs different people for identity attestation, destination
  review and settlement.

---

## Bookings and integrity

**Status (2026-12-03):** B1 to B9 are fixed by the bookings pull request, with the B2 and B6
answers below. The alert email and the uptime check stay off until Ismail switches them on. See
`docs/PHASE_BOOKINGS_LAUNCH_BLOCKERS.md`.

### B1 · A payment can fund a deal on a trip that was just cancelled

- **Sources:** BIZ-01.1 (P1), W29 (P3).
- **Now:**
  - `cancel_journey` (`apps/trips/services.py` ~286–400) commits the cancellation in one transaction,
    then releases the unpaid deals in separate transactions;
  - `fund_deal` (`apps/deals/services.py` ~231–291) checks the deal status and its pending allocations,
    never the journey status;
  - a payment reconciled in that gap funds the deal and issues a pickup code.
- **Done when:**
  - funding refuses, under the same lock, when the journey is cancelled;
  - that payment becomes unapplied and is refunded through the existing path;
  - the release has a durable way to finish;
  - a PostgreSQL test with independent connections covers both orders.

### B2 · A late payment can fund a reservation whose space was already given to another parcel

- **Sources:** BIZ-01.2 (P1), W12 (P2).
- **Now:**
  - `active()` stops counting a `pending_payment` allocation once `expires_at` has passed
    (`apps/deals/models.py` ~563–575), so acceptance can sell that space
    (`apps/matching/v1_services.py` ~1395–1408);
  - `fund_deal` still promotes the expired rows (`apps/deals/services.py` ~276–291);
  - the capture path (`apps/finance/services.py` ~3105–3180) checks neither expiry nor capacity;
  - the payment grace and the checkout lifetime are both 3,600 s, so a checkout opened late can be paid
    after the grace has ended.
- **Done when:**
  - `fund_deal` refuses when `expires_at <= now` or when the leg's capacity would be exceeded;
  - that payment becomes unapplied and is refunded;
  - a PostgreSQL thread test runs two parcels on a full leg, for weight, volume and slots.
- **Needs Ismail:** does the space end at the payment deadline, with a late payment refunded
  automatically (recommended), or does a payment started in time keep the space for a short settling
  window?

### B3 · A deposit can be created and paid for a cancelled or already open parcel

- **Sources:** FIN-01-04 (P1), W10 (P2).
- **Now:**
  - `PostingDepositView.post` (`apps/finance/views.py` ~546–585) and `ensure_posting_deposit_order`
    (`apps/finance/services.py` ~852–972) never check that the parcel is `awaiting_deposit`;
  - cancelled orders do not count for uniqueness, so a new order is created;
  - on payment, publication (~984–995) quietly exits for any other status, and no refund is raised.
- **Done when:**
  - the deposit is refused unless the parcel is `awaiting_deposit`, read under the request lock at
    creation, checkout and capture;
  - such a payment becomes unapplied and is refunded;
  - the tests include a stale second device.

### B4 · A paid deposit is stranded when a deal accepted near the deadline lapses unpaid

- **Source:** W09 (P2, "blocks launch, cheap").
- **Now:**
  - the deposit-expiry refund job is armed once (`apps/finance/services.py` ~1007);
  - if a deal holds the request when it runs, it completes as `request_matched`
    (`apps/finance/jobs.py` ~127–135);
  - when that unpaid deal lapses, `release_pending_deal_reservation` reopens the request
    (`apps/deals/services.py` ~90) and does not re-arm the job;
  - acceptance does not cap the payment grace at the request's deadline
    (`apps/matching/v1_services.py` ~1456).
- **Done when:**
  - the job waits while a deal is `payment_required`, or a fresh job is armed when the request reopens;
  - a test lets the deal lapse after the deadline and sees the deposit refunded.

### B5 · The finance worker never recovers after a database restart

- **Source:** W01 (P1). Claude audit only.
- **Now:**
  - the loop in `apps/finance/management/commands/run_finance_worker.py` (~47–80) never calls
    `close_old_connections`, which the reservation releaser does;
  - once its database connection dies, every round fails, but the process stays up and nothing
    restarts it;
  - the container health check only probes ports (`infra/vps/runtime.py` ~57–65);
  - the threads of `apps/kyc/grpc_server.py` have the same gap;
  - refunds, payouts, offer expiry, the delivery-code release and the recipient emails all stop.
- **Done when:**
  - `close_old_connections` runs around each round, and in the KYC recorder;
  - the health check reads a worker heartbeat;
  - a test kills the worker's database connection and asserts that it recovers;
  - `infra/vps/tests/integration.py` has the same case.

### B6 · No alert ever leaves the server

- **Sources:** W08 (P2, "blocks launch"), OPS-01 (P2). Ride-along: W32 (P3).
- **Now:**
  - `infra/vps/systemd/wacla-alert@.service` only writes to the journal;
  - `infra/vps/monitor.py` checks a lot and tells no one;
  - there is no outside uptime or certificate check;
  - `SENTRY_DSN` is blank;
  - W32: Sentry as configured (`config/settings/prod.py` ~195) has no `before_send` and no
    `max_request_body_size="never"`, so turning it on would send handover codes in request bodies.
- **Done when:**
  - `wacla-alert@` sends to one channel off the server;
  - an outside uptime check watches `/readyz` and the certificate expiry;
  - Sentry scrubs request bodies if it is used;
  - a simulated outage proves the alert arrives;
  - the B5 worker heartbeat is included.
- **Needs Ismail:** where alerts go and which uptime service to use. Turning it on changes the live
  server, which needs his OK.

### B7 · The sender, or refused tries, can lock the traveler out of entering the delivery code

- **Source:** W13 (P2, "blocks launch, one-line fix").
- **Now:**
  - `_window_attempts` (`apps/handover/services.py` ~646) counts every attempt for the deal and code
    kind, including the `not_authorized` and `rate_limited` rows (~670–702);
  - the sender can call the submit endpoint (`apps/handover/views.py` ~99–112).
- **Done when:**
  - only the traveler's own wrong-code attempts count;
  - tests show that the sender's calls and refused tries never lock the traveler out.

### B8 · A nearby airport can be picked automatically as the city's own

- **Source:** T2-01 (P2, "before public flight posting"). Ride-along: T2-02 (P3).
- **Now:**
  - the geography API returns a nearby airport with the searched city as its `search_context`
    (`apps/locations/geography_views.py` ~225–233);
  - `servesCity` (`mobile/lib/domain/canonical_place.dart` ~107–118) accepts that context without
    checking the relation;
  - `journey_route_editor.dart` (~191–216) picks a single result by itself and skips the "no airport"
    prompt.
- **Done when:**
  - only served airports count as the city's own;
  - nearby ones stay visible as labelled suggestions;
  - widget tests use a server-shaped nearby result;
  - T2-02: the same flow runs when an added stop newly needs a flight.

### B9 · The technical admin can save invalid trip route choices

- **Source:** T2-03 (P2, "pre-launch staff integrity fix").
- **Now:**
  - `JourneyAdmin` (`apps/trips/admin.py` ~96–116) leaves `excluded_routes` and `max_parcel_size`
    editable with no route validation;
  - `validate_excluded_routes` (`apps/trips/stops.py` ~135) is used only by the serializer;
  - the console journey page indexes the stops by those pairs (`apps/admin_panel/console_views.py`
    ~1611) and breaks on a bad pair.
- **Done when:**
  - both fields are read-only in `JourneyAdmin`;
  - the console view tolerates bad data;
  - a test covers both.

---

## Decisions for Ismail

| Item | Question | Recommendation |
|---|---|---|
| B2 | When a reservation's payment time runs out, is the space gone for good? | Yes. A later payment is refunded automatically, so the same space is never sold twice. Built that way (2026-12-03). |
| M4 | In a mixed-currency deal, a dispute split that lowers Wassla's fee: should the sender's refund first come from the deposit, in the deposit's currency? | Yes. It keeps the traveler's money in the traveler's currency. Ismail: yes (2026-12-03), built in #102. |
| S4 | How long to keep ID photos, selfies, ticket proofs and dispute media after a final decision, and what account deletion removes | Ismail sets the periods, ideally with qualified legal advice for the EU. Built in #103 with 90 days after the decision, and at once for a deleted account's ID and ticket photos; Ismail's call pending. |
| S6 | May staff ever act on their own deals or KYC? Must a DZD payout be handled by different staff at each step? | Never on their own cases. Separate steps can wait until there is more than one staff member. Built in #103 (no exception, the owner included); Ismail's call pending. |
| B6 | Where alerts go, and which outside uptime service | Ismail's choice of channel; switching it on is a live-server change. Built for Ismail's email (Sender.net) and a GitHub uptime check, both off until he sets `ALERT_EMAIL_TO` and `UPTIME_URL`. |
| S1 | Refuse member sign-in for staff accounts? | Optional. Built in #103: a staff account cannot use the member app; Ismail's call pending. |

M3 needs no decision: the recommended fix keeps today's flow.
