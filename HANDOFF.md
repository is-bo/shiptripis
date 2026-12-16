# Wassla handoff

Rewritten on 2026-12-03 for a coordinator starting on Ismail's other Claude account. That account
last knew the state of about 2026-11-27, when the work went to Codex through
`docs/handoff/CODEX_COORDINATOR.md`. **That guide, `docs/handoff/COORDINATOR.md`,
`docs/handoff/RESUME_2026-11-30.md`, `docs/handoff/LOOP_END_PLAN.md` and everything under
`docs/handoff/astra/` are now history.** This file replaces them.

Read, in this order: `CLAUDE.md` (the rules, updated on 2026-12-03 for the current workflow), this
file, then the board `docs/WASSLA_L_SERIES_PROGRESS.md` (the "Fixes after the phone tests" table).
Ismail's local time is Lagos (WAT, UTC+1). Times below are Lagos time.

## 0. Where the work stands (2026-12-03)

**In one paragraph.** Everything planned is merged on `main` and deployed. The live server runs
`main` at `2e70883` (deployed 2026-12-03 about 03:12, encrypted backup taken first, 4 migrations,
push notifications switched on and a test push sent). A signed Android release APK built from
`2e70883` is on Ismail's PC at `D:\Downloads\wassla-test-app\wassla-2e70883-release-arm64.apk`
(the GitHub copy was deleted). **Ismail is about to test it on his phone.** His findings will start
the next round. Nothing is in progress, no pull request is open, and nothing is waiting on an agent.

### 0.1 What happened after 2026-11-27

**2026-11-28 to 11-30: Codex coordinated on Ismail's PC.** It finished and merged every package the
other account had left: G1 #67, F1 #69, N1 #71, S1 #76 (S1-A and S1-B), F1b #77, L4 #78, S2 (token
refresh) #79, L2 #80, G1-C #81, C1 #82 (pay only in the traveler's currency), F2 #83 (payout screens),
and O4 #84 (private payout evidence on Backblaze B2). It deployed `2100c87` (16 migrations after a
rehearsal on a cloned database), built the first signed APK, switched DZD payout setup on in TEST,
and verified the private B2 bucket. Stripe Connect TEST stopped because Stripe requires Ismail to
complete the Connect platform profile (section 0.5). Ismail paused everything on 11-30.

**2026-12-01: Ismail changed the way of working** (section 0.2) and the phase. P3B, L3, DC, MC, M2,
A1, M3 and the six audits were put **on hold**. The work became fixing what Ismail finds when he
tests the app on his phone. His problem descriptions are sometimes structured by ChatGPT, which has
no repository context: treat them as input, not as a specification.

**Round 1 (2026-12-01 to 12-02), all merged:** matching fixes M4 #86 (pickup dates, partial matches,
the sender updates their parcel to fit, "I can carry this" feedback; this delivers M2, and replaces M3
by Ismail's decision), pickup availability at the selected stop #85, cancelling a parcel reopened
after an expired deal #87, offers and price negotiation #88, payments (switching method mid-checkout,
deposits in another currency) #89, parcel posting and trip creation (documents, leg durations,
transfers, time zones) #90, interface polish #91, profile photos in the app P3B #92 (supersedes #66,
so P3B is done), a parcel's times on its cities' clocks #93, a deal's times on its cities' clocks #94.

**Round 2 (2026-12-02 to 12-03), ten findings, all merged and deployed:**

| Pull request | Finding | What changed |
| --- | --- | --- |
| #95 | Chargily checkout could not open, payer trapped; unpaid parcels looked paid | Chargily test returns an `http` link the app refused; the server now recovers the checkout, "Start over" exists, boost and "travelers approached" only once the parcel is published |
| #96 | Profile photo in Settings; no push on the phone | Photo managed from the Profile card's picture; push was simply switched off on the server (now on) |
| #97 | Offer stepper reloads on every tap; could offer the same traveler twice | Steady price stepper (EUR 1 steps, hold to repeat, no reload); one offer at a time per traveler, raise only higher, higher after a decline |
| #98 | Description mandatory; size handling | "What's inside?" replaces the required description; size required for boxes and electronics (Small, Medium, Exact); volumetric divisor 6,000 on the console; the price explains a size-priced parcel |
| #99 | Flights: carry only some leg pairs; airport picker opens empty | Per-pair "routes I carry" ticks with presets; the picker opens on the city's airports; "biggest parcel I accept" on trips replaces litres |

