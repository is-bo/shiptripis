# Ismail's admin console brief (2026-12-16, verbatim)

Copied word for word from Ismail's project chat message of 2026-12-16 21:06 UTC. It is guidance,
not a specification. Where it differs from the product as built (fixed price, no negotiation,
Chargily off at launch), `../ADMIN_CONSOLE_REDESIGN_FOR_CODEX.md` section 3 says what holds.

---

this goes last after everything else is done # Wassla — Admin Console UX Redesign Brief

## 1. Project objective

Redesign the Wassla administration console into a clear, efficient operational workspace that allows administrators to supervise the marketplace, manage users, resolve delivery problems, review verification submissions and handle financial operations without needing to understand the underlying database architecture.

The current administration console already contains substantial functionality. Its primary weakness is the organization, accessibility and presentation of that functionality.

The redesign should focus on:

- Simplifying navigation.
- Reducing the number of steps required to complete common administrative tasks.
- Connecting related records.
- Prioritizing outstanding work.
- Making operational and financial states understandable.
- Preserving existing security, permissions and business rules.

This is a separate UX project from the mobile application redesign, although both should use consistent terminology and lifecycle descriptions.

---

## 2. Existing implementation and scope

The initial recommendation is based on the administration console at commit `1c7c39a445275a8c9190156bef6ce60d15c5dcb4`.

The existing console already supports:

- Staff work queues and urgency rules.
- Member management and detailed person profiles.
- Identity verification.
- Travel-proof verification.
- Parcel and trip management.
- Delivery supervision.
- Problem reports and disputes.
- Chat, listing and review moderation.
- Payment and refund management.
- EUR and DZD payouts.
- Payout-method verification.
- Financial reconciliation and ledger access.
- Staff roles and permissions.
- Internal notes and audit logs.
- Business settings.
- Background jobs and provider monitoring.
- Transactional email monitoring.
- Account deletion and data preservation.
- AI helper access and confirmation workflows.

These capabilities must remain available.

Do not rewrite working domain services or replace the administration infrastructure solely for visual reasons.

Prefer adapting the existing Django console, shared templates, views, presenters and services unless there is a demonstrated technical reason to change the architecture.

---

## 3. Design principles

### 3.1 Work-oriented administration

The console should be organized around what administrators need to accomplish, rather than the internal structure of the backend.

An administrator should immediately understand:

- What needs attention?
- Why does it need attention?
- Which user, parcel or trip is affected?
- What has already happened?
- What action is available?
- What will happen if I perform that action?

### 3.2 Connected records

Related information should be directly accessible.

From a delivery, an administrator should be able to open its:

- Sender.
- Traveler.
- Parcel listing.
- Associated trip.
- Negotiation and agreed terms.
- Payments.
- Refunds.
- Payouts.
- Problem reports.
- Disputes.
- Relevant audit records.

Avoid requiring administrators to manually copy identifiers and search unrelated sections.

### 3.3 Progressive disclosure

Show essential operational information first.

Technical records, historical events, provider responses, financial breakdowns and advanced settings should remain accessible without competing with routine administrative actions.

### 3.4 Desktop-first design

The administration console should prioritize desktop productivity.

Use:

- Permanent sidebar navigation.
- Compact tables.
- Search and filters.
- Clear page headers.
- Contextual actions.
- Tabbed detail workspaces.
- Efficient review layouts.

Maintain responsive usability for smaller screens, but do not design the desktop console as an enlarged mobile application.

### 3.5 Security by design

Simplification must never weaken administrative safeguards.

Preserve:

- Existing staff capabilities and roles.
- Server-side permission checks.
- Two-step authentication.
- Sensitive evidence access restrictions.
- Financial authorization requirements.
- Audit logging.
- Required decision reasons.
- Existing confirmation mechanisms.

Hiding a button in the interface is not a substitute for server-side authorization.

---

## 4. Global navigation

Replace the fragmented navigation structure with six principal operational destinations and one secondary administration area.

| Destination | Purpose |
|---|---|
| Overview | Outstanding work and operational priorities |
| Operations | Parcels, trips, offers and deliveries |
| Support | Delivery problems and formal disputes |
| Trust & safety | Identity, travel proof and moderation |
| People | Member accounts and associated records |
| Finance | Payments, refunds, payouts and financial integrity |
| Administration | Staff, settings, system health and technical tools |

### 4.1 Sidebar

Use a permanent desktop sidebar containing:

- Wassla branding.
- Main operational destinations.
- Relevant outstanding-work indicators.
- Secondary administration access.
- Current staff identity and role.

Keep labels visible. Do not rely exclusively on icons.

### 4.2 Header

Provide a consistent global header containing:

