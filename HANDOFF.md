# Wassla handoff

Written on 2026-11-15 by the planning session of the L-series, at Ismail's request, so that a
session on another account can continue exactly where the work stands. Everything such a session
needs is in this repository. Nothing here depends on an earlier conversation.

**Read `CLAUDE.md` first** (the rules), then this file, then the board
(`docs/WASSLA_L_SERIES_PROGRESS.md`).

## 0. Current status (2026-11-30, Lagos time) — read this before section 1

**Paused by Ismail on 2026-11-30.** Do not retry Stripe, change the VPS, build the app or start a
package until he says to continue. The [coordinator resume note](docs/handoff/RESUME_2026-11-30.md)
records the exact release, what was verified, what approvals carry forward and where to resume.
Stripe Connect TEST is waiting for Ismail to acknowledge the platform responsibilities in Stripe.

**Since 2026-11-28 coordination runs in Codex on Ismail's computer. A new coordinator reads
`docs/handoff/CODEX_COORDINATOR.md` first**: the role, the model mapping, Ismail's standing rules,
running locally, the packages already merged at takeover, and what is deferred. The latest updates
are in 0.0 and 0.3. P3B #66 stays open on purpose.

**A coordinator on a new account reads `docs/handoff/COORDINATOR.md` first**: the workflow (the
coordinator only coordinates, one builder per package at the plan's model and effort, Astra reviews
every package, Ismail runs Astra), the escalation and anti-loop triage rules, the merge rule and
Ismail's reply format. Sections 1 to 11 below date from 2026-11-15 and still hold for rules and
background; this section overrides them where they differ. Server access details are never in this
public repository: they live in Ismail's uncommitted `CLAUDE.local.md` on his PC.

### 0.0 Plan revision 3 is approved (2026-11-27)
- Ismail approved `docs/handoff/LOOP_END_PLAN.md` revision 3 (`aee12fd`) on 2026-11-27, with
  decisions D1 to D5 as recommended (plan section 2).
- **The package queue is plan section 9**, with one builder brief each in `docs/handoff/builders/`.
  It replaces the order in 0.4.
- **Reviews (D1, plan 3.4):** only a Blocker stops a merge. One Astra pass for F1, F1b, G1, N1, S1
  and S2; a Blocker is fixed and re-checked once, the fix only.
- **Ismail's standing rule, 2026-11-28 (overrides the Astra pass above):** no more Astra reviews.
  Merge each package when every CI check is green, take the recommended option without asking, and
  do not wait for his input until the VPS step (deploy, restart and server changes still need his OK).
- **Launch order approved by Ismail on 2026-11-29:** G1-C (guest checkout gate and screens), then C1
  (payment currencies), then F2 (payout screens), followed by end-to-end payment and payout testing.
  Submit the tested release to Google and Apple. Profile photos, route improvements and cleanup can
  proceed separately while the stores review it. Each server or app step still needs its own OK.
- **Next release step:** Test the signed Android APK on a phone and rehearse payment and payout
  with Ismail's approval for each remaining operation. New frontend work follows the Wassla design
  language and tokens in `DESIGN.md` and `mobile/lib/design/`.
- **Reasoning support:** Ismail authorized an Astra subagent for difficult design or diagnosis
  questions. The assigned builder still writes the code and the coordinator reviews the pull request.

### 0.1 Where everything stopped (2026-11-27)
Ismail ran out of usage on his account and **stopped all four builders at about 11:20 UTC**. Each
builder was told to push its work in progress to its PR branch and write a status file
**`docs/handoff/status/<PKG>.md` on that PR branch** (P3B, F1, G1, N1): what is done, what is half
done, the next step, and the findings still open. **Read that file first** when resuming a package,
then `git log` on the branch, then the latest Astra result. If a status file is missing, the builder
stopped before writing it: work from the last commit, the phase doc and the latest Astra result.

**Final heads at the stop (11:24 UTC). These override the table below where they differ.**

| Package | Branch | Final head | State | Exact next step |
|---|---|---|---|---|
| P3B #66 | `claude/p3b-profile-photos-app` | `778da3a` | Round 8 **WIP**, CI has not run on it | Read `docs/handoff/status/P3B.md` on the branch and finish round 8. The round-8 Astra prompt draft was **lost** (it was never committed): rewrite it as `docs/handoff/astra/p3b-review-round8.md` from the round-7 prompt, stating the three triage rules. |
| F1 #69 | `claude/f1-payout-availability` | `9ff1fca` | Astra round 5 on `bd74c3a`: **reject** (2026-11-27 14:46 UTC). Round 6 **in progress** (F1 builder thread) | Round 6 fixes, at the root: the blocker (a creation sent after the onboarding worker's database session died; the committed creation intent becomes the gate for EUR preference writes, the setup lock only a throughput aid), bounded lock waits with a retryable busy answer, eligibility rechecked after waiting and at the link handoff, one projection per rail per GET. Then CI green, then `docs/handoff/astra/f1-review-round6.md` to Ismail. |
| G1 #67 | `claude/g1-guest-checkout-csrf` | `6933306` | Round 7 **WIP** | Read `docs/handoff/status/G1.md`, finish, get CI green. The round-7 Astra prompt draft is committed on `main` at `docs/handoff/astra/drafts/g1-review-r7.md` (fill `NEWHEAD`, `NEWSHORT`, `CHECKS7`, then move it into `docs/handoff/astra/g1-review.md`). The PR body draft was lost: rewrite the PR description from the phase doc's seventh-pass section. |
| N1 #71 | `claude/n1-notification-first-open` | `d8e53f6` | Round 5 code **done**; Astra prompt not written yet | Get CI green, then write the round-5 section of `docs/handoff/astra/n1-review.md` (head SHA, triage rules) and give it to Ismail. |

