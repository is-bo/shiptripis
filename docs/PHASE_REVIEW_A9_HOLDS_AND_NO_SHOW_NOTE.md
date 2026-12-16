# Release payout holds from the Stripe payout page and keep stuck payouts visible

The final combined review of A1–A8 found no money risk, but it found gaps in staff control over payout holds and one no-show route without a reason. This change closes them.

- **Stripe payout page.** Finance can now release a closed card chargeback's hold from the Stripe payout page, as the manual dinar page already allowed, under the same rule and with a reason.
- **Finance review holds.** "Hold for Finance review" records who placed it, and only that person can release it.
- **Reasons and own case.** Every hold release needs a reason (1–500 characters) in its audit row. Staff can no longer open or release a payout hold on their own case.
- **Work list.** The "Unresolved payout operations" row now also lists a Stripe request that crashed and is still committed after its lease, which a later hold had kept out of sight. Its next step warns that a Finance review hold stops automatic recovery.
- **Staff no-show route.** Recording a no-show through the staff data route now requires a note (1–255 characters), as the console and staff helper already did.
- **Mobile.** The mobile font-axis guard also catches double-quoted "wght".

Nothing here moves money, and there is no migration. PR #199 passed every check, Schema drift included.
