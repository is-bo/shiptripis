# Round 4 build spec (lead, 2026-12-04)

**Status: ready to build. Nothing starts until Ismail says "go".** In the repository at Ismail's
request (2026-12-04).

A fresh lead session builds from this file without new planning: it creates the worktrees, pastes
the briefs into DeepSeek workers, reviews every diff against the "Lead review" list, runs the gate,
opens the pull requests, watches CI and merges. Product questions are answered (section 1). If the
code no longer matches a brief (a merge moved it), the lead adapts the brief to the same intent;
only a change to a money, code or matching **result** goes back to Ismail (CLAUDE.md, plan 1.7).

Basis: `main` at `cb47b90a`. Every finding was re-read in that source. Astra's round 4 reports
stay on Ismail's PC (`audit/round4/`, not in the repository); this file supersedes their proposed
fixes and every brief stands on its own.

---

## 0. How the build session works

### 0.1 Roles and rules
- Lead: Claude Opus, extra-high, on Ismail's PC in `D:\Code\Shiptrip`. Reads `CLAUDE.md`,
  `HANDOFF.md` section 0, this file. Reviews every worker diff line by line, runs the gate (plan
  1.6), writes the second pass on races, authorization, idempotency and money on the PR.
- Workers: DeepSeek V4.1 Flash, max effort, `mcp__deepseek__deepseek_run` with `mode: "implement"`,
  `model: "flash"`, `effort: "max"`, `cwd` = the package worktree. Call `deepseek_status` once first.
  For runs that may pass 30 silent minutes, use the detached runner pattern from the money round
  (project memory "money-launch-blockers"). If DeepSeek credit runs out, switch to Claude Sonnet
  builders without asking (Ismail, 2026-12-04).
- A worker never pushes, never merges, never touches another worktree. The lead pushes.
- Never tell Ismail package labels (R4-A...). Name the problem in plain words. Never say "partner".

### 0.2 Worktree and branch
```
cd /d/Code/Shiptrip && git fetch origin && git worktree add .claude/worktrees/r4-<name> -b claude/r4-<name> origin/main
```
If the session is told to use a specific branch name, use that instead. One package, one branch,
one PR into `main`. Open the PR early (draft) so CI runs while local tests run.

### 0.3 Environment block (paste at the top of every brief)
```
You are a coding worker on Wassla. Work ONLY in the git worktree <WORKTREE> (branch <BRANCH>).
Do not touch other folders, do not push, do not switch branches, do not merge. Commit on this branch
in small commits with clear messages. Read CLAUDE.md at the worktree root first: "Hard rules",
"Quality bar", "Working style: ponytail", "Product invariants", "Engineering rules" and (for app
work) "Mobile rules" apply. Smallest complete change; remove what you replace; no dead or
commented-out code; no new dependency; every user-facing string in English, French and Modern
Standard Arabic.

ENVIRONMENT (C: is nearly full): in every shell
  export TMP=D:/tmp/<name> TEMP=D:/tmp/<name> SHIPTRIP_TEST_PGDATA=D:/tmp/pg-<name> PATH=/d/flutter/bin:$PATH
Django tests: cd backend/monolith && .venv/Scripts/python.exe -m pytest -q --ds=config.settings.test_pg <files>
  (if the worktree has no .venv or no config/settings/test_pg.py, use the main checkout's:
   D:/Code/Shiptrip/backend/monolith/.venv/Scripts/python.exe and copy test_pg.py from
   D:/Code/Shiptrip/backend/monolith/config/settings/; never commit test_pg.py)
Never run two pytest processes at once. Never run the whole suite: run the files listed in this brief
plus any file you change or that covers the code you change. Lint: ruff check <changed files>.
Migrations: python manage.py makemigrations <app> then makemigrations --check --dry-run.
App: cd mobile && flutter pub get (BEFORE dart format), flutter analyze, flutter test <files>,
  dart format lib test. Windows-only failures to ignore: "mechanical checks" in
  s1a_session_core_test / s1b_member_boundary_test; test_l17_skill.py; the literal-translation test in
  notifications/tests/test_v2_readiness.py.
Report at the end: files changed, tests added, test commands run with their results, anything you
could not do.
```

### 0.4 Gate for every PR (lead)
1. Worker diff read in full; "Lead review" list of the package checked.
2. Local: the package's test files plus `ruff check`, `makemigrations --check`; app: `flutter analyze`,
   touched tests. The whole suites run on GitHub CI.
3. Migration added: `cd backend && task check-drift`, commit the regenerated contract (see project
   memory "local-test-environment" for the pg_dump framing fix-up).
4. `docs/PHASE_R4<letter>_<NAME>.md`, dated entry at the top of `docs/IMPLEMENTATION_STATUS.md`, a
   line in `docs/WASSLA_L_SERIES_PROGRESS.md` ("Fixes after the phone tests" table).
5. PR body: attribution lines, each "Done when" line with evidence, tests rewritten to a new rule
   named with why, second pass on races, authorization, idempotency and money for money/matching/
   staff packages, screenshots EN and AR at 360 px for every changed screen.
6. `gh pr checks <n> --watch` in the background; fix failures; merge when every check is green,
   "Schema drift" included. Docs-only PRs may merge without CI. Then the board line in a docs commit.

### 0.5 What is still owned by round 3 work (do not edit until merged)

| Work | Files it owns |
| --- | --- |
| PR #112 forms part 1, PR #111 trip form step by step | `request_create_screen.dart`, `journey_route_*.dart`, `journey_form*.dart`, `journey_create/edit_screen.dart`, `change_times_screen.dart`, `forms.dart`, **every l10n file** (`mobile/lib/l10n/*`) |
| Tracking (worktrees `r3-tracking`, `r3-tracking-app`, not yet a PR) | `apps/trips/{views,schedule_changes,progress,models,serializers,urls}.py`, `apps/deals/{models,serializers,timeline,tracking}.py`, `apps/notifications/{push,resolution}.py`, `apps/core/marketplace_policy.py`; app: deal screen, progress, push handling, l10n |
| Place names / data | catalogue data and city display (same thread as tracking) |

Check `gh pr list` before starting each wave; a merged PR frees its files.

---

## 1. Decisions (all answered, 2026-12-04)

| Question | Ismail's answer | Package |
| --- | --- | --- |
| Stripe account closed by Finance while a payout is owed: move it to the traveler's new account after the traveler confirms? | **Yes** (same amount, currency, rate) | R4-O |
| Must a euro traveler connect their payout account before a price is agreed? | **No.** The traveler connects later; the sender must still be able to pay (this also lets test payments run on the server) | R4-B |
| Sender lowers or removes the boost after the traveler proposed a price: traveler must confirm the new total? | **Yes** | R4-G |
| An agreed new pickup time moves "the other person did not come" and the 24-hour late-cancel line? | **Yes** | R4-N |

