# Wassla: instructions for every agent

Wassla (repository `shiptripis`; earlier names ShipTrip and Waçla) is a marketplace where a sender's
parcel travels with a traveler who is already making the trip. Since 2026-11-13 it targets **fast
delivery**: urgent parcels, mostly on flights and drives made the same day. "Same day" is the target,
not a rule the app enforces.

These rules hold for every agent working here, whatever the tool.

**Ismail is the owner.** Whoever runs a session acts for him. Product decisions, money rules, scope,
and deploying stay his.

## Where to look

Start from the task, then the code. Do not read handoffs, boards, plans or phase documents at the
start: they are history. Open one of these only when the task needs it, and only the part it needs:

- `docs/SHIPTRIP_V1_SPEC.md`: the V1 specification.
- `docs/WASSLA_DISCOVERY_PRO_SPEC.md`: the owner-approved addendum. It overrides the V1 specification
  for the topics it covers; its later sections override its earlier ones where they say so.
- `docs/OPEN_ITEMS.md`: the next release, what is still open, known limits and developer traps.

Authority, highest first: the owner's latest instruction, the addendum, the V1 specification, then
code, comments and older documents. Older documents record what was built; they never replace a
specification.

## Hard rules

- **Never deploy** without Ismail's explicit approval.
- Work goes to `main`: one package or task per branch, one pull request into `main`.
- **Merge only when every CI check is green, "Schema drift" included,** and the gate review is
  recorded on the pull request ("How work is done", step 5).
- Never skip, delete or weaken a test to get green. A test that encoded a rule the specification has
  since changed is rewritten to the new rule, and the pull request says which and why.
- **Parked scope is not built.** Professional transporters, the manifest dashboard, custody history
  and courier handoff are parked for a later subdomain. Do not start them and do not leave hooks for
  them. Their complete plan is `docs/parked/WASSLA_PROFESSIONAL_AND_COURIER_PLAN.md`.
- **The app is not public yet and has no real users.** Spend nothing on legacy data,
  backward compatibility with old clients, tombstone routes or data-migration notes. One caution
  stays: a table or column is dropped only in a cleanup task Ismail has approved, never inside a
  feature.
- Do not fake payment, verification, delivery or payout success in the client. The server decides.
- Stop and ask Ismail instead of guessing when a rule cannot be built as written, when a change would
  alter a money, code or matching result, when a migration would drop or rewrite data, or when a
  product question is open.
- Wording with Ismail: the requirements document of 11 November 2026 is "the cahier des charges".
  Do not use the word "partner".

## How work is done

Any model may write the code. **Claude Opus reviews everything another model wrote**, every changed
line, changes to existing tests included. Until then that code is a draft and is not merged.

1. Branch from the tip of `main`. Build the task and nothing else. Tasks run in parallel only when they
   touch different areas, each in its own worktree and branch.
2. Open the pull request early, so CI runs while local tests run.
3. Run the checks for what changed, the whole suites, not only the new tests:
   - Python, in `backend/monolith`: `ruff check .`, `python manage.py makemigrations --check --dry-run`,
     `python -m pytest -q --ds=config.settings.dev` (needs PostgreSQL and Redis);
   - a migration, in `backend`: `task check-drift`;
   - Go, or a Redis channel, in `backend/services`: `gofmt -l .`, `go build ./...`, `go vet ./...`,
     `go test -race -count=1 ./...`;
   - Dart or texts, in `mobile`: `flutter gen-l10n`,
     `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --fatal-infos`,
     `flutter test`.
4. The pull request description is the record: what changed, why, which tests changed and why. Write no
   phase document or status entry. Update a document only when it describes how something works today
   and that has changed.
5. Gate review, by Opus, recorded on the pull request: every requirement of the task with its
   evidence; nothing outside its scope; for matching, money, codes, sign-in or staff authority, a
   second independent pass on races, authorization, idempotency and money; for every new screen,
   screenshots in English and Arabic at 360 px, with the keyboard open where there is a form.
6. Watch CI yourself and fix failures; never wait for Ismail to report it. On a PC use
   `gh pr checks --watch`; in a cloud session that command is refused, so subscribe to the pull
   request's activity instead. Merge when every check is green.

## Quality bar

Ismail's words: impeccable user experience; clean code, which includes removing dead and messy code;
location, finance and admin-control logic airtight. A package removes what it replaces in the same
pull request. No commented-out code, no parameter "for later", no second implementation of a rule
that already has a home.

## Working style: ponytail

Every agent works in "ponytail" mode, always, on every task, at level `full`. The rules are here in
full, so the `/ponytail` skill does not need loading. Source and version:
`.claude/skills/PONYTAIL_SOURCE.md`.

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
- Test tables stay complete: every case the task or the specification lists is tested, and "one
  small test" is the floor, never the ceiling.
- The quality bar, the parked-scope rule and the gate review apply in full. Fewer lines is never a
  reason to skip a requirement.

Use `/ponytail-review` as a first pass before the gate review; it does not replace it.

## Product invariants

- EUR integer cents are canonical. Every traveler payout is funded and settled in one currency
  the traveler accepts. Stripe pays a UK, US or Canadian account in its own currency, converted
  from the euro transfer; the ledger stays in euros. DZD collection and manual DZD settlement use the same server-snapshotted rate.
- People see and pay prices in their own currency, with the euros under it (`apps/finance/local_currency.py`). The payer's
  place decides the money of a card payment; from Algeria and Tunisia it is euros. Local amounts are shown, never booked,
  and a guest payer's currency is never told to the owner.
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
- A different parcel at pickup is refused, or taken with a new photo the sender must confirm before the pickup
  code works (addendum, section 31).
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
  Italy, United Kingdom, United States, Canada, Switzerland; manual euro payouts by staff: UAE, Türkiye,
  China, Qatar, Saudi Arabia, Morocco, Tunisia; dinar payouts: Algeria.

## Engineering rules

- The server enforces every rule; the app mirrors a rule only to avoid offering what the server
  would refuse.
- Financially important operations are idempotent, transactional and auditable.
- Django owns migrations. After a migration run `task check-drift` in `backend/` and commit the
  regenerated contract in the same pull request.
- The previous release keeps serving on the new schema during a deploy. Add first; drop or rename only
  in a later release. `check_rolling_migrations` refuses the rest (`infra/vps/README.md`).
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
