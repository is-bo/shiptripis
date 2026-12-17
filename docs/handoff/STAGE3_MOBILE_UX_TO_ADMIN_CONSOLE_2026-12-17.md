# Handoff: mobile UX redesign (stage 3) to admin console redesign (stage 4), 2026-12-17

For the lead of the admin console redesign. Read `CLAUDE.md` and `docs/PHASE_UX_REDESIGN.md` first.

## Where things stand

- The mobile UX redesign is merged into `main` in five pull requests: phase 1 navigation (#214),
  phase 2 trip dashboard, parcel workspace and delivery screen (#215), phase 3 fixed-price offers,
  payments and handovers (#216), phase 4 messages, notifications, profile, discovery and problems
  (#217) and phase 5 QA (the pull request that adds this file). Nothing is deployed and no app build was made. The single final
  deploy waits for the admin console and for Ismail (passphrase popup on his PC).
- Every decision the mobile lead took is in `docs/PHASE_UX_REDESIGN.md` ("Decisions taken by the
  lead" and one record per phase).

## The brief

Ismail's brief is his chat message of 2026-12-16 21:06 UTC (project chat, message id
`cmsg_01RarBx7U8quQjusLrHDb17n66N4kxSJtGbWtx4uEPJAmf`). It is guidance, not a specification: audit
first (its section 23 lists the deliverables expected before building), challenge anything that
conflicts with real admin needs or security. Ismail added (2026-12-16): reuse the app's design
tokens, adapted for a dense desktop layout.

## Product facts the console must reflect (changed since the brief was written)

The brief predates stage 2 and parts of it describe the old rules. Build to these instead:

- **Fixed price** (PR #213, CLAUDE.md invariant): the sender pays the full price before the parcel
  is published; no negotiation, counter-offer, traveler-listed price or deposit. The brief's
  "Negotiation and agreed terms", "Counter-offers", "Bookings awaiting funding" and "Applicable
  deposits" become: the posting payment, the traveler's ask (accepted / declined / expired /
  withdrawn) and the frozen terms. After acceptance only a **Boost** added after posting can still be
  due (`Deal.Status.PAYMENT_REQUIRED`); the app words it "Boost still to pay". Ismail's later todo:
  a Boost should be paid before it is applied (not built; raise it before launch).
- **Deadline passed**: the sender extends the deadline or gets a full refund, automatic after 7 days
  (`finance.jobs.EXPIRED_REQUEST_CHOICE_WINDOW`).
- **Currencies**: a traveler carries a paid parcel only if paid in its currency. **Chargily (dinar)
  is disabled at launch** (Ismail 2026-12-17): the manual DZD payout workspace must keep working
  but is not a launch-day path. Manual **euro** payouts by staff exist for UAE, Türkiye, China,
  Qatar, Saudi Arabia, Morocco and Tunisia (stage 1); they deserve the same "who / how much / why /
  is settlement permitted / what to do / done?" layout the brief asks for DZD.
- **Early arrival** confirm/refuse was removed; "I landed" is only possible after departure.
- Fifteen launch countries (CLAUDE.md).

## Words: use the app's vocabulary

The app now says: **Trip** (journey), **Delivery** (deal), **Parcel** (request; the brief's
"Parcel listing" is fine in the console), **Request to carry** / **ask** (offer; there is no
negotiation), **Identity check** (KYC), **Tracking number** (never a record id on member surfaces),
"You're sending" / "You're carrying" for the two sides. Delivery stages shared by every surface come
from one reading, `mobile/lib/features/common/next_step.dart`: awaiting confirmation (recipient or
Boost missing), to collect, in the traveler's possession, delivered, issue, closed. The console's
delivery list and trip "Deliveries" tab should group the same way so staff and members describe a
delivery identically. The mobile trip dashboard (Deliveries grouped by stage, issues first, a stop
filter on multi-stop trips) is the model for the brief's section 8.4.

## Design tokens to reuse

Source of truth: `mobile/lib/design/tokens.dart` and `typography.dart` (Astra's #190 look; keep it).

- Fonts: **Fraunces** for headings, **DM Sans** for UI text, **Noto Sans Arabic** for Arabic. The
  font files already ship with the app; serve the same families to the console.
- Colours: navy `#042D49` and midnight `#021E33` (sidebar), sand `#FDFBF7` to `#D5CCB9` (workspace
  background and borders), ink `#0E1F2C` to `#A9B3BD` (text), emerald (confirmed), amber (waiting),
  clay (action required), rust (blocked or failed). The brand yellow is the Send tile accent on Home;
  use it sparingly, as the brief says.
- Status always has an icon or word as well as a colour (the app's `StatusPill`).

## Server projections added during stage 3 (reuse them)

- Deal list rows and the deal detail: `counterparty {id, name, photo}`, `parcel {title, category,
  weight_kg}` (`apps/parcels/projection.py`), `pickup_city`, `delivery_city`, `open_issue`
  (`Exists` annotations). The deal detail adds `counterparty.public_profile_id`, published only while
  the profile is visible and the `profiles_enabled` switch is on
  (`apps/discovery/profiles.is_visible`, `profiles_enabled_in`).
- Chat thread rows: `viewer_role`, `parcel`, cities, `counterparty_profile_id` (same rule, never for a
  blocked pair).
- Find travelers: the request block carries the sender's own `title` and `category`.
- Push titles and bodies carry no names, cities, amounts or codes.

## Open items found during stage 3 (not built)

- Arabic screens show city names as the server stores them (often Latin script); localized place
  names per viewer would need a server change.
- Ismail's Boost-before-applying todo (above).
- Real-user usability testing was skipped by instruction; the section 20 scenarios run as widget
  tests (`mobile/test/ux_scenarios_test.dart`).

## Environment notes for a cloud lead

Flutter 3.47.1 from the tarball in `/opt/flutter`; backend env in
`/mnt/project-files/deepseek-cloud/backend-env.sh`; Postgres via `initdb` in `/tmp/pg`; DeepSeek
workers via `/mnt/project-files/deepseek-cloud/ds-claude.sh` with
`--permission-mode acceptEdits --allowedTools "Bash Edit Write Read Glob Grep MultiEdit TodoWrite Task"`
(root cannot skip permissions). Worker briefs used for stage 3 are in
`/mnt/project-files/ux-redesign/briefs/`. Use `python -m ruff` (pinned), not a newer ruff on PATH.
