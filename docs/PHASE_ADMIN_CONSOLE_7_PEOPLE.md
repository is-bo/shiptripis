# Staff console 7 · People, Administration and search

Built on #252. Luna implemented the pages and regression tests. Astra reviewed access and data boundaries and ran cross-screen checks against local synthetic records. The release remains separate.

## Acceptance record

| Brief | Evidence |
| --- | --- |
| 26 · Outstanding obligations | **Deletion → Person → Ban** follows member 64. The profile uses the current deletion service for outstanding work. The preview explains what sign-out changes and what it leaves in place. The nine existing profile tabs remain individually loaded, with separate sending and carrying views and role and state filters on deliveries. See ConsoleDeletionRequestTests, AccountBanTests and test_phase_j64_person_profile. |
| 27 · Access change | **Finance search → Access review → Support search → Access audit** uses one temporary operator. See the recovery demonstration below and test_console_search. |
| 28 · Audit | **History**, **Audit** and **Access audit** show the authorized record trail. The catalogue demonstration produced at least five new audit entries. The invalid settings change produced none. test_console_catalogue covers stale edits, role loss, audit and rejection without writes. |
| 29 · AI helper | The existing keys, approvals, rejection and stop controls remain behind the helper's own checks. Eight targeted ConfirmTests passed, including another administrator, loss of role, second step, changed data, stopped key, disabled helper, refusal and single execution. The new search page has no helper task. |
| 30 · Bookmarks | Existing paths remain in place. The directory returns to the filtered list. The Work emails link still targets Overview. System links to the permitted job, email, geography and financial queues. SystemConsoleTests check restricted roles and environment separation. |
| 32 · Search | GET only, up to ten matches per permitted group. Directory access requires view_users. Tracking uses the existing tracking search. Trips, deliveries, disputes, payments and payouts also accept exact typed IDs. Exclude personal dispute cases and filter financial results to the configured environment. No submitted proof, identity contents, chat or bank field is searched. Role, direct URL, foreign environment, partial tracking and revocation checks are in test_console_search. |

## Catalogue demonstration

1. **Configured → Envelope → Books** shows Documents with an example 0.50 kg envelope and a new inactive Books child using actual weight. Existing parent restrictions still apply. The one-tap Documents member flow has no manual quantity, weight or description.
2. **Inherited → Exempt** shows a new test child under Medicine. The inherited proof instruction requires approval. Explicit proof exemption removes that instruction. Where approval is separately enabled it remains in force. These controls never open a submitted document.
3. **Historical** shows parcel 35 with its earlier Clothing and Medicine snapshot, unchanged after the edits. **Quantity** shows Clothing with the member editor default of 1 and another line of 3. The server accepted €35 and 0.75 kg plus €65 and 1.25 kg as whole-line totals. The parcel is €100 and 2 kg.
4. **Settings invalid** preserves the missing-confirmation error. **Read only** and **Catalogue read** show a settings viewer. A direct save and search both returned 403. Independent switches need explicit save. Inheritance, irreversible actions and confirmations use separate controls.

## Recovery and access demonstration

A local Finance member of staff requested a password reset using the test outbox. The neutral reply contained neither email nor code. The old session lost access. The new password still required the authenticator. Finance could open payments and could not open Settings. A search for WSL-P9TMKGRA linked to the payment for parcel 33.

After the owner confirmed a role change to Support, the old session lost the payment link and search access. A new Support session could still find the permitted parcel and delivery. No Finance link was present. The old payment URL and direct refund POST returned 403 and created no refund. The change had an audit entry. Deactivation then blocked search in that session. The test transactions rolled back.

## Verification and limits

