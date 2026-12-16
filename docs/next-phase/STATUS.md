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

## Added by Claude on 2026-12-13 (while Astra was paused)

- [x] Staff work emails (#185). Owner asked to be emailed when the console needs him. Read this before touching the files below.
  - What it does: `apps/admin_panel/staff_alerts.py` reads each staff member's work list (`worklist.work_items`, the overview page) and emails through the outbox (new kind `staff_alert`). Urgent email when an urgent item gets more rows than the last email reported, checked every 5 minutes, at most one per 30 minutes. Daily summary from 09:00 Africa/Algiers, none on empty days. Urgency is `worklist.py`'s own severity rules: change those, and the emails follow.
  - Who: active staff who can open the console (`view_dashboard`), each only their role's items. Each picks Off / Urgent only / Urgent and a daily summary on the console overview (card `#st-work-emails`, POST `admin/work-emails/`). Default is both.
  - Files: `apps/admin_panel/staff_alerts.py`, `StaffAlertSetting` in `apps/admin_panel/models.py`, `console_views.py` (`overview_context`, `staff_alerts` view), `console_urls.py`, `templates/admin/console/overview.html`, `_staff_alert` in `apps/notifications/outbox.py`, `OutboundMessage.Kind.STAFF_ALERT`, fr/ar `.po`/`.mo` (11 entries), `run_finance_worker.py` (calls `run_due()` each round inside its own `try`, so it never stops money jobs).
  - Migrations: `admin_panel 0012_staff_alerts` (new table `admin_panel_staff_alert_setting`), `notifications 0010_staff_alerts` (choices only). `schema.sql` re-exported. Renumber your own next migrations after these.
  - Keep: the email carries queue names, counts, waiting times and a console link only, never member or record data. Queue names stay in English (the console's page names). Tests: `apps/admin_panel/tests/test_staff_alerts.py`.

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

## Final review of 43436f93

- [x] 1. Require fresh email proof after repeated failed sign-ins and resets (#183)
- [x] 2. Require a stable request ID for every staff refund (#184)
- [x] 3. Verify all 14 checks on the combined branch (#186)
- [x] 4. Bound routine polling of confirmed bank settlements (#187)
- [x] 5. End chargeback protection after a loss (#188)
- [x] 6. Offer the incoming route in an existing parcel form (#189)

## Review of 52126f36 (taken over by Claude from Astra on 2026-12-14)

Eight problems from the latest independent review, plus A9 for the four follow-ups of the final combined review. One PR each into `next-phase`.

- [x] A1. Keep pending payout deadlines when the sweep runs (#191)
- [x] A5. Recover the agreed pickup of older deals at funding (#192)
- [x] A7. Refresh a replacement payout account before the traveler confirms (#195)
- [x] A4. Release closed chargeback holds for retention and audited staff clearance (#194)
- [x] A2. Keep unknown payouts unknown after a credentials error (#193)
- [x] A3. Surface bank payouts Stripe created but we could not bind (#196)
- [x] A6. Apply the member no-show window to staff (#197)
- [x] A8. Merge the mobile design system with Bold Text intact (#190)
- [x] A9. Release payout holds from the Stripe payout page and keep stuck payouts visible (#199)