Defaults he accepted by not objecting (2026-12-04): Back after a notification from a closed app
lands on Home; parcel draft kept 24 h on the phone and reopened automatically; signup keeps its clear
"account exists" message; payout wait minimum 48 h; dinar rate band 100-500 per euro with a confirm
step above a 10 % change; dinar refunds never exceed what was paid, staff type the dinar amount and
reference; a held payment marked returned needs amount and reference; Redis outage gives "try
again", providers resend.

Not built (decided, by design, or measure first): awards under EUR 1 wait for staff; configurable
commission; dinar balance reuses the dinar deposit's rate (one rate per deal); competing offers close
on acceptance; helper sees members' own text (within the locked rule); 5-minute socket window after
sign-out; refresh-token recovery; 160 % text cap; query speed items (PERF-01/02/03, W35b/d); job retry
budget (W30, revisit after alerts are on); ARCH-01 (already gone). Server operations before launch,
each with Ismail's OK: separate database roles (OPS-02), recovery targets and immutable backups
(OPS-04/05), test tools out of the production image (W44a), protected signing environment (OPS-03b).

---

## 2. Waves and order

| Wave | Starts when | Packages (parallel inside a wave, own worktrees) |
| --- | --- | --- |
| 1 | Ismail's "go" | R4-A money refunds, R4-B euro pay later, R4-C privacy, R4-D accounts and staff, R4-E server resilience, R4-F offers, R4-H app transport, R4-I console guards, R4-J repo hygiene |
| 2 | #111 and #112 merged (translation files free) | R4-K parcel form, R4-G boost confirmation (after R4-F), R4-L small app-string fixes (after R4-B) |
| 3 | tracking merged | R4-M back after notification, R4-N pickup and schedule rules |
| 4 | before Stripe payouts are switched on | R4-O payout destination and bank event order (after R4-A) |

File overlaps inside wave 1: R4-A and R4-B both edit `apps/finance/services.py` (different functions:
refunds ~3238-3960 vs payment options ~1459); whichever merges second rebases. R4-A, R4-D and R4-I
edit `apps/admin_panel/console_views.py` / `console_forms.py` in different views; same rule. R4-F and
R4-G share `apps/matching/v1_services.py`: R4-G starts after R4-F merges. Suggested start order when
slots are limited: R4-B (unblocks test payments), R4-A, R4-H, R4-C, R4-D, R4-E, R4-F, R4-I, R4-J.

---

## 3. Wave 1 packages

### R4-A · Staff refunds cannot take money already in a deal; dinar refunds add up (W23, FIN-01-08, W43/FIN-01-02, held return)

- Worktree `r4-money-refunds`, branch `claude/r4-money-refunds`. Money: strongest care; second pass
  on the PR.
- Verified today: `refund_capacity_refusal` (`apps/finance/services.py:3238`) ignores money a funded
  deal applied and deposit credit; four staff entry points reach `services.request_refund`:
  console (`console_views.py:2540` → `staff_actions.request_refund`), helper (`admin_helper/actions.py:433`
  → same), staff API `apps/finance/views.py:701`, staff API `apps/admin_panel/views.py:872`. Internal
  callers (`services.py:1277, 3202, 3975`, `settlement.py:731`) are authorized flows. Each dinar
  partial refund is converted on its own and rounded up (`_refund_provider_amount`, `services.py:3752`);
  the dinar amount is never stored; manual completion (`settle_refund_manually`, `services.py:3870`)
  takes a reference only; the console refund page shows only euros (`finance_detail.html`).

**DeepSeek brief** (after the 0.3 block):
```
TASK 1. One staff path for refunds.
- apps/finance/views.py (the admin refund view at ~701, route "finance-admin-refund") and
  apps/admin_panel/views.py (AdminRefundRequestView ~865, route "admin-refund-request") call
  apps/admin_panel/staff_actions.request_refund instead of apps.finance.services.request_refund,
  and drop their own record_admin_action (staff_actions writes it). Keep their response shapes and
  error mapping. Keep the finance view's idempotency key: give staff_actions.request_refund an optional
  idempotency_key parameter passed through.
- staff_actions.request_refund passes standalone=True to services.request_refund.

TASK 2. A standalone refund never takes money backing a deal (apps/finance/services.py).
- Add keyword-only `standalone: bool = False` to request_refund. When True:
  * inside the existing transaction, lock with apps.core.financial_locks.lock_payment_order_aggregate(order_id)
    (it locks the deal or the request graph, then the order) instead of _order_for_update(order_id);
    then lock the attempt as today;
  * after the existing refund_capacity_refusal check, call a new
    `deal_backing_refusal(attempt, amount_eur_cents)` and raise its result.
- deal_backing_refusal(attempt, amount) -> RefundAppliedToDeal | None (new FinanceError subclass,
  code "refund_applied_to_deal", HTTP 409 through the existing _finance_error_response mapping; message:
  "This payment is part of a paid delivery. Refund it through the delivery's cancellation or dispute."):
  * attempt.is_unapplied -> None (unapplied money stays refundable);
  * order.purpose == DEAL_BALANCE and order.deal_id and the deal's funded_at is not null -> refuse;
  * order.purpose == POSTING_DEPOSIT: credited = credited_eur_cents of the PaymentOrder whose
    credit_source_id == order.pk (OneToOne, may not exist), counted only while that balance order is
    not cancelled/void (read how a lapsed or cancelled reservation clears credit: grep "credit_source = None"
    and "credited_eur_cents" in apps/finance and apps/deals; follow the same notion of a live credit).
    free = sum(amount_eur_cents of the order's succeeded, not-unapplied attempts)
           - sum(refunds PENDING/PROCESSING/SUCCEEDED on the order) - credited.
    Refuse if amount > free.
  * otherwise None.
- Reactivating a FAILED refund (the existing-key branch at the top of request_refund) when standalone:
  re-run refund_capacity_refusal (excluding the refund itself) and deal_backing_refusal under the same
  locks before moving it back to PENDING; if refused, leave it FAILED and raise.
- Helper preview: apps/admin_helper/actions.py _refund_check (~359) also calls deal_backing_refusal
  (no lock, as it already does for capacity) so the helper refuses what the commit would refuse.
- Settlement (apps/finance/settlement.py) and the automatic refunds keep standalone=False: unchanged.

TASK 3. Dinar refunds add up exactly and staff record what they sent.
- apps/finance/models.py PaymentRefund: add provider_amount_minor = PositiveBigIntegerField()
  (check constraint >= 1). Migration 0041 adds it with a RunPython that fills existing rows with
  the current _refund_provider_amount formula (test/demo data only), then makes it non-null.
- In request_refund, under the locks, compute the refund's provider amount CUMULATIVELY:
    if attempt.payment_currency == "EUR": provider = amount_eur_cents
    else:
      before_eur  = EUR of the attempt's refunds PENDING/PROCESSING/SUCCEEDED
      before_prov = provider_amount_minor of those same refunds
      after_eur   = before_eur + amount_eur_cents
      after_prov  = attempt.provider_amount_minor if after_eur == attempt.amount_eur_cents
                    else min(attempt.provider_amount_minor,
                             convert_eur_cents(after_eur, to_currency=..., rate_micros=attempt.fx_rate_micros))
      provider = after_prov - before_prov; refuse (RefundExceedsCapture) if provider < 1.
  Store it on the refund. _refund_provider_amount is deleted; its two readers (~3466, ~3584) read
  refund.provider_amount_minor.
- settle_refund_manually gains required `settled_amount_minor: int`; refuse (RefundNotPermitted,
  code "settled_amount_mismatch") unless it equals refund.provider_amount_minor. Store it in the
  audit row "after". Callers: console_views.refund_detail (~2658), apps/admin_panel/views.py (~904),
  apps/finance/views.py (~761) and their serializers/forms: ManualRefundForm (console_forms.py ~700)
  gets "Amount sent" (integer, in the refund's currency minor units, labelled with the currency);
  ManualRefundSettleSerializer gets settled_amount_minor.
- Console refund page (templates/admin/console/finance_detail.html, kind "refund"): show the amount
  to send in the payment's own currency ("Send 1,234 DZD") next to the euro figure.
- Held payment returned (apps/finance/operations.py resolve_payment_attention ~269, console view
  ~2440 payment_resolve, PaymentDispositionForm): when resolution == returned, require
  return_reference (str, <=128) and returned_amount_minor (int) equal to attempt.provider_amount_minor
  (code "return_amount_mismatch"); store both on PaymentAttempt (new fields
  operational_return_reference, operational_returned_amount_minor in the same migration 0041; extend
  the existing operational-resolution check constraint so "returned" requires both) and in the audit row.

TESTS (new file apps/finance/tests/test_r4_staff_refunds.py; reuse factories from
test_money_m1_m7_refunds_events.py, test_money_m4_refund_policy.py and test_p_series_cross_currency_deposit.py):
- funded balance capture: console, both staff APIs and helper confirm refuse with
  refund_applied_to_deal; no PaymentRefund row, no ScheduledJob, ledger balances unchanged.
- deposit fully credited: refused; partly credited: refund of the uncredited excess passes, one cent
  more is refused; after a reservation lapses (credit cleared) the whole deposit is refundable.
- unapplied capture on a funded deal: refundable.
- a FAILED standalone refund reactivated after the deal was funded: stays FAILED, refused.
- settlement refunds (cancellation and dispute) still succeed on the same funded deal (standalone=False).
- dinar: rate 280 and a non-integer rate (e.g. 279.333333): two and three partial refunds; sum of
  provider_amount_minor == attempt.provider_amount_minor when the euros are fully refunded; never more
  at any point; parallel partials (TransactionTestCase, two connections) never exceed.
- manual settle: missing amount (400), wrong amount (refused), right amount (succeeded, audit has it).
- held returned: missing reference or amount refused, wrong amount refused, right one recorded.
Run: the new file, test_concurrency.py, test_money_m1_m7_refunds_events.py, test_money_m4_refund_policy.py,
test_phase8fh4_manual.py, apps/admin_helper/tests (refund files: grep -l refund), apps/admin_panel/tests
(grep -l refund).
```