- Authorized record search.
- Current environment indicator, particularly TEST or LIVE where applicable.
- Relevant staff account controls.
- Breadcrumb navigation where needed.

### 4.3 Navigation behavior

- Highlight the active workspace.
- Preserve relevant filters and pagination when returning from a record.
- Provide meaningful back navigation.
- Preserve existing bookmarks and route names where practical.
- Maintain permission-based destination visibility.
- Avoid multiple competing navigation systems.

---

## 5. Overview dashboard

The Overview should become a daily operational dashboard.

Its purpose is to tell staff what needs their attention, rather than present every administrative feature.

### 5.1 Priority summary

Display a small set of meaningful indicators, such as:

- Urgent work queues.
- Other outstanding work.
- Active deliveries, where authorized.
- Significant operational or financial exceptions.

Clearly distinguish the number of queues from the number of individual records.

Do not add decorative metrics that do not support administrative decisions.

### 5.2 Priority work

Display urgent queues first.

Examples:

| Queue | Outstanding | Context |
|---|---:|---|
| Open disputes | 1 | Payout held |
| Delivery problems | 2 | Active deliveries affected |
| Payments needing review | 3 | Financial discrepancies |
| Background job failures | 1 | Operator attention required |

Each queue should show:

- Clear title.
- Outstanding record count.
- Why it matters.
- Oldest waiting time.
- Existing urgency level.
- Direct link to the exact filtered queue.

Preserve the existing `worklist.py` logic as the authoritative source of work counts, permissions and severity.

### 5.3 Routine work

Below urgent work, display remaining applicable queues.

Examples:

- Identity submissions.
- Travel-proof submissions.
- Payout-method reviews.
- Reported listings.
- Reported messages.
- Reported reviews.
- Account deletion requests.
- Pending AI helper confirmations.

Do not hard-code a second definition of what counts as outstanding work.

### 5.4 Empty and unavailable states

Distinguish:

- Queue checked and empty.
- Queue unavailable.
- Queue not authorized for this staff member.
- Queue failed to load.

An unavailable queue must never be presented as successfully checked and empty.

### 5.5 Secondary dashboard information

Move the following away from the primary operational area:

- Staff email preferences.
- AI helper configuration.
- Full destination directory.
- Detailed provider diagnostics.
- Technical records.
- Full audit history.

A compact system-health summary may remain, with direct access to the relevant technical workspace.

Preserve staff email reminders and their existing relationship to the work list.

---

## 6. Operations workspace

Operations should contain the marketplace's core operational records.

Provide clearly defined internal destinations:

**Deliveries | Trips | Parcel listings**

Offers should remain accessible through the appropriate parcel and trip records, with a dedicated list only if necessary for staff workflows.

### 6.1 Consistent terminology

Use understandable terminology in the interface:

| Internal concept | Recommended interface term |
|---|---|
| Journey | Trip |
| Deal | Delivery |
| Request | Parcel listing |
| Match or offer | Negotiation or offer |
| KYC submission | Identity verification |

Where technical terminology is necessary, retain it in advanced information or explanatory text.

Do not rename backend models or API contracts merely to change interface wording.

### 6.2 Common list behavior

Operational lists should support applicable:

- Search.
- Status filters.
- Date filters.
- Route filters.
- User filters.
- Needs-attention filters.
- Pagination.
- Clear result counts.

Rows should contain sufficient information for staff to identify records without opening every one individually.

Preserve existing list efficiency, query optimization and pagination.

---

## 7. Delivery management

The delivery workspace should be one of the most useful screens in the console.

### 7.1 Delivery list

Display:

- Parcel name or category.
- Tracking reference.
- Sender.
- Traveler.
- Route.
- Current delivery status.
- Relevant payment or protection state, where permitted.
- Active problem indicator.
- Last relevant update.

Example:

| Parcel | Route | Status | Issue |
|---|---|---|---|
| Winter clothes | Paris → Algiers | In transit | None |
| Documents | Lyon → Oran | Awaiting handover | Recipient unavailable |
| Suitcase | Paris → Jijel | Delivered | Payout pending |

Opening a row should lead directly to its delivery workspace.

### 7.2 Delivery header

At the top of the detail page, display:

- Parcel identity.
- Tracking reference.
- Route.
- Current delivery state.
- Outstanding operational issue, if any.
- Sender and traveler.
- Associated trip.

Make the most important issue visible immediately.

Do not require administrators to scroll through financial information and route history before discovering that a delivery is disputed.

### 7.3 Internal delivery tabs

Recommended structure:

**Overview | Tracking | Payments | Cases | Audit**

Only display sections authorized for the staff member.

### 7.4 Overview tab

Provide a concise operational summary:

