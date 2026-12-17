# Wassla: instructions for every agent

Wassla (repository `shiptripis`; earlier names ShipTrip and Waçla) is a marketplace where a sender's
parcel travels with a traveler who is already making the trip. Since 2026-11-13 it targets **fast
delivery**: urgent parcels, mostly on flights and drives made the same day. "Same day" is the target,
not a rule the app enforces.

These rules hold for any agent working here (Claude Code, Codex or another). `AGENTS.md` points to
this file. There is no longer a split between a frontend owner and a backend owner: since 2026-11-11
the owner assigns all work, backend included, to whichever agent runs the task.

**Ismail is the owner.** Whoever runs a session acts for him. Product decisions, money rules, scope,
and deploying stay his.

## Read first

1. `HANDOFF.md`: where the work stands, what is next, the owner's decisions and the open items.
2. `docs/WASSLA_L_SERIES_PROGRESS.md`: the live board and every finished package's handoff notes.
3. For the topic you touch:
   - `docs/SHIPTRIP_V1_SPEC.md`, the V1 specification;
   - `docs/WASSLA_DISCOVERY_PRO_SPEC.md`, the owner-approved addendum, which overrides the V1
     specification for the topics it covers;
   - `docs/WASSLA_DISCOVERY_PRO_PLAN.md`, the work packages, their order, model and effort, the rules
     every package follows (section 1) and the decisions (section 5).

Authority, highest first: the owner's latest instruction, the addendum, the V1 specification, then
code, comments and older documents. `docs/IMPLEMENTATION_STATUS.md` and the `docs/PHASE_*.md` files
record what was built. They never replace a specification.

## Hard rules

- **Never deploy** without Ismail's explicit approval.
- Work goes to `main` (the working branch since 2026-11-16; the old `main` is kept as `main-old`):
  one package or task per branch, one pull request into `main`. Only docs-only board and plan commits go to it
  directly.
- **Merge only when every CI check is green, "Schema drift" included,** and the gate review is
  recorded on the pull request (plan 1.6).
- Never skip, delete or weaken a test to get green. A test that encoded a rule the specification has
  since changed is rewritten to the new rule, and the pull request says which and why.
- **Use the model and effort the plan gives for each package, exactly** (plan 1.2 and section 3). For
  new work the same rule decides: the strongest model for anything that touches matching, money,
  codes or staff authority; the lighter model for the rest; never low effort.
