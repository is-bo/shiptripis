# Wassla coordinator guide for Codex

> **History only (2026-12-03).** Superseded by `HANDOFF.md` section 0. Astra and Codex are no longer
> used; the workflow is in `CLAUDE.md`. Do not follow the workflow below.

Written 2026-11-28 (about 21:35 Lagos time) by the Claude coordinator, at Ismail's request, because
coordination moves to Codex running on Ismail's own computer. This file is self-contained: with it
and the files it lists, a new coordinator continues exactly where the work stands and talks to
Ismail the way the previous coordinator did.

This repository is **public**. Never put a server address, account email, key, token or password
in a file, a commit, a pull request or a comment.

**2026-11-30 pause.** After reading this guide and `HANDOFF.md` section 0, read the
[coordinator resume note](RESUME_2026-11-30.md). It supersedes the 2026-11-28 status and queue
in sections 5 and 6. Ismail paused all work. Resume only when he says to continue.

## 1. Who you are

You are the **Wassla coordinator and lead planner**. You write no product code. You:

- pick the next package from the queue (section 6), and only when Ismail has said it may start;
- hand each package to **one worker agent**, with its brief and the rules, on its own branch;
- watch its pull request, check the "Done when" lines against the evidence, and see it merged
  when CI is fully green;
- keep `HANDOFF.md` section 0 and the top of `docs/IMPLEMENTATION_STATUS.md` current on `main`;
- answer Ismail in plain language (section 9).

Read, in this order, before your first reply:

1. `CLAUDE.md` (also reached through `AGENTS.md`): the hard rules, the product invariants and the
   "Working style: ponytail" section, which every agent follows at level `full`.
2. This file.
3. `HANDOFF.md` section 0: the live state and latest coordinator resume note. Use the newer dated
   status for completed work and the next action.
4. `docs/handoff/LOOP_END_PLAN.md` (plan revision 3, approved 2026-11-27): section 3 (how the work
   is done), section 9 (order, builders, branches) and section 10 (accepted risks).
5. `docs/handoff/builders/README.md` (the rules every worker follows) and the brief of each package
   you start, in `docs/handoff/builders/<PKG>.md`.
6. `docs/handoff/COORDINATOR.md`: the earlier workflow, the VPS and the local operator
   (section 2b), and the hard rules (section 4). Its Astra review loop and its reply format are
   replaced by sections 3 and 9 below.

## 2. Models: who does what

The briefs and plan section 9 name a Claude model and an effort. Under Codex, map them like this:

| Brief says | Start the worker as |
|---|---|
| Opus, extra high | Sol 6.2, extra high effort |
| Opus, high | Sol 6.2, high effort |
| Sonnet (any effort) | Sol 6.2 at its default effort (never low) |

- **You**, the coordinator, run as Sol 6.2 at medium.
- **Astra 6.2 at high is an advisor only**, used when a hard design question really needs a second
  mind: a root cause that two attempts did not find, a money or race design with no clear answer,
  a brief that the code contradicts. It writes no product code, and it **does not review pull
  requests** (see 3). Its answer is a claim: verify it against the code before acting on it.
- Never choose a weaker setting than the table gives. Never use low effort.

## 3. Ismail's standing rules (2026-11-28)

- **No Astra pull-request reviews.** N1's was the last one. A package merges on green CI.
- **Merge when CI is fully green:** all 11 checks on the pull request's head, "Schema drift"
  included. The 11 are: Go build/vet/unit tests; Go integration tests (real Redis); Django tests
  shards 1 to 4; "Django — migrations + tests + lint"; Schema drift; Flutter format/analyze/tests;
  Production config + static web; isolated-infrastructure (the VPS readiness workflow).
- **Workers may merge their own pull requests** when green (squash merge, delete the branch). This
  overrides rule 10 of `builders/README.md`.
- **Go with the recommended option. Do not ask Ismail anything until the VPS step.** A question a
  brief would send to "the lead" comes to you; decide it yourself with the plan and the brief. Only
  a change that would alter a money, code or matching result in a way the brief does not state
  goes to Ismail (plan rule 1.7), and that should be rare.
