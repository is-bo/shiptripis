# Wassla next phase

Integration branch `next-phase`, starting from `de7134c1`. A checkmark means the change is included here. Deployment, app releases and live configuration are outside this work.

## Round 4

- [x] Euro payment before Stripe payout setup (#142)
- [ ] Staff refunds and dinar refund totals
- [x] Parcel and evidence privacy (#144)
- [x] Account verification and staff access (#143)
- [x] Recovery during service outages (#147)
- [x] Counteroffers and deadlines (#148)
- [x] Uploads, connection recovery, checkout and inbox (#145)
- [x] Payout delay and exchange rate safeguards (#149)
- [x] Repository and workflow safeguards (#150)
- [ ] Parcel draft recovery and duplicate prevention
- [ ] Traveler confirmation after a Boost reduction
- [x] Recipient email, route controls and payment messages (#154)
- [x] Back navigation from notifications (#152)
- [ ] Rescheduled pickup, ticket review and trip cancellation
- [ ] Replacement Stripe accounts and bank event ordering

The [revised payout brief](https://github.com/is-bo/shiptripis/pull/155) is ready. Implementation follows the refund safeguards in #146.

## After Round 4

- [ ] Refusal at pickup, incidents and parcel value claims without automatic money changes
- [ ] Retention settings and automatic purge
- [ ] Plan staged account deletion with limited access for open cases
- [ ] Stripe and EUR only for commercial payments (off)
- [ ] Directional route, customs and commercial claim rules (off)

## Owner decisions on 2026-12-12

- Keep delivery photos, chat, payment evidence and contact details until 90 days after the last linked delivery, dispute, refund or payout closes. Keep required accounting records separate. Keep the existing 90 days from decision for ID and ticket photos.
- For deletion requests, hide the profile and stop new bookings immediately. Keep only access and evidence needed for open cases. Finish erasure when obligations close, subject to the retention rules above.

## Open decisions

Commercial routes and claim limits still need approval before activation.
