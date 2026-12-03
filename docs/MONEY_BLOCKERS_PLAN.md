# Money launch blockers M1–M7 and the refund policy: lead's design notes

Status 2026-12-03: investigation done, no code written yet. Branch `claude/project-thread-p14zi0`,
worktree `.claude/worktrees/money-blockers`. Scope: `docs/LAUNCH_BLOCKERS.md` M1–M7 plus Ismail's
refund policy of 2026-12-03. Sources read: the Codex audit (`audit/03-payments/Primary-review.md`,
FIN-01-01/03/05/06/07/11) and the Claude audit (project library, W02–W06, W24).
DeepSeek balance at start: USD 3.38, shared with the Security and Bookings leads.

## Suggested worker split (separate worktrees)

- A: M1 + M7 (refund worker, provider events, Connect bank-payout event). One migration.
- B: M2 + M3 + M4 + refund policy (eligibility gates, release, settlement, cancellation, no-show).
- C: M5 + M6 (transfer slices, bank coverage, committed-lease recovery). Shares
  `payout_execution.py` with B (different functions; `execute_payout` touched by both, merge by hand).

## M1: Stripe refunds (services.py `_settle_refund_with_provider`, `settle_refund_manually`,
`mark_refund_succeeded`; providers/stripe.py; payout_provider_events.py `_handle_refund_event`)

- New field `PaymentRefund.provider_status` ("", pending, requires_action, succeeded, failed,
  canceled, rejected, unsupported). Migration + regenerate schema.sql (see memory note on pg_dump
  `\restrict` lines).
- StripeGateway: `retrieve_refund(provider_refund_id)` (GET /v1/refunds/{id}) and
  `find_refund(payment_intent, idempotency_key)` (GET /v1/refunds?payment_intent=…, match
  `metadata[shiptrip_refund]`). POST adds `metadata[shiptrip_refund]=<idempotency key>`.
  `RefundResult` gains `status`, `amount_minor`, `currency`, `payment_intent` (keep `succeeded`).
