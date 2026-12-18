# Paid parcel approval server handoff

This change follows the catalogue in #230 and work emails in #229 on `codex/wassla-next`. See [the phase record](../PHASE_PAID_PARCEL_APPROVAL.md) for the API and refund behavior.

- The migrations are parcels 0021 and 0022 and finance 0048. Seeded children inherit their parent’s rule. All seeded categories still resolve to off.
- Refresh sender pricing and the payment order after payment or a decision. `requires_approval` records the requirement. `pending_approval` means staff have not decided yet.
- Keep category controls off until the private evidence and weight rules and their client flows are ready. This server stage includes neither the editor nor mobile changes.
- Use simulated payments only. The GitHub gate includes schema drift. No live transactions or deployment.
