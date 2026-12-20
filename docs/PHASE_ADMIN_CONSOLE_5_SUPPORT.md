# Staff console 5 · Support and Trust & safety

Based on #250. Luna implemented the screens, guards and regression tests. Astra reviewed the diffs, cross-screen states, access boundaries, phone layouts and focused checks.

## What staff can do

| Scenario | Workflow and evidence |
| --- | --- |
| 10 | Problems show the reported stage, current delivery and next staff step. Acknowledging and closing a report are separate from a no-show decision. The console uses the existing eligibility window, party, note and audit with an explicit confirmation. The helper retains its own confirmation. See test_l9a_problems, test_incident_console and test_l16_equivalence. |
| 11–12 | A dispute connects the claim, authorized evidence, people, delivery, notes and timeline. Preview shows the existing allocation without moving money. The recorded split and actual refund or payout status appear separately. Support cannot resolve a dispute or open private evidence. See test_console_dispute, ConsoleDisputeFinanceTests and test_sec_media_retention. |
| 13–15 | ID and ticket facts appear beside evidence, with evidence before decisions on phones. Filters and page survive a decision. Next waiting item is a link, excluding the current and own records. Existing approval, rejection, new upload, leg revision and evidence controls remain. See test_l6a_verification_inbox, ConsoleVerificationTests and ConsoleDeletedKycTests. |
| 16 | Payout identity checks keep the assigned reviewer, legal name attestation and scope. Only an eligible reviewer gets document previews here. The next link uses the reviewer's remaining assignments. Finance decides the payout method separately. See test_phase_j64_payout_review. |
| 17–18 | Moderators return to filtered queues and can open another waiting report. Service checks also refuse their own cases. Existing authorized moderator detail retains the reported context and reporter details. No expansion to other roles or member views. Reported profiles link to existing photo moderation when permitted. Deletion links open People. See test_a2_listing_reports, test_store_report_block and test_l13a_reviews. |

## Paid parcel walkthrough

The same authorized Overview and immediate email action opened `/admin/marketplace/requests/?status=pending_approval`. The seeded queue had two parcels. The parcel with Clothing and Medicine contributed one item. The console showed three garments at 1.25 kg and €65 total and one medicine at 0.75 kg and €35 total. Those are line totals. The posting payment was €25. The medicine rule was simulated in a rolled-back local transaction. The original category trigger is not stored separately, so the page labels current rules separately from the saved declaration.

- Follow **overview → approvals → review → viewed → approved same** below. An audited proof open and explicit approval published the parcel. The next link did not approve another parcel. Settings-only access to review, proof and approval was denied.
- Follow **refund pending → refunded same** for a different rejected parcel. The same €25 refund progressed from pending to succeeded through the simulated gateway. No live calls. See test_parcel_review and test_parcel_proof_review.

## Verification and limits

Local PostgreSQL runs included 14 dispute checks, 35 problem checks, 28 paid-review checks, 13 chat and review checks, 12 listing console checks, 42 verification and helper checks and 13 payout-method checks. Further focused runs covered 23 incident and retention checks and 22 integration checks plus four subtests. Runs overlap. Pinned Ruff, Django system checks and diff checks passed.

Local browser checks covered 360, 390 and 1440 px, with intermediate width checks at 768, 1025 and 1280 px. Verified focus, disclosure keyboard operation, wrapping, authorization, unavailable evidence and desktop versus mobile document order. Synthetic data and document stand-ins only. No device, real storage, email or provider verification. No migration, switch change or deployment. Keep live proof and approval activation off pending compatible clients and separate approval.

## Gallery