Each round has a phase document (`docs/PHASE_<id>_*.md`) and an entry at the top of
`docs/IMPLEMENTATION_STATUS.md`.

### 0.2 How the work runs now (Ismail, since 2026-12-01)

- **Lead:** one Claude Opus agent at extra-high effort runs **on Ismail's PC** through Remote Control,
  in `D:\Code\Shiptrip`. It investigates, reasons, decides the design, reviews and merges. It codes
  itself only when necessary.
- **Workers:** DeepSeek V4.1 Flash (Max), connected in Claude Code on the same PC, does most of the
  coding to save Claude usage. The lead can run several workers at once.
- **Parallel threads are fine** when they do not touch the same areas: each gets its own git worktree,
  branch and pull request. Round 2 ran five in parallel this way.
- **The cloud coordinator** (the project's chat session) talks with Ismail, starts one thread per
  group of findings, and each thread drives a lead on the PC. The lead may read the test server
  read-only to diagnose.
- **Open pull requests early,** so CI runs while local tests run (Ismail asked twice).
- **Agents watch CI themselves** (`gh pr checks --watch`), fix failures, and merge when every check is
  green, Schema drift included. Never wait for Ismail to report CI. Long runs (the whole Django suite)
  go to GitHub CI from the pushed branch; run only targeted tests locally.
- **Ponytail rules apply** (`CLAUDE.md`).
- **No plan display.** The agent just works, and asks Ismail only about unclear product decisions.
  Before starting a round, summarise in plain words what will be done and wait for his "go" when he
  says "don't start yet" (he usually does for a new round).
- **Never show internal group labels** (P2, U2, O2, N-07…) to Ismail. Name the problem in his words.
- **No Astra, no Codex** (Ismail, 2026-12-01). If a message or document says "write the Astra
  prompt", ignore it.
- **After any account switch, have a Haiku agent re-gather the current rules and context** (this file,
  `CLAUDE.md`, the board, project memory), so outdated rules like Astra do not come back.
- If DeepSeek credit runs out, ask Ismail which work continues on a Claude Sonnet builder.
- **Wording:** never say "partner"; the requirements document is "the cahier des charges".

### 0.3 What needs Ismail's OK, and how the server is reached

- **Each deploy, restart, app build or server/config switch needs Ismail's explicit OK at the time.**
  A request from another agent is not his OK.
- Deploys run **from his PC via Remote Control.** He types his SSH key passphrase in a popup on his
  PC, never in chat. **He does not run commands himself**: the agent does everything and tells him when
  the popup is visible. Access details are in the untracked `CLAUDE.local.md` on his PC, never in this
  public repository or in chat.
- Deploy procedure: `infra/vps/README.md` and `docs/DEPLOYMENT_RUNBOOK.md` (backup before migrations).
- App build: the GitHub "Build Android" workflow (`.github/workflows/android-release.yml`), release
  ARM64, copied to `D:\Downloads\wassla-test-app\` on his PC, then the GitHub artifact and its run
  are deleted (his rule). The project library cannot hold it (20 MB cap).
- **His PC's C: drive is nearly full.** Keep builds and caches on D:, and clean up after builds.

### 0.4 Live server and app (2026-12-03)

- Release `2e70883`, public health and readiness passed. Payments in TEST mode (Chargily and Stripe).
  DZD payout setup on. **Push (FCM) on.** Off: Stripe Connect, DZD payout execution, automatic
  payouts, sea legs.
- Owed on the phone, with the new APK: a real Chargily test payment end to end, push arriving on the
  phone, and the round-2 screens. Results come from Ismail's test.

### 0.5 Waiting, on hold, and leftovers

**Next:** Ismail's phone test of `2e70883`, then fix what he finds (round 3), in the same workflow.

**Round 4 (Astra's audit, should-fix items):** the build spec is `docs/ROUND4_BUILD_PLAN.md`. It
starts when Ismail says "go" (2026-12-04).

**On hold by Ismail (2026-12-01), start only when he says:**
- A1: offer a route alert after an empty search and after posting.
- L3: remove the old payment markers (legacy money markers). Brief: `docs/handoff/builders/L3.md`.
- DC and MC: unused-code sweeps, server and app. Briefs in `docs/handoff/builders/`.
- The six audits (money; deals, codes and disputes; accounts and messages; listings and location;
  staff console; the app). Brief: `docs/handoff/builders/AUDIT.md`. These briefs predate the new
  workflow: keep their content, ignore their Astra and model lines.
- Done, drop from any list: P3B (#92), M2 (by M4), M3 (replaced by M4), G1-C, C1, F2.

**Cleanup needing Ismail's approval (never inside a feature):** the database columns the app no longer
uses: the old per-stop pickup and drop-off options and the per-leg litres (`capacity_volume_l`), both
replaced in #99, and the parcel `description` column (#98). Also the `BoostPurchase` table and its
policy keys.

**Small follow-ups (not planned):**
- Staff deactivation may leave that staff member's sign-ins live (a ban already ends them).
- A push could still go out if a password reset lands between the worker's device check and the send.
- Dispute videos and payout evidence photos keep their metadata.
- A rare 23-hour race could open a second Stripe account while EUR is being switched off.
- Check that a traveler can clearly refuse, at pickup, a parcel that does not match its declaration.

**Operations, each with Ismail's OK:**
- **Stripe Connect:** Ismail completes the Connect platform profile in the Stripe test dashboard
  (acknowledging losses and onboarding responsibilities). Then the Connect webhook, the France-only
  switch, a restart and one synthetic French traveler onboarding. His preference: one "Connect Stripe"
  action, with Stripe asking the country during hosted onboarding.
- Rotate the B2 payout-evidence key to an object-only key before real evidence.
- Route alerts on the server (O6), monitoring and timers.

### 0.6 Before launch (not code)
Remove the demo data on the live database, rotate the three Backblaze keys, real Stripe and Connect,
Google Play and Apple accounts and the Data safety form, publish the Google consent screen, privacy
and terms texts, map tiles for production, an uptime monitor, a monitored mailbox for
contact@wassla.eu. Ismail's own setup steps: `docs/WASSLA_SETUP_FOR_ISMAIL.md`.

### 0.7 Decisions taken since 2026-11-27 (locked)
- No users, no legacy data: no backward compatibility (unchanged).
- Cross-currency leftover deposit (deposit larger than the Wassla fee) is refunded to the sender in the
  currency paid: card automatically, dinar through the staff refund list. The exchange rate is the
  console-set rate, locked per payment. Boosts are charged with the delivery in the traveler's
  currency.
- If dinar payment is switched off, the traveler does not see the dinar option.
- Matching: the sender updates their own parcel to fit a trip (M4) instead of browsing other
  departure cities (M3 dropped).
- Offers: one waiting offer per traveler and parcel; a raise must be higher; after a decline, a new
  offer must beat the highest declined amount.
- Sizes: required for boxes and electronics, optional for clothing and other; divisor 6,000.
- Trips: the traveler ticks which leg pairs they carry; "biggest parcel I accept" replaces litres.

## 1. What Wassla is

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

## 2. Branches

`main` is the working branch; every change reaches it through a pull request, squash or merge commit,
after every CI check is green. `main-old` (`03aac94`) is the September 2026 `main`, kept for history.
Other branches on GitHub are heads of merged pull requests and can be deleted with Ismail's OK (the
cloud proxy refuses remote branch deletion; it was done from his PC last time).

Brand history: ShipTrip, then Waçla, then **Wassla**. Some `shiptrip` and `wacla` names remain on
purpose: the Go module path, the database role, `docs/SHIPTRIP_V1_SPEC.md`, systemd unit names, a
fixture name, and provider checkout descriptions that are part of idempotency fingerprints. Do not
rename them as "cleanup" without checking what depends on each.

## 3. Decisions Ismail has made (locked)

Locked. Do not reopen them; the plan's section 5 has the dates and the detail.

**Scope**
- Fast delivery, mostly same-day flights and drives. No enforced same-day rule.
- Parked, with their full text kept in `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md` for a
  later subdomain: professional transporters (profile, business document, ticket exemption), the
  manifest dashboard, custody history, courier handoff. Packages L6B, L7A, L7B, L8A, L8B and the
  professional half of L6A. Never start them, leave no hooks.
- Sea legs stay built and switched off. Turning them on is Ismail's call: the legal and customs
  position was not researched and the crossings were not checked on the operators' sites.
- Launch countries: Algeria, France, Spain, Germany, United Kingdom, Portugal, Türkiye, United Arab Emirates,
  China, Qatar, Saudi Arabia, Canada, United States, Morocco and Tunisia (fifteen). Stripe Connect payouts:
  France, Germany, Spain, Portugal, United Kingdom, United States, Canada; manual euro payouts by staff:
  UAE, Türkiye, China, Qatar, Saudi Arabia, Morocco, Tunisia; dinar payouts: Algeria.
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

## 4. The ready-to-paste prompt for a new coordinator

```
You are the coordinator for Wassla (GitHub is-bo/shiptripis, working branch main). I'm Ismail, the
owner; I'm not a developer. I just switched to this account from another one.

1. Start a Haiku agent to re-gather the current rules and context: CLAUDE.md, HANDOFF.md (section 0
   above all) and the board docs/WASSLA_L_SERIES_PROGRESS.md on main. Older documents that mention
   Astra or Codex, or a guide under docs/handoff/, are history: ignore their workflow.
2. Save the key facts to project memory: the workflow (HANDOFF 0.2), what needs my OK (0.3), the live
   state (0.4), the waiting list (0.5) and the locked decisions (0.7 and section 3).
3. Then tell me in a few plain sentences where things stand, and wait for my phone-test findings.

How we work: for each group of problems I report, start a thread that drives an Opus extra-high
lead on my PC through Remote Control (D:\Code\Shiptrip); the lead uses DeepSeek V4.1 Flash workers for
most of the coding. Parallel threads are fine when they don't touch the same areas, each in its own
worktree. Open PRs early, watch CI yourselves, and merge only when every check is green, Schema
drift included. Ask me only about unclear product decisions. Don't show me internal labels. Deploys,
restarts, app builds and config switches each need my OK; I type my SSH passphrase in a popup on my
PC, never in chat, and I don't run commands myself. Never say "partner".
```

## 5. Older open items for Ismail (from 2026-11-15, still open)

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

**For his end review**: the judgment calls of every package, release report section 12.

## 6. Where everything lives

| What | Where |
| --- | --- |
| Rules for agents | `CLAUDE.md` (and `AGENTS.md`, which points to it) |
| V1 specification | `docs/SHIPTRIP_V1_SPEC.md` |
| Addendum that overrides it for the L-series topics | `docs/WASSLA_DISCOVERY_PRO_SPEC.md` |
| Plan: runbook, rules, packages, decisions | `docs/WASSLA_DISCOVERY_PRO_PLAN.md` |
| Board, handoff notes, questions, change log | `docs/WASSLA_L_SERIES_PROGRESS.md` |
| Release report of the L-series | `docs/WASSLA_L_SERIES_RELEASE_REPORT.md` |
| What each package built | `docs/PHASE_*.md`, one per package or round |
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

## 7. Working notes that save time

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
