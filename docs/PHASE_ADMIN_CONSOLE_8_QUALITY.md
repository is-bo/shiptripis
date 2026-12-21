# Staff console 8 · Quality and workflow checks

## The 33 scenarios in the owner’s brief

Each pair links to original seeded browser captures. Test references identify the controls exercised across the phase PRs. A screenshot alone cannot prove access control, financial correctness or concurrency.

| # | Scenario | Check | Evidence |
| --- | --- | --- | --- |
| 1 | Super Admin opens the console and identifies urgent work immediately. | Super Admin sees urgent work before routine queues. test_console_overview exercises missing sources and the single worklist pass. | [Desktop](screenshots/admin-shell/overview-1440.png) · [Phone](screenshots/admin-shell/overview-390.png) |
| 2 | A staff member sees only authorized destinations and records. | ConsoleShellTests and test_console_search check five roles. Losing a role also removes results and protected links. | [Desktop](screenshots/admin-people/support-search-1440.png) · [Phone](screenshots/admin-people/support-search-390.png) |
| 3 | Staff open a work queue and return without losing filters. | The local directory round trip preserved the search, deletion status and page through the profile, role and state filters. Parcel review and verification have separate filtered returns. | [Desktop](screenshots/admin-people/active-1440.png) · [Phone](screenshots/admin-people/active-390.png) |
| 4 | A sender contacts support using a tracking reference. | Enter the sender’s tracking number. StaffSearchTests and test_console_search check exact references and partial misses. | [Desktop](screenshots/admin-people/search-1440.png) · [Phone](screenshots/admin-people/search-390.png) |
| 5 | Staff locate the corresponding delivery and understand its current situation. | The delivery explains the current stage and what needs action. See test_console_delivery. | [Desktop](screenshots/admin-operations/delivery-1440.png) · [Phone](screenshots/admin-operations/delivery-390.png) |
| 6 | Staff navigate from a delivery to its sender, traveler and associated trip. | Follow authorized links to the sender, traveler and trip from the delivery. The people profiles keep their own tab permissions. | [Desktop](screenshots/admin-operations/delivery-tracking-1440.png) · [Phone](screenshots/admin-operations/delivery-tracking-390.png) |
| 7 | A traveler has several deliveries associated with one trip. | Trip 16 groups three associated deliveries by stage. test_console_trip checks membership through the actual trip. | [Desktop](screenshots/admin-operations/trip-1440.png) · [Phone](screenshots/admin-operations/trip-390.png) |
| 8 | Staff identify which deliveries are affected by a travel disruption. | The first leg carries the camera and documents. Each leg has 4 kg reserved. Free capacity is 8 kg and 4 kg respectively. | [Desktop](screenshots/admin-operations/leg-one-1440.png) · [Phone](screenshots/admin-operations/leg-one-390.png) |
| 9 | A problem affecting one parcel does not obscure unrelated deliveries. | The camera issue follows its delivery. The lens only uses the second leg. It stays independently visible. | [Desktop](screenshots/admin-operations/leg-two-1440.png) · [Phone](screenshots/admin-operations/leg-two-390.png) |
| 10 | Staff review a no-show report using the existing specialized workflow. | Use the dedicated decision with its time window and confirmation. test_l9a_problems and test_incident_console also cover the separate problem path. | [Desktop](screenshots/admin-support/no-show-1440.png) · [Phone](screenshots/admin-support/no-show-390.png) |
| 11 | Staff review a formal dispute and its authorized evidence. | Authorized staff see evidence and a proposed allocation. Preview leaves the dispute undecided. See test_console_dispute. | [Desktop](screenshots/admin-support/dispute-preview-1440.png) · [Phone](screenshots/admin-support/dispute-preview-390.png) |
| 12 | An unauthorized staff member cannot perform a financial resolution. | ConsoleDisputeFinanceTests and test_console_dispute enforce the staff role and own-case controls. The financial execution state remains distinct. | [Desktop](screenshots/admin-support/dispute-1440.png) · [Phone](screenshots/admin-support/dispute-390.png) |
| 13 | Staff approve or reject an identity submission. | ConsoleVerificationTests exercise identity decisions. Compare the handled state and unavailable document in the [support gallery](PHASE_ADMIN_CONSOLE_5_SUPPORT.md#gallery). | [Desktop](screenshots/admin-support/kyc-1440.png) · [Phone](screenshots/admin-support/kyc-390.png) |
| 14 | Staff move to the next pending verification record. | test_l6a_verification_inbox covers the waiting queue. The next link skips the current record and performs no decision. | [Desktop](screenshots/admin-support/kyc-decided-1440.png) · [Phone](screenshots/admin-support/kyc-decided-390.png) |
| 15 | Staff review travel proof in the correct trip context. | The proof belongs to the trip and relevant leg revision. The unavailable state offers no false successful preview. | [Desktop](screenshots/admin-support/ticket-1440.png) · [Phone](screenshots/admin-support/ticket-390.png) |
| 16 | Staff handle an assigned payout identity check. | The assigned payout identity reviewer sees their own check. The payout method decision is separate. | [Desktop](screenshots/admin-support/identity-1440.png) · [Phone](screenshots/admin-support/identity-390.png) |
| 17 | Staff review reported listings, messages and reviews. | The [moderation examples](PHASE_ADMIN_CONSOLE_5_SUPPORT.md#gallery) include a listing, reported message and rating. See test_a2_listing_reports and test_l13a_reviews. | [Desktop](screenshots/admin-support/listing-1440.png) · [Phone](screenshots/admin-support/listing-390.png) |
| 18 | Private conversation content remains protected. | test_store_report_block covers reported context. Chat content stays outside global search and the helper. | [Desktop](screenshots/admin-support/message-1440.png) · [Phone](screenshots/admin-support/message-390.png) |
| 19 | Staff locate and investigate an unresolved payment. | Open an unresolved attempt and compare the provider amount with the order. FinanceOperationsTests cover the review path. | [Desktop](screenshots/admin-finance/investigate-1440.png) · [Phone](screenshots/admin-finance/investigate-390.png) |
| 20 | Staff review an authorized refund operation. | Review a completed €25 return and its original attempt. Confirmation, manual settlement and provider completion have separate states. | [Desktop](screenshots/admin-finance/refund-1440.png) · [Phone](screenshots/admin-finance/refund-390.png) |
| 21 | Staff review a manual DZD payout and understand all blocking requirements. | Compare 15,600 DZD with €60 at the saved rate. Check method, identity, hold, evidence and confirmation before settlement. | [Desktop](screenshots/admin-finance/processing-1440.png) · [Phone](screenshots/admin-finance/processing-390.png) |
| 22 | A duplicate settlement attempt remains prevented. | The missing bank attestation left the attempt unchanged. test_manual_cancel_guard and the PostgreSQL race tests cover repeats, stale versions and concurrent actions. | [Desktop](screenshots/admin-finance/cancel-refused-1440.png) · [Phone](screenshots/admin-finance/cancel-refused-390.png) |
| 23 | TEST and LIVE operations cannot be accidentally mixed. | test_finance_registers and SystemConsoleTests check selected environment and restricted actions. A foreign payment attempt is also excluded from default search. | [Desktop](screenshots/admin-finance/register-1440.png) · [Phone](screenshots/admin-finance/register-390.png) |
| 24 | EUR and DZD amounts remain clearly distinguished. | Provider units use their own currency and exponent. The euro obligation remains separate from DZD settlement. | [Desktop](screenshots/admin-finance/payment-1440.png) · [Phone](screenshots/admin-finance/payment-390.png) |
| 25 | Reconciliation problems remain visible and accurately described. | The operator discrepancy test raises a difference. Reversal and repayment examples show reconciliation returning to the same totals. | [Desktop](screenshots/admin-finance/reconciliation-1440.png) · [Phone](screenshots/admin-finance/reconciliation-390.png) |
| 26 | Staff review an account deletion request with outstanding obligations. | An authorized account reviewer sees the deletion reference and current blockers. The account action preview names outstanding work. | [Desktop](screenshots/admin-people/person-1440.png) · [Phone](screenshots/admin-people/person-390.png) |
| 27 | Staff permissions change and unauthorized access is revoked. | Recovery preserved the Finance role and required the authenticator. A later role change removed old session, search, detail and action access. | [Desktop](screenshots/admin-people/access-review-1440.png) · [Phone](screenshots/admin-people/access-review-390.png) |
| 28 | Audit history remains accurate for sensitive decisions. | The owner’s change was audited. Catalogue writes have separate before and after checks. Invalid confirmation caused no write. | [Desktop](screenshots/admin-people/access-audit-1440.png) · [Phone](screenshots/admin-people/access-audit-390.png) |
| 29 | AI helper confirmations retain their existing authorization requirements. | ConfirmTests cover identity, fresh access, stopped keys, changed state, refusal, rejection and single execution. No added helper action. | [Desktop](screenshots/admin-people/helper-1440.png) · [Phone](screenshots/admin-people/helper-390.png) |
| 30 | Existing bookmarks and deep links remain functional. | The route inventory and test_staff_alerts cover existing bookmarks, protected queue links and the Overview email preference anchor. | [Desktop](screenshots/admin-people/preferences-1440.png) · [Phone](screenshots/admin-people/preferences-390.png) |
| 31 | Large operational queues remain performant. | test_console_operations_queries compares one and at least 20 rows. Directory SQL count was seven for both one and 50 rows. The profile regression adds 25 records. | [Desktop](screenshots/admin-operations/deliveries-1440.png) · [Phone](screenshots/admin-operations/deliveries-390.png) |
| 32 | Unauthorized records cannot be discovered through global search. | test_console_search checks role groups, own disputes, revocation, forbidden details, private content and other environments. | [Desktop](screenshots/admin-people/empty-search-1440.png) · [Phone](screenshots/admin-people/empty-search-390.png) |
| 33 | The console remains usable on smaller screens. | The switch position and labels were measured in both states. The final layout checks below include narrow phones and both sides of the sidebar breakpoint. | [Desktop](screenshots/admin-people/view-settings-1440.png) · [Phone](screenshots/admin-people/view-settings-390.png) |

## Product coverage through #246

The [separate change table](admin-console/AUDIT_AND_PLAN.md#coverage-of-changes-through-246) maps each group to the staff destination, permissions, fields withheld, regression coverage and evidence. All 98 original route names and the new read-only search reversed and resolved to their own names. Search is recorded in the helper's no-task registry. The existing helper change review is still required.

| Demonstration | Route through the evidence |
| --- | --- |
| 1. One paid Clothing and Medicine parcel | [Overview, work email, queue, audited proof and approval](PHASE_ADMIN_CONSOLE_5_SUPPORT.md#paid-parcel-walkthrough) follow one €25 case. A settings editor was refused. A separate rejected €25 case goes from pending refund to confirmed settlement. |
| 2. Catalogue, quantity and history | [Documents, Books and proof exemption](PHASE_ADMIN_CONSOLE_7_PEOPLE.md#catalogue-demonstration) use a local 0.50 kg envelope, actual weight for Books, and a child exemption. A historical snapshot survives. Quantities of one and three total 2 kg and €100. |
| 3. Trip exceptions and disruption | [Itinerary and leg filters](PHASE_ADMIN_CONSOLE_4_OPERATIONS.md#what-to-verify) show a partially accepted group. One refused Perfumes line blocks the mixed parcel. Only affected deliveries appear for a selected leg. |
| 4. Boost and refund | [Posting, increase and settlement](PHASE_ADMIN_CONSOLE_4_OPERATIONS.md#what-to-verify) and [Finance](PHASE_ADMIN_CONSOLE_6_FINANCE.md) distinguish failed and paid increments. A €25 posting and two €6.25 charges fund €37.50 exactly once. The unmatched example returns all three captures. |
| 5. Manual payout correction | [Original, reversal, later payment and reconciliation](PHASE_ADMIN_CONSOLE_6_FINANCE.md#unsent-transfers-using-isolated-test-records) compare a processing transfer, a genuine settlement and an erroneous paid entry. A missing attestation blocks cancellation. The canceled €60 returns to owed. |
| 6. Recovery and revocation | [Private sign-in](PHASE_ADMIN_CONSOLE_2_ACCESS.md) and [recovery through access revocation](PHASE_ADMIN_CONSOLE_7_PEOPLE.md#recovery-and-access-demonstration) check the old session, authenticator, role change, fresh search, stale detail and action denial. A filtered People list also round-trips through the member's active sending history. |

## Scope and evidence limits

Staff wording changed in the guided console and bundled helper guidance. Database values, URLs, technical model labels, stored audit records, transaction keys, existing export column names and API contracts remain stable. Staff work alerts use English. The pre-existing invitation flow retains the explicitly selected recipient language and separate acceptance page, as covered by the invitation locale tests. The console does not change the member app, setup prompts, route alert opt-in or place selection. Five focused member-side listing and alert checks passed with five subtests, including unpublished records, excluded product details and notification replay.

Search and job links are filtered independently of the destination’s own checks. The job payload alone does not establish whether a payout is a protected manual instruction. Payout references there require all three payout viewing permissions. The ordinary payout register remains available according to its own rules.

The cleanup removed unused styling for the retired step list, queue and directory blocks, seal, confirmation list and other unreferenced selectors. Source searches covered templates, scripts, Python and related styles. Dynamic status and profile selectors were retained. No view or template was proven safe to delete. There are no schema changes in the redesign.

## Final verification

- [x] At 360 and 390 px the verification tabs fit and a long audit email wraps inside its row. The dispute age stays readable. The verification queues use labelled fields at intermediate widths so the submitted date remains visible.
- [x] The local browser pass covered 109 saved page renders, including repeated states. Layout checks ran at 360, 390, 768, 1024, 1025, 1181 and 1440 px. The six pages affected by the age and email fixes were checked again across the seven widths. Narrow clipping checks were repeated across the set. The galleries include normal, empty, restricted, failed, handled and invalid examples across the phases.
- [x] Keyboard checks covered Menu, account, search and horizontal table scrolling. A region enters keyboard navigation only while it overflows. On the settings page Space toggled 14 switches each way at four widths without submitting. The knob had equal top, bottom and outer clearances and the label stayed vertically centered within one pixel. Compare [original settings](screenshots/admin-people/before-settings-390.png) with [current settings](screenshots/admin-quality/view-settings-390.png).
- [x] Sampled text contrast against flat backgrounds at desktop and phone sizes and in dark mode on a phone. Browser emulation and automated measurements do not establish screen reader compatibility, real device behavior or full accessibility conformance.
- [x] The lead selection for roles, queues, query growth, return links and alerts passed 21 tests and five subtests. Separate checks covered manual payout discovery, job links, the finance dashboard, dispute detail, the helper inventory and the generated download. Search applies manual payout visibility before limiting results. A versioned payout needs the sensitive and evidence grants and the enabled feature. No new grant or mutation was added.
- [x] The downloaded guide and its text agree after normalizing line endings when reading the ZIP inputs. The strict download comparison remains in place. Five local checks initially ran against a reused database with zero settings versions. All five passed on a newly migrated PostgreSQL test database with unchanged assertions. Django system checks, the generated guide check, Ruff on changed Python, JavaScript syntax and diff checks passed.
- [x] Luna implemented the changes. Astra reviewed the integrated differences, checked the role map, workflow evidence, query behavior and browser results. No live requests, production data, payments or deliveries of mail were used.

## Gallery

Open a capture for its original pixel dimensions. The before examples use the merged phase 7 baseline. The earlier galleries preserve the original pre-redesign pages.

### Queues, operations and review

| Screen | 1440 px | 390 px |
| --- | --- | --- |
| Ticket inbox | [1440 px](screenshots/admin-quality/view-tickets-1440.png) | [390 px](screenshots/admin-quality/view-tickets-390.png) |
| Identity inbox | [1440 px](screenshots/admin-quality/view-identities-1440.png) | [390 px](screenshots/admin-quality/view-identities-390.png) |
| overview | [1440 px](screenshots/admin-quality/view-overview-1440.png) | [390 px](screenshots/admin-quality/view-overview-390.png) |
| search | [1440 px](screenshots/admin-quality/view-search-1440.png) | [390 px](screenshots/admin-quality/view-search-390.png) |
| trip | [1440 px](screenshots/admin-quality/view-trip-1440.png) | [390 px](screenshots/admin-quality/view-trip-390.png) |
| delivery | [1440 px](screenshots/admin-quality/view-delivery-1440.png) | [390 px](screenshots/admin-quality/view-delivery-390.png) |
| parcel | [1440 px](screenshots/admin-quality/view-parcel-1440.png) | [390 px](screenshots/admin-quality/view-parcel-390.png) |
| dispute | [1440 px](screenshots/admin-quality/view-dispute-1440.png) | [390 px](screenshots/admin-quality/view-dispute-390.png) |
| approval | [1440 px](screenshots/admin-quality/view-approval-1440.png) | [390 px](screenshots/admin-quality/view-approval-390.png) |
| Dispute queue | [1440 px](screenshots/admin-quality/view-disputes-1440.png) | [390 px](screenshots/admin-quality/view-disputes-390.png) |
| Ticket inbox | [1440 px](screenshots/admin-quality/tickets-1440.png) | [390 px](screenshots/admin-quality/tickets-390.png) |
| Identity inbox | [1440 px](screenshots/admin-quality/identities-1440.png) | [390 px](screenshots/admin-quality/identities-390.png) |
| Dispute queue | [1440 px](screenshots/admin-quality/disputes-1440.png) | [390 px](screenshots/admin-quality/disputes-390.png) |
| Before · tickets | [1440 px](screenshots/admin-quality/before-view-tickets-1440.png) | [390 px](screenshots/admin-quality/before-view-tickets-390.png) |
| Before · trip | [1440 px](screenshots/admin-quality/before-view-trip-1440.png) | [390 px](screenshots/admin-quality/before-view-trip-390.png) |
| Before · dispute | [1440 px](screenshots/admin-quality/before-view-dispute-1440.png) | [390 px](screenshots/admin-quality/before-view-dispute-390.png) |
| Before · parcel | [1440 px](screenshots/admin-quality/before-view-parcel-1440.png) | [390 px](screenshots/admin-quality/before-view-parcel-390.png) |

### Verification near the sidebar change

| Screen | 768 px | 1025 px |
| --- | --- | --- |
| Ticket inbox | [768 px](screenshots/admin-quality/view-tickets-768.png) | [1025 px](screenshots/admin-quality/view-tickets-1025.png) |
| Before · tickets | [768 px](screenshots/admin-quality/before-view-tickets-768.png) | [1025 px](screenshots/admin-quality/before-view-tickets-1025.png) |

### Administration

| Screen | 1440 px | 390 px |
| --- | --- | --- |
| settings | [1440 px](screenshots/admin-quality/view-settings-1440.png) | [390 px](screenshots/admin-quality/view-settings-390.png) |
| staff | [1440 px](screenshots/admin-quality/view-staff-1440.png) | [390 px](screenshots/admin-quality/view-staff-390.png) |
| jobs | [1440 px](screenshots/admin-quality/view-jobs-1440.png) | [390 px](screenshots/admin-quality/view-jobs-390.png) |
| geography | [1440 px](screenshots/admin-quality/view-geography-1440.png) | [390 px](screenshots/admin-quality/view-geography-390.png) |
| audit | [1440 px](screenshots/admin-quality/view-audit-1440.png) | [390 px](screenshots/admin-quality/view-audit-390.png) |

### Finance

| Screen | 1440 px | 390 px |
| --- | --- | --- |
| ledger | [1440 px](screenshots/admin-quality/view-ledger-1440.png) | [390 px](screenshots/admin-quality/view-ledger-390.png) |
| reconciliation | [1440 px](screenshots/admin-quality/view-reconciliation-1440.png) | [390 px](screenshots/admin-quality/view-reconciliation-390.png) |
| Before · ledger | [1440 px](screenshots/admin-quality/before-view-ledger-1440.png) | [390 px](screenshots/admin-quality/before-view-ledger-390.png) |
| Before · reconciliation | [1440 px](screenshots/admin-quality/before-view-reconciliation-1440.png) | [390 px](screenshots/admin-quality/before-view-reconciliation-390.png) |
