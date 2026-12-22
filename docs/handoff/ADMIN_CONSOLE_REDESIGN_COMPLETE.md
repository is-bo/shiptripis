# Staff console redesign

All eight phases merged into `codex/wassla-next` after [#246](https://github.com/is-bo/shiptripis/pull/246).
The work is ready for release planning. It has not been deployed. The redesign adds no migrations
or mobile client changes.

Start with the [33 scenarios and six demonstrations](../PHASE_ADMIN_CONSOLE_8_QUALITY.md)
and the [coverage of changes through #246](../admin-console/AUDIT_AND_PLAN.md#coverage-of-changes-through-246).
The phase notes link to original captures from local Django pages using synthetic records.
Earlier examples show the design at that phase. Use the final gallery for current layouts.

| Phase and evidence | What changed | Pull request | Merge |
| --- | --- | --- | --- |
| [Audit](../PHASE_ADMIN_CONSOLE_1_AUDIT.md) | 98 existing routes and 19 queues | [#247](https://github.com/is-bo/shiptripis/pull/247) | `a3584acf` |
| [Access](../PHASE_ADMIN_CONSOLE_2_ACCESS.md) | Sign-in, authenticator and password recovery | [#248](https://github.com/is-bo/shiptripis/pull/248) | `71244d22` |
| [Shell](../PHASE_ADMIN_CONSOLE_3_SHELL.md) | Overview, work email links and responsive navigation | [#249](https://github.com/is-bo/shiptripis/pull/249) | `b96268c1` |
| [Operations](../PHASE_ADMIN_CONSOLE_4_OPERATIONS.md) | Trips, deliveries, parcels and disruption by leg | [#250](https://github.com/is-bo/shiptripis/pull/250) | `baeef40c` |
| [Support](../PHASE_ADMIN_CONSOLE_5_SUPPORT.md) | Problems, disputes, verification and moderation | [#251](https://github.com/is-bo/shiptripis/pull/251) | `6721589d` |
| [Finance](../PHASE_ADMIN_CONSOLE_6_FINANCE.md) | Registers, manual payouts, refunds and reconciliation | [#252](https://github.com/is-bo/shiptripis/pull/252) | `753506e8` |
| [People](../PHASE_ADMIN_CONSOLE_7_PEOPLE.md) | Profiles, administration, settings and search | [#253](https://github.com/is-bo/shiptripis/pull/253) | `352bcbb5` |
| [Quality](../PHASE_ADMIN_CONSOLE_8_QUALITY.md) | Responsive fixes, access review and helper guidance | [#254](https://github.com/is-bo/shiptripis/pull/254) | `f1a641e3` |

## Decisions and review

- Staff can move from Overview or a work email to the right filtered queue. All 98 existing
  route names still resolve. Read-only search is the 99th. Five roles share the same workspace.
  Permissions and record access determine which results, links, evidence and actions are available.
  A job without a payout version requires all three viewing permissions to expose a payout reference.
- Trip, Delivery and Parcel are staff labels. Existing identifiers and export contracts stay intact.
  Only the current profile tab loads. The helper guide follows the visible navigation and existing
  role map. Search adds no helper task. The same approval and confirmation rules apply.
- The separate sign-in review covered private recovery, code reuse, session revocation, two-step
  verification and rollback. The finance review covered duplicate requests, races, stale versions,
  evidence and reversals. A simulated €60 correction moved the amount back to owed and a new
  payment settled it once. Reconciliation stayed balanced. The DZD instruction and euro obligation
  stay separate, as do TEST and LIVE.
- Luna implemented the application and regression tests. Astra led the audit and design, reviewed
  the changes, checked the integrated workflows and verified the merges. All 15 checks passed on
  each final implementation head, including Schema drift. The audit used the documentation filter.

## Mobile and accessibility evidence

See the [390 px settings](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-quality/view-settings-390.png),
[390 px audit](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-quality/view-audit-390.png) and
[verification comparisons](../PHASE_ADMIN_CONSOLE_8_QUALITY.md#verification-near-the-sidebar-change).
The browser pass covered seven widths from 360 to 1440 px, including 1024 and 1025 px.
Keyboard checks included navigation, search, wide tables and 14 settings switches in both positions.
The switches were measured for even knob clearance and vertical label alignment.
Real devices, assistive technology and the live private network remain unverified.

## Release work still requires separate approval

Carry forward the [pre-redesign release checks](FINAL_PRE_REDESIGN_2026-12-20.md#release-order).
No server inspection, activation, release, app build, real mail or real payment occurred here.

1. Check migration history and geography data. The earlier changes since #225 include
   `admin_panel` 0013–0014, `parcels` 0019–0024, `trips` 0018 and `finance` 0048.
   Release Django, the finance worker, the Go stream worker and the new app together. Verify
   private proxy restrictions, static assets, worker health and transactional mail.
2. Verify provider mode, Stripe and Connect webhooks, the payout keyring, restricted storage
   access and key rotation, mailbox monitoring, backups and restore, database roles, signing,
   timers and monitoring. Complete store, consent, privacy and legal checks.
3. Verify phone navigation, push, file selection and sign-in on actual devices, including iOS
   sign-in configuration. For a separately approved Android build, check Play Console and use
   the next unused version code, at least 7.
4. Simulate Boost checkout, approval, rejection and full refund with the new app. Once the app
   and server are live, staff turn on Medicine approval as the
   [release order](FINAL_PRE_REDESIGN_2026-12-20.md#release-order) describes. Keep Chargily DZD
   off at launch.