**Lead review:** lock order matches `financial_locks` (request/deal before order before attempt);
settlement and automatic refunds untouched; the euro capacity rule and the new rule both run on the
reactivation path; cumulative dinar math capped by the capture; migration backfill is reversible-safe;
no second implementation of "credit is live" (reuse the existing notion). Done when: four staff entry
points share one guarded path; every test above green; `task check-drift` committed.

### R4-B · A euro traveler can be paid before connecting Stripe (FIN-01-09, Ismail's "no")

- Worktree `r4-euro-pay-later`, branch `claude/r4-euro-pay-later`. Money: strongest care.
- Verified today: `preflight` (`apps/finance/payout_snapshots.py:199-206`) refuses
  `payout_account_required` in production (`mode_safety.enforced()` is true on the server,
  `SHIPTRIP_ENVIRONMENT=production`) when the euro method version has no Stripe account. It runs at
  acceptance (deposit credit path) and at the balance checkout, so on the test server, with Stripe
  payouts off, a euro traveler can neither be accepted (with a deposit) nor paid. Everything after
  payment already handles a missing account: `create_snapshot` (`payout_snapshots.py:226`) funds the
  payout with `block_reason="payout_setup_required"` against the currency-only method version that
  `set_preference` creates, and `release_after_account_ready` / `complete_initial_eur_setup`
  (`payout_setup_reconciliation.py:237, 419`) move it to the account once Stripe says it is ready.
  This rule came from the addendum section 24 bullet "Agreeing still means being payable" (2026-12-02);
  Ismail reversed it on 2026-12-04.

**DeepSeek brief:**
```
TASK. Remove the "euro account required" refusal; the payout waits for setup instead.
- apps/finance/payout_snapshots.py preflight (~199-206): replace the `if enforced() and method.currency == "EUR"`
  block with: `if enforced() and method.currency == "EUR" and method.current_version and
  method.current_version.stripe_account: require_object_mode(method.current_version.stripe_account.provider_mode)`
  (the mode check stays for an account that exists; the refusal for a missing account goes).
  Keep the DZD live-execution refusal and every other refusal unchanged.
- apps/finance/services.py (~1459): remove "payout_account_required" from the reason order tuple.
- grep -rn payout_account_required backend/: no server code may still raise or list it.
- docs/WASSLA_DISCOVERY_PRO_SPEC.md section 24: replace the bullet "Agreeing still means being payable"
  with: "A traveler paid in euros can agree a price and be paid by the sender before connecting a
  Stripe payout account. The payout waits, marked as needing setup, and moves to the account once
  Stripe reports it ready (Ismail, 2026-12-04)." Section 23's "only the currency is asked for" stays.
- Tests: apps/finance/tests/test_p_series_cross_currency_deposit.py has two tests asserting
  payout_account_required (accept both directions ~340-369; checkout and options ~371-394). REWRITE them
  to the new rule (do not delete): under SHIPTRIP_ENVIRONMENT="production", acceptance succeeds in both
  directions, the balance order lists its providers, checkout opens, and after a successful (fake)
  payment the deal is funded and its Payout has block_reason "payout_setup_required",
  active_instruction_version = the currency-only version, stripe_account None. Add one test: the
  traveler then gets a ready Stripe account (use the existing ready-account helpers in
  test_phase8fh*_*.py / payout setup tests) and release_after_account_ready attaches it
  (initial_payout_setup_completed amendment) without changing amount or currency.
  Add one test: an existing account in the other mode still refuses (mode mismatch kept).
Run: test_p_series_cross_currency_deposit.py, the payout setup reconciliation tests
(grep -l release_after_account_ready apps/finance/tests), test_phase8fh1_foundations.py,
apps/matching/tests/test_v1_matching.py.
```

**Lead review:** no money moves differently (same amount, currency, frozen rate); the payout cannot be
sent before an account is attached (execution checks the active instruction); the traveler's payout
screen already shows "set up your payout" for `payout_setup_required` (`payout_mobile.py:419-460`):
check it on the deal and payout screens with a screenshot. Done when: test payments to a euro
traveler work under production settings, rewritten tests say why in the PR. The app still maps the
code `payout_account_required` (`error_codes.dart:226`, `negotiation_screen.dart:873-882`,
`checkout_section.dart:1031`) and its strings: that dead code is removed in R4-L, because the
translation files belong to #111 until it merges (say so in the PR). Deploying this needs Ismail's OK.