- **Parked scope is not built.** Professional transporters, the manifest dashboard, custody history
  and courier handoff are parked for a later subdomain. Do not start them and do not leave hooks for
  them. Their complete plan is `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.
- **There are no real users and the app has never been in production.** Spend nothing on legacy data,
  backward compatibility with old clients, tombstone routes or data-migration notes. One caution
  stays: a table or column is dropped only in a cleanup task Ismail has approved, never inside a
  feature.
- Do not fake payment, verification, delivery or payout success in the client. The server decides.
- When a rule cannot be built as written, or a change would alter a money, code or matching result,
  stop and ask instead of guessing (plan 1.7).
- Wording with Ismail: the requirements document of 11 November 2026 is "the cahier des charges".
  Do not use the word "partner".

## Models: who leads, who builds, who reviews

Ismail's rule since 2026-12-01, for every code change, however small:

- **One lead per task: Claude Opus at extra-high effort, on Ismail's PC** (Remote Control, repository
  at `D:\Code\Shiptrip`). It investigates, decides the design, splits the work, reviews every change,
  runs the gate and merges. It writes code itself only when that is cheaper or safer than briefing a
  worker. Product, money, code-rule and matching questions go to Ismail before building (plan 1.7).
- **DeepSeek V4.1 Flash (Max), connected in Claude Code on the same PC, does most of the coding** to
  save Claude usage. The lead may run several DeepSeek workers at once, each in its own git worktree,
  on parts that do not touch the same files. A worker's code is a draft until the lead has read it.
- **No external reviewer.** Astra and Codex are no longer used (Ismail, 2026-12-01). The second pass
  on races, authorization, idempotency and money is the lead's own, written on the pull request.
- If DeepSeek credit runs out, the lead asks Ismail which work continues on a Claude Sonnet builder.

## How work is done

1. Read the board. Take the next package or the task Ismail gave. Tasks run in parallel only when
   they touch different areas, each in its own worktree and branch.
2. Branch from the tip of `main`. Build that package and nothing else.
3. Run every check of plan 1.4 that applies. The whole suites, not only the new tests.
4. Write `docs/PHASE_<id>_<NAME>.md`, add a dated entry at the top of
   `docs/IMPLEMENTATION_STATUS.md`, and fill in the package's handoff block on the board.
5. Open the pull request into `main` early, so CI runs while local tests run, and list each "Done
   when" line with its evidence. Watch CI yourself (`gh pr checks --watch`) and fix failures; never
   wait for Ismail to report CI.
6. Gate review (plan 1.6), recorded on the pull request: every "Done when" line, nothing outside the
   package's scope, a second independent pass on races, authorization, idempotency and money for
   packages on the strongest model (by the lead, see "Models" above), and screenshots in English and
   Arabic at 360 px for every new screen.
7. Merge when all checks are green. Then update the board in a docs-only commit.

## Quality bar

Ismail's words: impeccable user experience; clean code, which includes removing dead and messy code;
location, finance and admin-control logic airtight. A package removes what it replaces in the same
pull request. No commented-out code, no parameter "for later", no second implementation of a rule
that already has a home.

## Working style: ponytail

Ismail's rule since 2026-11-27: every agent works in "ponytail" mode, always, on every task. It is
the lazy senior developer's rule set of github.com/DietrichGebert/ponytail (MIT), copied here at
version 5.3.3 (commit `ebd8654`) so nothing changes under us. It is never updated from the author's
repository; a new version is a reviewed pull request. Level: `full`.

The best code is the code never written. Solve the whole problem with the least new code. End every
reply with one or two lines: what you skipped or did not check, and any risk Ismail must know.

**Before you write.** Read the task and the code it touches. List every place the change must reach:
callers, tests, fixtures, config, exports. Check what it could break for users: data it would
destroy or expose, callers that stop working. That is scope. Extra features are not.

**The smallest complete change.** Take the first option that fully works:

1. Does it need to exist? Skip features, options and flexibility nobody asked for, and name them in
   one line.
2. Already in this codebase (a helper, component, service, pattern)? Use it the way the surrounding
   code does.
3. Standard library or a platform feature? Use it, unless the project has its own. A house component
   beats a native widget.
4. An installed dependency? Use it. Never add a dependency for a few lines.
5. Can it be one line a reader gets at a glance? One line.
6. Otherwise: the minimum code that works.

- Be lazy about the solution, never about the change: finish every part the task needs, including
  the callers, tests and fixtures your change breaks.
- No abstraction, wrapper, option, config, boilerplate or "for later" code nobody asked for.
  Deletion beats addition. Keep the structure the codebase already has.
- The shortest working diff wins, once you know everything it must touch. A one-liner that needs
  decoding is not short.
- Comment only the why the code cannot show, in one line.
- Bug fix: before you edit, grep every caller of the function you touch, then fix the root cause
  once in the shared code.
- Code you move or merge keeps its error handling and validation.
- Between options of equal size, take the one that is correct on edge cases.
- New non-trivial logic (a branch, a loop, a parser, money or security) leaves a test.
- A shortcut with a known limit gets a comment `shortcut: <the limit>, <when to upgrade>`.

Never cut: validation at trust boundaries, error handling that prevents data loss, security,
accessibility, anything the owner asked for.

**Wassla's rules stay above ponytail.** Where they differ, these hold:

- In money, payout, codes, sign-in, staff authority, matching and location code there is no
  `shortcut:`. Those areas get the complete solution, the server-side check and the audit row.
- Test tables stay complete: every case the plan or the specification lists is tested, and "one
  small test" is the floor, never the ceiling.
- The quality bar above and the parked-scope rule still decide what "smallest" means: a package
  removes what it replaces, and leaves no hook for parked scope.
- The gate review still checks every "Done when" line. Fewer lines is not a reason to skip one.

Tools. The skills `/ponytail`, `/ponytail-review`, `/ponytail-audit` and `/ponytail-debt` are
checked into `.claude/skills/`. Use `/ponytail-review` as a first pass before the gate review (it
does not replace it). The ponytail plugin's hooks, its cost board and its webhook are not used.

## Product invariants

- EUR integer cents are canonical. Every traveler payout is funded and settled in one currency
  the traveler accepts. Stripe pays a UK, US or Canadian account in its own currency, converted
  from the euro transfer; the ledger stays in euros. DZD collection and manual DZD settlement use the same server-snapshotted rate.
- A journey is an ordered list of legs: flight, drive, or sea (sea is built and switched off).
  Flight and sea legs need an approved ticket; the one rule lives in `apps/trips/proofs.py`.
- A traveler passes the ID check before publishing a journey. A sender confirms their email before
  posting a request; payout setup needs a confirmed email too.
- The sender proposes first. Boost cannot bypass compatibility. "I can carry this" is a signal of
  interest, not a proposal.
- The sender pays a fixed price, in full, before the request is published: the formula's suggested
  reward for the parcel's route, weight and dates, plus Wassla's fee. No negotiation, counter-offer,
  traveler-listed price or deposit. A traveler carries a paid parcel only if paid in its currency.
  Nobody by the deadline: the sender extends it or gets a full refund (automatic after 7 days).
- Exact locations stay hidden until the deal is funded.
- The traveler can never retrieve the delivery code, and it stays locked for 30 minutes after pickup.
  Final delivery is the traveler entering the recipient's code.
- Payout waits 48 hours after delivery, and a dispute freezes it.
- Progress reports, problem reports and schedule changes sit beside the deal: they never write
  `Deal.status`.
- Staff sign in with a second step. A new staff action writes `AdminAuditLog` with actor, target,
  before, after and a required reason.
- A parcel is named by its tracking number (`apps/parcels/tracking.py`), never by a record id, and the
  number never appears on a public or guest surface.
- Kaba/ProductRequest is not active.
- Launch countries: Algeria, France, Spain, Germany, United Kingdom, Portugal, Türkiye, United Arab Emirates,
  China, Qatar, Saudi Arabia, Canada, United States, Morocco, Tunisia, Belgium, the Netherlands, Italy and
  Switzerland (nineteen). Stripe Connect payouts: France, Germany, Spain, Portugal, Belgium, the Netherlands,
  Italy, United Kingdom, United States, Canada; manual euro payouts by staff: UAE, Türkiye, China, Qatar,
  Saudi Arabia, Morocco, Tunisia, Switzerland; dinar payouts: Algeria.

## Engineering rules

- The server enforces every rule; the app mirrors a rule only to avoid offering what the server
  would refuse.
- Financially important operations are idempotent, transactional and auditable.
- Django owns migrations. After a migration run `task check-drift` in `backend/` and commit the
  regenerated contract in the same pull request.
- A new switch is read from the marketplace policy on the server at the moment of the action
  (`apps/core/marketplace_policy.py`); switched off, the capability answers a stable code.
- Every public payload is built from an explicit allowlist and has a privacy test.
- Every user-facing string exists in English, French and Arabic (Modern Standard Arabic).
- Critical delayed jobs survive Redis and process restarts.
- Guardrails the code cites as `CLAUDE.md G1` to `G6b` (from an earlier version of this file):
  **G1** WebSocket fan-out by pub/sub with delivery receipts and presence keys before the push
  fallback; **G2** 30 seconds of JWT clock leeway on both the Django and Go sides; **G3** the schema
  drift gate re-exports `schema.sql` and regenerates sqlc before diffing; **G4** object storage only
  through the S3-compatible abstraction; **G5** mutual TLS for gRPC in production, 16 MB message
  limit on both sides; **G6** Redis publish only after commit, with a `PublishedEvent` row (**G6b**)
  so a missed delivery is detected.

## Mobile rules

- Main navigation is Home, My parcels, My trips and Messages. Profile and notifications live in the header.
- A traveler's trips and the parcels they carry are in the same My trips experience.
- Nothing may hide behind the bottom navigation: check forms, lists, maps, chat, the keyboard,
  sheets, small phones, Android gesture navigation, the iPhone home indicator, landscape and Arabic
  right-to-left.
- Loading, empty, error, offline and validation states are designed, translated and accessible.
