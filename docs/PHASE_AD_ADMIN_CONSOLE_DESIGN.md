# Phase AD: the staff console in its new design

Approved by Ismail on 2026-12-23 ("Wassla admin: all screens"). The whole console was redrawn in the app's
ivory and navy. Only the look and the words change: the addresses, rights, two-step checks, confirmations,
required reasons and audit records are those of `main`. No migration, no deployment.

## How it is built

- **One look** (`static/shiptrip/console.css`, `console.js`). Every page extends `admin/console/base.html`;
  sign-in, two-step, recovery and invitation pages extend the page with the dotted Earth. `admin.css` keeps
  only Django's own raw screens (Technical records).
- **One set of parts** (`templates/admin/console/_*.html`, `apps/core/templatetags/console.py`,
  `apps/core/console_icons.py`): list, cell, tabs, filters, question over a page (`_ask.html`), next step,
  avatar, icon, flag, `when`/`clock`.
- **One menu** (`console_menu.py`): what a role may open, its sections and what waits in each. All menu counts
  are one database statement (`worklist.counts`).
- **Page builders**: `console_delivery`, `console_requests`, `console_trips`, `console_dispute_page`,
  `console_support_page`, `console_people`, `console_payout_detail`, `console_settings`, `console_staff`,
  `console_start` (overview), `console_records` (linked records).
- **Time**: everything under `/admin/` is shown and typed in Algeria time (`ConsoleTimeMiddleware`). Stored
  times stay UTC. The finance reporting day stays Europe/Paris and exports stay whole UTC days, both said on
  the page.
- **Payout words**: `_payout_state` in `console_views.py` is the one place that says where a payout stands;
  the four payout lists and "Behind a figure" use it.

## What behaves differently

- The payment page offers a refund only when the server would accept it (own payment, money already used for a
  delivery, money already going back). Before, it offered refunds that were then refused.
- Finance overview: euro payouts by hand say "Not totalled here" (the server totals dinars only there). It
  said "Not applicable".
- "By hand" opens on the open work; "By Stripe" lists only Stripe payouts, and older payouts without a stored
  method are counted and linked. Its "Ready" tab no longer fails.
- "Behind a figure" opened without a figure shows "Owed to travelers". The ledger's search box, which did
  nothing, is gone.
- Traveler names on the payout and accounting lists need `view_payouts`; without it a row says TR-n.
- Approving a payout method over a name difference is one page with a required tick, not a dialog.
- "Remove photo" is on the person's overview and public profile.
- Work emails and the AI helper have their own pages instead of cards on the overview.

## Not changed, worth a later fix

- Trying a stopped email job again marks it done without sending the email (`notifications/outbox.py`). The page
  warns about it.
- Only the data-retention form checks that nobody else saved first; other settings can overwrite a value a
  colleague has just saved.
- A person's Activity tab shows reward and boost amounts to roles without finance rights.
- "Mark payout paid" on very old payouts is offered and always refused by the server.
- A payment for posting whose parcel awaits approval still shows the refund button; the server refuses it.
- The largest default Boost the settings accept is €1,000,000.

## Checked

- 108 addresses, opened and posted to as each of the five roles, on `main` and on this branch, on two databases:
  same answers. The only differences are the page people land on after "Work emails", "AI helper" and staff
  actions, and a link to an unknown invitation, which now says not found.
- Every call that writes (payments, refunds, payouts, holds, disputes, staff, settings) has the same arguments as
  on `main`.
- Every page in a real browser at 1440 and 390 px, the main ones in dark and as each role: no error, no sideways
  scroll. Not checked: a real phone, the live server, live Stripe.

## Existing tests that changed, and why

58 test files, 2,471 lines added and 722 removed. No test was skipped or dropped; a few were renamed because the
thing they name moved ("card" became "page"). Query ceilings are the ones of `main`.

| Kind of change | Where |
| --- | --- |
| New words or markup for the same fact (a button's name, a tag's class, a heading) | most of the 58 files; where a word alone proved little, the test now looks for the form's own value or address |
| One menu line a subject, with tabs, instead of a menu line a page | `test_console_shell`, `test_phase8d_console`, `test_phase8fh52_finance_operator_ux`, `test_l6a_verification_inbox` |
| Work emails and the AI helper have their own page | `test_l15_keys`, `test_l15_api`, `test_staff_alerts`, `test_l16_confirm` |
| Settings are one page a subject | `test_console_settings`, `test_retention_settings`, `test_admin_surface` |
| Payout stages: "Open / To send / Being sent / Sent, not confirmed / Paid" and the shared state words | `test_phase8fh51_finance_dashboard`, `test_phase8fh52_finance_operator_ux`, `test_manual_eur_console` |
| Traveler names shown to those who may open payouts, `TR-n` to others | `test_phase8fh52_finance_operator_ux`, `test_phase8fh51_finance_dashboard` |
| A question asked on its own page state instead of a dialog in every page | `test_parcel_review`, `test_phase_j64_payout_review`, `test_preservation`, `test_r4_staff_access` |
| Two lists and the overview may hold a table | `test_phase8fh52_finance_operator_ux` |

About 80 new tests cover the lists, the counts, the menu, what each role sees, and refunds that must not be offered.