- The directory made seven SQL queries for both one matching row and 50 rows. The synthetic filtered directory opened member 64, then Deliveries → Sending → Active. The return link preserved the email filter, deletion filter and page 1. The ban preview named the current open deliveries.
- The tracking search returned six links in twelve queries. A broad email search returned 35 links in ten queries, the same query count as no results. A 200-digit ID returned no links. The profile query regression compares every history tab as another 25 records are added.
- Focused PostgreSQL tests covered search, user access, catalogue, settings, staff, System and the helper. The lead integration selection passed 33 tests and nine subtests covering navigation, retention, audit, staff and helper boundaries. Ruff and whitespace checks were also run.
- Seeded Django renders in Edge covered 360, 390, 1025 and 1440 px. At each width, Space toggled all nine Settings switches and five catalogue controls in both directions without submitting. Measured knob clearances were equal at the top, bottom and active end. State labels stayed vertically centered, including Books at 360 px. The narrow staff layout was also checked with disclosures open.
- The local harness blocks external connections and mail. Storage, routing and provider conditions are simulated. No migration, real staff account, live activation, release, device certification or live connectivity check is part of this work.

## Gallery

The first two pairs show the switches at normal viewport size. The remaining pairs link to original full-page captures, including the baseline from #252. Fields and filenames are synthetic.