- Current delivery status.
- Collection confirmation.
- Travel progress.
- Final delivery confirmation.
- Active problems.
- Relevant deadlines.
- Payment and payout summary, where authorized.
- Links to associated records.

Example:

Payment: Funded  
Pickup: Confirmed by code  
Travel progress: Arrival reported by traveler  
Final delivery: Awaiting handover  
Payout: Not released

Preserve the distinction between these independent states.

### 7.5 Tracking tab

Display:

- Agreed route.
- Relevant itinerary segments.
- Scheduled departure and arrival.
- Updated estimates.
- Traveler-reported progress.
- Collection confirmation.
- Delivery confirmation.
- Schedule changes.
- Relevant lifecycle events.

Clearly distinguish scheduled, estimated, reported and independently confirmed information.

Do not imply continuous GPS tracking.

### 7.6 Payments tab

Where authorized, show:

- Agreed total.
- Traveler reward.
- Wassla fees.
- Applicable deposits.
- Payment orders and attempts.
- Refund status.
- Payout status.
- Financial protection.
- Disputes and holds affecting settlement.

Provide direct access to the appropriate Finance records.

The delivery page must not become a separate implementation of financial calculations or settlement logic.

### 7.7 Cases tab

Show associated:

- Delivery problem reports.
- No-show reports.
- Formal disputes.
- Relevant permitted support information.

Each case should display its status and link to the corresponding case workspace.

### 7.8 Audit tab

Provide authorized access to:

- Lifecycle changes.
- Staff interventions.
- Internal notes.
- Relevant system events.
- Decision reasons.
- Timestamps and actors.

Do not expose sensitive provider data, internal secrets or unauthorized evidence.

### 7.9 Administrative actions

Display only currently permitted actions.

Examples include:

- Record an authorized no-show.
- Review cancellation options.
- Add an internal note.
- Open an existing support case.
- Access an authorized financial operation.

Sensitive actions must retain their existing confirmation and authorization requirements.

Do not introduce a generic button allowing administrators to force any delivery into an arbitrary status.

---

## 8. Admin trip management

Trip management should become a complete operational workspace, not merely an itinerary inspection page.

This is a particularly important part of the redesign.

### 8.1 Trip list

Display:

- Route.
- Traveler.
- Travel dates.
- Transport type.
- Publication status.
- Current reported travel progress.
- Associated delivery count.
- Outstanding operational issues.
- Verification status where relevant.

### 8.2 Trip header

Example:

**Paris → Algiers**

Karim B. · 22 December · Flight

3 associated deliveries  
3 collected  
1 delivered

Current travel update: Arrival reported.

Display applicable capacity information without incorrectly combining capacity across different route segments.

### 8.3 Internal trip tabs

Recommended structure:

**Deliveries | Offers | Itinerary | Verification | Audit**

Deliveries should be the default for active trips.

Draft or unpublished trips should prioritize their outstanding publication requirements.

### 8.4 Associated deliveries

Every confirmed delivery belonging to the trip must be directly accessible.

Display:

- Parcel identity.
- Sender.
- Collection location.
- Delivery location.
- Collection status.
- Delivery status.
- Applicable operational issue.
- Tracking reference.
- Direct link to delivery details.

Example:

| Parcel | Sender | Collection | Delivery |
|---|---|---|---|
| Winter clothes | Sarah | Confirmed | In transit |
| Documents | Nadia | Confirmed | Recipient unavailable |
| Electronics | Amine | Confirmed | Delivered |

Where useful, allow filtering by:

- Awaiting collection.
- Collected.
- Delivered.
- Awaiting confirmation.
- Active issues.
- Relevant journey segment.

Use authoritative journey-to-delivery associations.

Do not associate records using matching city names, dates or traveler identity alone.

### 8.5 Trip-wide incidents

When a traveler reports a disrupted trip, delayed flight or major schedule change, help administrators identify all affected deliveries.

The administrator should be able to understand:

- Which segment is affected.
- Which parcels are allocated to that segment.
- Which parcels have already been delivered.
- Which senders have been affected.
- What existing actions are available.

Do not introduce bulk cancellation, refunds or state changes without separately defining and validating their consequences.

### 8.6 Offers tab

Display relevant:

- Incoming offers.
- Counter-offers.
- Accepted negotiations.
- Expired or declined offers.
- Bookings awaiting funding.

Distinguish negotiations from confirmed deliveries.

### 8.7 Itinerary tab

Preserve the existing information about:

- Complete route.
- Intermediate stops.
- Transport segments.
- Collection and delivery windows.
- Per-segment capacity.
- Carrying preferences.
- Traveler-reported progress.
- Schedule changes.
- Permitted trip-management actions.

### 8.8 Verification tab

Show authorized access to:

- Traveler identity status.
- Travel-proof status.
- Outstanding verification requirements.
- Relevant verification records.

Sensitive documents should remain behind the existing audited evidence-access workflow.

---

## 9. Parcel listing management

Parcel listing details should connect the posting, negotiation and eventual delivery.

Display:

- Parcel identity and description.
- Sender.
- Route.
- Timing.
- Weight and dimensions where applicable.
- Declared value.
- Permitted parcel images.
- Publication status.
- Applicable posting payment.
- Associated offers.
- Confirmed delivery, if one exists.
- Active moderation or operational issues.

Provide direct links to the relevant sender, traveler, trip and delivery.

Preserve existing listing visibility and moderation operations.

Do not confuse hiding a listing with cancelling an already confirmed delivery.

---

## 10. Support workspace

Group delivery problems and formal disputes within one Support workspace while maintaining their distinct underlying processes.

Recommended internal destinations:

**Problems | Disputes**

### 10.1 Problem report queue

Display:

- Report type.
- Associated delivery.
- Reporting party.
- Current delivery stage.
- Submission time.
- Current case status.
- Available staff action.

Preserve existing specialized workflows, including:

- No-show handling.
- Parcel refusal.
- Parcel mismatch.
- Recipient unavailability.
- Damage or loss.
- Travel disruption.
- Customs-related issues.

Do not treat all reports as financial disputes.

### 10.2 Problem report details

Provide:

- Associated parcel.
- Sender and traveler.
- Current delivery situation.
- Reported issue.
- Submitted description.
- Authorized evidence.
- Existing claim information, where relevant.
- Current report status.
- Case activity.
- Permitted follow-up actions.

Preserve distinctions between acknowledging, escalating and closing reports.

The interface must accurately explain what each action does.

### 10.3 Dispute queue

Display:

- Case reference.
- Associated delivery.
- Dispute category.
- Opened by.
- Current status.
- Age.
- Relevant financial amount.
- Applicable payout hold.
- Required action.

### 10.4 Dispute workspace

Recommended structure:

1. Case identity and current status.
2. Delivery and involved parties.
3. Original complaint.
4. Authorized evidence.
5. Financial protection and amount at stake.
6. Case activity timeline.
7. Internal notes.
8. Permitted resolution actions.
9. Final decision and actual settlement status.

When resolving a dispute, clearly display the consequences before confirmation.

Where applicable, show:

- Refund allocation.
- Traveler allocation.
- Wassla fee allocation.
- Financial adjustments.
- Required decision reason.

Preserve existing resolution authority, validation and financial service boundaries.

Do not confuse a dispute resolution decision with successful execution of the resulting refund or payout.

### 10.5 Cross-navigation

Staff should be able to move directly between:

- Support case.
- Associated delivery.
- Associated trip.
- Involved users.
- Applicable financial records.

Maintain navigation context so staff can return to the same queue after completing a review.

---

## 11. Trust and safety workspace

Create one coherent area for verification and moderation work.

Recommended destinations:

- Identity verification.
- Travel proof.
- Assigned payout identity checks, where authorized.
- Moderation.

Account deletion requests should have a clear canonical location in People, with authorized queue links from Trust & safety and Overview if appropriate.

Do not duplicate the underlying deletion workflow.

### 11.1 Identity verification queue

Display:

- Applicant.
- Submission date.
- Current review status.
- Document type where permitted.
- Waiting time.
- Relevant outstanding requirements.

### 11.2 Identity review workspace

Use a focused review layout.

On a wide desktop screen:

**Left side:** Submitted information and existing verification checklist.

**Right side:** Authorized evidence viewer.

Provide the existing applicable decisions, such as approval or rejection, with the appropriate required reasons.

After a successful review, allow staff to return to the queue or open the next authorized pending submission.

Do not automatically approve identity submissions based on superficial document characteristics.

### 11.3 Travel-proof review

Use a similar layout for flight or travel-proof submissions.

Display:

- Associated traveler.
- Associated trip.
- Relevant route and dates.
- Submitted travel information.
- Existing verification state.
- Authorized supporting documents.

Preserve current review rules and ticket-validation requirements.

### 11.4 Payout identity checks

Keep assigned payout identity checks distinct from general identity verification.

Preserve their existing:

- Reviewer assignment.
- Capability requirements.
- Evidence controls.
- Approval or attestation requirements.
- Financial consequences.

Do not merge identity approval with payout-destination approval.

### 11.5 Moderation

Group existing moderation queues into understandable categories:

- Reported profiles and listings.
- Reported chat messages.
- Reported reviews.
- Profile-photo moderation where supported.

Each record should identify the content being reviewed, applicable report reasons and available actions.

Preserve existing moderation controls and decision history.