### R4-C · Parcels and photos only for the right people; staged photo purge; evidence link headers (W27, PRIV-01-04, PRIV-01-06a, PRIV-01-07a)

- Worktree `r4-privacy`, branch `claude/r4-privacy`.
- Verified today: `ParcelRequestDetailView.get` (`apps/parcels/views.py:524`) lets any signed-in member
  read any non-targeted parcel by id in every status (value, handling notes, sender); the photo gate
  `may_view_parcel_media` (`views.py:~718`) opens everything past `awaiting_deposit`. The staged-photo
  purge (`apps/parcels/management/commands/purge_staged_parcel_media.py:53-78`) deletes the object, then
  `media.delete()` by id, even if the row was claimed meanwhile. The member dispute evidence link
  (`apps/disputes/views.py:212-242`) has no cache or referrer headers.

**DeepSeek brief:**
```
TASK 1. One audience rule for a parcel (apps/parcels/views.py).
- Write `may_read_parcel(user, parcel) -> bool` and use it in ParcelRequestDetailView.get and in place
  of may_view_parcel_media (rename callers; delete the old function):
  * not authenticated -> False; sender -> True;
  * the traveler of any Deal on this request (any status) -> True;
  * a traveler with a Match on this request (any status) -> True (they saw it while negotiating);
  * targeted request: target traveler -> True, anyone else -> False;
  * otherwise True only while the request is listed: reuse apps/discovery/listings.listable_requests
    (at=timezone.now()).filter(pk=parcel.pk).exists() so "listed" has one definition.
- Refusal: detail answers 403 with one generic detail "This request is not available." for every refused
  case (targeted or closed; update the existing targeted-private test's message only); the photo route
  keeps its 403 code "not_authorized". Keep every existing exact-location and tracking protection.
- App check (no code change expected): mobile request detail must show its existing forbidden state
  (stateForbiddenTitle/Body) on 403. If it shows a raw error, route it to that state (no new string).
TASK 2. Purge cannot delete a claimed photo (purge_staged_parcel_media.py).
- Per stale row: in transaction.atomic(), select_for_update(skip_locked=True) the row filtered by
  pk and parcel__isnull=True; if none, skip; delete the object; delete the row; commit. On storage error
  roll back that row (it stays for the next run) as today.
TASK 3. Evidence link response (apps/disputes/views.py ~212): add Cache-Control: no-store and
  Referrer-Policy: no-referrer to the member evidence URL response.
TESTS:
- apps/parcels/tests/test_r4_parcel_audience.py: statuses awaiting_deposit, open (listed), open with
  active deal, cancelled, expired, completed x viewers guest, stranger, sender, deal traveler, match
  traveler, targeted traveler, other traveler on a targeted request; detail and photo URL agree.
- purge: claim-before-purge keeps the row and object (fake s3 client records no delete);
  unclaimed is purged; storage error keeps the row.
- disputes: headers present on the member evidence URL.
Run: the new file, apps/parcels/tests/test_phase8fb_item_photo.py, apps/parcels/tests (grep -l detail),
apps/discovery/tests (grep -l listable), apps/disputes/tests/test_disputes.py.
```

**Lead review:** "listed" comes from `listable_requests` only; deal and match travelers keep history;
one 403 shape for every refusal; no change to the public card allowlist. Done
when: every audience case tested for detail and photo.

### R4-D · Accounts and staff: confirmation code first, per-account limits, staff removal ends access, reasons (SEC-04a, W28a, W26)

- Worktree `r4-accounts-staff`, branch `claude/r4-accounts-staff`. Staff authority: strongest care.
- Verified today: `VerifyEmailView` (`apps/accounts/views.py:403-440`) answers 204 for an already
  verified account before checking the code. Sign-in and password reset are limited per address only
  (`throttle_scope` "login", "password_reset"). `set_admin_access` (`apps/admin_panel/services.py:366`)
  disables without ending sessions or helper keys and takes no reason; `change_admin_role`,
  `create_admin_invitation`, `revoke_admin_invitation` take no reason. Reset already does the right
  thing: `two_step.end_sessions(user_id)` and `admin_helper.keys.stop_all_keys(admin, reason=...)`.

**DeepSeek brief:**
```
TASK 1. apps/accounts/views.py VerifyEmailView: check the code first. An unknown email, a wrong code
  or no active code -> the existing 400 "Invalid code." for every account, verified or not. Only a
  valid code answers 204 (and sets verified if not yet).
TASK 2. Per-account limits.
- apps/core/throttles.py: class AccountEmailThrottle(SimpleRateThrottle): get_cache_key reads
  request.data.get("email"), lowercases and strips it, returns None if empty, else
  f"throttle_{self.scope}_{sha256(email).hexdigest()}". Scope set per view via a subclass:
  LoginAccountThrottle (scope "login_account"), ResetAccountThrottle (scope "password_reset_account").
- config/settings/base.py DEFAULT_THROTTLE_RATES: "login_account": env DRF_LOGIN_ACCOUNT_THROTTLE_RATE
  default "20/hour"; "password_reset_account": env DRF_PASSWORD_RESET_ACCOUNT_THROTTLE_RATE default "5/hour".
- SignInView: throttle_classes = (ScopedRateThrottle, LoginAccountThrottle).
  PasswordResetRequestView and PasswordResetConfirmView: (ScopedRateThrottle, ResetAccountThrottle).
  The reset request keeps answering 202 for unknown emails (count them too).
TASK 3. Staff removal ends access; reasons required (apps/admin_panel/services.py).
- set_admin_access(actor, user_id, enabled, reason): reason required (ValidationError
  "A reason is required.", code "reason_required", same as retire_account). When disabling: after the
  save, call two_step.end_sessions(user.pk) and keys.stop_all_keys(user, reason=AdminHelperKey.StopReason.ACCESS_REMOVED)
  inside the same transaction (follow two_step.reset for the helper-key lock it takes first). Record
  sessions_ended and helper_keys_stopped in the audit row metadata, and the reason.
- change_admin_role(actor, user_id, role, reason): reason required; when the new role has fewer
  permissions than the old (or none), end sessions and stop keys the same way.
- create_admin_invitation(..., reason) and revoke_admin_invitation(actor, invitation_id, reason):
  reason required, written to their audit rows.
- apps/admin_helper/models.py AdminHelperKey.StopReason: add ACCESS_REMOVED = "access_removed",
  "Staff access removed" (migration for the choices).
- Callers: apps/admin_panel/console_views.py ~3236, ~3318, ~3344, ~3417 and their forms in
  console_forms.py get a required "Reason" field (same widget as other reasoned console forms).
  apps/admin_panel/admin.py ~41: remove the Django-admin revoke action (the console owns it; S5 keeps
  technical admin read-mostly).
TESTS:
- accounts: verified + wrong code -> 400; verified + right code -> 204; unknown email -> 400;
  per-account limit: 21st sign-in for one email from different REMOTE_ADDR values -> 429, another email
  same address unaffected; reset unknown email counts and still 202.
- admin_panel: disable -> sessions ended (create a DB session for the staff user), helper key stopped
  with access_removed, audit has reason; re-enable does not revive old sessions or keys; downgrade
  ends access; missing reason refused on all four actions (console and service).
Run: new tests in apps/accounts/tests/test_r4_account_limits.py and apps/admin_panel/tests/test_r4_staff_access.py,
plus apps/accounts/tests/test_email_verification.py, test_l18a_verify_email_resend.py,
apps/core/tests/test_throttles.py, apps/admin_panel/tests/test_admin_role_grants.py,
test_v2_invitation_web.py, test_sec_technical_admin.py, apps/admin_helper/tests (grep -l stop_all_keys).
```