| Page | Desktop | Mobile |
| --- | --- | --- |
| disputes | [1440 px](screenshots/admin-support/disputes-1440.png) | [390 px](screenshots/admin-support/disputes-390.png) |
| dispute | [1440 px](screenshots/admin-support/dispute-1440.png) | [390 px](screenshots/admin-support/dispute-390.png) |
| dispute preview | [1440 px](screenshots/admin-support/dispute-preview-1440.png) | [390 px](screenshots/admin-support/dispute-preview-390.png) |
| problems | [1440 px](screenshots/admin-support/problems-1440.png) | [390 px](screenshots/admin-support/problems-390.png) |
| problem | [1440 px](screenshots/admin-support/problem-1440.png) | [390 px](screenshots/admin-support/problem-390.png) |
| no show | [1440 px](screenshots/admin-support/no-show-1440.png) | [390 px](screenshots/admin-support/no-show-390.png) |
| no report | [1440 px](screenshots/admin-support/no-report-1440.png) | [390 px](screenshots/admin-support/no-report-390.png) |
| overview | [1440 px](screenshots/admin-support/overview-1440.png) | [390 px](screenshots/admin-support/overview-390.png) |
| approvals | [1440 px](screenshots/admin-support/approvals-1440.png) | [390 px](screenshots/admin-support/approvals-390.png) |
| review | [1440 px](screenshots/admin-support/review-1440.png) | [390 px](screenshots/admin-support/review-390.png) |
| viewed | [1440 px](screenshots/admin-support/viewed-1440.png) | [390 px](screenshots/admin-support/viewed-390.png) |
| approved same | [1440 px](screenshots/admin-support/approved-same-1440.png) | [390 px](screenshots/admin-support/approved-same-390.png) |
| refund pending | [1440 px](screenshots/admin-support/refund-pending-1440.png) | [390 px](screenshots/admin-support/refund-pending-390.png) |
| refunded same | [1440 px](screenshots/admin-support/refunded-same-1440.png) | [390 px](screenshots/admin-support/refunded-same-390.png) |
| kyc | [1440 px](screenshots/admin-support/kyc-1440.png) | [390 px](screenshots/admin-support/kyc-390.png) |
| ticket | [1440 px](screenshots/admin-support/ticket-1440.png) | [390 px](screenshots/admin-support/ticket-390.png) |
| kyc decided | [1440 px](screenshots/admin-support/kyc-decided-1440.png) | [390 px](screenshots/admin-support/kyc-decided-390.png) |
| assigned | [1440 px](screenshots/admin-support/assigned-1440.png) | [390 px](screenshots/admin-support/assigned-390.png) |
| identity | [1440 px](screenshots/admin-support/identity-1440.png) | [390 px](screenshots/admin-support/identity-390.png) |
| message | [1440 px](screenshots/admin-support/message-1440.png) | [390 px](screenshots/admin-support/message-390.png) |
| rating | [1440 px](screenshots/admin-support/rating-1440.png) | [390 px](screenshots/admin-support/rating-390.png) |
| listing | [1440 px](screenshots/admin-support/listing-1440.png) | [390 px](screenshots/admin-support/listing-390.png) |
| kyc unavailable | [1440 px](screenshots/admin-support/kyc-unavailable-1440.png) | [390 px](screenshots/admin-support/kyc-unavailable-390.png) |
| ticket unavailable | [1440 px](screenshots/admin-support/ticket-unavailable-1440.png) | [390 px](screenshots/admin-support/ticket-unavailable-390.png) |
| before disputes | [1440 px](screenshots/admin-support/before-disputes-1440.png) | [390 px](screenshots/admin-support/before-disputes-390.png) |
| before dispute | [1440 px](screenshots/admin-support/before-dispute-1440.png) | [390 px](screenshots/admin-support/before-dispute-390.png) |
| before problem | [1440 px](screenshots/admin-support/before-problem-1440.png) | [390 px](screenshots/admin-support/before-problem-390.png) |
| before no show | [1440 px](screenshots/admin-support/before-no-show-1440.png) | [390 px](screenshots/admin-support/before-no-show-390.png) |
| before review | [1440 px](screenshots/admin-support/before-review-1440.png) | [390 px](screenshots/admin-support/before-review-390.png) |
| before kyc | [1440 px](screenshots/admin-support/before-kyc-1440.png) | [390 px](screenshots/admin-support/before-kyc-390.png) |
| before ticket | [1440 px](screenshots/admin-support/before-ticket-1440.png) | [390 px](screenshots/admin-support/before-ticket-390.png) |
| before identity | [1440 px](screenshots/admin-support/before-identity-1440.png) | [390 px](screenshots/admin-support/before-identity-390.png) |
| before message | [1440 px](screenshots/admin-support/before-message-1440.png) | [390 px](screenshots/admin-support/before-message-390.png) |
| before rating | [1440 px](screenshots/admin-support/before-rating-1440.png) | [390 px](screenshots/admin-support/before-rating-390.png) |
| before listing | [1440 px](screenshots/admin-support/before-listing-1440.png) | [390 px](screenshots/admin-support/before-listing-390.png) |