Do not provide unrestricted access to private chat conversations. Staff should only see message content and associated context that the current authorization model permits.

Reporter identities and private moderation information must remain protected.

---

## 12. People workspace

The existing person profile is already a useful foundation and should be preserved.

The objective is to make it easier to reach and navigate rather than rebuild it.

### 12.1 Member list

Display applicable:

- Member name.
- Account reference.
- Account status.
- Verification status.
- Relevant reputation information.
- Active delivery count.
- Outstanding issues.

Show sensitive information only where authorized.

Support existing account search and filters.

### 12.2 Member profile

At the top, display:

- Name and permitted profile information.
- Account status.
- Verification status.
- Relevant reputation summary.
- Significant outstanding issues.
- Available administrative actions.

Retain existing capability-gated tabs, organized where appropriate into:

**Overview | Identity | Activity | Deliveries | Payments | Payouts | Trust & support | Discovery | Audit**

Do not replace efficient, individually loaded tabs with one page that retrieves the member's entire account history.

### 12.3 Connected activity

Allow staff to understand the member's relationship to:

- Parcels they are sending.
- Trips they are undertaking.
- Negotiations.
- Active and historical deliveries.
- Payment attempts.
- Refunds.
- Payouts.
- Disputes.
- Published reviews.
- Existing support records.

Clearly distinguish sending and carrying activities.

### 12.4 Account administration

Preserve existing authorized controls for:

- Account restrictions.
- Account bans and restoration.
- Public-profile visibility.
- Profile-photo moderation.
- Account deletion.
- Data-preservation orders.
- Internal notes.

Display applicable consequences and require existing decision reasons.

### 12.5 Account deletion requests

Provide a clear workspace showing:

- Request status.
- Outstanding delivery obligations.
- Financial obligations.
- Applicable retention requirements.
- Preservation orders.
- Available staff actions.

Do not mark deletion completed while unresolved obligations or required retention conditions remain.

---

## 13. Finance workspace

Finance must remain accurate, operationally efficient and difficult to misuse.

The existing finance operations module already provides useful queue-based functionality. Preserve its underlying calculations and reconciliation infrastructure.

### 13.1 Finance navigation

Organize Finance into:

**Overview | Payments | Payouts | Refunds | Payout methods | Reconciliation**

Keep exports, ledger inspection and technical financial diagnostics accessible through appropriate secondary destinations.

Preserve the existing dedicated manual DZD workflow.

### 13.2 Finance overview

Display outstanding financial work rather than overwhelming staff with equally weighted statistics.

Prioritize:

- Payments requiring review.
- Unapplied or unresolved funding.
- Refunds requiring action.
- Manual DZD payouts.
- Unresolved provider payout operations.
- Payout-method approvals.
- Financial holds.
- Reconciliation problems.

Clearly differentiate operational work from accounting-integrity warnings.

### 13.3 Payments

Payment records should answer:

- Who paid?
- What was the payment for?
- What amount and currency were involved?
- Was the payment received?
- Was it correctly applied?
- Is there an outstanding problem?
- What is the next authorized action?

Display applicable links to the parcel, delivery, payment order, attempt and provider records.

Provider-level technical data should remain secondary.

### 13.4 Refunds

Refund records should distinguish:

- Refund requested.
- Refund authorized.
- Refund processing.
- Refund failed.
- Refund completed.
- Unresolved entitlement.

Show the exact authoritative amount, currency and affected payment.

Preserve existing manual refund and provider refund workflows.

Do not present a refund as completed before settlement is confirmed.

### 13.5 Payouts

Separate clearly:

- EUR payouts.
- Manual DZD payouts.
- Payouts awaiting protection-period completion.
- Payouts blocked by outstanding requirements.
- Payouts affected by disputes or holds.
- Payouts awaiting authorized settlement.
- Completed payouts.
- Failed or unresolved provider operations.

Do not combine these into an ambiguous pending-payment status.

### 13.6 Manual DZD payout workspace

This workflow should receive particular attention.

For each payout, prominently display:

**Who receives the money?**

The authorized traveler and approved payout destination.

**How much is owed?**

The exact approved DZD amount.

**Why is it owed?**

The associated delivery and financial entitlement.

**Is settlement permitted?**

Applicable identity checks, destination approval, protection period and holds.

**What does staff need to do?**

The next server-authorized financial action.

**Has the transfer been completed?**

Actual settlement status and required evidence.

Preserve existing:

- Payout destination approval.
- Identity attestations.
- Destination-change protections.
- Fresh authorization requirements.
- Settlement evidence.
- Manual settlement validation.
- Duplicate-payment prevention.
- Audit logs.

Do not introduce a direct Mark as paid shortcut that bypasses these safeguards.