**Lead review:** lock order of key stop matches `two_step.reset`; nothing lets a staff member remove
their own access (existing self-guard kept); the per-account key never stores the raw email; no
translated string needed (console is English, accounts errors unchanged). Done when: every rule tested.

### R4-E · The server holds up when Redis or file storage is slow (W17, W19, W35a/c)

- Worktree `r4-server-resilience`, branch `claude/r4-server-resilience`.
- Verified today: no custom DRF exception handler; production cache is Django's `RedisCache`
  (`config/settings/prod.py:179`), so a Redis error inside any throttle (`check_throttles` runs in
  `initial()`) becomes a 500, webhooks included. `/readyz` reports `degraded` with HTTP 200
  (`apps/core/health.py:51-77`, deliberate) and reuses one key per release; the uptime workflow
  checks only the status code (`.github/workflows/uptime.yml`). The normal S3 client has library
  default timeouts and retries (`apps/core/storage.py:147-175`). The finance worker sleeps 30 s
  (`FINANCE_JOB_INTERVAL_SECONDS`) even after a full batch (`run_finance_worker.py:84-96`); the failed
  job sweep (`jobs.py:951`) always rereads the oldest 100 unresolved failures.

**DeepSeek brief:**
```
TASK 1. Cache failures answer "try again".
- New apps/core/api_errors.py: exception_handler(exc, context): if exc is a redis.exceptions.ConnectionError
  or redis.exceptions.TimeoutError, log a warning (no request body) and return
  Response({"code": "service_busy", "detail": "The service is busy. Try again in a moment."}, status=503,
  headers={"Retry-After": "30"}); otherwise return rest_framework.views.exception_handler(exc, context).
- config/settings/base.py REST_FRAMEWORK["EXCEPTION_HANDLER"] = "apps.core.api_errors.exception_handler".
- Rate limits keep answering 429. Payment webhooks get the 503 before any state change, so the provider
  resends. Check the app maps HTTP 503 to its existing server/try-again copy (mobile/lib/core/api):
  no new string.
TASK 2. Readiness and the uptime check.
- apps/core/health.py: the cache probe writes a fresh value (uuid4 hex) to a fresh key
  f"readyz:{uuid}" with timeout 5, reads it back, deletes it; mismatch or error -> "degraded". Keep the
  200-with-degraded contract.
- .github/workflows/uptime.yml probe: when the body is JSON with a "status" key, fail unless it is
  "ready" (report "degraded" or the checks); a non-JSON 200 keeps passing as today.
TASK 3. Storage timeouts (apps/core/storage.py _client_for): the non-probe Config gets
  connect_timeout=5, read_timeout=30, retries={"mode": "standard", "total_max_attempts": 3}. Probe config
  unchanged. Check each inline caller (parcels/views.py ~169 and ~630, trips/views.py ~587,
  disputes/services.py ~983, accounts/photos.py ~338, finance/payout_evidence.py ~113) turns a botocore
  timeout/connection error into its existing retryable error response, not a 500; fix only the ones
  that do not.
TASK 4. Worker.
- run_finance_worker.run_round returns whether any part reached its limit (run_due_jobs claimed ==
  limit, or dispatched == limit, or push_results == limit); handle() skips the sleep after such a round
  (still checks the stop flag and the snapshot timer). Keep the heartbeat semantics.
- jobs.resolve_satisfied_failed_jobs: rotate the window without a schema change: keep the last examined
  pk in a module-level variable and select unresolved FAILED rows with pk > it (order by pk); when fewer
  than `limit` rows come back, wrap to the start for the rest. A process restart simply starts over.
  Permanently unsatisfied rows then stop starving later ones.
TESTS: apps/core/tests/test_api_errors.py (a throttled view and a webhook view with a cache that raises
ConnectionError -> 503 service_busy, no state written; a normal 429 still 429); test_health.py (degraded
on write failure, ready otherwise, no key left behind); test_storage.py (client config values; probe
unchanged); test_finance_worker_recovery.py (full round no sleep, short round sleeps);
test_jobs_and_payouts.py (more unsatisfied rows than one batch: a later satisfied row is resolved within
two sweeps).
Run: those files, test_phase_k7d_storage_probe_bound.py, test_throttles.py, apps/finance/tests (grep -l webhook).
```

**Lead review:** no fail-open on any limit; webhooks never mutate on 503; the workflow change cannot
alert on the normal HTML homepage; worker fairness keeps the stop signal. Done when: tests above green;
the uptime change noted as active only once Ismail sets `UPTIME_URL`.

### R4-F · Counter-offer carries a price only; offer deadline checked after the locks (BIZ-01.6, BIZ-01.4)

- Worktree `r4-offers`, branch `claude/r4-offers`. Matching: strongest care.
- Verified today: `CounterOfferV1Serializer` and `counter_offer` (`apps/matching/serializers.py:468`,
  `v1_services.py:991`) accept and store a note; the app sends `note` (`mobile/lib/data/repositories.dart:889-896`,
  caller `negotiation_screen.dart:363`). Addendum section 23: a counter carries a price only. Accept,
  counter and raise check the deadline (`_refuse_lapsed`) before waiting for the journey and leg locks
  (`v1_services.py:1127` path in `_replace_pending_offer_locked`, `:1340` in `_accept_offer_locked`).

**DeepSeek brief:**
```
TASK 1. apps/matching/serializers.py CounterOfferV1Serializer: remove `note`. apps/matching/v1_services.py
  counter_offer: remove the note parameter and pass note="" to _replace_pending_offer. raise_offer and the
  initial offer keep their note. mobile/lib/data/repositories.dart counter(): remove the note parameter
  and the 'note' body key; update negotiation_screen.dart and any test fake (grep -rn "counter(" mobile).
TASK 2. Deadline after the locks.
- _replace_pending_offer_locked: right after `journey._matching_legs = _lock_journey_legs(journey)` and
  `sent_at = timezone.now()`, call _refuse_lapsed(current, at=sent_at). Keep the early check.
- _accept_offer_locked: right after _lock_acceptance_eligibility(..., at=eligibility_at), call
  _refuse_lapsed(current, at=eligibility_at). Keep the early check.
TESTS: apps/matching/tests/test_r4_offers.py: a counter with a note is accepted and stores ""
(DRF ignores unknown keys; assert Offer.note == ""); raise keeps its note; a deadline that passes while
the counter/accept waits for the journey lock (TransactionTestCase: thread A holds the Journey row lock,
offer expires_at set 1 s ahead, thread B's accept/counter blocks then is refused with the expired code;
no Deal, no child offer). App: the counter request body has no note (repository test with the fake api).
Run: the new file, test_l12a_offer_deadlines.py, test_o2_repeat_offers.py, test_phase8dr_offer_locks.py,
test_v1_matching.py; flutter test on the negotiation tests (grep -l counter mobile/test).
```

