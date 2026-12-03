# Bookings and integrity launch blockers B1 to B9

- **Date:** 2026-12-03.
- **Source:** `docs/LAUNCH_BLOCKERS.md`, area Bookings and integrity (B1 to B9).
- **Branch:** `claude/project-thread-gy30cc`, one pull request into `main`.
- **Status:** merged, pull request #106 (`946e81b`). Nothing deployed; the alert email and the uptime check stay off until Ismail
  switches them on (below).

## Decisions taken (relayed for Ismail, 2026-12-03)

| Item | Decision |
|---|---|
| B2 | When a reservation's payment time runs out, the space is released for good. A payment that arrives later is refunded automatically, through the existing unapplied-payment refund. |
| B6 | Alerts go to Ismail's email (Sender.net, the provider the app already uses), plus a free outside uptime check (a scheduled GitHub workflow). Both are configured in the repository only; Ismail turns them on. |
| Money | No new money rule: every refusal below uses the refund path already merged (#102). |

## Design, per item

### B1, B2 · One rule decides whether a payment can fund a deal

`funding_refusal(aggregate, at=...)` in `apps/deals/services.py` answers, under the deal's locks, why
a deal cannot take its balance now: `deal_closed` (not `payment_required`), `journey_not_active` (the
trip is not active or in progress), `reservation_expired` (no pending allocation, or one past
`expires_at`) or `capacity_exceeded` (the leg's weight, volume or parcel slots would overfill, by the
shared `exceeds_leg_capacity` that acceptance now uses too). Three places ask it:

- `fund_deal` refuses with `DealFundingError(code=...)` instead of promoting expired rows;
- `reconcile_attempt` (the capture of a payment) treats a refused balance payment as unapplied and
  refunds it (`reason=` in the `finance.unapplied_payment` log line);
- `_checkout_step` refuses to open a checkout for it (`FundingRefused`, a code the app already
  translates).

`release_expired_reservations` also releases a `payment_required` deal left on a cancelled trip
(reason `journey_cancelled`), so a crash between `cancel_journey`'s commit and its releases is
finished by the next sweep.

Races: a trip cancellation and a capture both lock the Journey row, so they serialise; a late payment
and a new acceptance both lock the trip's legs, and the expiry decides who keeps the space, with the
capacity check as the backstop.

### B3 · A deposit only while the parcel waits for one

The parcel is read under the request lock at creation (`ensure_posting_deposit_order`), checkout
(`_checkout_step`) and capture (`reconcile_attempt`). Anything but `awaiting_deposit` refuses
creation and checkout (`order_not_collectable`) and makes a captured deposit unapplied and refunded.

### B4 · The deposit-expiry refund waits for an unpaid deal

`handle_deposit_expiry_refund` defers (`deal_awaiting_payment`, 5 minutes) while the request is
matched by a `payment_required` deal. If that deal lapses, the request reopens, the next run finds it
past its deadline, expires it and refunds the deposit. A funded deal still ends the job as
`request_matched`.

### B5 · The finance worker survives a database restart

- `run_finance_worker` calls `close_old_connections` before and after each round (`run_round`) and
  touches a heartbeat file (`--heartbeat-file`) only after a round that completed.
- The KYC gRPC recorder does the same around each call (`_FreshDatabaseConnection` interceptor in
  `runkycgrpc`; `grpc_server.py` is unchanged).
- The container health check (`runtime.py health`) fails when the heartbeat is missing or older than
  `max(600 s, 3 × FINANCE_JOB_INTERVAL_SECONDS)`. An unhealthy app is reported by the host monitor
  (`app_unhealthy`), which sends the B6 alert.

### B6 · Alerts leave the server

- `wacla-alert@.service` keeps its journal line and runs `infra/vps/alert.py`, which emails
  `ALERT_EMAIL_TO` (stack.env) through Sender.net with the token already in `app.json`. Empty address:
  no email. The same problems for the same unit are sent at most once every 6 hours. For the monitor
  unit the email lists the problem codes from `monitor-last-report.json`, which the monitor now
  writes.
- The monitor checks the site certificate (`certificate_expires_soon` under 14 days,
  `certificate_check_failed`).
- `.github/workflows/uptime.yml` probes `/readyz` and the certificate every 10 minutes once the
  repository variable `UPTIME_URL` is set, opens an issue "Wassla is not answering" assigned to the
  owner on failure, and closes it when the site answers again.
- Sentry, if `SENTRY_DSN` is ever set, keeps only the request method (`config/sentry.py`), never
  sends request bodies and never sends local variables.

### B7 · Only the traveler's own wrong codes count

`_window_attempts` counts only `mismatch` rows written by the traveler. The sender's calls, refused
calls and the lockout's own rows no longer extend the lockout.

### B8 · A nearby airport is never the city's own

`CanonicalPlace.servesCity` accepts only the catalogue's locality or a `serves_place` search row. A
nearby airport (`isSuggestedFor`) stays visible in the city's airport list under its "nearby, N km"
label and is never chosen automatically, so the "this stop needs an airport" prompt stays. An airport
the traveler picked for the city is kept. Adding a stop, continuing the trip, or switching a leg to a
flight now chooses the new stop's single served airport (T2-02).

### B9 · The technical admin cannot write route choices

`excluded_routes` and `max_parcel_size` are read-only in `JourneyAdmin`; the traveler's validated form
is their only writer. The console journey page shows a stored pair it cannot read as raw text instead
of failing.

## Tests

| Item | Tests |
|---|---|
| B1 to B4 | `apps/finance/tests/test_bookings_late_payments.py`: capture after a cancelled trip and after an expired reservation, checkout refusals, `fund_deal` refusal codes, the cancelled-trip sweep, weight, volume and slot backstops, deposit creation, checkout and capture on a cancelled or published parcel, a stale second device, the deposit refund after a lapsed deal; PostgreSQL thread races for cancel against capture (both orders) and for two parcels on a full leg (weight, volume, slots). |
| B5 | `apps/finance/tests/test_finance_worker_recovery.py` (kills the worker's connection, the next round recovers, a failed round never moves the heartbeat), `apps/kyc/tests/test_grpc_db_connection.py`, `infra/vps/tests/test_health.py`, and a database-restart case in `infra/vps/tests/integration.py`. |
| B6 | `infra/vps/tests/test_alert.py` (a stand-in Sender.net: the email arrives, no repeat within 6 hours, a changed problem list is sent, no address sends nothing, a refused send records nothing), `infra/vps/tests/test_monitor.py` (certificate and last report), `apps/core/tests/test_sentry_scrub.py`. |
| B7 | `apps/handover/tests/test_handover_codes.py`: the sender's calls and the traveler's refused calls never lock the traveler out. |
| B8 | `mobile/test/t2_route_choices_test.dart`: a server-shaped nearby row is not chosen and the prompt shows, a served row is chosen, the picker lists the nearby airport with its label, switching a leg to a flight chooses the airport, unit tests for `servesCity` and `isSuggestedFor`. |
| B9 | `apps/trips/tests/test_t2_routes_and_size.py`: both fields read-only on the change form, a post cannot change them, the console page survives bad stored pairs. |

A test changed: `apps/boosts/tests/test_j2_boost.py` wrote a posting deposit for a request that was
already published, which B3 now refuses. It now writes the deposit row directly, as the state it
guards (a deposit committed against a boosted total) still needs testing.

## Switching alerts on (Ismail, live-server change)

1. Set `ALERT_EMAIL_TO=<your address>` in `/etc/wacla/stack.env`, install the updated
   `wacla-alert@.service`, then `sudo systemctl start wacla-alert@test.service` to see one email.
2. In GitHub, Settings, Secrets and variables, Actions, Variables: add `UPTIME_URL` =
   `https://wassla.eu/readyz`.

Both need a deploy of this release first; nothing here is installed on the server yet.

## Not covered

- A checkout opened just before the payment time ends can still be paid after it; that payment is
  refunded (the B2 decision). The checkout lifetime is not shortened to the reservation.
- GitHub turns scheduled workflows off after 60 days without repository activity; the uptime check
  then needs re-enabling.