### 13.7 Payout methods

Provide a focused review queue for submitted payout methods.

Keep account details restricted and accessible only through the existing authorized reveal mechanism.

Display:

- Member.
- Currency.
- Payout-method status.
- Outstanding verification requirement.
- Relevant review or identity-check status.
- Permitted decisions.

### 13.8 Financial record detail

Use a consistent hierarchy across payment, refund and payout records:

1. Record reference and current state.
2. Amount and currency.
3. Associated person and delivery.
4. Blocking reason, if applicable.
5. Next authorized action.
6. Relevant financial history.
7. Evidence.
8. Technical or provider information.
9. Audit activity.

### 13.9 Reconciliation

Preserve existing financial reconciliation and ledger tools.

Reconciliation should remain distinct from ordinary payment processing.

Clearly explain:

- Whether accounting records agree.
- Which discrepancy exists.
- Which records are affected.
- Whether investigation is required.
- Whether an existing repair or reconciliation action is available.

Never simplify financial integrity checks into misleading success indicators.

### 13.10 Currency and environment separation

EUR and DZD amounts must remain distinct.

Do not combine currencies without an explicit, authoritative conversion mechanism.

TEST and LIVE financial records must remain unmistakably separated.

Preserve existing scope validation and prevent mixed-environment financial operations.

---

## 14. Administration workspace

Place infrequently used configuration and technical tools in a secondary Administration area.

Recommended destinations:

### Staff and access

- Staff accounts.
- Invitations.
- Role management.
- Permission information.
- Two-step authentication administration.
- Staff work email preferences.

### Business settings

- Marketplace policies.
- Applicable pricing settings.
- Payment configuration.
- Operational rules.
- Existing policy revision history.

### System operations

- Provider health.
- Background jobs.
- Transactional email.
- Storage health.
- Geography and location catalogue.
- Technical records.

### Audit and accountability

- Full audit log.
- Existing administrative action history.
- Authorized technical inspection.

### AI helper

- Existing helper access configuration.
- Key management.
- Supported skill and instructions.
- Pending proposed changes.
- Confirmation and rejection controls.
- Applicable activity history.

Preserve existing AI helper permissions and confirmation mechanisms.

Do not expand the helper's access to private documents, chat content, payout evidence or unauthorized records through the redesign.

---

## 15. Universal administrative search

Assess the implementation of a permission-aware search available from the global header.

This could substantially reduce the time administrators spend locating records.

Support relevant searches by:

- Member name.
- Authorized email address.
- Account ID.
- Tracking reference.
- Parcel ID.
- Trip ID.
- Dispute reference.
- Payment reference.
- Payout reference.

Group results by record type.

Example:

**People**

Karim B. — Member account.

**Deliveries**

WS-4821 — Winter clothes, Paris → Algiers.

**Trips**

T-208 — Paris → Algiers.

**Financial records**

PO-102 — Payout record.

Search results must enforce the same permissions as the corresponding detail pages.

Do not expose unauthorized record existence through counts, suggestions, previews or search-result metadata.

Avoid searching private evidence, identity-document contents, payout account numbers or conversation contents without a separately approved security design.

First assess whether existing search functions can be reused efficiently.

---

## 16. Shared record interactions

Standardize interactions across the entire console.

### 16.1 Record headers

Every detail page should have:

- Clear record type.
- Human-readable identity.
- Relevant reference.
- Current state.
- Outstanding problem.
- Primary available action.

### 16.2 Related records

Use consistent links for associated members, trips, parcels, deliveries, cases and financial records.

### 16.3 Internal notes

Preserve existing authorized internal notes.

Clearly identify:

- Author.
- Timestamp.
- Associated record.
- Note content.

Do not allow notes to appear in customer-facing interfaces accidentally.

### 16.4 Sensitive confirmations

For consequential administrative operations, explain:

- What is being changed.
- Which record is affected.
- Who may be affected.
- Applicable financial consequences.
- Required authorization.
- Required decision reason.

Use the existing confirmation and fresh-authentication mechanisms.

### 16.5 Queue completion

After successfully reviewing an item, provide useful next destinations:

- Return to queue.
- Review next pending item.
- View updated record.

Do not silently perform another decision on the next item.

Preserve filters and queue scope where possible.

---

## 17. Visual design direction

Use a mature operations-console design consistent with Wassla's brand.

### Visual identity

- Deep navy sidebar.
- Warm off-white or neutral workspace background.
- White content surfaces.
- Restrained yellow accents.
- Clear, readable typography.
- Subtle borders.
- Consistent iconography.

### Information density

Desktop screens should be compact enough for operational work.

Avoid:

- Oversized statistics.
- Excessive decorative cards.
- Large unused spaces.
- Unnecessary gradients.
- Excessive status badges.
- Generic AI-generated dashboard aesthetics.
- Decorative charts without operational purpose.

Use tables when comparing records and cards when presenting focused summaries.

### Status presentation

Apply consistent semantic treatment:

- Confirmed or completed.
- Waiting or pending.
- Action required.
- Blocked or failed.
- Informational or historical.

Never rely solely on color.

Avoid making every outstanding item appear urgent.

Use the existing authoritative urgency and status rules.

### Responsive behavior

On narrower screens:

- Allow navigation to collapse into an accessible menu.
- Preserve readable labels.
- Convert appropriate tables into structured record cards or provide controlled horizontal scrolling.
- Keep important actions available.
- Avoid hiding critical information solely because of screen size.

### Accessibility

Support:

- Keyboard navigation.
- Visible focus indicators.
- Accessible table headers.
- Screen-reader labels.
- Sufficient contrast.
- Predictable confirmation dialogs.
- Clear validation errors.
- Existing localization requirements.

---

## 18. Performance and technical requirements

The administration console must remain efficient as Wassla grows.

Preserve existing:

- Paginated queries.
- Permission-aware querysets.
- Related-record prefetching.
- Efficient grouped aggregates.
- Existing financial snapshots.
- Bounded history queries.
- Protected evidence access.
- Audit behavior.

Avoid introducing:

- N+1 queries across operational tables.
- Unbounded member or trip history loads.
- Full financial recalculation on every page.
- Repeated work-list computations within a single request.
- Large document downloads merely to render overview pages.
- Unnecessary frontend dependencies.

The proposed universal search and additional trip summaries must be assessed for query efficiency and permission safety.

Reuse existing data where available.

---

## 19. Repository implementation guidance

Review the latest versions of the following components:

- `backend/monolith/apps/admin_panel/console_urls.py`
- `backend/monolith/apps/admin_panel/console_views.py`
- `backend/monolith/apps/admin_panel/worklist.py`
- `backend/monolith/apps/admin_panel/staff_alerts.py`
- `backend/monolith/apps/admin_panel/console_people.py`
- `backend/monolith/apps/admin_panel/console_presenters.py`
- `backend/monolith/apps/admin_panel/permissions.py`
- `backend/monolith/apps/admin_panel/verification_inbox.py`
- `backend/monolith/apps/admin_panel/console_problems.py`
- `backend/monolith/apps/admin_panel/console_reviews.py`
- `backend/monolith/apps/admin_panel/console_chat_reports.py`
- `backend/monolith/apps/admin_panel/console_listing_reports.py`
- `backend/monolith/apps/admin_panel/console_payout_reviews.py`
- `backend/monolith/apps/admin_panel/finance_operations.py`
- `backend/monolith/apps/admin_panel/finance_dashboard.py`
- `backend/monolith/apps/core/templatetags/shiptrip_admin.py`
- `backend/monolith/templates/admin/base_site.html`
- `backend/monolith/templates/admin/console/`
- Existing administration CSS and JavaScript.
- Existing admin helper modules.
- Related tests and domain services.

Verify current file names and subsequent repository changes.

### Suggested component strategy

Introduce or refine shared components for:

- Sidebar and workspace navigation.
- Page headers.
- Breadcrumbs.
- Record tables.
- Search and filtering.
- Work queue rows.
- Record status presentation.
- Related-record links.
- Detail tabs.
- Review workspaces.
- Evidence panels.
- Internal notes.
- Financial summaries.
- Confirmation dialogs.

Avoid duplicating domain logic across template helpers and frontend scripts.

---

## 20. Implementation priorities

### Phase 1 — Foundation and navigation

- Audit the existing console.
- Define the complete destination inventory.
- Consolidate terminology.
- Implement the new navigation shell.
- Simplify Overview.
- Preserve work-list and permission logic.
- Establish shared visual components.

### Phase 2 — Operational workspaces

- Redesign delivery lists and details.
- Redesign trip lists and details.
- Show associated deliveries inside trips.
- Improve parcel listing details.
- Connect related records.
- Improve return navigation.

### Phase 3 — Support and verification

- Consolidate Support navigation.
- Improve problem and dispute workspaces.
- Standardize identity and travel-proof review layouts.
- Improve moderation queues.
- Add efficient review-next navigation.

### Phase 4 — Finance

- Simplify Finance navigation.
- Refine financial record details.
- Improve manual DZD settlement presentation.
- Clarify payment, refund and payout states.
- Preserve reconciliation and settlement safeguards.

### Phase 5 — People and administration

- Refine the existing person profile.
- Improve account administration.
- Organize system and staff settings.
- Integrate authorized global search if justified.
- Preserve AI helper and staff alert workflows.

