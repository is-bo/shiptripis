# Admin console redesign: brief for Codex (written 2026-12-17)

This file is everything you need to redesign Wassla's staff console. It was written for Codex, to
be picked up later without any chat history. `main` was at `2026995` when it was written; check
what has changed since (`git log 2026995..main -- backend/monolith/apps/admin_panel
backend/monolith/templates/admin backend/monolith/apps/core`).

Inputs, in order of authority:

1. Ismail's later instructions (section 2 below). Ismail is the owner. He is not a developer: talk
   to him in plain language, ask him only about product, money and security decisions.
2. The repository rules (`CLAUDE.md`, `AGENTS.md`), summarised in section 1.
3. Ismail's own brief of 2026-12-16, copied word for word in
   [`admin-console/ISMAIL_BRIEF_2026-12-16.md`](admin-console/ISMAIL_BRIEF_2026-12-16.md). It is
   **guidance, not a specification**: audit first, and challenge anything that clashes with real
   staff needs, the product as built, or security. Section 3 below lists where it is already out of
   date.
4. The previous stage's handoff, `docs/handoff/STAGE3_MOBILE_UX_TO_ADMIN_CONSOLE_2026-12-17.md`
   (vocabulary, design tokens, server projections you can reuse).

---

## 1. Repository rules you must follow

Read `CLAUDE.md` in full before starting; these are the ones that bite in this project.

- **One pull request per phase** (section 6), branched from the tip of `main`, merged into `main`.
  Open each pull request early so CI runs while you work.
- **Merge only when every CI check is green, "Schema drift" included.** Watch CI yourself
  (`gh pr checks <n> --watch`), fix failures, never wait for Ismail to report CI. Pull requests that
  touch only `docs/**` or root `*.md` skip the heavy CI jobs; that is expected.
- **Never skip, delete or weaken a test to get green.** A test that encoded a rule that has since
  changed is rewritten to the new rule, and the pull request says which and why.
- **No deploy, no server restart, no app build** without Ismail's explicit OK. Nothing in this
  project needs one; the redesign ships with the next deploy he approves.
- **No table or column is dropped** in this project. Drops happen only in a cleanup task Ismail
  approves.
- **Migrations:** Django owns them. After any migration run `task check-drift` in `backend/` and
  commit the regenerated `schema.sql`/sqlc output in the same pull request.
- **Money, payouts, sign-in, staff authority, codes and matching are airtight.** No `shortcut:`
  comments there. Every new staff action: server-side capability check, fresh two-step where the
  existing pattern uses it (`console_two_step.require_fresh_two_step`), a required reason, an
  `AdminAuditLog` row (actor, target, before, after, reason), idempotent and transactional.
- **Hiding a button is not authorization.** Every view keeps its capability check; every link a
  staff member cannot follow is not shown.
- **Ponytail mode** (`CLAUDE.md`, "Working style"): the smallest complete change, reuse what exists,
  remove what you replace in the same pull request, no dead or commented-out code, no options "for
  later". End each pull request description with what you skipped or did not check.
- **Parked scope is not built**: professional transporters, manifest dashboard, custody history,
  courier handoff. Leave no hooks for them.
- There are **no real users** and the app has never been in production: no backward compatibility
  work, no legacy-data handling. Keep existing URL names working anyway, because staff bookmarks,
  emails (`staff_alerts.py`) and tests use them.
- Never use the word "partner" with Ismail. The requirements document of 11 November 2026 is "the
  cahier des charges".
- Checks before review (plan 1.4), the whole suites, not only new tests:
  ```
  cd backend/monolith
  python -m ruff check .            # use the pinned ruff, not a newer one on PATH
  python manage.py makemigrations --check --dry-run
  python -m pytest -q --ds=config.settings.dev   # PostgreSQL, whole suite
  cd .. && task check-drift          # only when a migration was added
  ```
- After each merge: a dated entry at the top of `docs/IMPLEMENTATION_STATUS.md`, a
  `docs/PHASE_ADMIN_CONSOLE_<n>_<NAME>.md` record, and a line on the board
  `docs/WASSLA_L_SERIES_PROGRESS.md` (docs-only commit).