| Screen | 1440 px | 390 px |
| --- | --- | --- |
| view settings | [1440 px](screenshots/admin-people/view-settings-1440.png) | [390 px](screenshots/admin-people/view-settings-390.png) |
| view books | [1440 px](screenshots/admin-people/view-books-1440.png) | [390 px](screenshots/admin-people/view-books-390.png) |
| settings | [1440 px](screenshots/admin-people/settings-1440.png) | [390 px](screenshots/admin-people/settings-390.png) |
| settings invalid | [1440 px](screenshots/admin-people/settings-invalid-1440.png) | [390 px](screenshots/admin-people/settings-invalid-390.png) |
| read only | [1440 px](screenshots/admin-people/read-only-1440.png) | [390 px](screenshots/admin-people/read-only-390.png) |
| catalogue | [1440 px](screenshots/admin-people/catalogue-1440.png) | [390 px](screenshots/admin-people/catalogue-390.png) |
| catalogue read | [1440 px](screenshots/admin-people/catalogue-read-1440.png) | [390 px](screenshots/admin-people/catalogue-read-390.png) |
| add | [1440 px](screenshots/admin-people/add-1440.png) | [390 px](screenshots/admin-people/add-390.png) |
| configured | [1440 px](screenshots/admin-people/configured-1440.png) | [390 px](screenshots/admin-people/configured-390.png) |
| envelope | [1440 px](screenshots/admin-people/envelope-1440.png) | [390 px](screenshots/admin-people/envelope-390.png) |
| books | [1440 px](screenshots/admin-people/books-1440.png) | [390 px](screenshots/admin-people/books-390.png) |
| inherited | [1440 px](screenshots/admin-people/inherited-1440.png) | [390 px](screenshots/admin-people/inherited-390.png) |
| exempt | [1440 px](screenshots/admin-people/exempt-1440.png) | [390 px](screenshots/admin-people/exempt-390.png) |
| historical | [1440 px](screenshots/admin-people/historical-1440.png) | [390 px](screenshots/admin-people/historical-390.png) |
| quantity | [1440 px](screenshots/admin-people/quantity-1440.png) | [390 px](screenshots/admin-people/quantity-390.png) |
| people | [1440 px](screenshots/admin-people/people-1440.png) | [390 px](screenshots/admin-people/people-390.png) |
| deletion | [1440 px](screenshots/admin-people/deletion-1440.png) | [390 px](screenshots/admin-people/deletion-390.png) |
| person | [1440 px](screenshots/admin-people/person-1440.png) | [390 px](screenshots/admin-people/person-390.png) |
| ban | [1440 px](screenshots/admin-people/ban-1440.png) | [390 px](screenshots/admin-people/ban-390.png) |
| sending | [1440 px](screenshots/admin-people/sending-1440.png) | [390 px](screenshots/admin-people/sending-390.png) |
| carrying | [1440 px](screenshots/admin-people/carrying-1440.png) | [390 px](screenshots/admin-people/carrying-390.png) |
| carry requests | [1440 px](screenshots/admin-people/carry-requests-1440.png) | [390 px](screenshots/admin-people/carry-requests-390.png) |
| active | [1440 px](screenshots/admin-people/active-1440.png) | [390 px](screenshots/admin-people/active-390.png) |
| payments | [1440 px](screenshots/admin-people/payments-1440.png) | [390 px](screenshots/admin-people/payments-390.png) |
| payout | [1440 px](screenshots/admin-people/payout-1440.png) | [390 px](screenshots/admin-people/payout-390.png) |
| history | [1440 px](screenshots/admin-people/history-1440.png) | [390 px](screenshots/admin-people/history-390.png) |
| staff | [1440 px](screenshots/admin-people/staff-1440.png) | [390 px](screenshots/admin-people/staff-390.png) |
| preferences | [1440 px](screenshots/admin-people/preferences-1440.png) | [390 px](screenshots/admin-people/preferences-390.png) |
| system | [1440 px](screenshots/admin-people/system-1440.png) | [390 px](screenshots/admin-people/system-390.png) |
| jobs | [1440 px](screenshots/admin-people/jobs-1440.png) | [390 px](screenshots/admin-people/jobs-390.png) |
| email | [1440 px](screenshots/admin-people/email-1440.png) | [390 px](screenshots/admin-people/email-390.png) |
| geography | [1440 px](screenshots/admin-people/geography-1440.png) | [390 px](screenshots/admin-people/geography-390.png) |
| audit | [1440 px](screenshots/admin-people/audit-1440.png) | [390 px](screenshots/admin-people/audit-390.png) |
| technical | [1440 px](screenshots/admin-people/technical-1440.png) | [390 px](screenshots/admin-people/technical-390.png) |
| helper | [1440 px](screenshots/admin-people/helper-1440.png) | [390 px](screenshots/admin-people/helper-390.png) |
| search | [1440 px](screenshots/admin-people/search-1440.png) | [390 px](screenshots/admin-people/search-390.png) |
| empty search | [1440 px](screenshots/admin-people/empty-search-1440.png) | [390 px](screenshots/admin-people/empty-search-390.png) |
| finance search | [1440 px](screenshots/admin-people/finance-search-1440.png) | [390 px](screenshots/admin-people/finance-search-390.png) |
| access review | [1440 px](screenshots/admin-people/access-review-1440.png) | [390 px](screenshots/admin-people/access-review-390.png) |
| support search | [1440 px](screenshots/admin-people/support-search-1440.png) | [390 px](screenshots/admin-people/support-search-390.png) |
| access audit | [1440 px](screenshots/admin-people/access-audit-1440.png) | [390 px](screenshots/admin-people/access-audit-390.png) |
| Before · people | [1440 px](screenshots/admin-people/before-people-1440.png) | [390 px](screenshots/admin-people/before-people-390.png) |
| Before · person | [1440 px](screenshots/admin-people/before-person-1440.png) | [390 px](screenshots/admin-people/before-person-390.png) |
| Before · carrying | [1440 px](screenshots/admin-people/before-carrying-1440.png) | [390 px](screenshots/admin-people/before-carrying-390.png) |
| Before · staff | [1440 px](screenshots/admin-people/before-staff-1440.png) | [390 px](screenshots/admin-people/before-staff-390.png) |
| Before · settings | [1440 px](screenshots/admin-people/before-settings-1440.png) | [390 px](screenshots/admin-people/before-settings-390.png) |
| Before · catalogue | [1440 px](screenshots/admin-people/before-catalogue-1440.png) | [390 px](screenshots/admin-people/before-catalogue-390.png) |
| Before · documents | [1440 px](screenshots/admin-people/before-documents-1440.png) | [390 px](screenshots/admin-people/before-documents-390.png) |
| Before · system | [1440 px](screenshots/admin-people/before-system-1440.png) | [390 px](screenshots/admin-people/before-system-390.png) |