### Phase 6 — Quality assurance

- Test all existing administrative roles.
- Verify sensitive actions.
- Verify financial safeguards.
- Test navigation and usability.
- Test performance.
- Check responsive layouts.
- Confirm that no existing functionality became inaccessible.

---

## 21. Required testing scenarios

Validate at least the following workflows:

1. Super Admin opens the console and identifies urgent work immediately.
2. A staff member sees only authorized destinations and records.
3. Staff open a work queue and return without losing filters.
4. A sender contacts support using a tracking reference.
5. Staff locate the corresponding delivery and understand its current situation.
6. Staff navigate from a delivery to its sender, traveler and associated trip.
7. A traveler has several deliveries associated with one trip.
8. Staff identify which deliveries are affected by a travel disruption.
9. A problem affecting one parcel does not obscure unrelated deliveries.
10. Staff review a no-show report using the existing specialized workflow.
11. Staff review a formal dispute and its authorized evidence.
12. An unauthorized staff member cannot perform a financial resolution.
13. Staff approve or reject an identity submission.
14. Staff move to the next pending verification record.
15. Staff review travel proof in the correct trip context.
16. Staff handle an assigned payout identity check.
17. Staff review reported listings, messages and reviews.
18. Private conversation content remains protected.
19. Staff locate and investigate an unresolved payment.
20. Staff review an authorized refund operation.
21. Staff review a manual DZD payout and understand all blocking requirements.
22. A duplicate settlement attempt remains prevented.
23. TEST and LIVE operations cannot be accidentally mixed.
24. EUR and DZD amounts remain clearly distinguished.
25. Reconciliation problems remain visible and accurately described.
26. Staff review an account deletion request with outstanding obligations.
27. Staff permissions change and unauthorized access is revoked.
28. Audit history remains accurate for sensitive decisions.
29. AI helper confirmations retain their existing authorization requirements.
30. Existing bookmarks and deep links remain functional.
31. Large operational queues remain performant.
32. Unauthorized records cannot be discovered through global search.
33. The console remains usable on smaller screens.

---

## 22. Implementation boundaries

Do not:

- Rewrite working backend business logic simply to support a new layout.
- Expand staff privileges.
- Bypass two-step authentication.
- Expose private identity or payout documents.
- Expose unauthorized conversations.
- Introduce arbitrary delivery-state overrides.
- Simplify away financial safeguards.
- Change dispute-resolution policy.
- Introduce unapproved bulk financial operations.
- Remove existing administrative features.
- Create new independent financial calculations.
- Hard-code illustrative counts, balances or statuses.
- Duplicate existing work-list logic.

Challenge any proposed UX requirement that conflicts with actual administrative needs, existing business rules or security requirements.

Provide a better alternative when appropriate.

---

## 23. Expected deliverables before implementation

Before making substantial changes, produce:

1. An audit of the current administration console.
2. A complete inventory of existing pages and actions.
3. A mapping from current destinations to the proposed navigation.
4. A list of features and components that should remain unchanged.
5. Proposed layouts for key workspaces.
6. A list of genuinely necessary data or backend changes.
7. A capability and privacy impact assessment.
8. A financial regression-risk assessment.
9. A phased implementation plan with specific files and components.
10. A testing and acceptance plan.

Identify any recommendation that cannot be implemented safely using the current architecture.

Do not proceed with a broad rewrite without establishing which existing functionality can be reused.

---

## 24. Success criteria

The redesigned administration console should allow staff to:

- Immediately understand what requires their attention.
- Locate a member or delivery without searching multiple unrelated menus.
- Understand a delivery's operational and financial status.
- View every associated delivery from its trip.
- Resolve problems through a coherent support workspace.
- Process verification submissions efficiently.
- Handle payments, refunds and payouts without ambiguity.
- Access configuration and technical tools when necessary.
- Complete routine work without needing to inspect raw database records.

Suggested usability targets include:

- Reach an outstanding work queue directly from Overview.
- Open associated deliveries directly from a trip.
- Navigate between related records without copying identifiers.
- Identify the current blocking reason and authorized next action on financial records.
- Return to the same work queue after completing a review.

Validate these targets through actual usability testing.

## 25. Final direction

Wassla's administration console should become an operational control center, not a collection of database management pages.

The fundamental structure is:

**Overview tells staff what needs attention.**

**Operations explains what is happening across the marketplace.**

**Support helps resolve delivery problems.**

**Trust & safety protects marketplace participants.**

**People provides complete, authorized member context.**

**Finance controls and explains the movement of money.**

**Administration provides configuration and technical control.**

Preserve the existing operational depth. Remove the unnecessary complexity from the experience of using it.