- Gate review recorded on each pull request: every "Done when" line of the phase with its evidence,
  nothing outside the phase's scope, and for phases that touch money or sign-in (phases 2 and 6) a
  second, separate pass on races, authorization, idempotency and money written on the pull request.
- **Model:** `CLAUDE.md` describes an Opus lead on Ismail's PC; for this project Ismail chose Codex.
  Use your strongest model at high reasoning effort for phases 2 and 6, never a low effort setting.

Language: the console has always been **English only** (no `{% trans %}` in
`templates/admin/console/`). Keep it English only. The French and Arabic rule in `CLAUDE.md` is for
member surfaces. The one exception is the staff password-reset **email** (phase 2): send it in
English too, like the other staff emails.

---

## 2. Ismail's instructions on top of his brief

1. **Do it last** — after countries, bugs, fixed price and the mobile redesign. All of those are
   merged. On 2026-12-17 Ismail asked to hold the console until he says; start only when he (or the
   person running the project for him) says go.
2. **Reuse the app's design** (Astra's look from PR #190 and the visual polish of PR #219), adapted
   to a dense desktop layout. Details in section 5.
3. **Staff "forgot password"** on the console sign-in. Details in phase 2.
4. **Staff "cancel payout"** that reverses the amount in the ledger. During testing a stuck test
   payout could only be closed by uploading a placeholder receipt and marking it paid. Details in
   phase 6.
5. Staff accounts cannot use the member app, staff never act on their own cases, and ID and dispute
   media are deleted after 90 days (all already built; keep them true).

---

## 3. Where the brief is out of date: build to these facts

The brief was written against an older commit (`1c7c39a`). Since then:

