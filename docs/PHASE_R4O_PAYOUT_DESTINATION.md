# Replacing a retired payout account

[The revised brief](next-phase/PAYOUT_MOVE.md) was written before implementation. This follows the staff refund safeguards in #146.

## Traveler and Finance

Only the owner sees a replacement on the payout detail. The server checks the funded EUR instruction, retired account, current method and new account. The platform, environment and traveler must agree. Readiness must be recent. The app shows a masked destination. Two taps on the same version record one confirmation. Finance sees the exact confirmation, needs both review permissions and must give a reason. Neither party may approve their own case.

The service locks the trip and member before the financial rows, rechecks all conditions and preserves the funding snapshot. It releases only allocations tied to a local prepared attempt. It reruns the source planner after releases in the same transaction. A shortfall rolls everything back. Committed, uncertain and bank work are excluded. The ordinary eligibility check or settlement review can rearm a worker. Approval itself never contacts Stripe. Account retirement rechecks the payouts after obtaining the account lock. A stale worker cannot overwrite a newer instruction with an old refusal.

## Bank updates

Callbacks, reconciliation and provider responses share a transition check. Every observation must match the payment, account, environment, amount and destination. Estimated arrival dates never determine order. A return requires a verified failure transaction. A failure received first needs earlier status evidence from the signed record or connected account history. Ambiguous results stay open for reconciliation. A return preserves the prior settlement, reverses the bank allocation once and leaves the transfer intact.

## Verification

Local coverage includes an owner confirmation followed by staff approval, refusal for either party reviewing their own payout, obsolete decisions, split funding, return evidence and reversed callback order. Mobile layouts were checked at 360 pixels in English, French and Arabic. The English staff console was checked at that width with English and Arabic browser settings. Tests use synthetic data and fake payment providers. This change does not activate live payments.