All four were **rejected in the latest Astra round**, and their next fix round had started:

| Package | PR | Branch | Builder (model, effort) | Last Astra verdict | Round in progress at the stop | Resume |
|---|---|---|---|---|---|---|
| P3B profile photos in the app | #66 | `claude/p3b-profile-photos-app` | Claude Sonnet, high | Round 7 on `a286b34`: **reject** (result on the PR comment; commit to `docs/handoff/astra/results/p3b-astra-round7-result.md` if absent) | Round 8 (last pushed head before it: `a286b34`) | Finish round 8 on the in-scope findings only. The round-7 wrong-account writes outside photos (KYC, cheque, account deletion, sign-out, public profile and discovery) are **out of scope**: follow-up package, section 0.8. Escalation: one more reject moves P3B to Opus extra high. |
| F1 payout setup availability, server | #69 | `claude/f1-payout-availability` | Claude Opus, extra high (already the strongest; no escalation applies) | Round 5 on `bd74c3a`: **reject**, 1 blocker and 3 should-fixes (`docs/handoff/astra/results/f1-astra-round5-result.md` on the PR branch, commit `9ff1fca`; also the PR comment) | Round 6 | Finish round 6 (all four findings in scope; the blocker is the third round of the superseded-dispatch family, so the design changes, not the case). Then the round-6 prompt with the three triage rules. The `jobs.py` item is out of scope (section 0.8). |
| G1 guest checkout without CSRF dependency | #67 | `claude/g1-guest-checkout-csrf` | Claude Opus, extra high | Round 6 on `4e4c0ea`: **reject** (`docs/handoff/astra/results/g1-astra-round6-result.md` on `main`) | Round 7 (last pushed head before it: `4e4c0ea`) | Finish round 7. The round-6 items about rows or URLs written by older code are **N/A** (no live data); fix the rest at the root. Then a round-7 prompt in `docs/handoff/astra/g1-review.md`. |
| N1 notification prompt on first open | #71 | `claude/n1-notification-first-open` | **Claude Opus, extra high** (moved from Sonnet by the escalation rule) | Round 4 on `227d8aa`: **reject** (`docs/handoff/astra/results/n1-astra-round4-result.md` on the PR branch) | Round 5: first commit `0cd1330` pushed (sign-in issued under the account lock, sign-out proved by either token) | Finish round 5, which also covers the FCM queued job (revalidate owner, sign-in and token before each send) and WebSocket expiry. Then the round-5 section of `docs/handoff/astra/n1-review.md`. Testers must sign in again after deploy. |

The old `wip/g1-…`, `wip/f1-…` and `wip/n1-…` branches from 2026-11-26 are superseded by the PR
branches; delete each after its package merges.

### 0.2 How to resume a package
1. Start one fresh cloud builder for it, at the model and effort in the table above (never another).
2. Tell it: read `CLAUDE.md`, `docs/handoff/COORDINATOR.md`, this section, `docs/handoff/status/<PKG>.md`
   on its branch, the phase doc and the latest Astra result; check out the PR branch; finish the round.
3. It runs the targeted tests locally and pushes; CI runs the whole suites.
4. It writes or updates the Astra prompt (head SHA set, the three triage rules of COORDINATOR.md
   section 3 stated), and pushes.
5. Give Ismail the prompt; he runs Astra at high and pastes the result back; the builder commits it.
6. Approve and all checks green: gate comment, squash-merge, board and this section updated.

### 0.3 Merged already
P1 #60, P2 #62, P4 #61, P3A #64, P3C #65, M1 #68, N2 #70 (`ec24abc`). Earlier: the whole L-series,
EGS #53, STORE fixes #54.
Ponytail working rules #72 (`d44345a`, 2026-11-27): documents and skill files only, no code. Every agent now works under the "Working style: ponytail" section of `CLAUDE.md`.
H1 #73 (`37eedf1`, 2026-11-27): stale root files and tool folders removed, root docs corrected, 0 broken doc links. Seven old branches await Ismail's manual deletion.
L1 #74 (`1e8c41c`, 2026-11-27): the old payments, wallet and handover-code tables are dropped (one migration per app; the three apps stay as empty shells so the drop runs on existing databases), their admin pages and `core/historical_admin.py` removed, chat gated on the Deal only. L4's `historical_admin.py` item is done. Follow-ups: the chat inbox `route` is always empty for V1 requests; `REASON_V1_PAYMENT_UNAVAILABLE` has no reader (DC).
PV #75 (`f1d973c`, 2026-11-28): photos stored without metadata, first names for other members. Follow-ups: dispute videos are stored as sent and keep their metadata; payout evidence could be re-encoded later.