**Lead review:** the second check uses the same instant as compatibility; no lock order change. Done when.

### R4-H · App: uploads after idle, connection blips, stuck payment screen, notifications past 30, ID photo picker (MOB-02, MOB-05, MOB-03, MOB-04, MOB-07 KYC)

- Worktree `r4-app-transport`, branch `claude/r4-app-transport`. No new strings (translation files
  belong to #111). Files not owned by round 3 (checked).
- Verified today: access tokens last 5 minutes and are refreshed only after a 401; the replay
  (`mobile/lib/core/api/api_client.dart:_resolveReplay`, ~600) refetches the same `RequestOptions`,
  whose `FormData` Dio 5.11 cannot send twice: every upload after idling fails once. A refresh that
  timed out or got a 5xx returns the original 401 (`onResponse`, ~584-588), which the app shows as
  "session expired" and background confirmation stops on. `payment_screen.dart:117` shows a skeleton
  forever when the deal lookup fails. The inbox loads one page per tab (`notifications_screen.dart:28-59`).
  `kyc_screen.dart` reads the file length outside the picker guard.

**DeepSeek brief:**
```
TASK 1. Upload replay (api_client.dart _resolveReplay): before `_dio.fetch(request)`, if request.data is
  FormData, replace it with (request.data as FormData).clone() (all files here are MultipartFile.fromFile,
  which clones). Keep the idempotency header/field, cancel token and progress callback. Nothing else replays.
TASK 2. Transient refresh failure is not "signed out".
- _performRefresh returns a small result: ok(access) | refused | transient(DioException? cause, int? status, Duration? retryAfter).
  401 -> refused (existing session end). Network error, timeout, 429 or 5xx -> transient.
- onResponse: on transient, reject the original request with a DioException whose type/response make the
  app's existing ApiException classify it as offline / timeout / rate-limited / server (reuse the
  classifier in mobile/lib/core/api: read how ApiFailureKind is derived and build the exception it expects).
  The session stays signed in; session.dart _confirm keeps retrying because the error isRetryable.
TASK 3. payment_screen.dart (~110-170): render the prerequisite deal with the standard AsyncView
  (onRetry invalidates dealDetailProvider); a deal without a member perspective shows the existing
  unavailable/forbidden state. Reuse existing copy.
TASK 4. Notifications paging: replace the single-page FutureProvider in notifications_screen.dart with an
  AsyncNotifier per (accountId, bucket) modelled on DealHistoryController (mobile/lib/app/app_state.dart
  ~360-470): first page, loadMore() when the list nears its end, dedupe by id, keep loaded rows and show the
  existing inline retry on a next-page failure, reset on live invalidation and explicit refresh, cancel on
  account change. Repository page(page: n) already exists.
TASK 5. kyc_screen.dart _pick: wrap the file length read in the same guard; on failure show the existing
  picker error snack, keep the previously chosen image; re-check mounted and the account after every await.
TESTS: api client: 401 on an upload -> refresh -> replay succeeds once with a fresh body
(fake adapter that consumes the stream); refresh timeout / offline / 503 / 429 -> session kept, error kind
not unauthenticated, background confirm retries; refresh 401 -> signed out as today.
payment screen: lookup fails then retry shows the payment view. notifications: 31+ rows in each tab, next
page failure keeps rows + retry, live update dedupes. kyc: file vanishing after pick -> snack, no crash.
Run: those tests, s1a_session_core_test.dart, phase8ff4_session_test.dart, k5_session_snapshot_test.dart,
n1_notification_recovery_test.dart, checkout_screen_test.dart, f2_payout_evidence_test.dart, flutter analyze.
```

**Lead review:** no automatic replay of a mutation after an ambiguous transport failure (only the
401-then-refresh replay); session-change refusal intact; screenshots of the payment error state and
notifications list EN/AR 360 px. Done when.

### R4-I · Console guards: payout wait at least 48 h; dinar rate band and confirm (W25a/b)

- Worktree `r4-console-guards`, branch `claude/r4-console-guards`.
- Verified today: `protection_window_seconds` is parsed with `minimum=0` in two places
  (`apps/core/phase4_policy.py:247`, `apps/finance/policy.py:246`); no test uses 0. The dinar rate
  accepts 0.000001-100,000 (`finance/policy.py:222`, `console_forms.FxSettingsForm`, view
  `console_views.py:~3602, ~3718`). Tests use 150 and 300.

**DeepSeek brief:**
```
- Both parsers: protection_window_seconds minimum=172_800 (48 h), maximum unchanged.
- apps/finance/policy.py eur_dzd_rate_micros: minimum 100 * 1_000_000, maximum 500 * 1_000_000
  (update the comment). grep every test and seed for eur_dzd_rate_micros values outside 100..500 and fix
  only fixtures that are not testing the bound.
- FxSettingsForm: min 100, max 500; the view passes the current rate; when the new rate differs by more
  than 10 % from the current one, the form requires an extra checkbox "I checked this rate: it changes by
  N %" (show old and new rate in the label); otherwise as today.
- Tests: parser refuses 172_799 and accepts 172_800; rate 99.999999 and 500.000001 refused, 100 and 500
  accepted; console: 280 -> 300 saves without the extra box, 280 -> 350 needs it; existing snapshots
  unchanged. Run apps/core/tests (grep -l protection_window), apps/finance/tests (grep -l eur_dzd_rate),
  apps/admin_panel/tests (grep -l FxSettings or fx).
```

**Lead review:** no migration seeds a value outside the new bounds (`core` 0005/0006 seed 172_800). Done when.

### R4-J · Repository hygiene (W38, ARCH-02, OPS-03a)

- Worktree `r4-repo-hygiene`, branch `claude/r4-repo-hygiene`. Small; the lead may do it directly.
```
- .gitignore: add exact lines CLAUDE.local.md, app-secrets.json, infra/vps/app-secrets.json and /audit/;
  keep infra/vps/app-secrets.example.json tracked (check with git check-ignore -v).
- backend/contracts/sql/README.md: describe today's writers (Django writes chat and records KYC; Go reads
  and serves sockets); keep the drift-gate description accurate to backend/Taskfile.yml.
- .github/workflows/*.yml: pin every third-party `uses:` to the full commit SHA of the version in use
  (keep the tag as a trailing comment), and add a top-level `permissions:` with the least each workflow
  needs (contents: read by default; uptime needs issues: write for its report step). Do not add GitHub
  environments (needs Ismail's settings).
- Verify: actionlint if available, otherwise the workflows parse on the PR's CI run.
```

---

## 4. Wave 2 packages (after #111 and #112 merge)

### R4-K · Parcel form survives the camera; a parcel is posted once; photo file errors (W22, W36, W44b, MOB-07 parcel)

- Worktree `r4-parcel-form`, branch `claude/r4-parcel-form`. Re-read `request_create_screen.dart` after
  the merges; line numbers below are from `cb47b90a`.
- Verified: the draft is in memory only (`request_draft_store.dart:86`), saved on dispose; create has no
  operation key (`apps/parcels/views.py:276`); `File(picked.path).length()` is unguarded (~1261).

**DeepSeek brief:**
```
TASK 1. Server: parcel create is idempotent (apps/parcels).
- DeliveryRequest (or ParcelRequest, wherever sender lives): client_operation_key CharField(max_length=64,
  blank=True, default="") and client_operation_hash CharField(max_length=64, blank=True, default="");
  UniqueConstraint(fields=["sender", "client_operation_key"], condition=~Q(client_operation_key=""),
  name="parcel_unique_client_operation"). Migration.
- Create view (~276): optional body field idempotency_key (<=64). With a key: under the existing
  create transaction, look up (sender, key): same canonical hash of the validated input (sorted JSON of
  serializer.validated_data with ids for model instances) -> return the existing parcel with 200 and the
  normal payload; different hash -> 409 code "idempotency_key_reused". IntegrityError on the race -> re-read
  and answer the same way. No key -> today's behaviour.
TASK 2. App: draft checkpoint and key.
- request_draft_store.dart: persist the draft per account in flutter_secure_storage (key
  "request_draft.<accountId>"), JSON of RequestFormDraft plus savedAt and a generation id (uuid) that is
  also the create idempotency key. API: Future<void> save(...), Future<RequestFormDraft?> load(accountId)
  (null if older than 24 h or corrupt, and deletes it), Future<void> clear(accountId). Serialize writes
  (one in-flight future) so a late save cannot resurrect a cleared draft (compare generation).
- request_create_screen.dart: await save before opening the camera/gallery (_pickPhoto); keep saving on
  dispose; on open, show a short loading state while load() runs, then restore (fresh-prefill entry from
  a trip still wins). Clear on successful post, Start over, sign-out and account switch (session
  cleanup boundary in app.dart / session code). Send the generation id as idempotency_key on create.
  A restored photo with a media id is kept; a path without id retries under its stored key; a missing
  file shows the photo-required state.
- Guard the file length read (~1261) like the KYC picker (R4-H): existing picker error copy.
TESTS: server: replay returns the same parcel and creates one deposit order; different body 409; parallel
retries one row. App: fresh container restore, 24 h expiry, wrong account ignored, write failure before
picker shows error and does not open it, clear then late save does not resurrect, post/start over/sign-out
clear, idempotency key sent and reused on retry, file vanishing.
Run: apps/parcels/tests (create tests), mobile/test/phase_j7a_request_create_ux_test.dart,
st_request_posting_test.dart, phase8fb_request_form_test.dart, phase_j92_form_reentrancy_test.dart.
```

**Lead review:** draft holds no exact location (removed in round 3); storage is account-scoped and
cleared at sign-out; the lost-photo discard of `pick_guard.dart` unchanged. Screenshots of the restore
state EN/AR. Done when.

### R4-G · A lowered boost needs the traveler's confirmation (Ismail "yes")

- Worktree `r4-boost-confirm`, branch `claude/r4-boost-confirm`. Starts after R4-F merges. Matching
  and money: strongest care.
- Verified: a pending offer's totals include the request's current boost (`apps/matching/offer_economics.py`);
  `set_boost_intent` can lower it and only sends a live hint (`boosts/services.py:379`);
  `_confirm_committed_economics` (`v1_services.py:536-562`) checks only the acceptor's view, so a sender
  can lower the boost and accept the traveler's counter at a total the traveler never saw.

**DeepSeek brief:**
```
- apps/matching/models.py Offer: traveler_seen_total_minor = PositiveBigIntegerField(null=True). Migration.
- When a TRAVELER-proposed V1 offer is created (counter path in _replace_pending_offer_locked), set it to
  the traveler total the offer projects at that moment (offer_economics.py is the one source).
- New endpoint POST /api/offers/<id>/confirm-total (apps/matching/v1_views.py + urls), body
  {"traveler_total_minor": int}: only the offer's traveler, only a pending TRAVELER-proposed V1 offer on a
  pending match; locks in request -> Match -> Offer order; the posted total must equal the current
  projection (else 409 offer_economics_changed with current figures, the existing shape); sets
  traveler_seen_total_minor to it; publishes the existing OFFER_ECONOMICS_CHANGED hint to the sender after commit.
- _accept_offer_locked: when the accepted offer is TRAVELER-proposed and terms.traveler_total_minor <
  offer.traveler_seen_total_minor, raise OfferTravelerConfirmationRequired (code
  "traveler_confirmation_required", 409) and create one notification for the traveler (existing
  notification service; kind offer_total_changed; deep link to the negotiation) - idempotent per offer and total.
  A higher or equal total needs nothing.
- App: negotiation_screen.dart: sender gets the refusal notice "The traveler must confirm the new total
  first" (add the code to error_codes.dart and the stale-state set); traveler sees, on their pending offer
  whose projected total is below traveler_seen_total_minor (serialize the field), a card "The sender
  lowered the boost. New total X." with "Confirm" (calls the endpoint) and the existing "Propose another
  price". New strings EN/FR/AR and the notification copy (server templates in the three languages).
TESTS: lowered, removed, raised, unchanged boost x sender accepts; confirm then accept passes; confirm with a
stale total refused; only the traveler may confirm; notification once; app widget tests for both sides.
Run: test_phase_j61_offer_boost_projection.py, test_phase_j62_offer_economics_signal.py, test_o2_repeat_offers.py,
apps/boosts/tests, mobile phase_j62_boost_copy_offer_refresh_test.dart and the negotiation tests.
```

### R4-L · Small app-string fixes (W42, R4-B cleanup, T2-04/05)

- Worktree `r4-app-strings`, branch `claude/r4-app-strings`. After R4-B merges.
```
TASK 1. Recipient cannot be the traveler's own email (apps/deals/recipient.py set_recipient): after the
  status checks, refuse when email.strip().lower() == deal.traveler.email.strip().lower() with
  RecipientError(code="recipient_is_traveler"), returned as a field error on "email" (follow how the
  recipient view maps RecipientError). Also refuse at handover-code issuance if the saved recipient
  matches the traveler's current email (apps/handover/services.py ~336): do not send, raise the same code
  so the sender is asked to fix it. App: error_codes.dart + recipient_screen.dart field message
  "This is the traveler's email. Enter the person who will receive the parcel." EN/FR/AR.
  Tests: casing/spaces, ordinary recipient, change before send, refusal after pickup unchanged.
TASK 2. Remove the dead euro-account code (R4-B made the server stop sending payout_account_required):
  error_codes.dart payoutAccountRequired, negotiation_screen.dart cases (~191, ~873-882),
  checkout_section.dart mapping (~1031), and the strings offerPayoutAccountSenderTitle,
  offerPayoutAccountSender, offerPayoutAccountTitle, offerPayoutAccountTraveler,
  paymentPayoutAccountRequired (grep each first; delete only if unused elsewhere). flutter gen-l10n.
TASK 3. Route checkboxes (T2-04, T2-05): re-check on the merged trip form. If the only enabled route still
  exposes a tap or a checkbox action, give it a real disabled state (callback null and semantics
  disabled, explanation kept). If two presets mean the same pairs, keep the tapped label selected.
  Extend mobile/test/t2_route_choices_test.dart. Skip a part that #111 already fixed and say so.
```

---

## 5. Wave 3 packages (after tracking merges)

### R4-M · Back after opening a notification (W21)

- Worktree `r4-push-back`, branch `claude/r4-push-back`. Re-read `push_coordinator.dart` after tracking.
- Verified: `_openPendingIfReady` (`push_coordinator.dart:~711-735`) uses `router.go(location)`, replacing
  the stack; `_pendingNotificationId` survives a later push without an id.
```
- Keep pending location and notification id in one record; a new tap replaces both.
- Cold start (from getInitialMessage): go to Home ("/"), wait one frame for the shell, then
  router.push(location). Warm tap (onMessageOpenedApp): router.push(location), except when the current
  top route already equals location (no duplicate).
- Signed out: keep today's sign-in with `next`; after sign-in, the router's `next` is the only consumer
  (the coordinator does not navigate again); mark read only when the signed-in account is the one the
  session generation belonged to.
- Keep deep-link validation and the full query (leg, ask).
TESTS: k5_cold_start_test.dart, phase8fd_push_test.dart + new cases: cold and warm to a journey and a chat
thread, Back returns to Home / previous screen, repeated tap no duplicate, sign-in in between opens once,
missing id after an earlier id does not mark the wrong row, per-leg query kept.
```

### R4-N · Pickup time after an agreed change; stale ticket approval; trip cancellation clean-up (BIZ-01.5, BIZ-01.3, W29)

- Worktree `r4-schedule-rules`, branch `claude/r4-schedule-rules`. Re-read tracking's changes to
  `schedule_changes.py` first; if tracking already defines an effective pickup, reuse it.
- Verified: an accepted schedule change keeps `deal.agreed_pickup_at`; `no_show_window`
  (`apps/problems/services.py:109`) and the late-cancel cutoff (`apps/deals/cancellation.py:183`) read it.
  `review_flight_proof` (`apps/admin_panel/services.py:513`) takes only id and decision. Trip
  cancellation closes pending negotiations in a second transaction (`apps/trips/services.py:354`).
```
TASK 1. One effective pickup. In apps/trips/schedule_changes.py add effective_pickup_at(deal): if the deal
  has ACCEPTED JourneyScheduleChangeConsent rows, agreed_pickup_at + (latest accepted consent.pickup_after
  - earliest accepted consent.pickup_before); else agreed_pickup_at. Use it in no_show_window and in the
  cancellation cutoff/quote; expose it in the deal serializer where agreed_pickup_at drives a time the app
  shows for these rules. Frozen deal snapshot unchanged. Tests: earlier and later accepted change, declined
  change (original time), pickup already confirmed, both cutoff boundaries (24 h before old vs new).
TASK 2. Ticket review bound to what staff saw. Console and staff API review forms carry the leg's
  revision (updated_at or a version field the proof review page renders); review_flight_proof(...,
  expected_leg_revision) refuses (code "leg_changed_since_opened") when the leg changed; the delayed
  upload in apps/trips/views.py (~584-624) re-checks the leg revision before inserting. Tests: edit after
  the review page opened -> refused; unchanged -> approved; upload racing an edit.
TASK 3. Cancellation clean-up survives a crash: move the pending-match branch of trip cancellation
  (trips/services.py ~354-386) into a durable ScheduledJob (existing schedule_job) keyed per journey,
  idempotent. Tests: run twice, crash between commit and job, competing acceptance.
```
Ismail's answer to question 4 is "yes" for TASK 1.

---

## 6. Wave 4 package (before Stripe payouts are switched on)

### R4-O · Owed payout moves to the traveler's new Stripe account; bank events in Stripe's order (W11, FIN-01-10)

- Worktree `r4-payout-destination`, branch `claude/r4-payout-destination`. After R4-A. Money: strongest care.
- Verified: `confirm_instruction` and `amend_instruction` (`apps/finance/payout_domain.py:250, 287`)
  exist with no caller; `retire_account` (`payout_accounts.py:805`) leaves owed payouts on the inactive
  account and execution refuses `account_missing`.
```
TASK 1. Traveler confirms (member API, apps/finance/payout_mobile.py + urls):
- The payout read model adds `destination_change` when the payout's active instruction names an inactive
  Stripe account and the traveler's method has a different current version with a ready, active, same-mode
  account: {version_id, masked_destination (existing mask_account), expected_state_version}.
- POST /api/payouts/<id>/confirm-destination {version_id, expected_state_version} -> confirm_instruction.
  Tighten confirm_instruction: refuse paid/cancelled/processing/sent payouts; the version must be the
  method's current version, method ready, account active, owned by the traveler, same mode.
TASK 2. Finance approves (console payout detail, console_payout_account.py / console_urls.py):
- "Approve new destination" with a required reason, visible to review_payout_profiles + view_payout_sensitive,
  shown only when a confirmation exists -> amend_instruction(reason_code="account_retired_replacement", ...)
  then evaluate_payout_release(deal_id=...) to resume. Audit row: masked old and new destination and reason.
- Before amending, a prepared attempt with a live source allocation must be released atomically (find the
  append-only allocation release in payout_domain.py; cancel_prepared_locked alone does not release it);
  refuse while any attempt is committed, unknown or sent.
TASK 3. Retirement re-reads the affected payouts after taking the method and account locks; a payout to a
  replacement account counts against that account only (match on active_instruction_version's account).
TASK 4. Bank payout events (FIN-01-10): apps/finance/payout_reconciliation.py and payout_provider_events.py
  order observations by Stripe's own time/version (event created / payout arrival fields), not by our clock
  after the call; a paid payout never moves back to in transit; paid -> returned only with a verified
  return event.
App: payout detail shows "Your payout account changed. Send this payment to <masked>?" with Confirm
(new strings EN/FR/AR).
TESTS: end to end confirm + approve; amount, currency, rate and source allocations unchanged; stale state
version, wrong owner, unready or other-mode account, missing confirmation refused; prepared attempt
released once; retirement racing funding; event order: in-transit after paid ignored, duplicate paid,
return after paid in both arrival orders.
```
Dinar destinations are not included (Ismail was not asked; the old approved dinar profile stays usable).

---

## 7. After each wave

Update project memory "round4-audit-plan" with merged PRs, and tell Ismail in plain words what is fixed
on `main` (not yet on the server: deploys and app builds each need his OK).
