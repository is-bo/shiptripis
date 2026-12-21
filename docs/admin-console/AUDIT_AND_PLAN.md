# Wassla staff console audit and plan

Baseline [#246](https://github.com/is-bo/shiptripis/pull/246) at `b8e71ddf` on `codex/wassla-next`. This is a source audit. The checks below identify existing evidence and the acceptance work still to run. See the [original workflows](../handoff/admin-console/ISMAIL_BRIEF_2026-12-16.md), [phase criteria](../handoff/ADMIN_CONSOLE_REDESIGN_FOR_CODEX.md) and [release dependencies](../handoff/FINAL_PRE_REDESIGN_2026-12-20.md).

## Decisions from the audit

Start with the waiting work. One click opens its filtered queue. The record shows the issue, the people involved and the permitted next step before technical history. A real link goes back to the same page, filters and tab. The route inventory below groups the original 98 names and the new header search by destination. A second entry to a record uses its existing view and checks.

* Keep Django templates, existing URLs, APIs, helper contracts, role grants and domain services. The console actually mounts at `/admin/` in `config/urls.py`. Validate return paths against the resolved console namespace, excluding sign-in, technical pages and action-only endpoints. Reject external, scheme-relative, malformed or backslash paths. Recheck access on arrival. Fall back to the permitted list.
* Today `overview_context` computes work once but also assembles provider details, recent audit, email preferences and a helper card. Navigation counts verification separately. Work emails currently link to Overview only. Move controls to Administration, reuse the measured rows for Overview badges and link alert queues from their registered definitions. Keep the existing helper key reveal and confirmation flows reachable.
* The paid parcel queue uses **manage_requests**, normally Ops or Super Admin. A Trust destination groups this work without giving it to every Trust reviewer. The queue opens the filtered parcel list. Proof appears only via a deliberate audited request from an eligible review. No permission comes from editing the catalogue.
* The old plan predates full posting payment and paid increases. Show Request to carry and frozen terms. Omit negotiation, deposits, traveler prices, early arrival acceptance and a routine charge after acceptance. Retain accurate handling of any actual outstanding payment state. The current country list has 19 entries. Read it dynamically. No map picker, new member flows, action to force a status, duplicate alert engine or bulk financial action.
* Password recovery and correction of unsent transfers are already implemented. Keep their transactions intact. No new schema, provider, permission, network boundary or activation is planned. Keep unused-scope work out. No data clean-up.

## Entry points and capability boundaries

Paths and modules below are relative to `backend/monolith/`. Keep the private network restriction on both admin prefixes. The anonymous recovery views are inside that boundary. The authenticated staff gate and the second step still apply to protected requests, including direct and stale URLs.

| Entry | Current behavior and test anchor |
| --- | --- |
| Django `admin:login`, `admin:logout`, password change and done | Password form, POST sign-out and existing password writer. Preserve CSRF and safe next redirects through `two_step_middleware.py`. Check `test_l14_two_step` and `test_r4_staff_access`. |
| `/admin/invitations/accept` | Existing invitation page, separate token acceptance flow. Never search or log the token. See `test_v2_invitation_web`. |
| `/admin/password-recovery/`, `sent/`, `confirm/` | GET forms and neutral notice, POST request and confirm. Per-address and IP throttle, active unambiguous staff only, newest eight-digit code for 30 minutes, single use, validated password, sessions revoked, audit and security email. Authenticator retained. Member reset excludes staff. See `test_staff_recovery` and `test_staff_recovery_views`. |
| `/admin/` and Django model URLs | Console patterns precede admin site URLs. Technical records require Django superuser. Keep the owner-only guard even for staff holding the Super Admin group. See `test_sec_technical_admin`. |
| `/api/admin/` | Leave session and capability checks, staff resources, invitation exceptions and mutation contracts in `apps/admin_panel/urls.py` intact. Frozen inventory in `test_l14_two_step.STAFF_API_ROUTES`. No UI shortcut via API. |
| `/api/admin/helper/v1/` | Guide, briefing, queues, record, search, tasks and actions use their existing key scopes and grants. Keep `apps/admin_helper/resources.py:REGISTRY`, action definitions, `CONSOLE_POSTS`, `NEVER`, `NEVER_ON_PAGE`, prepared-change review and `test_l16_coverage` in sync. No extra read or submit rights. |

### Overview and email links

The 19 queues in `apps/admin_panel/worklist.py` own count, age, visibility, urgency and URL. Read `work_items` once for Overview. Exclude unauthorized queues entirely. Direct forbidden requests get a denial without counts. Distinguish a checked zero, an unavailable source and a failed query. Never turn an exception into zero or send a false all-clear. Preserve the separate alert exclusions for own cases and batching. `staff_alerts.py` records queue titles, counts and age. `apps/notifications/outbox.py` checks mode and visibility again at send time. Preserve title lookup, use safe registered URLs only with a valid HTTPS base and keep Overview available for multi-queue mail. No identifiers, submissions or reason text in email.

| Destination | Existing named links from the queue registry |
| --- | --- |
| Trust & safety | `kyc-queue?status=pending`, `proof-queue?status=pending`, `reviews?status=open`, `chat-reports?status=open`, `listing-reports?status=open`, `requests?status=pending_approval`, assigned `identity-checks` |
| Support | `disputes?attention=1`, `problems?attention=1` |
| People | `users?status=deletion`, also linked from authorized Trust views |
| Finance | `payout-reviews`, `payments?attention=1`, `refunds?manual=1`, `payouts?attention=1`, `payouts?unresolved=1` |
| Administration | `email?status=failed`, `jobs?status=failed`, `ai-helper#st-helper-waiting`, `system#providers` |

### Coverage of changes through #246

The original audit covers the product through #246. The final column links to implementation evidence. Each page retains its own access checks.

| Change | Destination and authority | Read or action, visible data and exclusions | Test or preview and phase | Final evidence |
| --- | --- | --- | --- | --- |
| #190, #219 | All authorized staff | Self-hosted Fraunces and DM Sans, navy navigation, warm surfaces, yellow marker. Retain one `--st-*` palette and check text contrast. | Login, Overview and list at both widths, 2–3 and 8 | [Navigation and roles](../PHASE_ADMIN_CONSOLE_3_SHELL.md) |
| #213, #227, #228 | Operations for parcel or delivery readers, Finance for payment readers | Posting payment, requests, frozen terms, active paid Boost, pending increase, actual fee, status and settlement. Failed payment leaves ranking unchanged. Free extension or eligible full refund after the seven-day choice window. No duplicate credit or hidden provider data. | `test_fp_posting`, `test_paid_boost`, compare captures and unmatched refund, 4 and 6 | [Boost captures and refunds](../PHASE_ADMIN_CONSOLE_4_OPERATIONS.md) |
| #226, #241 | Private staff sign-in | Existing reset service, neutral notice, validation and new sign-in. Never expose account existence or reset material. Lost authenticator requires Super Admin. | Recovery tests above, old session and role check, 2 | [Recovery and revocation](../PHASE_ADMIN_CONSOLE_2_ACCESS.md) |
| #229 | Overview and Administration for authorized staff | Immediate + daily, Urgent only or Off. Retain explicit choices. Check exact protected links, deduplication, batching, failure and revocation. | `test_staff_alerts`, view queue from mail, 3 and 7 | [Immediate email and filtered queues](../PHASE_ADMIN_CONSOLE_3_SHELL.md) |
| #230, #232, #237 | Operations parcel readers, authorized pending review | Shared photo and whole description per existing visibility. Expand saved line labels, quantity default 1, weight and euro value already total for all units. Only sender and authorized review get private line text. No line text in search, lists, mail, helper, traveler data or offers. | `test_product_posting`, `test_listings`, `test_parcel_review`, compare single and multiple units, 4–5 | [Quantities, totals and historical lines](../PHASE_ADMIN_CONSOLE_7_PEOPLE.md) |
| #231, #233 | Trust & safety via Ops or Super Admin | One paid parcel, one urgent review. Show waiting line, age, deadline, publication, payment and decision separately. Audited Open proof only when allowed. Approval or rejection with full fee-inclusive refund, pending until settled, including manual DZD. | `test_approval`, `test_parcel_proof_review`, `test_proof_retention`, Clothing plus Medicine, repeated and stale decisions, 3–6 | [Published and refunded cases](../PHASE_ADMIN_CONSOLE_5_SUPPORT.md) |
| #233, #235 | Administration → Business settings → Parcel catalogue, read settings and separately manage | Dynamic parents and children, stable keys, inactive additions, labels in EN/FR/AR, icons, order, country exclusions and warnings. Saved, inherited and effective approval, proof and weight. Fresh verification, reason, version conflict and audit. No submitted document. | `test_console_catalogue`, `test_parcel_catalogue`, old snapshots and example below, 7 | [Inheritance and proof exemption](../PHASE_ADMIN_CONSOLE_7_PEOPLE.md) |
| #238 | Operations → Trip, journey reader | Show effective groups and exceptions. Beauty & care except Perfumes. Keep saved overrides and at least one accepted item. Matching and acceptance reject a mixed parcel on one refused line. No new matching calculation. | `test_l3a_matching`, `test_l3a_routes`, multi-stop disruption and per-leg capacity, 4 | [Refused child and leg allocations](../PHASE_ADMIN_CONSOLE_4_OPERATIONS.md) |
| #234, #240, #243 | Member-only, unchanged | Keep contextual setup, opt-in after publication or empty search, typed search, canonical geography, reviewed Arabic names and official fallback. Pending review is private. Separate from staff alerts. | `test_alerts`, [route alert handoff](../handoff/ROUTE_ALERT_OFFERS.md), [place refresh](../handoff/LOCALIZED_PLACE_REFRESH.md), 8 | [Member-only scope](../PHASE_ADMIN_CONSOLE_8_QUALITY.md) |
| #242 | Finance → Payout methods, authorized reviewers | Manual EUR PDF up to 8 MiB or supported image. Keep upload on submission. Show type and safe open action, bank masked. No raw file path, unguarded preview or cross-use as parcel proof. | `test_manual_eur_console`, [bank evidence](../handoff/EUR_BANK_PDF.md), long and bidirectional text, 6 | [Evidence and mixed currencies](../PHASE_ADMIN_CONSOLE_6_FINANCE.md) |
| #244 | Finance → Payouts, Finance or Super Admin | Existing cancel-unsent service for eligible manual attempts only. Stop instruction, attest nothing left bank, fresh second step and reason. Return amount to owed, preserve history and later repayment. No helper submission, fake receipt or paid override. | `test_manual_cancel_console`, `test_manual_cancel_guard`, `test_manual_cancel`, `test_manual_cancel_reconciliation`, 6 | [Blocked, reversed and repaid transfers](../PHASE_ADMIN_CONSOLE_6_FINANCE.md) |
| #236, #239, #245, #246 | Project records and existing readers | Keep removed definitions absent. Retain fields for disputes, pricing, history, exports and capacity. Preserve all privacy assertions. | `test_listings`, [cleanup record](../handoff/UNUSED_SERVER_CODE.md), verify final diff, 8 | [Diff and release review](../PHASE_ADMIN_CONSOLE_8_QUALITY.md) |

Catalogue example for phase 7. Set Documents to envelope and Books to actual weight. Documents takes one tap without manual count, weight or line description. Show the marketplace increment or configured 0.01–100.00 kg, with 0.50 kg only as an example. A child can inherit, require or disable proof independently of approval. Required proof forces approval. An exemption leaves independent approval intact. Require the exact instruction in each language up to 240 characters. Parent availability still restricts children. Keep Medicine and Perfumes warnings and declarations. Exercise changes on synthetic records only.

## Record sketches

Examples show hierarchy only. A missing grant removes the field, link and query. On narrow screens the left column precedes the right. Keep the action next to its consequence.

```text
Overview                                      Search   TEST   Staff / role   Sign out
Urgent queues                                 Count    Oldest       Action
Paid parcels     Hidden pending a decision     [n]      [age]        Open waiting
Disputes         Check payment protection      [n]      [age]        Open active
Routine work     [same columns]                Checked and empty / Unavailable / Failed

Delivery · [Tracking number]   [Route]         [Issue first]         Back to results
[Sender] → [Traveler]           [Trip]          [Current stage]
Overview | Tracking | Payments | Cases | Audit
Pickup confirmed · Arrival reported            Next required action · Deadline
Recipient confirmation pending                 Holds and related records

Trip · [Route]   [Traveler]    [Progress]       [Exception]           Back to trips
Deliveries | Requests to carry | Itinerary | Verification | Audit
[Stage] [Stop]   Issues first                  [Leg] [Used / available kg]
[Tracking number] [Sender] [Stops] [Stage]     Open delivery
Itinerary · Beauty & care accepted except Perfumes

Dispute · [Reference]          [State]          [Age]                 Back to cases
Delivery · Sender · Traveler                   Complaint · Open authorized evidence
Protection · Amount at stake                   Timeline · Internal notes
Proposed refund / traveler / fee               Reason · Review decision → Confirm
Decision recorded                              Refund processing · Open refund

Manual payout · [Reference]    [TEST]          [Actual status]        Back to payouts
Traveler · Masked destination                  Amount owed · Currency · Delivery
Identity · Approval · Protection · Holds       Blocker or next permitted step
Transfer history · Open evidence               Completion and ledger state
If eligible · Review unsent transfer → Attest → Verify → Confirm return to owed

Payment · [Reference]          [TEST]          [Amount and currency]  Back to payments
Payer · Parcel · Delivery                      Posting or Boost increase
Received · Applied · Blocker                   Next permitted action
Attempts · Refunds · Settlement                Evidence · Provider detail · Audit
```

## Implementation and acceptance gates

Use `apps/admin_panel/` for the modules below unless indicated. Each phase owns its corresponding templates in `templates/admin/console/`. Preserve keyboard-operable primary links in `apps/core/static/shiptrip/console.js`. Keep confirmation POSTs separate from navigation, including next waiting item. A selection or a switch never commits by itself.

| Phase | Smallest necessary change | Checks before merge |
| --- | --- | --- |
| 1 · Audit | Map handlers, readers, guards and downstream references. | Compare inventory against URL names and paths. Review this plan against the 33 scenarios. |
| 2 · Access | Restyle login, two-step and recovery templates with shared scoped CSS. Keep `staff_recovery_views.py`, `staff_recovery.py` and `console_two_step.py` as authorities. | Recovery matrix above, CSRF, expiry, throttles, duplicate use, revocation, rollback and authenticator. Separate security review. |
| 3 · Shell | Update `apps/core/templatetags/shiptrip_admin.py`, `templates/admin/base_site.html`, `admin.css`, Overview and alert links. Use the existing environment source. Preserve email and helper controls under Administration. | Scenarios 1–3. Each role, feature flags, all existing names, precise filtered links, return URL rejection, one worklist call and bounded queries. Include error and empty states. |
| 4 · Operations | Extend `console_views.py`, `console_requests.py` and `console_presenters.py` with bounded related queries and authorized tabs. Match `mobile/lib/features/common/next_step.dart` for closed, issue, awaiting confirmation, to collect, with traveler and delivered. Use `Deal.journey` and actual stop ranges. Keep scheduled, estimated, reported and confirmed events separate. | Scenarios 4–9. Compare 1 and at least 20 records for each list and Trip Deliveries. Exclude another trip on the same route. Test issue scope, per-leg capacity, frozen terms and hiding without cancellation. |
| 5 · Cases and review | Reuse `console_problems.py`, dispute handlers, `verification_inbox.py`, `console_identity_checks.py`, parcel and moderation handlers. Preview existing resolution allocations before confirming. Keep decisions separate from execution. | Scenarios 10–18. No-show timing, claim and case actions, unauthorized resolution, next pending without mutation, evidence denial and 90-day ID/dispute retention. Include `test_sec_own_case_guard` and `test_l6a_verification_inbox`. |
| 6 · Finance | Keep `finance_operations.py`, `finance_dashboard.py`, `console_manual_presenter.manual_view`, `console_manual_payout.py` and `console_payout_reviews.py`. Put competing payout and refund links under their canonical workspaces. Keep all deep links and scope filters. | Scenarios 19–25. Run the correction matrix below, existing payout tests, exports, reconciliation and manual EUR and DZD previews. Separate finance and concurrency review. |
| 7 · People and Administration | Reuse `console_people.person_profile`, single-tab queries, settings revisions, `console_catalogue.py` and `tracking_search.py`. Group settings by consequence with units, dependencies, effective values, labeled switches and three-way inherited choices. Keep attestations distinct. Add bounded search using authorized list queries. | Scenarios 26–30 and 32. Check `test_phase_j64_person_profile`, `test_preservation`, `test_admin_role_grants`, fresh verification, answer changed while editing, revoked search and direct links, helper decisions and audit. |
| 8 · Quality | Verify all 33 rows and update the coverage table. Review helper knowledge and regenerate with `build_helper_instructions` when changed. Only remove proven unused code. | Include 31 and 33. Exercise normal, empty, restricted, failed, already handled and invalid states on real local pages. Check 1440, 390 and both sides of 1024 px, focus order, labels, contrast, keyboard, long identifiers and contained scrolling. |

### Role and privacy checks

Use `permissions.py` checks on the server for links, counts, hints, detail tabs, actions and downloads. Roles can combine. Exercise individual grants as well as the five role groups. Test a filtered list → record → back, then revoke access and repeat by direct URL and stale form. Keep CSRF and fresh two-step where required. Audit actors, targets, safe before and after values and reasons. Never log submitted secrets.

| Role fixture | Positive path | Negative path |
| --- | --- | --- |
| Ops | Trips, parcel approval, no-show | No financial resolution or unrestricted People search |
| Support | Tracking number → Delivery → People and Trip | No payment or payout hints, counts, links, exports or settlement |
| Finance | Payments, payout methods, manual correction and reconciliation | No general identity documents or unrestricted person lookup |
| Trust / Verification | Identity, tickets, assigned payout identity and moderation | No unassigned review, payout settlement or implied parcel approval |
| Super Admin | All capability-gated workspaces and staff access | Own-case restrictions remain. Test Django superuser distinction separately. |

Keep reporter identity hidden. Show only authorized reported chat context. No indexing of chat, proof, identity contents or account numbers. Keep staff notes internal and secrets out of caches and the helper. Use tracking numbers for staff parcel references. Restrict personal contact fields to the existing visibility rules. Profile tabs separate sending and carrying. Deletion shows obligations, retention and preservation orders before decisions.

### Financial checks

* Read stored cents, fees and settlement amounts from the existing projections. Never combine TEST and LIVE, currencies, captured and merely attempted amounts, or a euro ledger entry and its local settlement. Test provider conversion, locked DZD rate, exact refunds and protection holds. A decision or an upload alone never proves money moved.
* Compare processing, sent, erroneously marked paid and genuinely settled manual transfers. Verify released funding, intact original postings, matching reversal only where needed, restored debt, later valid payment and agreement across ledger, queues and reconciliation. Refuse Stripe, disputes, holds, self-cases, stale or inconsistent records, missing reason, missing attestation and expired verification. Race confirmation against correction, repeat a submission and test rollback.
* Use local PostgreSQL, mocked providers and synthetic preview data per `tools/preview/README.md`. Keep full suites and Schema drift on CI. No real emails, payments, app builds, server operations or switch changes. Keep proof and approval activation pending compatible clients and explicit approval. Chargily stays off at launch.

## Route inventory

Paths are relative to the console prefix `/admin/`. All routes require active, unbanned staff access. Permissions below are additional to the staff gate. Console two-step middleware also applies to staff sessions.

### Overview

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `overview` | `(empty)` | GET overview | view_dashboard |
| `search` | `search/` | GET from the shared header, up to ten matches per authorized group | Any of view_users, view_requests, view_journeys, view_deals, view_disputes, view_payment_attempts, view_payment_orders or view_payouts. Recheck each group, own-case exclusions and financial environment. No helper task. |

### Operations

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `requests` | `marketplace/requests/` | GET request list | view_requests |
| `request-detail` | `marketplace/requests/<int:pk>/` | GET request detail | view_requests |
| `request-visibility` | `marketplace/requests/<int:pk>/<slug:action>/` | GET form. POST hide/show | manage_requests |
| `journeys` | `marketplace/journeys/` | GET journey list | view_journeys |
| `journey-detail` | `marketplace/journeys/<int:pk>/` | GET journey detail | view_journeys |
| `journey-pause` | `marketplace/journeys/<int:pk>/<slug:action>/` | GET form. POST pause/resume | manage_journeys |
| `deals` | `marketplace/deals/` | GET deal list | view_deals |
| `deal-detail` | `marketplace/deals/<int:pk>/` | GET deal detail | view_deals |

### Support

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `disputes` | `disputes/` | GET dispute list | view_disputes |
| `dispute-detail` | `disputes/<int:pk>/` | GET detail. POST status or preview/confirm resolution | view_disputes. status needs manage_disputes, resolution needs resolve_disputes |
| `dispute-evidence` | `disputes/<int:pk>/evidence/<int:evidence_id>/` | GET private evidence | view_disputes and view_evidence. evidence belongs to dispute |
| `problems` | `disputes/problems/` | GET problem queue | view_disputes |
| `problem-detail` | `disputes/problems/<int:pk>/` | GET detail. POST acknowledge/close or view photo | view_disputes. manage_disputes for decisions, view_evidence also for photo. own cases excluded |
| `deal-no-show` | `marketplace/deals/<int:pk>/no-show/` | GET form. POST record no-show | record_no_show. case eligibility checked |

### Trust & safety

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `verification` | `verification/` | GET verification inbox | view_kyc or view_flight_proofs |
| `kyc-queue` | `verification/kyc/` | GET ID queue | view_kyc |
| `kyc-detail` | `verification/kyc/<int:pk>/` | GET detail. POST approve/reject or request resubmission | view_kyc. review_kyc to decide |
| `kyc-evidence` | `verification/kyc/<int:pk>/evidence/<slug:slot>/` | GET private ID evidence | view_kyc and view_evidence. slot and access checked |
| `identity-checks` | `verification/payout-identity/` | GET payout identity queue | attest_payout_identity |
| `identity-check-detail` | `verification/payout-identity/<uuid:reference>/` | GET detail. POST confirm identity | attest_payout_identity. assigned reviewer only |
| `proof-queue` | `verification/flight-proofs/` | GET ticket queue | view_flight_proofs |
| `proof-detail` | `verification/flight-proofs/<int:pk>/` | GET detail. POST approve/reject or request resubmission | view_flight_proofs. review_flight_proofs to decide |
| `proof-evidence` | `verification/flight-proofs/<int:pk>/evidence/` | GET private ticket evidence | view_flight_proofs and view_evidence. evidence checks apply |
| `request-approval` | `marketplace/requests/<int:pk>/approval/` | POST approve/reject paid request | manage_requests. paid pending request and independent reviewer checks |
| `request-proof` | `marketplace/requests/<int:pk>/proofs/<int:line_index>/` | POST retrieve one private parcel proof | manage_requests. paid pending request, proof and reviewer rechecked |
| `reviews` | `trust/reviews/` | GET reported reviews | moderate_ratings |
| `review-detail` | `trust/reviews/<int:pk>/` | GET detail. POST dismiss, hide comment, remove rating or lift decision | moderate_ratings |
| `chat-reports` | `trust/chat-reports/` | GET chat report queue | moderate_chat |
| `chat-report-detail` | `trust/chat-reports/<int:pk>/` | GET detail. POST dismiss, remove or restore message | moderate_chat |
| `listing-reports` | `trust/listing-reports/` | GET listing report queue | review_safety |
| `listing-report-detail` | `trust/listing-reports/<slug:kind>/<int:target_id>/` | GET detail. POST dismiss or mark actioned | review_safety |

### People

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `users` | `users/` | GET people list | view_users |
| `user-detail` | `users/<int:pk>/` | GET person profile and tabs | any people_links.PROFILE_CAPABILITIES grant, then per-tab checks |
| `preservation-place` | `users/<int:pk>/preservation/` | POST place preservation order | manage_users. self/shared-case restrictions |
| `preservation-lift` | `users/<int:pk>/preservation/<int:lift_id>/lift/` | POST lift preservation order | manage_users. self/shared-case restrictions |
| `user-ban` | `users/<int:pk>/ban/` | GET form. POST ban/restore | manage_users. ban refusal and independent-action checks |
| `note-add` | `notes/<slug:target_type>/<int:pk>/` | POST append internal note | target page capability: view_deals, view_disputes or profile access |
| `user-photo-remove` | `users/<int:pk>/photo/remove/` | GET form. POST remove photo with reason | moderate_profile_photos |
| `user-profile-visibility` | `users/<int:pk>/public-profile/` | GET form. POST change public visibility | manage_users |

### Finance

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `finance-control-plane` | `finance/control-plane/` | GET snapshot or metric drilldown JSON | view_finance_summary. dashboard flag |
| `finance-dashboard` | `finance/dashboard/` | GET finance overview | view_finance_summary. dashboard flag |
| `finance-payouts` | `finance/payouts-hub/` | GET payout hub | view_finance_summary. dashboard flag |
| `finance-dzd` | `finance/manual-dzd/` | GET manual DZD hub | view_finance_summary. dashboard flag |
| `finance-exceptions` | `finance/exceptions/` | GET exceptions | view_finance_summary. dashboard flag |
| `finance-reconciliation` | `finance/reconciliation/` | GET reconciliation | view_finance_summary. dashboard flag |
| `finance-rows` | `finance/dashboard/rows/` | GET metric rows | view_finance_summary. dashboard flag |
| `finance-exports` | `finance/exports/` | GET form. POST audited CSV download | export_finance |
| `payments` | `finance/payments/` | GET payment list | view_payment_attempts or view_payment_orders |
| `payment-detail` | `finance/payments/<int:pk>/` | GET payment detail | view_payment_attempts or view_payment_orders |
| `payment-reconcile` | `finance/payments/<int:pk>/reconcile/` | GET form. POST reconcile provider state | reconcile_finance |
| `payment-resolve` | `finance/payments/<int:pk>/resolve/` | GET form. POST resolve payment attention | reconcile_finance |
| `refunds` | `finance/refunds/` | GET refund list | issue_refunds or settle_manual_refunds |
| `refund-new` | `finance/refunds/new/<int:attempt_id>/` | GET form. POST request refund | issue_refunds |
| `refund-detail` | `finance/refunds/<int:pk>/` | GET detail. POST record manual settlement | issue_refunds or settle_manual_refunds. settle_manual_refunds to act |
| `payouts` | `finance/payouts/` | GET payout list | view_payouts |
| `payout-detail` | `finance/payouts/<int:pk>/` | GET detail. POST manual settlement, refresh, retry_bank, flag or clear_hold. See manual actions below | view_payouts. settle_payouts for the general form, reconcile_finance for refresh, retry_payouts for retry, manage_payout_holds for hold actions |
| `payout-approve-destination` | `finance/payouts/<int:pk>/approve-destination/<uuid:confirmation_reference>/` | POST approve destination change | view_payouts, review_payout_profiles and view_payout_sensitive. independent reviewer |
| `payout-evidence` | `finance/payouts/<int:pk>/evidence/<uuid:reference>/` | GET private payout evidence | view_payouts, view_payout_sensitive and view_payout_evidence. scoped to payout |
| `payout-accounts` | `finance/payout-accounts/` | GET payout accounts | view_finance_summary |
| `payout-account-retire` | `finance/payout-accounts/<int:pk>/retire/` | GET form. POST retire Stripe account | retry_payouts |
| `payout-reviews` | `finance/payout-reviews/` | GET payout method review queue | review_payout_profiles |
| `payout-review-detail` | `finance/payout-reviews/<uuid:reference>/` | GET detail. POST reveal, assign, confirm_identity or decide | review_payout_profiles and view_payout_sensitive. confirm_identity also needs attest_payout_identity, view_kyc and view_evidence. assignment checks apply |
| `payout-review-evidence` | `finance/payout-reviews/<uuid:reference>/cheque/` | GET private cheque or bank evidence | review_payout_profiles, view_payout_sensitive and view_payout_evidence. profile-owned document |
| `ledger` | `finance/ledger/` | GET ledger | reconcile_finance |

### Administration

| URL name | Path | Actions | Guards |
| --- | --- | --- | --- |
| `two-step` | `two-step/` | GET redirect to enrol or verify | signed-in staff |
| `two-step-enrol` | `two-step/enrol/` | GET setup. POST confirm authenticator code | signed-in staff. unenrolled only |
| `two-step-recovery-codes` | `two-step/recovery-codes/` | GET show new codes once | signed-in staff. verified session and codes present |
| `two-step-verify` | `two-step/verify/` | GET form. POST verify authenticator code | signed-in staff. enrolled account |
| `two-step-recovery` | `two-step/recovery/` | GET form. POST consume recovery code | signed-in staff. enrolled account |
| `staff-alerts` | `work-emails/` | POST save own work email mode. GET redirects | view_dashboard |
| `ai-helper` | `ai-helper/` | GET helper page | view_dashboard |
| `ai-helper-skill` | `ai-helper/skill.zip` | GET download skill zip | view_dashboard |
| `ai-helper-instructions` | `ai-helper/skill.txt` | GET skill text | view_dashboard |
| `ai-helper-create` | `ai-helper/keys/new/` | POST create read/change key | view_dashboard. fresh two-step required |
| `ai-helper-stop` | `ai-helper/keys/<uuid:pk>/stop/` | POST stop key | view_dashboard. owner or manage_admins |
| `ai-helper-change` | `ai-helper/changes/<uuid:pk>/` | GET prepared change. POST confirm/reject | view_dashboard. preparing admin only, fresh two-step for confirmation |
| `staff` | `staff/` | GET staff list. POST invite staff | manage_admins |
| `staff-role` | `staff/<int:pk>/role/` | GET redirects. POST change role | manage_permissions. fresh two-step |
| `staff-access` | `staff/<int:pk>/access/` | GET redirects. POST change access | manage_admins |
| `staff-two-step-reset` | `staff/<int:pk>/two-step-reset/` | GET redirects. POST reset staff two-step | manage_admins. fresh two-step and super admin/independent action checks |
| `staff-invitation-action` | `staff/invitations/<uuid:pk>/<slug:action>/` | GET redirects. POST revoke/replace invitation | manage_admins |
| `settings` | `settings/` | GET settings. POST pricing, boost_economics, fx, providers, payout, retention, marketplace or admin_helper | view_settings. manage_settings to write |
| `catalogue` | `settings/catalogue/` | GET catalogue | view_settings |
| `catalogue-new` | `settings/catalogue/new/` | GET form. POST create category | view_settings and manage_settings, fresh verification for writes |
| `catalogue-edit` | `settings/catalogue/<int:pk>/edit/` | GET form. POST update category | view_settings and manage_settings, fresh verification for writes |
| `system` | `system/` | GET system status | view_provider_health or view_operational_incidents or view_scheduled_jobs |
| `jobs` | `system/jobs/` | GET scheduled jobs | view_scheduled_jobs or view_operational_incidents |
| `job-bulk` | `system/jobs/bulk/` | POST bulk retry/resolve | reconcile_finance or manage_lifecycle. per-job permission checked |
| `job-detail` | `system/jobs/<int:pk>/` | GET job detail | view_scheduled_jobs or view_operational_incidents |
| `job-retry` | `system/jobs/<int:pk>/retry/` | GET form. POST retry job | reconcile_finance or manage_lifecycle. per-job permission checked |
| `job-resolve` | `system/jobs/<int:pk>/resolve/` | GET form. POST resolve job | reconcile_finance or manage_lifecycle. per-job permission checked |
| `email` | `system/email/` | GET email queue | view_provider_health |
| `geography` | `system/geography/` | GET geography | view_operational_incidents or view_journeys |
| `sea-crossing-new` | `system/geography/sea-crossings/new/` | GET form. POST create crossing | manage_settings |
| `sea-crossing-toggle` | `system/geography/sea-crossings/<int:pk>/<slug:action>/` | GET form. POST activate/deactivate crossing | manage_settings |
| `audit` | `audit/` | GET audit log | view_audit_log |
| `technical` | `technical/` | GET technical records | staff and Django superuser |

For versioned manual payouts, `console_manual_payout.manual_detail` additionally requires view_payout_sensitive and view_payout_evidence. POST operations include reveal, proof, review and view_receipt with the profile and evidence service checks. Prepare, begin, release and receipt confirmation use `payout_manual.authorize` including retry_payouts. Hold and clear_hold retain the hold checks. Cancel_unsent requires cancel_manual_payouts, fresh verification and the independent eligibility checks above. These actions share the payout-detail URL.

For profile access, `people_links.PROFILE_CAPABILITIES` accepts view_users, view_kyc, view_deals, view_disputes, view_payouts, view_finance_summary, review_payout_profiles, attest_payout_identity, view_payment_orders or view_payment_attempts. A related profile link can be authorized even when the full People list is hidden. Never use this broader gate for global people search.
