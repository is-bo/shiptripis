# Before the console redesign · 19 December 2026

The [progress board](../WASSLA_L_SERIES_PROGRESS.md#board) lists the ten changes in PRs
#226–#235, their merge commits and phase records. They are together on `codex/wassla-next`
at `2a9417c1`. No deployment, restart, app build or live setting change was made for this batch.
**Ismail must approve each of those actions separately at the time.**

## Release dependencies

1. **Server first.** Include the Django server, finance worker and Go stream worker. Apply
   `admin_panel` 0013, `parcels` 0019–0024, `trips` 0018 and `finance` 0048 in migration dependency order.
   Verify the schema and worker versions. The [finance worker](../PHASE_IMMEDIATE_STAFF_ALERTS.md)
   now checks for new cases each pass. The previous urgent-and-daily choice becomes immediate
   plus daily for superusers and the Super Admin group. Off and Urgent only stay unchanged.
2. **App.** Verify the next unused Android version code in Play Console before building.
   [The app version](../../mobile/pubspec.yaml) is `1.0.5+6`, so use **7 or higher**. The
   [Boost checkout](../PHASE_BOOST_APP.md) and [parcel picker](PARCEL_PICKER.md) depend on the
   corresponding server changes. Verify both flows with simulated payments before release.
3. **Category activation.** Keep approval and proof requirements off until compatible clients
   can upload proof and display review states, and Ismail approves activation. Required proof
   comes before payment and forces review. A [flagged parcel](../PHASE_PAID_PARCEL_APPROVAL.md)
   stays private after payment until staff approve it. Rejection starts a full refund including
   fees. Dinar refunds still need staff settlement.

## Deferred console work

The [full redesign](ADMIN_CONSOLE_REDESIGN_FOR_CODEX.md) remains pending. Carry forward these
decisions when it begins.

- Group related settings and use labeled on/off switches with keyboard support, visible focus
  and state announcements for screen readers.
- Keep staff password recovery in the private console. Retain the authenticator step, end other
  sessions and audit successful resets. [Public reset](../PHASE_MEMBER_PASSWORD_RESET.md)
  already excludes staff.
- Allow cancellation only for unsent manual payouts. Require a fresh two-factor check and a
  reason. Record the reversal in the audit log and return the amount to **owed**. Exclude
  Stripe payouts, dispute-frozen payouts and the operator’s own cases.

## Addendum · 19 December 2026

[Product descriptions](PRODUCT_DESCRIPTIONS.md) (#237) and
[trip product preferences](TRIP_PRODUCT_PREFERENCES.md) (#238) also merged into
`codex/wassla-next`, now at `8bf85674`. The migration list above adds `trips` 0018. No deployment,
live change or app build was made for these changes, and the release needs above still apply.