- **Fixed price** (PR #213). The sender pays the full price before the parcel is published. There
  is no negotiation, counter-offer, traveler-set price or deposit. Wherever the brief says
  "Negotiation and agreed terms", "Counter-offers", "Accepted negotiations", "Bookings awaiting
  funding" or "Applicable deposits", show instead: the posting payment, the traveler's **request to
  carry** (accepted / declined / expired / withdrawn) and the frozen terms. After acceptance only a
  **Boost** added after posting can still be due (`Deal.Status.PAYMENT_REQUIRED`); show it as
  "Boost still to pay".
- **Deadline passed:** the sender extends the deadline or gets a full refund, automatic after 7 days
  (`finance.jobs.EXPIRED_REQUEST_CHOICE_WINDOW`). Show that state on the parcel.
- **Early arrival confirm/refuse was removed.** "I landed" is only possible after departure.
- **Currencies.** A traveler carries a paid parcel only if paid in its currency. Stripe pays UK, US
  and Canadian accounts in their own currency; the ledger stays in euros (integer cents).
- **Chargily (dinar) is switched off at launch.** The manual DZD payout workspace must keep working
  but is not a launch-day path.
- **Manual euro payouts** exist (stage 1) for UAE, Türkiye, China, Qatar, Saudi Arabia, Morocco and
  Tunisia: Wassla's staff send the money by hand; Wassla pays the sending fee. They are as important
  as DZD and get the same "who / how much / why / is it allowed / what to do / is it done" layout
  the brief asks for DZD (brief 13.6). Switch: `payments.payout.manual_eur_enabled`.
- Fifteen launch countries (`CLAUDE.md`).

Interface words (same as the app now uses): **Trip** (model `Journey`), **Delivery** (`Deal`),
**Parcel** (`DeliveryRequest`; "Parcel listing" is fine in the console), **Request to carry**
(the old offer; no negotiation), **Identity check** (KYC), **Tracking number** (`apps/parcels/tracking.py`).
Delivery stages come from the single reading the app uses,
`mobile/lib/features/common/next_step.dart`: awaiting confirmation, to collect, with the traveler,
delivered, issue, closed. Mirror that grouping on the server side for the console; do not invent a
second set of stages. Do not rename models, routes or API fields to change wording.

---

## 4. What the console is today (audit of `main` at 2026995)

Stack: Django server-rendered pages under `/admin/console/`, on Django's admin base template.
Reachable only over Tailscale (Caddy answers 403 to `/admin` and `/api/admin` outside
`ADMIN_CIDRS`). Sign-in: Django admin password login (`admin:login`), then the two-step pages
(`console_two_step.py`, `two_step.py`, `two_step_middleware.py`): authenticator code or recovery
code. Roles (`permissions.py`): Ops, Support, Finance, Trust / Verification, Super Admin; each role
is a set of capabilities, and every view is gated by `capability_required`.

Main files (line counts): `console_views.py` 4,686 · `console_people.py` 1,493 ·
`finance_operations.py` 1,462 · `console_payout_reviews.py` 1,056 · `console_manual_presenter.py`
1,004 · `console_forms.py` 819 · `worklist.py` 627 · `finance_dashboard.py` 598 ·
`two_step.py` 567 · `permissions.py` 469 · `console_manual_payout.py` 411 · and about 20 smaller
`console_*.py` modules. Routes: `apps/admin_panel/console_urls.py`. Navigation:
`NAVIGATION` in `apps/core/templatetags/shiptrip_admin.py` (tag `operations_navigation`). Templates:
`templates/admin/console/` (about 60 files) and `templates/admin/base_site.html`. Styles:
`apps/core/static/shiptrip/admin.css` (4,269 lines, own `--st-*` tokens), `console.js` (86 lines,
whole-row links). Fonts DM Sans and Fraunces are already self-hosted for the console. Tests:
`apps/admin_panel/tests/` (29 files). Local rendering with seeded data: `tools/preview/README.md`.

Today's navigation (section → pages, capability):

| Section | Pages (URL name) |
|---|---|
| Overview | Overview (`overview`), AI helper (`ai-helper`) |
| People | Users (`users`, `user-detail` with tabs, ban, notes, photo removal, profile visibility, preservation orders) |
| Verification | Verification inbox with ID and Tickets tabs (`verification`, `kyc-*`, `proof-*`), Payout identity checks (`identity-checks`), Reported reviews (`reviews`), Reported chat messages (`chat-reports`), Reported listings (`listing-reports`) |
| Marketplace | Delivery requests (`requests`, hide/show), Journeys (`journeys`, pause), Deals (`deals`, no-show) |
| Disputes | Disputes (`disputes`, evidence), Problems (`problems`) |
| Finance | Overview (`finance-dashboard`), Payouts hub (`finance-payouts`), Manual DZD (`finance-dzd`), Payout method reviews (`payout-reviews`), Refunds & disputes (`finance-exceptions`), Reconciliation (`finance-reconciliation`), Exports (`finance-exports`), Payments (`payments`, reconcile, resolve), Refunds (`refunds`, new refund), Payouts (`payouts`, `payout-detail`, approve destination, evidence, manual settle), Payout accounts (`payout-accounts`, retire), Ledger (`ledger`), plus `finance-control-plane` and `finance-rows` |
| Staff | Staff & access (`staff`, role, access, two-step reset, invitations) |
| Settings | Business settings (`settings`) |
| System | Health (`system`), Background jobs (`jobs`, retry, resolve, bulk), Email queue (`email`) |
| Reference | Geography catalogue (`geography`, sea crossings, off), Audit log (`audit`), Technical records (`technical`, superuser only) |
| Other | Work emails (`staff-alerts`), two-step pages, invitation accept page (`/admin/invitations/accept`) |

Twelve sections with two competing finance "Payouts" pages and Refunds in two places is the main
navigation problem the brief describes. Keep `worklist.py` as the only definition of outstanding
work, counts, severity and who sees which queue; `staff_alerts.py` emails depend on it.

Your phase 1 audit (section 6) must confirm and complete this list, including every POST action
and which capability guards it.

---

## 5. Design direction

Source of truth for the look: `mobile/lib/design/tokens.dart` and `typography.dart`.

- Fonts: **Fraunces** for page titles, **DM Sans** for everything else (already served to the
  console). Dense desktop sizes: body 14 px, table rows 13–14 px, page title around 24 px.
- Colours, mapped onto the console's existing `--st-*` custom properties in `admin.css` section 1
  (change the values and names in one place, do not add a second token set):
  - Sidebar: navy `#042D49`, midnight `#021E33` for the active item and header strip; ivory
    `#F8F6F1` text.
  - Workspace: sand `#FDFBF7` (surfaces), `#F8F5EF`, `#F1ECE2` (page background), `#E6DFD1`,
    `#D5CCB9` (borders). White content surfaces where the brief asks.
  - Text: ink `#0E1F2C`, `#2A3B49`, `#525E69`, `#6B7785`, `#A9B3BD`.
  - States: emerald `#0E5A4F` / `#E6F2EF` (done), amber `#9A6D08` / `#FDF5E2` (waiting),
    clay `#9B4318` / `#FCEBE0` (action needed), rust `#8C2B20` / `#FCEDEB` (blocked or failed),
    lapis `#1B4477` / `#EAF2FB` (information).
  - Brand yellow sun `#FBBC04`: rare accents only (for example the active sidebar marker).
- Polish from PR #219: cards lighter than the background with a soft, slightly deeper shadow; one
  pill component for every status (icon or word plus colour, never colour alone).
- Check contrast (WCAG AA) for every text/background pair you use, and keep visible focus rings.
- No new frontend framework or build step; plain templates, CSS and the existing small JS file.
- Layout: permanent left sidebar with the brief's seven destinations, a header with search,
  a TEST/LIVE badge (from the finance mode already shown in `_finance_scope.html`), the staff
  member's name and role and sign-out; compact tables; tabbed detail pages; review pages split
  into facts on the left and evidence on the right on wide screens. Below about 1024 px the sidebar
  becomes a menu button; tables scroll horizontally inside their card.

---

## 6. The plan: one pull request per phase

Each phase lists what it changes and its "Done when" lines. Do them in order; a phase may start
when the previous one is merged.

### Phase 1: audit and plan (docs only)

Write `docs/admin-console/AUDIT_AND_PLAN.md` covering the brief's section 23: the full page and
action inventory with capabilities, the mapping from today's pages to the seven destinations, what
stays unchanged, sketches (ASCII or HTML screenshots) of Overview, Delivery, Trip, Dispute, manual
payout and Payment pages, the backend changes really needed, a privacy and capability impact list,
a money-risk list, and the test plan. Note anything in the brief you recommend not building, with
the reason.

Done when: the document exists and every route in `console_urls.py` appears in the mapping; send
Ismail a short plain-language summary (what changes for staff, what you recommend skipping, any
question). Continue to phase 2 unless your summary holds a question that blocks it.

### Phase 2: staff "forgot password" (sign-in, strongest model)

Today a staff member who forgets their password has no way back except another admin. Add a
"Forgot password?" link on the console sign-in page.

- The staff member enters their email. The answer is always the same neutral message, whether or
  not the address is a staff account (no account discovery). Throttle per address and per IP.
- If the address belongs to an **active staff account**, send a single-use reset link or code by
  email (reuse the email outbox and the code model behind the member reset,
  `PasswordResetCode` and `enqueue_secret_message` in `apps/accounts/views.py`, but as separate
  staff routes under the console). Short expiry (about 30 minutes), stored hashed, invalid after
  use or after a newer request.
- **Finding to fix in the same pull request:** the member reset API
  (`PasswordResetRequestView` / `PasswordResetConfirmView`, `/api/auth/password/reset/*`) does not
  check `is_staff` today, so a staff password can be reset from the public internet (the two-step
  code still protects the console). Make the member reset treat staff accounts like unknown
  addresses (same 202, no email, confirm refused), so staff passwords change only through the
  Tailscale-only console flow. Add the tests.
- The new password goes through the one save path, `write_password` (also used by
  `admin_site.password_change`), with Django's password validators.
- **The authenticator stays.** After the reset the staff member still signs in with password **and**
  their two-step code. A lost authenticator remains a Super Admin action (`staff-two-step-reset`),
  never something the email link can do.
- Successful reset ends every other session of that staff account and writes an `AdminAuditLog`
  row (and a security event email to that staff address: "your console password was changed").
- The pages live under the Tailscale-only `/admin` prefix like the rest of the console; the
  two-step middleware must let exactly these new pages through before sign-in, nothing more.

Done when: tests cover unknown email (same answer, no email sent), member email (no email),
member reset API refusing a staff address,
inactive or banned staff (no email), expired, reused and superseded links, throttling, password
validation, other sessions ended, two-step still required at the next sign-in, audit row written;
screenshots of the three pages (request, email sent, new password) at 1440 px and 390 px.

### Phase 3: shell, tokens and Overview

- Token values in `admin.css` (section 5), the sidebar with the seven destinations, the header
  (search box can link to the existing per-list searches until phase 8), TEST/LIVE badge.
- Rebuild `NAVIGATION` around Overview, Operations, Support, Trust & safety, People, Finance,
  Administration. Each entry keeps its capability rule; a destination with no visible entry is
  hidden. Keep every URL name; move pages, do not rename routes. The AI helper, work email
  preferences, audit log, technical records, geography, system and staff pages go under
  Administration.
- Overview: urgent queues first, then routine queues, each with count, why it matters, oldest
  waiting time and a link to the exact filtered list, all read from `worklist.work_items` once per
  request. Distinguish "checked and empty", "not available", "not allowed" and "failed to load"
  (brief 5.4).
- Remember list filters and page when returning from a record (query string carried in a `back`
  parameter that is checked to be a console path).

Done when: every role (Ops, Support, Finance, Trust, Super Admin) sees exactly the destinations its
capabilities allow (one test per role); every old URL name still resolves; Overview makes one
work-list computation per request (query-count test); screenshots of Overview and one list page at
1440 px and 390 px.

### Phase 4: Operations (Deliveries, Trips, Parcels)

- Delivery list and detail as in brief 7, with the stage grouping of section 3, tabs Overview,
  Tracking, Payments, Cases, Audit, and links to sender, traveler, parcel, trip, payments, refunds,
  payouts, problems, disputes. Payments tab reads the existing finance presenters; no new money
  calculation.
- Trip detail as in brief 8: Deliveries tab first (grouped by stage, issues first, filter by stop
  on multi-stop trips, joined by `Deal.journey`, never by city or date), Requests to carry tab,
  Itinerary, Verification (links to the ticket and ID checks, evidence stays behind the audited
  viewer), Audit. Capacity shown per leg, never summed across legs.
- Parcel detail as in brief 9 with the posting payment, the requests to carry, the delivery if any,
  the deadline state (section 3). Hiding a parcel stays distinct from cancelling a delivery.

Done when: tests for links on each page, permission per tab, no N+1 on the three lists and the trip
Deliveries tab (query-count tests with 20+ rows), brief scenarios 4–9 covered; screenshots.

### Phase 5: Support and Trust & safety

- Support = Problems and Disputes; queue columns as brief 10.1 and 10.3; dispute page in the order of
  brief 10.4, the resolution form showing who gets what before confirming, and the difference
  between "decided" and "money actually moved".
- Trust & safety = Identity checks, Tickets, Payout identity checks, Moderation (reviews, chat
  messages, listings, profile photos). Review pages: facts left, evidence right; after a decision
  offer "Back to queue" and "Next waiting item" (never decides the next one).
- Deletion requests have their home in People; Trust & safety and Overview link to them.

Done when: brief scenarios 10–18 covered by tests, chat content shown only as today's rules allow,
reporter identity still hidden, staff still cannot act on their own cases; screenshots.

### Phase 6: Finance, manual payouts and "cancel payout" (strongest model)

Finance navigation: Overview, Payments, Payouts, Refunds, Payout methods, Reconciliation; Exports
and Ledger as secondary pages. Merge the two payout pages and the two refund pages into one each
(keep the old URL names as redirects to the new filtered views only if a test or email links to
them; otherwise remove them). Every finance detail page follows brief 13.8. Manual payouts (DZD and
euro) use the six-question layout of brief 13.6. EUR, DZD and local Stripe currencies never add up
together; TEST and LIVE never mix.

**Cancel payout.** The problem: in `apps/finance/payout_manual.py`, `release()` only undoes a payout
that was prepared but not committed. Once staff committed the transfer (`begin()`, payout
`processing`), the only way forward is `confirm()` with an uploaded receipt, which marks it sent or
paid and, when settled, posts the payout to the ledger (`ledger.record_payout`). In testing a stuck
payout had to be closed with a placeholder receipt, which leaves a false "paid" record and ledger
entry. Build a staff action **Cancel payout**:

- Who: Finance role (capability you add to the Finance and Super Admin roles in `permissions.py`),
  fresh two-step, required reason, never on a payout where the staff member is a party.
- When it is allowed: (a) a manual payout committed but not settled (`processing` or `sent`), where
  staff attest no money left Wassla's account; (b) a manual payout marked paid where staff attest the
  money was never sent (the placeholder case). Not allowed for Stripe payouts (their provider states
  handle failure and return), and not for a payout frozen by a dispute.
- What it does, in one transaction with row locks: cancels the attempt; releases its funding
  allocations (`PayoutFundingRelease`, as `release()` does); for case (b) posts a **reversing ledger
  transaction** for the exact amount of the original `record_payout` posting (never edits or
  deletes the original); writes a `PayoutEvent` and an `AdminAuditLog` row with before/after;
  notifies the traveler only if they had been told it was sent or paid. Repeating the same request
  does nothing the second time (idempotent).
- **Ask Ismail before building** (plan 1.7, it changes a money result): after cancelling, does the
  payout go back to "owed" so staff can pay it again (recommended: the traveler is still owed the
  money), or end as "cancelled" with the money staying with Wassla? Put the question in plain words
  with the recommendation, and build the recommended option while you wait only if he has said not
  to wait.
- Reconciliation and the finance dashboard must show the reversal correctly (the ledger balances,
  the traveler's earnings drop back, the payout appears in the right queue).

Done when: tests for both cases, refused cases (Stripe, frozen, wrong role, no fresh two-step, no
reason, own case), double submit, concurrent cancel and confirm (one wins, the other is refused),
ledger balances after reversal, reconciliation clean; existing finance and manual payout tests all
pass unchanged; brief scenarios 19–25 covered; second pass on races, authorization, idempotency and
money written on the pull request; screenshots of Finance overview, a manual euro payout, a manual
DZD payout and the cancel confirmation.

### Phase 7: People, Administration and search

- Person profile: header as brief 12.2, existing tabs kept and loaded one at a time; sending and
  carrying clearly separated; account actions show their consequences.
- Administration: Staff & access, Business settings, System (health, jobs, email, storage,
  geography), Audit log, Technical records, AI helper (no wider access for the helper), Work email
  preferences.
- Global search in the header: people, tracking numbers, trips, disputes, payments, payouts,
  grouped by type, each group only for staff allowed to open that kind of record, no counts or hints
  for records they cannot open. Reuse `tracking_search.py` and the existing list searches. Never
  search evidence, ID contents, bank numbers or chat text.

Done when: brief scenarios 26–30 and 32 covered; search tests per role prove no unauthorised result
or count leaks; screenshots.

### Phase 8: quality pass

Run brief section 21's 33 scenarios (as tests where possible, the rest by rendering with
`tools/preview` seed data), check every role, keyboard use, focus, contrast, 1440 px and 390 px,
and remove any CSS, template or view that is no longer used. Update the AI helper knowledge
(`apps/admin_helper` knowledge notes) where console page names changed.

Done when: a table of the 33 scenarios with test name or screenshot for each; no unused template
or CSS rule left (grep evidence); final summary for Ismail in plain language.

---

## 7. Boundaries (from the brief, still true)

Do not: rewrite working business logic for a layout; widen any staff privilege; weaken or bypass
two-step; expose ID or payout documents, bank numbers or private chats; add a "force any status"
button; add bulk money operations; change dispute policy; create a second money calculation or a
second definition of outstanding work; show made-up numbers; remove an existing feature.

When something cannot be built safely as asked, stop and tell Ismail in plain words with a
recommended alternative.