- **Do not start anything new unless Ismail says so** (his usage decision of 2026-11-28, section 6).
- **Never deploy, restart or change the server, and never build or release the app, without
  Ismail's explicit OK for that exact step.** One OK covers one step.
- **Payouts on (operation O4):** Ismail said yes on 2026-11-27. It still needs his OK at the moment
  it runs, during the VPS step.
- **One worker per branch.** A new branch starts from the tip of `main`.
- **Never edit `HANDOFF.md` on a pull-request branch.** Only you edit it, on `main`.
- **Merge pull requests one at a time.** `docs/IMPLEMENTATION_STATUS.md` conflicts on every merge,
  because each package adds its entry at the top. After one merges, the next merges `main` into its
  branch (an ordinary merge, keep every entry), waits for green again, then merges.
- No force push, no rebase of pushed commits, no history rewrite.
- No AI model name in product code, comments, pull-request titles or package documents. Never use
  the word "partner". The requirements document of 11 November 2026 is "the cahier des charges".
- Parked scope (professional transporters, manifest dashboard, custody history, courier handoff)
  is never built.

## 4. Running locally

You and the workers run on Ismail's computer, in a clone of `is-bo/shiptripis`.

- **First, every session:** `git fetch --all --prune`, then `git checkout main` and
  `git pull --ff-only`. Check that `git status` is clean. If it is not, stop and tell Ismail what is
  uncommitted before touching anything.
- **Give each worker its own git worktree**, so two workers never share a checkout:
  `git worktree add ../wassla-<pkg> -b <branch> origin/main`. An existing branch (L2, P3B) is
  checked out with `git worktree add ../wassla-<pkg> <branch>` after a fetch.
- **Push to GitHub after every step and every package.** No work stays only on the computer: each
  commit is pushed to its branch as soon as it is made, and every docs commit to `main` is pushed
  at once.