S1-A and S1-B [#76](https://github.com/is-bo/shiptripis/pull/76)
(`1869e927cdd646b0dc1d1896899c01f7f3711329`, 2026-11-28 Lagos): phone session record, member boundary and screens.
S2 [#79](https://github.com/is-bo/shiptripis/pull/79)
(`59c3f55e7105722ec9b989e9f9fbbc026a68a937`, 2026-11-29 Lagos): token refresh survives a lost answer.

L2 [#80](https://github.com/is-bo/shiptripis/pull/80)
(`42b53262cb54fb46a42a170b4b87147e5caa9fdf`, 2026-11-29 Lagos): removed old trips, product requests
and schema versions. All 11 checks passed on the updated branch, including Schema drift.
The [L2 phase record](docs/PHASE_L2_CATALOGUE_PLACES.md#remaining-cleanup) lists the follow-ups.

G1-C [#81](https://github.com/is-bo/shiptripis/pull/81)
(`e6403ff5936eec2b7059d77fd3737bc998e184a4`, 2026-11-29 Lagos): checkout taps and payment screens
share one server decision, and older phone reads cannot restore a refused payment action.
All 11 checks passed, including Schema drift. See the
[phase record and 360 px screenshots](docs/PHASE_G1C_CHECKOUT_GATE.md).

C1 [#82](https://github.com/is-bo/shiptripis/pull/82)
(`2d6261b38b94c2120705f7127033a69a7a049766`, 2026-11-29 Lagos): traveler currency consent
governs checkout, deposit credit, capture and settlement. All 11 checks passed, including Schema
drift. See the [C1 phase record](docs/PHASE_C1_TRAVELER_CURRENCY.md) and
[F2 API contract](docs/PHASE8F_H6A_MOBILE_PAYOUT_CONTRACT.md#order-payment-and-c1).

F2 [#83](https://github.com/is-bo/shiptripis/pull/83)
(`055cd9106b2c030050a91023ff186bb13b0d8581`, 2026-11-29 Lagos): payout history, method setup,
and checkout follow the server's choices and status. All 11 checks passed, including Schema drift.
See the [phase record and 360 px screenshots](docs/PHASE_F2_PAYOUT_SCREENS.md).

O4 B2 payout evidence [#84](https://github.com/is-bo/shiptripis/pull/84)
(`46778960c95f338a024a2280903e44ad53eb40e7`): encrypted uploads now work with Backblaze B2.
All 11 checks passed, including Schema drift. See the [phase record](docs/PHASE_O4_B2_PAYOUT_EVIDENCE.md).

### 0.4 Next packages, in order (each planned in `docs/WASSLA_PHONE_TEST_2_PLAN.md`, each reviewed by Astra)
Replaced by plan section 9 (see 0.0); kept for the package descriptions.
1. **C1, pay only in the traveler's currency** (server). Starts **after G1 and F1 merge** (shared
   code in `payout_snapshots.py`). Builder: Claude Opus, extra high. The plan is
   `docs/handoff/astra/results/c1-plan.md`; Ismail's answers are recorded in its section 3 and in
   project memory: accept Astra's answers 1, 2, 3, 5 and 6; **Q4 changed**: when dinar payment is
   switched off, the traveler does not see the dinar option at all; **Q7 dropped**: no users, no
   old-deal check. The plan is complete; no rerun.
2. **F2, payout pages on the phone**, consuming F1 and C1.
3. **M2**, route/date failures on the phone (after P3B).
4. **A1**, route alert offer after an empty search and after posting (after P3B).
5. **M3**, other departure cities, browse only (after A1 and M2).

**O4 payout setup:** Ismail created the dedicated Backblaze B2 bucket
`wassla-payout-evidence-e8880c` for crossed-cheque evidence. The VPS has payout encryption keys.
On 2026-11-29 the VPS verified the bucket was private and a synthetic S3 upload, read and cleanup
worked. Backblaze closed the connection on the app's conditional upload (`If-None-Match: *`), and
the tested key also carried bucket settings permissions. No key was installed.

[PR #84](https://github.com/is-bo/shiptripis/pull/84) merged as `46778960c95f338a024a2280903e44ad53eb40e7`
after all 11 checks passed, including Schema drift. The fix uses a signed upload with an object key
derived from the exact encrypted bytes. On the deployed release, the application storage writer
uploaded an encrypted synthetic image and read and authenticated it. Anonymous reads were denied
and no test object versions were left. The one-off probe stored no credentials on the VPS. Payout
profiles were then enabled in TEST with Ismail's existing dedicated bucket key. The activation
probe verified private encrypted upload and read, denied anonymous access, and removed its fixture.
The existing key can manage bucket settings and should be rotated to an object-only key before
handling real evidence. The full crossed-cheque setup rehearsal on a phone is still pending.
Stripe Connect and payout execution require separate approval.

**O5 Stripe Connect TEST:** Ismail approved France-only onboarding on 2026-11-30. The deployed
gateway verified the Stripe test platform identity. Stripe rejected a synthetic French Express
account until the platform acknowledges its responsibilities for losses and collecting onboarding
information in the Stripe Connect platform profile. No test account, webhook or server switch
changed. Once that acknowledgement is complete, repeat the hosted-link check, configure the TEST
connected-accounts webhook, then enable France only. Payout execution remains off.

### 0.5 Live server
Release `2100c87b54e086de2a99c3e73a36b3dd072cdca6` (O4 upload fix) is live. Public health and
readiness passed. The deployment took a verified encrypted backup and applied zero migrations.
An isolated database clone confirmed schema compatibility with the previous release `055cd91`.
That previous release applied the 16 pending migrations after rehearsal. Its encrypted
pre-migration recovery snapshot and source image are retained for recovery into a separate database.
Payments remain in TEST mode (Chargily and Stripe on). DZD payout setup is enabled. Stripe Connect,
DZD payout execution, automatic payouts and FCM push remain off. Testers must sign in again.
C1 requires a compatible traveler payout preference before new deal funding.

The signed ARM64 Android APK was built in GitHub Actions from `3702109`, signature-checked in CI,
and checksum-verified after download to Ismail's PC. The O4 upload fix is server-side.
The GitHub artifact and its build runs were deleted after delivery. Physical-device testing is pending.

### 0.6 After every package is merged (each step needs Ismail's OK)
1. Deploy the reviewed `main` SHA to the VPS (`infra/vps/README.md`), then O2 (guest checkout check).
2. Build a `release` Android APK with the GitHub "Build Android" workflow, give it to Ismail on his
   PC, then delete the artifact and the run from GitHub (his rule). Run the device checks listed in
   the P3B and N1 phase docs (`AppDelegate.swift` was never compiled; nothing ran on a device).
3. Operations O3 (FCM push on), O4 (private payout bucket, payout profiles on, DZD rehearsal),
   O5 (France-only Stripe Connect test), O6 (route alerts), monitor and systemd timers.

### 0.7 Before launch (not code packages)
Remove the demo data on the live database, rotate the three Backblaze keys, real Stripe and
Connect, Google Play and Apple accounts and the Data safety form, publish the Google consent
screen, an uptime monitor, and the older findings (parcel photo GPS metadata, full name on journey
detail, own-card labels).

### 0.8 Follow-up packages (out-of-scope findings, not yet planned)
- **Request times at their places (S/T-series, 2026-12-02):** trip legs now show and take times in
  each stop's own time zone, but a parcel's pickup window and deadline, and the discovery cards, still
  use the phone's clock. Moving them to the pickup and delivery places' zones is a small phone package
  using `core/time/place_clock.dart` (`docs/PHASE_ST_SERIES_POSTING_AND_TRIPS.md`).
- **Stripe Connect (P-series, 2026-12-02):** no code needed. Ismail completes the Connect platform
  profile in the Stripe test dashboard; then, with his OK for each step, the Connect webhook, the
  France-only switch, a restart and one synthetic French traveler onboarding. The cross-currency
  deposit cases the O-series left blocked are fixed in the P-series
  (`docs/PHASE_P_SERIES_PAYMENTS.md`).
- **Stripe onboarding (Ismail, 2026-11-29):** Prefer one **Connect Stripe** action and let Stripe
  collect the account country during hosted onboarding. Revisit after F2. Any server design should
  check Stripe's reported country against the rollout allowlist and verify payout readiness before
  sending funds.
- **Wrong-account writes outside profile photos** (from P3B round 7): KYC upload, cheque, account
  deletion, sign-out, public profile and discovery can act for the previous account during an
  account switch. Plan it as one package after P3B merges, reusing P3B's `MemberScope`.
- **Scheduled readiness refresh after a platform switch** (from F1 round 5,
  `docs/handoff/astra/results/f1-astra-round5-result.md`): the job that refreshes readiness for an
  unpaid obligation loads the Stripe account by its id (`apps/finance/jobs.py`), so after a same-mode
  platform switch it can send the old platform's account id to the new credential. The member
  refresh and dashboard calls already refuse it (F1 `destination_account`). Small server package.

### 0.9 Astra history
Every round's result is in `docs/handoff/astra/results/` (on the PR branch until merge) and as a
comment on the pull request. Rounds so far: P3B 7, G1 6, F1 5, N1 4, all rejected; N2 approved; the
C1 plan complete.

## 1. Start here

```
git fetch origin
git checkout main
```

All current work is on `main`. Since 2026-11-16 `main` is the L-series branch; the September `main` is kept as `main-old` (section 4). Never deploy without Ismail's approval.

A first message that works for a fresh session:

> Read CLAUDE.md, HANDOFF.md and the board in docs/WASSLA_L_SERIES_PROGRESS.md on the branch
> main. Tell me where the work stands and what you would do
> next, then wait for my go.

## 2. What Wassla is

A marketplace where a sender's parcel travels with a traveler who is already making the trip.
A sender posts a request and proposes to a compatible traveler; the deal is funded; the traveler
collects the parcel with a pickup code, reports progress, and delivers by entering the recipient's
code; the payout is released 48 hours later unless a dispute freezes it.

Since 2026-11-13 the product is **fast delivery**: urgent parcels, mostly on flights and drives made
the same day. Ismail's words: "we just wanna try and target same day urgent delivery". It is a
target and a positioning, not a rule the app enforces.

Stack: Flutter app in `mobile/` (English, French, Arabic); Django monolith in `backend/monolith/`
(REST API, staff console, staff API under `/api/admin/`); Go services in `backend/services/` (chat,
notifications, ID upload); PostgreSQL 16, Redis 7, S3-compatible storage; the production host stack in
`infra/vps/`; the public site in `web/`. `ARCHITECTURE.md` describes the system.

## 3. Where the work stands (2026-11-15)

The **L-series** (Home discovery, routes for everyone, traveler pricing, progress reports, the staff
verification inbox, problems and schedule changes, tracking numbers, proposal deadlines and trip-fit
alerts, reviews, staff two-step sign-in, finance exports, the admin AI helper and its skill) is
built, merged into the integration branch and accepted by its final package:

- Every package from L1A to L18B, and L10 (final acceptance), is **merged**. Pull requests #22 to
  #49. The board has one row and one handoff block per package.
- L10 changed no product code. Its verdict and every number are in
  `docs/WASSLA_L_SERIES_RELEASE_REPORT.md`. Tests on the final build: Django 3,270 passed, Flutter
  1,533 passed, Go race tests clean on 14 packages.
- **On 2026-11-16 the integration branch became `main`** (at Ismail's request). Nothing is deployed. The release report has not yet been
  formally handed to Ismail for his end review; that is the next step (section 5).
- **L19** (the two findings of L10) is merged too: PR #51, `bfecca1`, 2026-11-16.

The last commit of the integration branch when this was written: `4478ad9` (board after L10).

## 4. Branches

| Branch | What it is |
| --- | --- |
| `main` | **The working branch. All work lands here** through pull requests. Since 2026-11-16 it holds the whole L-series (built on the former integration branch `feature/discovery-professional-delivery`, itself started from the baseline `dd7f820`) plus the old `main`. |
| `main-old` (`03aac94`) | The `main` before 2026-11-16: last real change in September 2026 (the K-series release record) plus Ismail's README revision. Kept for history; do not build on it. |

On 2026-11-16, at Ismail's request, every other branch was deleted: the former integration branch,
`feature/wassla-v3-baseline`, the three `codex/*` branches and the `claude/project-thread-*` package
branches. Each was checked first: either fully contained in `main` or the head of a merged pull
request. Their commits stay reachable from `main` or from the merged pull requests.

Pull requests are squash-merged. After a squash merge, a warning that the old branch has "unpushed
commits" is harmless; nothing needs a force-push.

Brand history: ShipTrip, then Waçla, then **Wassla**. Some `shiptrip` and `wacla` names remain on
purpose: the Go module path, the database role, `docs/SHIPTRIP_V1_SPEC.md`, systemd unit names, a
fixture name, and provider checkout descriptions that are part of idempotency fingerprints. Do not
rename them as "cleanup" without checking what depends on each.

## 5. What is next, in Ismail's order

Ismail decides when each starts. Do not start any of them on your own.

### 5.1 L19, findings of final acceptance (merged 2026-11-16, PR #51)

Plan section "L19" and decision 5.1g. **Done:** both findings are fixed and closed in release report
section 14; detail in `docs/PHASE_L19_ACCEPTANCE_FINDINGS.md`. What it was:

1. The admin helper's notes still describe a staff path to open a dispute that L18A removed
   (`backend/monolith/apps/admin_helper/skill/knowledge/architecture-and-diagrams.md`, and the same
   line in the generated `INSTRUCTIONS.txt`). Drop the sentence, search the skill for other mentions,
   regenerate with `python manage.py build_helper_instructions`, rerun the one proof conversation.
2. With `PAYOUT_PROFILES_ENABLED` off (the shipped example configuration), `ensure_payout_for_deal`
   in `apps/finance/services.py` creates the payout with no mode, so it defaults to `legacy_unknown`
   while its funding is in test mode, and the finance dashboard splits one deal's traveler balance
   across two modes. The payout takes the mode of its funding attempt (the `funding_attempt(order)`
   lookup that `create_snapshot` uses). Production cannot reach this branch.

Done when L10's 22 acceptance tests and the whole suites are green on its pull request and the
release report's section 14 marks both findings closed. **After L19, hand Ismail the release report**
(plan L10 item 9): the report, the switches still off, and the open decisions of section 8 below.

### 5.2 A scan for unnecessary complexity and repeated logic

Ismail wants the code scanned for unnecessary complexity and repeated logic. Suggested way to run it,
so that nothing changes behaviour by accident:

1. **Read-only first.** Produce a findings document (for example `docs/WASSLA_CLEANUP_AUDIT.md`):
   each finding with its place, why it is unnecessary or repeated, what would replace it, the risk,
   and whether it touches matching, money, codes or staff authority.
2. Ismail approves the list. Only then is anything changed.
3. Group the approved findings into small packages, one pull request each, with the model and
   effort decided by the rule of plan 1.2. Each is behaviour-preserving: the whole suites and L10's
   acceptance tests (`backend/monolith/apps/core/tests/test_l10_*.py`) pass unchanged.
4. No money result, code rule or matching result may change. If a simplification would change one,
   it stops and becomes a question for Ismail.

Rules that already have one home. A second copy of any of these is a finding; the home itself is
not:

| Rule | Its one home |
| --- | --- |
| Ticket proof for flight and sea legs | `apps/trips/proofs.py` |
| Switches and settings | `apps/core/marketplace_policy.py` |
| Listed price arithmetic | `apps/matching/listed_price.py` |
| Writes to `Deal.status` | `apps/deals` only |
| Tracking number | `apps/parcels/tracking.py` |
| Public rating averages and counts | `apps/ratings/public.py` (`countable`) |
| Staff work list and its severity | `apps/admin_panel/worklist.py` |
| "Waiting" in the verification inbox and its three decisions | `apps/admin_panel/verification_inbox.py` |
| Console actions the AI helper also runs | `apps/admin_panel/staff_actions.py`, registry in `apps/admin_helper/actions.py` |
| Problem reports | `apps/problems` |
| Schedule changes | `apps/trips/schedule_changes.py` |
| Ending every session of an account | `apps/accounts/sessions.py` (`end_all_sessions`) |
| "Confirmed email needed to write" | `apps/accounts/permissions.py` (`EmailVerifiedToWrite`) |
| Staff second-step gate | `apps/admin_panel/two_step.py` |

Known candidates, found during the L-series and deliberately left (verify each before acting):

- **Legacy tables and branches** (`docs/WASSLA_L1_CLEANUP_INVENTORY.md`, section 2): the models,
  migrations and tables of `apps.payments`, `apps.wallet`, `apps.verification`, `apps.trips.Trip`
  and `ProductRequest`; the `schema_version` 1 and 2 branches in matching, trips, parcels and
  finance; `apps/matching/services.py::_legacy_chat_eligibility`. No real row needs them. They stayed
  because the L-series forbade any migration that drops or narrows (plan 1.5 rule 5). **Removing
  them needs Ismail to lift that rule for a dedicated cleanup package**, on the strongest model,
  because the branches sit inside matching, finance and pricing reads.
- **The payout path without payout profiles** (`PAYOUT_PROFILES_ENABLED` off). Live mode requires
  profiles, so this branch serves development and tests only. Whether to keep two payout paths is a
  question for Ismail after L19.
- **Statuses nothing sets**: deal `offer_accepted` and `payment_failed`, journey
  `pending_verification`. Left on purpose (plan 5.1f): the V1 specification names them and they sit
  in status lists, a database constraint and the app.
- **About 80 code comments cite sections of an earlier `CLAUDE.md`** (`CLAUDE.md §4`, `§9`, `G1`
  and so on). The guardrails G1 to G6b are restated in today's `CLAUDE.md`; the numbered sections no
  longer exist. The earlier file is in git history (`git log --follow CLAUDE.md`, before 2026-08-30).
- L9A known limit: after an accepted later pickup time, the no-show window still uses the original
  time (`agreed_pickup_at` keeps its funded value).
- The console refund form, asked twice for the same payment and reason, answers with the refund that
  exists whatever the amount (`finance.services.request_refund`); the AI helper refuses that case.
- `tools/geography` tests are not run in CI.

### 5.3 Repository cleanup

Done in H1 (PR #73, 2026-11-27): removed `TASKS.md`, `ShipTrip_Progress_Report.pdf` and
`tools/make_progress_pdf.py`, the root `package.json` and `package-lock.json`, `.cursor/`,
`.codegraph/`, the code-graph and editor-agent files in `backend/services/`, `docs/superpowers/` and
two finished Astra prompts. Kept, because a live file names them: `backend/services/HANDOVER.md`
(named by `internal/kyc/handler.go`, `pkg/config/config.go` and the admin-helper knowledge sources;
follow-up for DC), `web/.impeccable/design.json`, `docs/k6-notes/`, `docs/k7-notes/`,
`backend/loadtest/`, `tools/preview/`. Evidence: `docs/PHASE_H1_REPO_FILES.md`. Still open here:
`web/README.md` says 'EU ↔ Algeria launch scope'.

- `docs/`: about 120 files. The dated phase reports (`PHASE_*`, `K_SERIES_*`, `V1_*`, `V2_*`,
  `k6-notes/`, `k7-notes/`, `superpowers/`) are history; `docs/IMPLEMENTATION_STATUS.md` is close to
  9,000 lines. An archive folder or a trimmed status file would make the live documents easier to
  find. The live ones are listed in section 9.
- `ARCHITECTURE.md` was corrected in L1A but predates most of the L-series.
- Removed in the handoff commit because they contradicted today's rules: the old `HANDOFF.md`
  (April 2026) and `.claude/MEMORY.md` with `.claude/memory/` (a two-agent split, DZD commission
  rules and a storage design that no longer exist). Git history has them.

### 5.4 Other changes

Ismail said there are other changes he wants. He has not described them yet. Ask him.

## 6. How the work is run

`CLAUDE.md` has the rules. The full procedure is plan section 1 (`docs/WASSLA_DISCOVERY_PRO_PLAN.md`):
1.0 the runbook, 1.2 models and effort, 1.4 the checks, 1.5 the rules of every package, 1.6 the gate
review, 1.7 when to stop and ask, 1.8 the board, 1.9 the brief for a package.

The L-series was run by three roles: an orchestrator that kept the board, started one worker per
package with the plan's model and effort, ran the gate review and merged; one worker per package;
and an advisor that settled questions about the specification and plan and recorded each answer in
the plan. One session can play all three, or the person can start one session per package. What must
not change:

- One package at a time, in the board's order, each in its own pull request into the integration
  branch.
- The model and effort the plan names for the package. Before starting a package, say which model
  and effort it needs so the person can switch to it. Ismail corrected this once and asked to be
  reminded at every step.
- The gate review is recorded on the pull request before the merge, and the merge waits for every
  check: `Go — build, vet, unit tests`, `Go — integration tests (real Redis)`, the four
  `Django — tests (shard N)` jobs, `Django — migrations + tests + lint`,
  `Production config + static web`, `Flutter — format, analyze, tests` and `Schema drift`.
- After a merge, the board is updated in a small docs-only commit on `main`. Pull
  before editing it.
- Ismail did not want to be asked small questions during the build. A question about what the
  specification or plan means, or a choice between two ways to build the same rule, is settled by
  reading them and recording the choice as a judgment call in the package's handoff block. Only
  what would change a product decision, a money rule or the approved scope waits for him.
- Judgment calls are listed, not hidden: each package's handoff block and the release report
  (section 12) collect them for Ismail's end review.

Gate screenshots were saved outside the repository (section 9). From now on, attach them to the
pull request, which the plan allows (1.6), unless Ismail names another place.

## 7. Decisions Ismail has made

Locked. Do not reopen them; the plan's section 5 has the dates and the detail.

**Scope**
- Fast delivery, mostly same-day flights and drives. No enforced same-day rule.
- Parked, with their full text kept in `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md` for a
  later subdomain: professional transporters (profile, business document, ticket exemption), the
  manifest dashboard, custody history, courier handoff. Packages L6B, L7A, L7B, L8A, L8B and the
  professional half of L6A. Never start them, leave no hooks.
- Sea legs stay built and switched off. Turning them on is Ismail's call: the legal and customs
  position was not researched and the crossings were not checked on the operators' sites.
- Launch countries: Algeria, France, Spain, Germany.
- Not built, because he declined them: a legal package (terms page with recorded acceptance, final
  prohibited-items list). He also declined shipping the AI helper switched off: it ships on.

**Product**
- Every traveler may build a multi-stop route. Travelers pass the ID check, and upload a ticket for
  each flight and sea leg. Nobody is exempt.
- No capacity cap set by staff.
- Pricing: a price per kg and a minimum per parcel, per route; the offer is pre-filled and still
  negotiable; Wassla's minimum applies; the fee is on top.
- Discovery profiles are opt-in. "I can carry this" stays. Depart and arrive reminders per leg.
- A declined schedule change followed by a cancellation counts as caused by the traveler.
- A proposal waits 6 hours, or until the pickup time if that is sooner, with a reminder 1 hour
  before.
- Senders verify by email only. Travelers by ID.
- Push: Firebase only, for the closed app.
- From the cahier des charges, he chose to build: the tracking number, alerts to travelers whose
  trip fits a new request, the reminder before a proposal expires, "the other person did not come",
  public reviews with report and hide, finance exports and staff two-step sign-in.

**Staff side**
- One verification inbox (ID and Tickets), switches, suspend and pause, everything audited.
- AI helper: per-admin keys; the read key ends 8 hours after creation, the change key after 30
  minutes; no ID documents, bank details, delivery codes or chat contents ever reach it; money, ban,
  role and settings actions are prepared by the helper and confirmed by the admin in the console.
  The skill is for the Super Admin only for now and must answer any question about the app,
  including how it is built, with diagrams.

**Process**
- Never deploy without his approval; work reaches `main` only through pull requests that follow the gate. Model and effort exactly as planned.
- The app has no real users: no legacy or backward-compatibility work.
- Quality bar: impeccable UX; clean code, dead and messy code removed; location, finance and
  admin-control logic airtight.

Four ways the app differs from the cahier des charges that Ismail has **not** decided, and that no
plan covers. Do not build any of them unless he asks: payment in full before matching (the app takes
a small refundable posting deposit, full payment after a traveler agrees); a fixed price grid (the
app has a minimum, a suggestion and negotiation); travelers alerted and the first to accept assigned
(the app lets the sender choose and propose); weekly payouts (the app pays per delivery after 48
hours).

## 8. Open items for Ismail

**Before real users** (release report section 10)
1. The support address is now set in the code and the examples: **contact@wassla.eu** (From,
   Reply-To and support). It still needs a real monitored mailbox with MX records, because Sender.net
   only sends.
2. `web/support.html` shows contact@wassla.eu. `web/robots.txt` and `web/sitemap.xml` name
   `https://wassla.eu` (2026-11-23).
3. A terms page with recorded acceptance and the final prohibited-items list.
4. If a CDN or another proxy is ever put in front of the web server, set the trusted proxies and the
   per-address limits for it first.
5. The payout keyring must be provisioned before the first production start.
6. Package EGS (email, guest browsing, Google and Apple sign-in) is built and off. Ismail's own steps,
   in order, are in `docs/WASSLA_SETUP_FOR_ISMAIL.md`: Sender.net account, domain, DNS and token; the
   mailbox; Google Cloud clients; Apple Developer, including the Sign in with Apple key that account
   deletion uses. The app id is `eu.wassla.app`, and account deletion, chat reports and blocking are
   built (STORE).

**Open decisions** (release report section 11, plan 5.1f and 5.1g)
1. Should staff be able to open a dispute? Today only the sender or the traveler can.
2. Payout setup needs a confirmed email (added in L18A as a safety measure). Keep it?
3. The AI helper's urgency thresholds: tickets after 2 hours; ID checks and payouts after 24;
   payout methods and payout identity after 48; reported reviews after 72.
4. Turning sea legs on.
5. The planner's choices he has not individually confirmed (plan 5.1c): random tracking number;
   trip-fit caps of 30 travelers per request and 5 alerts per traveler per day; reviews show the
   role, not the name; authenticator app only for two-step; no email, phone, address or bank detail
   in exports. Also the schedule-change threshold `route_change.material_shift_minutes`, 360.
6. When to start the scan and the cleanup, and what the other changes are (section 5). L19 is done.
7. For the cleanup: whether to lift the "no migration drops or narrows" rule so the legacy tables
   and branches can go (section 5.2).

**For his end review**: the judgment calls of every package, release report section 12.

## 9. Where everything lives

| What | Where |
| --- | --- |
| Rules for agents | `CLAUDE.md` (and `AGENTS.md`, which points to it) |
| V1 specification | `docs/SHIPTRIP_V1_SPEC.md` |
| Addendum that overrides it for the L-series topics | `docs/WASSLA_DISCOVERY_PRO_SPEC.md` |
| Plan: runbook, rules, packages, decisions | `docs/WASSLA_DISCOVERY_PRO_PLAN.md` |
| Board, handoff notes, questions, change log | `docs/WASSLA_L_SERIES_PROGRESS.md` |
| Release report of the L-series | `docs/WASSLA_L_SERIES_RELEASE_REPORT.md` |
| What each package built | `docs/PHASE_L*.md`, one per package |
| Parked plan | `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md` |
| What the first cleanup removed and kept | `docs/WASSLA_L1_CLEANUP_INVENTORY.md` |
| Progress log | `docs/IMPLEMENTATION_STATUS.md` (newest entry at the top) |
| AI helper skill and its notes | `backend/monolith/apps/admin_helper/skill/` |
| Staff operations, deployment, rollback, providers, push | `docs/ADMIN_OPERATIONS.md`, `docs/DEPLOYMENT_RUNBOOK.md`, `docs/ROLLBACK_RUNBOOK.md`, `docs/PROVIDER_ACTIVATION_RUNBOOK.md`, `docs/PUSH_NOTIFICATIONS_RUNBOOK.md` |
| Production host and its settings | `infra/vps/`, `infra/vps/ENVIRONMENT.md`, `infra/vps/stack.env.example` |
| CI | `.github/workflows/ci.yml` |
| Design and product notes | `DESIGN.md`, `PRODUCT.md`, `ARCHITECTURE.md` |

**Not in the repository.** These were kept in the previous account's project folder, which another
account cannot reach. Ismail has them and can pass them on:

- The gate screenshots of every package and the gallery L10 built from them (324 images, about
  57 MB, `l-series-screens/gallery.html`). The file names are listed in each package's phase doc.
- The comparison of the app with the cahier des charges (a PDF in English and one in French).

## 10. Working notes that save time

**Checks** (plan 1.4 has the full list)
- Backend: `ruff check .`, `python manage.py makemigrations --check --dry-run`, the whole pytest
  suite on PostgreSQL. Use `python -m ruff` with the pinned version (0.8.4 in `requirements.txt`); a
  newer global ruff reports about a thousand false errors.
- The Django suite needs PostgreSQL 16 and Redis 7 and the environment of `ci.yml`, including every
  `DRF_*_THROTTLE_RATE=10000/min` variable; without them about 30 tests fail with 429. Serially it
  takes about 30 minutes; CI splits it into four shards by file
  (`backend/monolith/config/test_shards.py`, durations in `config/test_durations.json`). A second run
  in parallel needs its own `POSTGRES_DB`.
- After a migration: `task check-drift` in `backend/`, and commit the regenerated `schema.sql` and
  sqlc output. If drift appears with no schema change, check the `pg_dump` client version first: CI
  runs `pg_dump` inside the PostgreSQL 16 service container for that reason.
- Go: `gofmt -l .`, `go build ./...`, `go vet ./...`, `go test -race -count=1 ./...` in
  `backend/services`.
- Mobile: `flutter gen-l10n`, `dart format --output=none --set-exit-if-changed lib test`,
  `flutter analyze --fatal-infos`, `flutter test` (about 3 minutes). CI uses Flutter 3.47.1,
  Go 1.26, Python 3.12.

**CI**
- If every check fails within seconds and shows no logs, the fault is the runner or the GitHub
  account, not the code. It happened on 2026-11-14 and twice on 2026-11-15, and Ismail fixed it each
  time. Tell him once, then re-run the failed jobs when he says. Never push an empty commit to
  retry.
- One test has failed once in a full local run and passed alone and in CI:
  `test_phase8fh5_control_plane::test_user_dispute_is_separate_and_postgres_plan_uses_existing_indexes`.

**Tests that fail when something new is not registered**
- A new `/api/admin` route must be added to the frozen inventory `STAFF_API_ROUTES` in
  `apps/admin_panel/tests/test_l14_two_step.py`.
- A new console POST route must be in the AI helper's action table or its "never" list
  (`apps/admin_helper/actions.py`), or `test_l16_coverage.py` fails.
- A new person-page tab in the console must be added to the expectations in
  `apps/admin_panel/tests/test_phase_j64_person_profile.py`.
- A new Redis channel is added in three places together (plan 1.5 rule 8); a Go test compares the
  lists.
- A change to the helper's notes needs `python manage.py build_helper_instructions`; a test fails
  when `INSTRUCTIONS.txt` is stale. A package that changes behaviour the notes describe updates the
  matching file in `skill/knowledge/`.

**Test helpers**
- Staff: sign in with `apps/admin_panel/tests/two_step_helpers.staff_login(client, user)`. Never
  `force_authenticate` on a staff route and never turn the gate off. The staff API is session-only;
  bearer tokens open no staff route.
- Any test that posts a parcel or writes payout setup over HTTP creates the user with
  `is_email_verified=True`.
- The acceptance world: `backend/monolith/apps/core/tests/l10_world.py`.

**PostgreSQL and Django traps met during the build**
- `select_for_update()` with `select_related(...)` locks the joined rows too. Use
  `select_for_update(of=("self",))` when only the main row should be locked.
- A `CHECK (x >= 1)` passes when `x` is NULL; a both-or-neither constraint needs an explicit
  not-null test.
- DRF wraps error values in lists, so `None` in a `ValidationError` payload renders as the string
  "None". Leave the key out instead.
- Lock order in the AI helper: the admin user row, then the active settings revision, then key rows,
  then prepared-action rows.
- "Ask for a new upload" in the verification inbox is stored as status `rejected` with
  `outcome: resubmission_requested`, because the Go service owns the ID status values. Never add an
  ID status in Django.
- A whole-route update of a journey that omits the price fields clears the price; the app always
  resends them.

**Flutter test traps**
- The test font is Ahem, every glyph one em wide, so overflow with long strings can be an artefact;
  wrap with `Flexible` anyway.
- To reach the end of a lazy list in a test, scroll in steps of 80% of the viewport; jumping to the
  maximum extent never converges. Call `ensureVisible` before tapping a row that
  `scrollUntilVisible` found.
- Screenshots come from a throwaway widget test that loads the real fonts and writes PNG files. Do
  not commit it. Console screenshots come from a live-server test driven by Playwright.

**Geography**
- Every French commune and Spanish municipality has coordinates (PR #27). Refresh only coordinates
  with `tools/geography/normalize_sources.py --download --supplement-coordinates ...`; a full rebuild
  pulls newer upstream data and is not needed.

## 11. What the other account needs

- Write access to the GitHub repository `is-bo/shiptripis`, given by Ismail.
- CI runs on the repository's own GitHub Actions; nothing to set up.
- The provider keys, the production host and the Firebase project are Ismail's. No task in section
  5 needs them: everything runs in test mode with the mock payment rail.