- Worker: id stored → GET only. No id and an earlier drive happened → find first, POST only if not
  found (safe inside and beyond Stripe's 24 h key window). First drive → POST.
- One `apply_refund_observation` under order then refund lock, used by worker and events:
  succeeded → validate amount/currency/PI, `mark_refund_succeeded`; pending/requires_action → store
  id + status, retry; failed/canceled → PENDING + requires_manual_action, no more POSTs; if the row was
  SUCCEEDED, post ledger reversal `refund_reversal:{id}` and re-settlement uses a new ledger key.
- `_handle_refund_event`: known refund → GET via payments gateway → same function (not `known_refund`).
- Manual settlement only when provider_status in (failed, canceled, rejected, unsupported) and the
  row is not freshly PROCESSING (fence against the worker's POST).
- Fix `test_recovery.py::test_pending_refund_is_re_driven_until_terminal` mock (fresh success on a
  reused key is not Stripe behaviour). New fake HTTP session with real key semantics: pending then
  succeeded by event and by GET; succeeded then failed; replay after the key is forgotten.

## M7: failed provider reads (payout_provider_events.py, services.py ~2785, connect_webhooks.py ~279)

- Refund/dispute handlers: `ProviderUnavailable` re-raises (event goes RETRYABLE through
  `apply_provider_event` / job); definitive 4xx → IGNORED note.
- Connect bank payout read failure: re-raise → view returns 500, record RETRYABLE, Stripe redelivers;
  wake `payout_reconcile` when a disbursement is known.
- `_open_source_hold`: include `source_reference` (and source attempt) in the lookup so two disputes
  never share one hold.
- `payout_domain.active_holds`: add holds on the credited deposit's attempts (balance order
  `credit_source`), not only funding attempt and allocations.
- Test: signed event whose first read fails, then the retry reconciles it (platform and Connect).

## M2: settlement awards never paid

1. One shared gate for both rails (used by `payout_execution._assert_dispatchable` and
   `payout_manual._gate`): arrival floor; settlement bases need the reviewed award
   (`eligibility_decision_reference` + matching amount revision) and, only if delivered, protection
   ended; other bases need delivery + protection ended; dispute/hold block.
2. One balance-order lookup (`cancelled` kept for settlement bases) shared by
   `_lock_payout_aggregate` and `_resolve_charges`.
3. `evaluate_payout_release`: for snapshot payouts with a settlement basis skip
   `_financial_state_is_clean` and run `reevaluate_settlement_setup`, then arm execution for Stripe.
4. W24: `PayoutBlocked` for pre-dispatch, persistent codes (funding_route_unavailable,
   balance_order_missing, source_charge_*, account_*, readiness_*, rail/mode/legacy/zero_award) →
   `_block()` (lock without needing the balance order; bump `next_action_at` when already blocked;
   notify once). Daily recheck: execute_payout un-blocks these codes, retries, re-blocks if still bad.
   Never for hold/dispute/frozen/terminal codes. Sub-€1 awards stay blocked for a person: report to
   Ismail, no new rule.
- Tests to `paid`: late sender cancel; award while in carriage; partial split inside and after the
  window with the refund pending and completed; both rails.

## M3: EUR payout funded before Stripe setup

- Release gate re-derives `payout_setup_required` for `stripe_transfer` from the bound account's
  stored readiness (both directions, only when block is "" or payout_setup_required).
- `payout_accounts._apply_snapshot`: when the verdict becomes ready, `on_commit` →
  `release_after_account_ready(account_id)` (EUR twin of `release_after_profile_approval`).
- `payout_mobile.py` ~436: ready account no longer shows "set up your payout".
- Test: onboarding finishes after funding, payout reaches `paid`.

## M4: two-currency split (settlement.py `_refund_sender_share`, `apply_settlement`)

- Foreign credit X (deposit currency ≠ payout currency). Deposit share
  D = min(R, max(0, X − F)) + any refund the balance cannot cover. Release credit D once, refund D
  from the deposit in its currency, R − D from the balance.
- Before any ledger write: check R − D ≤ balance cash, D ≤ credited, balance left ≥ traveler share.
- Tests: both directions, F exactly X, unused-deposit refund already in flight.
- Ismail's pending answer assumed "yes" (refund from the deposit first, in its currency).

## M5: bank payout after a failed transfer slice (payout_reconciliation.py, payout_execution.py)

- Derive the attempt state from all transfer ops on every transition: any failed while another is
  accepted or unresolved → hold `transfer_slice_failed`, payout failed; an accepted transfer keeps the
  attempt in a committed status (exposure stays counted).
- `_plan_bank_payout` and `_commit_bank_payout`: refuse unless accepted, non-reversed transfers of this
  attempt cover the amount; open hold `transfer_coverage_short`.
- Tests: both result orders, an unknown result, a reversal, funded connected account, no bank op.

## M6: crash between commit and Stripe call

- `execute_payout`: committed ops whose lease expired and with no provider id → unknown (bank op also
  marks the disbursement UNKNOWN), then one recovery policy: replay within 23 h, metadata lookup after.
- `_commit_dispatch` claims only `prepared` ops.
- `reconcile_payout`: read-only metadata lookup for expired ops without id.
- Transfer and Connect payout events with an unknown id: bind by `metadata.shiptrip_operation`
  before classifying as unknown/unexpected.
- Tests: crash before send and after acceptance, within and beyond 23 h, with and without webhook.

## Refund policy (Ismail, 2026-12-03)

- New business-settings version (core data migration): `sender_late_compensation_bps` 2500, cap 1500,
  `sender_late_platform_fee_bps` 10000 (Wassla keeps its whole fee). Update
  `admin_helper/skill/knowledge/money.md` and `settings-and-helper.md`.
- `deals/cancellation.py`: one helper for the late split (compensation on base reward, boost
  excluded; fee kept; rest refunded). Use `build_quote` fee from the policy (today the key is unused).
- Sender no-show: `record_no_show(party=sender)` settles like a late cancel by default (today it only
  records). Traveler no-show stays a full refund.
- Already right, add or confirm tests: early sender cancel, traveler cancel, traveler-fault dispute
  (`FULL_SENDER_REFUND` refunds the fee), unmatched deposit refund. Refunds return the full amount
  paid, so card/Chargily fees are absorbed by Wassla; no code deducts them (re-check with grep).