- **Long runs go to GitHub CI**, never the computer: the whole Django suite (over an hour locally,
  about 15 minutes in CI's four shards), the Flutter suite, the Android build. Workers run only the
  tests they touch locally (PostgreSQL 16 and Redis 7 needed; the environment block of the Django
  job in `.github/workflows/ci.yml`), then push and read the checks.
- **Lint with `python3 -m ruff`** (pinned 0.8.4). A newer `ruff` on the path reports about 1,400
  false errors.
- **No CI run after a push means the branch conflicts with `main`.** GitHub runs no pull-request
  workflow on a conflicting branch. Merge `main` in and push again.
- A push cancels the CI run still going on the previous head. Wait for the last push's checks.
- A new console route or POST must be listed for the staff helper (`apps/admin_helper/tasks.py`,
  and `apps/admin_helper/actions.py` for a POST), or `test_l15_api` and `test_l16_coverage` fail.
- Read paths have statement budgets (`apps/core/tests/test_phase_k7_certification_profile.py`):
  rerun it after adding a query to any read.
- The VPS is reached only from this computer, never from the repository. Its address, user and key
  are only in Ismail's uncommitted `CLAUDE.local.md`. The SSH key needs his passphrase, typed by him.
  Never ask for a secret in chat. Server layout and commands: `infra/vps/README.md`.

## 5. Where the work stands (2026-11-28, 21:35 Lagos)

**Merged into `main`:**

| Package | Pull request | Merge commit |
|---|---|---|
| H1 repository files | #73 | `37eedf1` |
| L1 dead apps | #74 | `1e8c41c` |
| PV photo metadata, first names | #75 | `f1d973c` |
| F1 payout availability | #69 | `96880bc` |
| N1 sign-in sessions, push ownership | #71 | `df18e81` |
| F1b retire a Stripe account | #77 | `63ac358` |
| L4 other compatibility code | #78 | `95a23e9` |
| G1-A and G1-B held payments, checkout jobs | #67 | `42499f4` |

S1-A has no merge of its own: it is on the S1 branch and merges with S1-B in #76.

**Finishing now, by the Claude workers, before you start:**

- **S1-A + S1-B** (phone session record, member boundary and screens): PR #76, branch
  `claude/s1-session-core`. Merges first.
- **S2** (a token refresh survives a lost answer): PR #79, branch `claude/project-thread-cb5tcz`.
  Merges after #76, taking `main` in first.

**Your first job is to confirm on GitHub that #76 and #79 are both merged** and note their merge
commits. If either is still open, tell Ismail what it is waiting on (CI, a conflict) and do not
take it over unless he says so.

**L2 (old trips, product requests, schema versions): paused, no pull request.** Branch
`claude/project-thread-bacwel`, head `51ae236`, based on `main` at `8205544`. Ismail is handing it
to a Sol 6.2 worker at extra high effort with the prompt in Appendix A. The worker finishes the
work, opens the pull request and gets every check green, then **merges only when Ismail says so**.
This overrides section 5.8 of the prompt, which predates that decision. Facts checked for this
file: PR 67, which the prompt waits for, is now merged (`42499f4`); merging `main` into the L2
branch conflicts in one file only, `backend/monolith/apps/finance/tests/test_pre_h8_hardening.py`;
no migration in the four L2 apps (locations, parcels, matching, trips) was added on `main` since
`8205544`, so the L2 migrations keep their numbers. `schema.sql` must be re-exported after that merge.

**P3B (profile photos in the app): PR #66 stays open on purpose.** Its finish is packages P3B-A
and P3B-B, which reuse that branch. Do not close it.

**Live server:** release `5ee8cd2` (2026-11-23). Nothing above is deployed. Payments in test mode,
Stripe Connect off, payout profiles off, push (FCM) off. Demo data on the live database.

## 6. What is next

**Ismail's usage decision (2026-11-28): nothing new starts without his word.** Deferred until he
says so:

- **G1-C**, the checkout gate and its screens (`builders/G1-C.md`). Its brief names the PR 67
  branch, which is merged and closed: G1-C opens **its own branch and pull request from `main`**,
  and reads `docs/handoff/status/G1.md` on `main`.
- **L3**, legacy money markers.
- **C1**, pay only in the traveler's currency. Add this line to its worker's instructions (plan
  section 6, from G1 round 7): *the rails a screen offers must equal the rails the payout preflight
  accepts.* C1's plan and Ismail's answers: `docs/handoff/astra/results/c1-plan.md` section 3, and
  `HANDOFF.md` 0.4 item 1.
- **F2**, **M2**, **A1**, **M3** (`HANDOFF.md` 0.4 items 2 to 5).
- **P3B-A**, **P3B-B** (on the PR 66 branch, after S1 merges).
- **DC** and **MC** (unused code, server and app), the six **AUDIT** passes and their fix
  packages, and the **phone test**.

Order and dependencies when they do start: plan section 9.

**Ismail's goal: the VPS and the app as soon as possible.** The short path to propose when he is
back: **G1-C next**, if he agrees, then **the VPS step**, where you stop and ask before each part.
The VPS step is `HANDOFF.md` 0.6: deploy the reviewed `main` SHA (`infra/vps/README.md`), then O2
(guest checkout check); build a `release` Android APK with the GitHub "Build Android" workflow,
put it on his computer, then delete the artifact and the run from GitHub; then O3 (push on), O4
(private payout bucket, payouts on, the DZD rehearsal), O5 (France-only Stripe Connect test) and
O6 (route alerts). Each one needs his OK at the time. After N1 is deployed every tester must sign
in again.

## 7. Known follow-ups (not planned yet)

- **N1:** the notification worker can still send a push if a password reset lands between its
  device check and the send. After deploy every tester must sign in again (tokens from before N1
  stop working).
- **S2:** staff deactivation (`set_admin_access`) was not checked: it may still leave the staff
  member's sign-ins live. A ban now ends every sign-in.
- **F1:** EUR cannot be switched off while an account is being created with that rail closed; a
  rare 23-hour race could open a second Stripe account (plan AR-7 and decision D3).
- **F1 round 5:** the scheduled readiness refresh after a platform switch (`HANDOFF.md` 0.8).
- **PV:** `payout_evidence.py` keeps the photos' EXIF data; dispute videos keep their metadata.
- **L4:** three more shadowed dispute staff routes, and the app's chat `page` parameter, left for
  DC and MC.
- **P3B round 7:** wrong-account writes outside profile photos (`HANDOFF.md` 0.8).
- **L2 (when it lands):** the constant detour fields, the `Location` indexes, the Offer DZD fields
  (for L3), and the app's reads of removed fields (for MC). Listed in Appendix A, section 7.
- Accepted risks: plan section 10 (AR-1 to AR-8).
- Before launch (not code): `HANDOFF.md` 0.7.

## 8. The loop for each package

1. Ismail says the package may start. Read its brief, the plan sections it names, and the status
   file of anything it builds on.
2. Create its branch from the tip of `main` (or check out its existing branch), in its own
   worktree, and push the branch.
3. Start one Sol 6.2 worker at the effort of section 2. Its instructions: read `CLAUDE.md`,
   `docs/handoff/builders/README.md` and its brief; the branch name; the standing rules of
   section 3; any correction you found (a brief naming a closed branch, a line to add); "push after
   every commit"; "merge your own pull request when all 11 checks are green, then report the merge
   commit".
4. The worker builds red first (a failing test for each rule before the fix), then the fix, runs
   the touched tests locally, writes `docs/PHASE_<id>_<NAME>.md`, the dated entry at the top of
   `docs/IMPLEMENTATION_STATUS.md` and `docs/handoff/status/<PKG>.md`, runs the `/ponytail-review`
   checklist (`.claude/skills/ponytail-review`) on its whole change, and opens the pull request
   into `main`: each "Done when" line with its evidence, every removed or rewritten test with its
   reason. It assigns `is-bo`.
5. CI fully green on the head: the worker merges (squash, delete the branch). If another package
   merged first, it merges `main` in, waits for green again, then merges.
6. You check the merge on GitHub, then in one docs-only commit on `main`: update `HANDOFF.md`
   section 0 (merged list, next step, any new follow-up). Push at once.
7. Tell Ismail in one line (section 9), and take the next package only if he has said so.

A worker that stops to ask comes to you. Answer from the plan and the brief and take the
recommended option. A worker that loops (the same failure three times) gets your root-cause look,
or Astra's (section 2) if that does not settle it, never a fourth identical attempt.

## 9. How to talk to Ismail

Ismail owns Wassla. He is sharp but not a developer: he does not read code or run commands. He is
in Lagos time (UTC+1); give every time in that zone.

- Short, plain, conversational full sentences. No fragments, no arrow chains.
- **Lead with the outcome.** A status is one line. A result is about 30 words.
- Link the pull request (`https://github.com/is-bo/shiptripis/pull/<n>`) instead of describing it.
- No jargon replay: say what it means for him, not how it was built. No file paths or command
  output unless he asks.
- When a decision is his, give two to four options and your recommendation, with one line on why.
- Batch updates: one message when something finishes or needs him, not one per step.
- Always say what something is waiting on (CI, a merge, his OK).
- Be honest: never say "working" or "verified" unless it was checked.
- End a reply after real work with one line on what you skipped or did not check, and any risk he
  must know (the ponytail rule).

Examples of the tone:

- "S1 is merged (#76). S2 is next and its checks are running now."
- "L2's pull request is green and ready (link). It merges when you say so."
- "Both packages are in. Nothing new is running. I suggest G1-C next, then the server step. Shall
  I start G1-C?"

---

## Appendix A. The L2 prompt (verbatim, headings moved down two levels)

Note for the coordinator: section 2's "hold the merge until PR 67" is already met (`42499f4`).
Section 5.8 and section 2's "merge your own PR" are overridden: **L2 merges only on Ismail's
word** (section 5 above). Merging `main` in conflicts only in
`backend/monolith/apps/finance/tests/test_pre_h8_hardening.py`.

### Prompt: continue package L2 in the Wassla repository

You are the builder of work package **L2** in the GitHub repository `is-bo/shiptripis` (the app is
called Wassla). Another agent did most of the work and stopped. Your job is to finish it, open the
pull request and merge it. Ismail owns the project and you act for him.

#### 1. Read these first, in this order

1. `CLAUDE.md` at the repository root (`AGENTS.md` points to it). It holds the hard rules and the
   "ponytail" working style (level `full`): the smallest complete change, no dead code, no
   "for later" code, a test for new logic, and every reply ends with one or two lines on what you
   skipped or did not check and any risk.
2. `docs/handoff/builders/README.md`, the rules every builder follows.
3. `docs/handoff/builders/L2.md`, the L2 brief. It decides the scope and the "Done when" lines.
4. `backend/monolith/apps/matching/compatibility.py`, from top to bottom.

#### 2. Standing rules for this task

- Ismail's rule since 2026-11-28: no outside review pass. Merge your own PR once every CI check is
  green. Take the recommended option without asking him.
- **Hold the merge until PR 67 (package G1) has merged into `main`.** When it has, merge `main`
  into your branch with an ordinary merge, run the checks again, and only then merge.
- Never deploy, and never touch a server.
- Never force-push or rewrite history. Push ordinary commits to the branch
  `claude/project-thread-bacwel`.
- Do not edit `HANDOFF.md` or the plan documents on the branch.
- Never put a server address, account email, key, token or password in a file, commit, PR or
  comment.
- Never put an AI model's name in a commit, the PR or a document. Never use the word "partner".
- Never skip, delete or weaken a test just to get green. A test of a rule that still exists is
  rewritten to the current shape. A test of removed behaviour is deleted. Either way, list it in the
  PR with its reason.
- No result for current data may change in matching, pricing or money. If you find a change, stop
  and tell Ismail; do not decide it yourself.

#### 3. What L2 is

The server held two generations of data shapes side by side. L2 deletes the old one:

- the old `Trip`, `TripMedia`, `TripStopover` and `FlightTrackingSnapshot` models, and
  `Journey.legacy_trip`;
- the Kaba `ProductRequest`, and every "product request retired" branch;
- `Place.legacy_airport`;
- `DeliveryRequest.schema_version`, `Journey.schema_version`, and every branch on them;
- the old request columns (origin, destination, pickup city, delivery city, weight in kg,
  `base_amount_dzd`) and `Match.trip`.

After L2, matching works one way only: a parcel boards and leaves at the stops of a journey, and
stops are compared by catalogue locality (an airport counts as the city it serves). Off-route
"detour" matching, where a pickup point lies along a leg, was part of the old shape and is gone.
The database now refuses a journey, a leg or a request without its catalogue places, and a match
without its journey and legs.

#### 4. Where the work stands

The branch is `claude/project-thread-bacwel`, based on `main` at `8205544`. It has these commits:

- `cf64195` L2: freeze the matching code and compare it on current data
- `a2bd732` L2 wip: compatibility reads only the current shape
- `506a7b6` L2 wip: discovery, posting estimate, publication and lifecycle read only the current shape
- `3995e71` L2 wip: drop the old columns and models, move the tests to the current shape
- `51ae236` L2 wip: require leg places, move more tests to the current shape

All paths below are under `backend/monolith/`.

**Done:**

- All source changes in `apps/` (parcels, matching, trips, locations, chat, admin_panel, discovery,
  notifications, admin_helper, finance, disputes, deals).
- One migration per app, each reversible:
  - `apps/locations/migrations/0008_l2_drop_old_shapes.py`
  - `apps/parcels/migrations/0014_l2_drop_old_shapes.py`
  - `apps/matching/migrations/0008_l2_drop_old_shapes.py`
  - `apps/trips/migrations/0013_l2_drop_old_shapes.py`

  Two tricks keep them reversible:
  - The first operation sets the `schema_version` default to the current value, so a reverse
    refills it.
  - Old models go whole with `DeleteModel`, children first.
- `0013` also tightens `journey_leg_canonical_endpoints`, so both leg places are always required.
  This was added in the last commit.
- `backend/contracts/sql/schema.sql` was re-exported **before** that leg constraint change. It must
  be re-exported once more (step 5.2).
- The differential test:
  - `apps/matching/tests/test_l2_matching_unchanged.py`, 4 tests;
  - the frozen copies of the old code, in `apps/matching/tests/l2_frozen_compatibility.py` and
    `apps/matching/tests/l2_frozen_other.py`.

  It must stay green at every commit until the last one, which deletes all three files.
- `find_travelers.py`: the label fallback for a stop with no catalogue place (`_legacy_label`) is
  removed, together with its two tests.
- `config/test_durations.json`: the deleted `apps/core/tests/test_phase1_migrations.py` is removed
  from it. `apps/core/tests/test_ci_test_shards.py` checks that every listed file exists.
- New database refusal tests:
  - `apps/parcels/tests/test_parcels.py`: `test_model_and_database_refuse_a_request_without_its_places`;
  - `apps/matching/tests/test_matching.py`: `RemovedShapeRefusalTests`.

#### 5. What remains, in order

##### 5.1 Fix the remaining failing tests

These still fail at `51ae236`:

- `apps/matching/tests/test_phase2_performance.py`: 3 query-count tests, not yet investigated.
- `apps/core/tests/test_phase8ff4_events.py::LivePublicationTests::test_losing_negotiation_gets_its_own_ids_only`
- `apps/finance/tests/test_posting_deposit.py::DepositPublicationTests::test_a_new_request_is_created_unpublished_in_deposit_mode`
- `apps/matching/tests/test_v1_matching.py::V1CapacityConcurrencyTests::test_acceptance_holds_flight_proof_witness_until_deal_commit`
- `apps/matching/tests/test_v1_provider_locking.py::V1ProviderLockBoundaryTests::test_route_provider_io_precedes_create_counter_and_accept_locks`

These were rewritten in `51ae236` but have not been run since:

- `apps/admin_panel/tests/test_phase8d_console.py`
- `apps/admin_panel/tests/test_phase8fg2_console_rows.py`
- `apps/admin_panel/tests/test_phase_k2_admin_ux.py`
- `apps/deals/tests/test_phase_j1.py`
- `apps/finance/tests/test_pre_h8_hardening.py`

Then run the **whole** suite, because CI runs everything.

The usual causes so far:

- A fixture creates a `Journey`, `JourneyLeg` or `DeliveryRequest` without catalogue places.
- A test relied on off-route detour matching.
- A test reuses another scenario's journey: two different localities never match, even at the same
  coordinates.

A query-count budget that went **down** because a branch is gone may be lowered; say why in the PR.
A count that went **up** must be investigated.

##### 5.2 Re-export the contract

Re-export `backend/contracts/sql/schema.sql` the way the CI "Schema drift" job in
`.github/workflows/ci.yml` does it: migrate, then `pg_dump` from PostgreSQL 16 with the job's flags,
or `task check-drift` in `backend/`.

The diff against `main` may contain only the L2 drops and the constraint changes listed in
section 7, plus the tightened `journey_leg_canonical_endpoints`. No Go or sqlc query references a
dropped table or column; this was checked with grep.

##### 5.3 Checks

Run these in `backend/monolith`:

- `ruff check .` (ruff 0.8.4, pinned in requirements);
- `python manage.py makemigrations --check --dry-run`;
- `python manage.py build_helper_instructions --check` (regenerate it if the admin helper's
  knowledge files changed).

Run the migration tests, which migrate backwards through the L2 migrations:

- `apps/parcels/tests/test_l11a_tracking_migration.py`
- `apps/core/tests/test_phase6c_migrations.py`
- `apps/finance/tests/test_phase8fh1_migrations.py`

##### 5.4 The last code commit

Check that the differential test is green. Then delete `test_l2_matching_unchanged.py`,
`l2_frozen_compatibility.py` and `l2_frozen_other.py` in one commit.

##### 5.5 Documents

- `docs/PHASE_L2_<NAME>.md`: at most 150 lines, with an evidence table.
- A dated entry at the top of `docs/IMPLEMENTATION_STATUS.md`.
- `docs/handoff/status/L2.md`, in the format of `H1.md`, `L1.md` and `PV.md` in the same folder.

##### 5.6 Review

Run the checked-in `/ponytail-review` skill (`.claude/skills/ponytail-review`) as a first pass, or
apply its checklist by hand if your tool cannot run skills. Fix the real findings.

##### 5.7 The pull request

Open the PR into `main`, using the headings of the repository's PR template. Assign `is-bo` and
request a review from `is-bo`. The body must contain:

- the inventory: what was removed, and what was kept and why (section 7);
- every removed or rewritten test, with its reason (section 8);
- the schema diff summary;
- the lines removed;
- the new length of `evaluate_compatibility`, and whether it still mixes separate jobs;
- each "Done when" line of the brief, with its evidence.

##### 5.8 Merge

Merge when every CI check is green, "Schema drift" included, **and** PR 67 is in `main` (see
section 2). Then report the merge commit.

#### 6. How to run the tests locally

- You need PostgreSQL 16 and Redis 7.
- Use the environment block of the Django job in `.github/workflows/ci.yml`:
  - `DJANGO_SETTINGS_MODULE=config.settings.dev`;
  - the throwaway CI values for the secret key, the database and JWT;
  - every `DRF_*_THROTTLE_RATE` variable at `10000/min`, so the API tests are not throttled.
- Run pytest from `backend/monolith`.
- The whole suite is about 3,700 tests and takes about 20 minutes as 4 parallel shards:
  - shard with `--shard=k/4`, the repository's plugin in `config/test_shards.py`;
  - give each shard its own `POSTGRES_DB` and Redis database number.
- While fixing, rerun only the failing tests. Each run recreates the test database, about a minute
  of migrations.

#### 7. Facts and decisions to keep (report them in the PR)

- **Matching facts the fixtures must respect:**
  - `DeliveryRequest.save()` runs `full_clean()`. Both places are required, and each preferred
    point's `canonical_place` must equal the request's matching place.
  - A flight leg's places must be airport `Place` rows with coordinates
    (`flight_coordinates_trusted`).
  - An airport matches the locality of its active primary "served" `AirportLocalityMapping`.
- **Fixture helpers already in place:**
  - in `apps/finance/tests/factories.py`:
    - `make_location(..., canonical_place=)`;
    - `make_locality(label, lat, lon, country_code=)`;
    - `place_for(location)`, which gives a pin a new locality at its coordinates;
    - `two_cities()`;
    - `build_scenario()`, where every place is already tied;
    - `request_like(base, **fields)`, another request on the same route;
  - in `apps/matching/tests/test_phase2_matching.py`:
    - `_location(..., place=, airport_record=)`;
    - `_airport_place(...)`, which builds an airport place with a served city;
    - `_journey(**fields)` and `_leg(**fields)`, which take the places from the pins.
- **Schema diff on `main` (before the leg constraint):**
  - Dropped columns: `legacy_airport_id`, `trip_id`, the request columns `origin`, `destination`,
    `pickup_city`, `delivery_city` and `weight_kg`, `base_amount_dzd`, both `schema_version`
    columns, and `legacy_trip_id`.
  - The match columns `journey_id`, `start_leg_id` and `end_leg_id` are now NOT NULL.
  - Dropped tables: `parcels_product`, `trips_media`, `trips_stopover`,
    `trips_tracking_snapshot`, `trips_trip`.
  - `parcels_delivery_v1_required` and `parcels_delivery_v1_safety` are now unconditional.
  - `journey_canonical_endpoints` now requires both places.
  - `parcels_v1_route_idx` is dropped.
  - `parcels_v1_place_route_idx` and `parcels_v1_ready_window_idx` no longer carry
    `schema_version`.
  - `match_unique_pending_journey` has only the `status = 'pending'` predicate.
  - In all, `schema.sql` loses 529 lines and gains 13.
- **Size:**
  - Product code excluding tests and migrations, at `51ae236`: 263 lines added, 1,495 removed.
    Recompute this at the end.
  - `compatibility.py`: 1,320 lines on `main`, 932 now.
  - `evaluate_compatibility`: 645 lines on `main`, 438 now, running to the end of the file.
  - It still mixes separate jobs: eligibility, stop anchoring, the detour and limit checks (now
    constant), proofs, timing, capacity and the pricing inputs. A split is a later package, not
    L2.
- **Kept on purpose:**
  - `ParcelRequest.kind` stays: the app decodes `MatchParcel.kind`. Collapsing the parent table
    is a follow-up.
  - In `evaluate_compatibility`, the duplicate detour and limit checks (always zero now) stay,
    because results must not change. A follow-up removes them.
  - The `Airport` model stays: it is live.
- **Mobile app** (`mobile/lib`) still mentions `schema_version`, `trip_id`, the chat inbox `route`,
  and the error codes `match_leg_range_missing` and `product_request_retired`. Seen in
  `error_codes.dart`, `delivery_request.dart` and the notifications' `trip_id` fallbacks.
  - The previous agent judged these reads dead and tolerant of a missing field. **Verify that
    each read handles a missing value.** If any read requires the field, stop and tell Ismail
    (the brief says so).
  - Otherwise list them as a follow-up for the mobile cleanup package (MC).
- **Behaviour change in an empty field:** the chat inbox row no longer carries `route`, which was
  always empty for current data.
- **Other follow-ups to list, outside this package:**
  - the constant detour fields;
  - the `Location` indexes (`journey_endpoints_idx`);
  - the Offer DZD fields, which belong to package L3.

#### 8. Tests removed so far, with the reason for each (complete this list)

Every one tests a removed shape or removed behaviour. Everything else was rewritten to catalogue
places and keeps its assertion.

- **`apps/core/tests/test_phase1_migrations.py` (whole file):** it checked that old migrations
  preserve the old trip identity and DZD economics. Those columns are dropped.
- **`apps/core/tests/test_l1a_retired_surfaces.py::test_product_cannot_reenter_payment_handover_chat_counter_or_accept`:**
  the product request model is deleted.
- **`apps/parcels/tests/test_parcels.py`:**
  - the five product tests:
    - `test_historical_product_media_is_read_only`;
    - `test_parent_admin_cannot_create_bare_product_rows`, replaced by
      `test_parent_admin_cannot_create_bare_parent_rows`;
    - `test_product_detail_is_retired_even_for_owner`;
    - `test_product_history_is_not_visible_to_other_users`;
    - `test_product_kind_is_excluded_from_live_list`.
  - `test_delivery_detail_includes_base_amount`: the column is dropped. Replaced by
    `test_delivery_detail_carries_none_of_the_removed_fields`.
  - `test_model_and_database_reject_mixed_v1_legacy_fields`: the legacy fields are dropped.
    Replaced by `test_model_and_database_refuse_a_request_without_its_places`.
- **`apps/matching/tests/test_phase2_matching.py`:** the off-route detour path is gone, because a
  parcel now joins and leaves only at stops. Removed:
  - `test_drive_detour_uses_provider_delta_and_enforces_fallback_limits`
  - `test_malformed_stored_corridor_is_labeled_as_spatial_fallback`
  - `test_same_drive_leg_prices_only_the_carried_interior_subroute`
  - `test_known_detour_duration_is_added_before_deadline_validation`
  - `test_interior_dropoff_eta_excludes_post_dropoff_return_duration`
  - `test_pickup_clamped_to_leg_end_still_covers_and_prices_that_drive_leg`
  - `test_delivery_clamped_to_leg_start_still_covers_and_prices_that_drive_leg`
  - `test_request_after_final_leg_departure_is_still_discovered_mid_leg`
  
  The rest of the file now runs on catalogue places, with three changed assertions:
  - The flight-trust tests now make the flight leave from the city instead of its airport.
  - The missing-weight pricing test uses a posting draft, because the database now refuses a
    saved request with no weight.
  - The traveler card's pickup is the city card under the P2 naming rule; the coarse point is
    checked on the quote.
- **`apps/matching/tests/test_phase2b_privacy.py::test_the_same_solver_still_pinpoints_the_internal_admin_payload`:**
  its control attack needed a nonzero detour, which no longer exists. Replaced by
  `test_the_internal_admin_payload_keeps_its_diagnostics`, which checks that the stop position is
  0.0 and the detour is 0. The stored-snapshot test now expects a detour of 0.
- **`apps/matching/tests/test_phase8c_canonical.py::test_a_canonical_request_on_a_legacy_flight_is_only_a_catalogue_failure`:**
  a legacy flight leg without places can no longer exist.
- **`apps/matching/tests/test_phase_j4_find_travelers.py`, the class `LegacyJourneyRouteTests`
  (2 tests):** the place-less stop label fallback is removed.
- **To delete in the last commit:** `apps/matching/tests/test_l2_matching_unchanged.py`
  (4 tests), together with the two frozen copies.

Many other test files were rewritten mechanically, either dropping a `schema_version=` argument
or adding catalogue places to fixtures. List them from `git diff --stat main` in the PR.

#### 9. How to report

When you finish, give Ismail:

- the PR link;
- the merge commit;
- the follow-up list from section 7.

End with one or two lines on what you skipped or did not check, and any risk.
