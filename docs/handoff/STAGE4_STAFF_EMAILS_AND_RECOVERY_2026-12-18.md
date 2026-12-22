# Staff emails and account recovery · 18 December 2026

Work on `codex/wassla-next`. Neither change authorizes a deployment, an app build or a live email.

## Keep these boundaries in the console

- [Member password reset](../PHASE_MEMBER_PASSWORD_RESET.md) (#226, `c92f5ccf`) treats staff like
  unknown addresses. Promotion also blocks earlier reset codes and pending reset mail. Staff
  recovery still belongs to the private console. Keep the authenticator step after recovery.
- [Work emails](../PHASE_IMMEDIATE_STAFF_ALERTS.md) (#229) follow the staff work list. Keep the
  personal choice on the overview, with immediate alerts and a daily summary as the Super Admin
  default. The console decides who can open and act on a case. Email carries only queue names,
  counts, waiting times and a link to the private console.

## Decisions for later changes

- The server catalogue can require staff approval for individual categories, such as Medicine.
  Collect payment first. Keep the paid parcel hidden until staff approve it. Rejection triggers a
  full refund. Add the review queue to the shared work list and immediate emails when building it.
- Group related settings clearly. Replace boolean checkboxes with accessible on/off switches.
  Give each switch a visible label, keyboard support, a visible focus indicator and a state
  screen readers can announce.

This change leaves category review, refunds, the settings redesign and staff recovery to their
own pull requests.
