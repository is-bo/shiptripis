# Wassla next phase

Integration branch `next-phase`, starting from `de7134c1`. A checkmark means the change is included here. Deployment, app releases and live configuration are outside this work.

## Round 4

- [x] Euro payment before Stripe payout setup (#142)
- [x] Staff refunds and dinar refund totals (#146)
- [x] Parcel and evidence privacy (#144)
- [x] Account verification and staff access (#143)
- [x] Recovery during service outages (#147)
- [x] Counteroffers and deadlines (#148)
- [x] Uploads, connection recovery, checkout and inbox (#145)
- [x] Payout delay and exchange rate safeguards (#149)
- [x] Repository and workflow safeguards (#150)
- [x] Parcel draft recovery and duplicate prevention (#151)
- [x] Traveler confirmation after a Boost reduction (#156)
- [x] Recipient email, route controls and payment messages (#154)
- [x] Back navigation from notifications (#152)
- [x] Rescheduled pickup, ticket review and trip cancellation (#153)
- [x] Replacement Stripe accounts and bank event ordering (#155)

## After Round 4

- [x] Refusal at pickup, incidents and parcel value claims without automatic money changes (#157)
- [x] Retention settings and automatic purge (#158)
- [x] Plan staged account deletion with limited access for open cases (#159)
- [ ] 19. EUR-only commercial payments — deferred by owner
- [ ] 20. Commercial route, customs and claim rules — deferred by owner

## Owner decisions on 2026-12-12

- Keep delivery photos, chat, payment evidence and contact details for at least 90 days after the last related case closes. Card cases also require 180 days from the last card payment. Open chargebacks and preservation orders protect the evidence. Keep required accounting records separate. Keep the existing 90 days from decision for ID and ticket photos.
- For deletion requests, hide the profile and stop new bookings immediately. Keep only access and evidence needed for open cases. Finish erasure when obligations close, subject to the retention rules above.
- Apply the remaining deposit to the delivery after a partial refund. On a €20 delivery, €3 remaining reduces the balance to €17.

## Review

Independent review of `a68299cf` complete. All 21 review items passed CI, including Schema drift, and are merged into `next-phase`. Staged deletion remains a plan only. Ready for independent review. No open owner questions. Nothing was merged to main or deployed.

- [x] 1. Staff refund identity and automatic returns (#162)
- [x] 2. Apply the remaining deposit after a partial refund (#163)
- [x] 3. Reopen bank checks and protect unsettled cases (#164)
- [x] 4. Keep payout confirmations valid through routine checks (#165)
- [x] 5. Allow incident reports during and after disputes (#166)
- [x] 6. Enforce the 90-day retention minimum (#167)
- [x] 7. Keep card evidence through the chargeback window (#168)
- [x] 8. Manage preservation orders in the console (#169)
- [x] 9. Keep held files from blocking cleanup (#170)
- [x] 10. Retain audited dinar payout details (#171)
- [x] 11. Bound identity photo uploads and decoding (#172)
- [x] 12. Freeze pickup at acceptance (#173)
- [x] 13. Keep one parcel draft open (#174)
- [x] 14. Sweep every payout and secure bank retries (#175)
- [x] 15. Verify Google identity again before deletion (#176)
- [x] 16. Protect legitimate sign-ins and retire old staff sessions (#177)
- [x] 17. Lock a dispute before accepting uploaded evidence (#178)
- [x] 18. Protect evidence access during settings failures (#179)
- [x] 19. Keep recipient email ownership private (#180)
- [x] 20. Explain photo and retention rules in all three languages (#181)
- [x] 21. Specify restricted account access and unresolved cases (#182)
