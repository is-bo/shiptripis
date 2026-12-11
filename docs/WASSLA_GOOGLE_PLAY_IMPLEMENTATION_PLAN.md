# Wassla Google Play implementation plan

**6 December 2026 · Proposed execution plan.** The linked [owner decisions](WASSLA_GOOGLE_PLAY_OWNER_DECISIONS.md) supply the PENDING approvals. This plan records future work. GP5 artwork is owner-approved. GP3 reviewer-account preparation and GP4 listing descriptions are deliberately deferred and still open. Source reports describe main at `7a336191`. Reconfirm the actual app, deployed revision, settings, provider facts and Play account before relying on any release claim.

## Shortest safe path to closed testing

| Order | Gate and what runs in parallel |
| --- | --- |
| **1 · Set scope** | Start E01–E03 in parallel. Decide the operator, sandbox, age/agreements, reporting policy, minimum retention and the form of Boost. Recruit eligible adult testers and prepare the device matrix, reviewer fixture recipe and listing outline while owner and adviser answers come back. |
| **2 · Build the minimum candidate** | In parallel, run policy and terms (A02–A04), moderation (A05–A06), pickup safety (A07), Boost (A08), privacy and media (A09–A11), and Android preparation (A12–A13). Enforce the approved synthetic scope (A01) and prove any reachable sandbox rails (A16). Use distinct worktrees for non-overlapping implementation. |
| **3 · Prepare review** | Complete GP3 (A14) and GP4 (A15) in parallel with stabilization. Reuse approved GP5 visuals, validate the captions against GP4, and queue owner listing approval. Draft declarations early and finalize against the released candidate (A18). |
| **4 · Sign, verify, submit** | After separate approvals, prepare one signed AAB on the authorized revision. Upload a draft and obtain Play split and runtime evidence (E04, A17). Use a regular internal track for proof if Play requires distribution first. Clear all applicable gates, record exact app/backend identity and submit the approved closed release (E05). |
| **5 · Start and maintain the clock** | Send the opt-in link once approved and available. Invitation, submission and installation alone do not create continuous opt-in. If Console applies the new-personal-account rule, keep at least **12 testers continuously opted in for 14 days** and record actual participation, feedback and fixes (E05, B01). Apply for production access only after qualification. [Google Play testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en) |
| **6 · Use the test window** | Work on section B and prepare C/E approvals in separate environments. Keep the closed candidate on its verified TEST service and recheck any pilot update against its changed flows and declarations. Commercial approval is a separate gate. |

Each task identifies its predecessors, the owner decisions needed for final implementation, the affected systems and parallel work. An acceptance gate can be proven with existing working behavior where specified. Any failed or unverified gate for a reachable feature requires a fix or an explicitly approved, enforced scope reduction before submission. Proof that a class is excluded may defer its full implementation. Disabling a UI control alone cannot establish exclusion when a direct API, deep link, backend job or stored state can still activate it.

**Common future implementation checks.** Use the current repository branch and lead rules, one scoped PR per task or tightly coupled package, with the full applicable Django/PostgreSQL, Go and Flutter suites and the repo gate including Schema drift. After a migration commit the regenerated contract. Preserve server authority, idempotency, money snapshots, two-step staff entry and reasoned audits, public allowlists and privacy tests. Translate EN/FR/AR and record required EN/AR 360 px screenshots for new mobile screens. Register new staff routes and helper actions in the corresponding inventories and keep sensitive moderation material out of the helper. Review races, permissions and money before merge. This document's source and scope checks are separate from those future implementation checks. [Repository rules](../CLAUDE.md) · [Plan checks and gate](WASSLA_DISCOVERY_PRO_PLAN.md#14-the-checks-every-package-runs-before-asking-for-review)

## A. Mandatory before closed testing

### A01 · Enforce the approved sandbox boundary

- **Scope and components.** Define a release matrix for roles, public surfaces, routes, origins, login, providers, payments and data classes. Enforce tester access and reachable features/data on the hosted TEST environment, including direct API, guest links and jobs. Use isolated fixtures and stores as needed. Components are VPS/gateway, Django/Go, Flutter release configuration and payment/storage settings.
- **Order, decisions and parallel work.** Start in wave 2 after E01–E03 establish the pilot and data basis. DEC-02, DEC-03, DEC-14, DEC-16. Medium to high. Parallel with A02, A05 and A12. Finish before A14/A16 and A17. If the current hostname could change to live, isolate it before pilot use or prove the approved design prevents installed testers reaching live mode.
- **Acceptance.** An invited adult can exercise the approved synthetic paths. A non-invited user, old test build or forged client request cannot reach excluded pilot data or services. Confirm real tester identifiers are minimized and handled, real proofs/contacts/original media are excluded from unverified paths, both payment providers are pinned to TEST if enabled, and no live credential, settlement, shipment or demo success is reachable. Record fixture reset/cleanup and any provider that remains enabled. [#122 release gates][122] · [#123 §§2–5][123] · [#125 §9][125]

### A02 · Publish effective notices and policies

- **Scope and components.** Produce approved EN/FR/AR privacy, terms, community, prohibited-items, deletion/support and pilot disclosure material. Link from Flutter, policy and guest web routes and Play. Correct public name/photo visibility, role-specific proof, recipients/guests, first deposit versus balance, DZD and refunds, route/location and exact-address claims, timing and unsupported guarantee claims. Use accurate privacy, backup, security and provider language.
- **Order, decisions and parallel work.** Wave 2 after E01/E03, DEC-01, DEC-02, DEC-06, DEC-07, DEC-10–DEC-12, DEC-14–DEC-17. Medium. Draft with A01, A05, A09 and A12 in parallel. Approve policy revisions before A03 final validation. Final wording and deadlines depend on proven A09–A11 behavior.
- **Acceptance.** Public URLs work unauthenticated over HTTPS, without geofencing, and show effective localized texts, real contacts and privacy rights. Notices explain necessary and optional inputs, purposes, audiences, provider destinations, measured deadlines and data holds. Test links in Android and web, guest and recipient disclosures, alt language/RTL, and the independent recording of any required affirmative purpose-specific consent. Run the static web check. [#120 gate review][120] · [#121 §§1, 6][121] · [#122 decisions 1–5, 13][122] · [#125 T8][125] · [#126 tasks 1–2][126]

### A03 · Record agreements and gate user contributions

- **Scope and components.** Publish a current, immutable revision of the applicable terms/rules. Record member, revision, server time and displayed locale once. Wire Flutter password, Google, returning and claimed-account flows and the shared Apple backend. Gate Django writes and staged uploads before side effects, including public profile, name/avatar, trips/tickets, parcels, deposit initiation, offer notes/Boost, reviews, chat, schedule/recipient notes and applicable participant-visible evidence. Include private Go KYC or Django payout uploads only if the approved onboarding rule applies.
- **Order, decisions and parallel work.** Wave 2 once DEC-06 and approved policy design from A02 are available. DEC-11 and DEC-15 for incorporated rules and receipt lifetime. Medium–high. Parallel with A05/A08/A12 with coordinated pub/deposit routes. A04 can implement in parallel after sharing the acceptance contract.
- **Acceptance.** Fresh, linked, claimed and existing users deal with missing/stale/unknown revisions. Verify duplicate/concurrent receipts, old unverified claimant, direct APIs and staged object ownership, a terms update during checkout and a content write denied before storage. Signed callbacks and owed refunds still reconcile. Reading, history, code use, progress, blocking, cancellation, deletion and approved safety/support remain available if someone declines. Check category and visibility of reports before restricting any safety intake. [#121 §1][121] · [#122 decision 4][122] · [#126 acceptance inventory and tasks 1–2][126]

### A04 · Enforce pilot age and guest capacity

- **Scope and components.** Implement the approved role eligibility in Flutter and Django, limited to the evidence needed. Include both browser and JSON guest checkout paths if covered. Keep recipient workflow account-free and add only the approved minimal rule.
- **Order, decisions and parallel work.** Wave 2 after DEC-07 and E03 pilot capacity opinion, coordinated with A03. DEC-06 if separate payer terms apply. Low–medium for one threshold, medium–high for jurisdiction-specific checks. Parallel with A06, A08 and A12.
- **Acceptance.** Server tests cover threshold, direct API, missing/stale attestation, claimed/returning accounts, capacity at new commitments and guest checkout as applicable. Preserve email, traveler ID and ticket checks, payer callbacks and recipient delivery code. Inspect stored data for the approved minimal proof, with no routine date of birth or extra documents unless approved. Align Play adult audience and available minor restriction with the actual policy. [#121 §5][121] · [#122 decision 4][122] · [#126 task 3][126]

### A05 · Add reporting and blocking before a match

- **Scope and components.** Flutter Discovery, detail and review controls, Django public/guest views, accounts blocks, matching, alerts, chat and media access. Report a profile/member, photo, trip, request/item image or review author from its visible context. Keep existing chat and review-content reports. Apply two-way visibility and new-contact restrictions to signed-in viewers, including direct links, without leaking review-author identity or closing an active deal.
- **Order, decisions and parallel work.** Wave 2 after DEC-08 and DEC-09, in parallel with A06 after agreeing the intake contract. High. Parallel with A02/A09. Coordinate matching code ownership with A08 and stage the changes serially where they touch the same entry points.
- **Acceptance.** Test every public surface and the agreed guest journey, sign-in returning to the correct target or the approved alternate guest behavior. Reject forged, hidden, stale photo-version and self targets. Test mutual block/unblock, signed media lifetime, both directions in lists, direct detail, preview, matching, interest, alerts and chat, including queued events near a block. Existing accepted-unpaid and funded cases keep authorized payment, codes, progress, evidence and safety exits in send/propose/block races. [#121 §5][121] · [#122 decisions 5, 9][122] · [#126 task 4][126]

### A06 · Staff moderation, escalation and remedies

- **Scope and components.** Extend Django Trust/Work list with public-content reports, categories, grouped targets and versioned evidence. Retain chat, review and Problems queues. Reuse photo removal, profile hide, journey pause and suspension. Add reversible request suppression for public visibility and fresh matching. Route nonmember/legal complaints and urgent safety alerts to the staffed owner and backup.
- **Order, decisions and parallel work.** Wave 2 after DEC-08–DEC-11, DEC-15 and staffing in E02. High. Parallel with A05 after contract agreement and A09, with shared staff console changes sequenced.
- **Acceptance.** An authorized staff member can receive, triage, dismiss, escalate, suppress or restore one synthetic case with private receipt, reasoned member notice and review channel. Test permission and two-step gate, own-case and two-staff races, stale photo/target version, rate limits, deduplication, malicious mass reports and protected evidence. Staff changes write audit records and do not alter the ledger. Owner and existing participants keep authorized access and ongoing handoff/support is accounted for before suspension. [#121 §5][121] · [#122 decisions 5, 9][122] · [#126 task 5][126]

### A07 · Make fictional parcel refusal usable at pickup

- **Scope and components.** Flutter pickup/request and Django declaration, Problems and cancellation. Link the approved prohibited-items policy at posting, offer review and pickup. Validate the allowed pilot catalog and blocked goods/category rules across descriptions, photos, free-text notes and direct API intake, with moderation for reported listings. Present inspection and explicit refuse/report guidance that reuses the mismatch case, with private urgent escalation and a separate existing cancellation quote. Capture the applicable declaration/rules reference.
- **Order, decisions and parallel work.** Wave 2 after DEC-11 and affected A02 policies. DEC-10 for escalation. Medium for the pilot path. Parallel with A04 and A09, coordinate A06 queues. A commercial interlock or fault outcome belongs to C04.
- **Acceptance.** A traveler can raise exactly one synthetic case for unsafe, sealed, damaged or mismatched contents and see reachable support. A report alone leaves codes, funds and capacity unchanged. Test simultaneous report/pickup, declined schedule-change attribution, cancellation vs real no-show, early/late cutoff, both relevant rails, mixed deposit and post-pickup dispute. Traveler cancellation uses the existing full-refund/zero-compensation quote. No suspicious parcel is settled as a no-show by this workflow. [#122 decisions 5, 11–12][122] · [#126 task 6][126]

### A08 · Remove the unclassified pay-linked ranking from the candidate

- **Scope and components.** Django Boost, ranking/preview/alerts, pricing, offer snapshots and guest checkout, Flutter EN/FR/AR, listing and staff/help copy. Implement reward-only or complete pilot exclusion as approved. Remove every pay-linked boost in score, badge, positioning or notification, including stale stored ranking state. For exclusion also refuse new positive commitments in the reachable pilot and prove old intents do not create one. Retain frozen deal history and physical money invariants.
- **Order, decisions and parallel work.** Wave 2 after DEC-12. Medium for reward-only or complete exclusion with evidence. Coordinate the already approved lowered-reward reconfirmation with the Round 4 offers/Boost work. If the case is reachable, close that protection before review. Parallel with A02/A09/A12; coordinate A05 matching files. The exact mixed offer requires the conditional E06 result before review. A separate Play product requires D02 and a separately approved candidate.
- **Acceptance.** Changing only a bonus never changes comparable compatible ranking, Matches preview or alert eligibility. Cover old/new/zero/expired/released/rematched intents, no incompatible matches, unchanged base and bonus amounts on frozen deals, idempotent edits/webhooks, reduced-bonus reconfirmation, fee display, unmatched deposit and physical refunds/payout. For reward-only show truthful traveler take-home and fee. For exclusion, test API, deep link, prior positive intent, offer freezing and UI fail closed for new benefit. [#121 §4][121] · [#122 decision 6][122] · [#124 technical handoff][124] · [Round 4 plan](ROUND4_BUILD_PLAN.md)

### A09 · Make deletion requests fulfillable and revoke access

- **Scope and components.** Android in-app deletion, public deletion/support and staffed request intake, Django/Go sessions, account data, push and app-local cache. Give requests verification, dates, narrow holds, status, outcome and completion evidence. Use the approved durable or staffed pilot mechanism. Revoke membership access, stop old device delivery within the proven bound, strip disposable links/derivatives and track open obligations without changing payment authority.
- **Order, decisions and parallel work.** Wave 2 after DEC-15 and DEC-17, with E02 mailbox, DEC-14 provider facts and A01 fixture scope. High. Parallel with A02/A05/A08, coordinate device proof with A13. Defer deeper T1/T2/T3 work only where the pilot can prove its actual obligations and limits.
- **Acceptance.** From a fresh Android install and from the web without the app, test password, Google-only, Apple-linked recovery/refusal, lost account email, guest and recipient requests, repeat requests and blocked payout/refund/dispute. Show receipt, bounded deadline, alternate verification and staged completion, preserving previously authorized settlement. Test another device, existing Go socket/KYC, stale refresh/rebind/push race, provider behavior, re-registration and account-local cache/data isolation. Verify an erased synthetic account across DB, queues, object store, recoverable copy and authorized projections. Disclose and document every justified residue. [#121 §§1, 6][121] · [#122 decision 13][122] · [#125 T1–T3, T8 and §9][125]

### A10 · Prove bounded sandbox copies and cleanup

- **Scope and components.** PostgreSQL, Redis, logs, S3/B2, backup/restore and maintenance workers. Record clocks for enabled pilot data, pending/orphan uploads, object versions, hold handling, failed jobs, exported data and backup age. Activate only relevant authorized limits and worker checks. Use narrow real-identifier processing, controlled fixtures and excluded real evidence paths to limit the work required for closed testing.
- **Order, decisions and parallel work.** Wave 2 after DEC-02, DEC-14 through DEC-17 and E03. Medium–high. Parallel with A09 and A11 using separate system surfaces. Any behavior required for reachable pilot data moves here from B03–B05.
- **Acceptance.** Show synthetic cleanup for each enabled pilot class in approved stores, including failed/missing media operations, scoped open-case exceptions, historical versions or dated verified expiry, quiet queues, and an isolated restore with outbound access fenced and completed erasures replayed or an equivalent tested pilot control. Record workload, oldest retained copy and escalation owner. Remove unproven one-hour/immediate erasure promises. [#121 §6][121] · [#125 T2–T4, T7 and §9][125]

### A11 · Limit evidence and verify metadata before collection

- **Scope and components.** Flutter image/picker and upload, Django and Go media acceptance, public notices and storage. Exclude original dispute video and unapproved real identity, ticket, bank and third-party evidence paths as chosen. Clean uploads before transmission and at intake for any permitted source able to carry metadata, with accessible alternatives, redaction guidance and fail-closed validation.
- **Order, decisions and parallel work.** Wave 2 after DEC-02 and DEC-16, aligned with A01/A10. Medium for narrow fixtures/exclusions, high for broad media support. Parallel with A06/A08/A12.
- **Acceptance.** Try synthetic metadata/orientation files, direct API attempts, invalid and canceled uploads, stale staged references and unsupported video. Inspect transmitted and stored bytes on every allowed path. Document location/audio processing by the actual candidate. Verify signing and network QA in A17 reproduces scope. A web or native path cannot bypass the approved limits. [#121 §§2–3, 6][121] · [#125 T5 and §§7–9][125]

### A12 · Prepare one traceable Android candidate

- **Scope and components.** GitHub manual Android workflow, build-input validator, Gradle and Flutter release defines, pubspec, runbooks and release record. Determine eligible version code, approved origins and signer fingerprint before signing. Use the existing workflow and pinned app dependency set unless a specific check establishes a defect. Align release-origin validation when needed, including API, WSS, KYC, payment return and public policy origin.
- **Order, decisions and parallel work.** Prep in wave 1 and finish in wave 2 after E01 and DEC-02 through DEC-04. Medium. Parallel with product streams, E01 and draft A15. Executing E04 needs DEC-05 authorization and approved candidate ref/settings.
- **Acceptance.** A reviewed release record carries ref/SHA, approved origins, exact backend, AAB checksum, app ID, version, signer, build ID and feature matrix. A wrong/missing input fails before signing or at the written release gate. Version code is unused and increasing for a new bundle, checked across tracks. Docs record both upload and Play signing certificate expectations and the permitted signed build route. [#123 §§1–4, 7][123]

### A13 · Verify enabled sign-in, Firebase and reminders

- **Scope and components.** Google Auth Platform, Firebase, GitHub release inputs, Flutter auth/notifications, Django OAuth and Go FCM. Match the Play SHA-1 Android client and Web client/backend audience, package/Firebase identifiers and authorized server sender. Test password always and optional Google/FCM only as scoped. Fix defects demonstrated by release-path tests.
- **Order, decisions and parallel work.** Prep in wave 2 after DEC-03, DEC-04 and E01. Certificate and final check depend on E04 where newly enrolled. Medium. Parallel with A09 and A16, and A12 except shared build inputs.
- **Acceptance.** Fresh Play install and intended external account can sign in, sign out and switch with no old-account delivery. If push is enabled, match Firebase tuple/project, deny/grant and refresh token, verify actual staff/marketplace event, socket/FCM fallback, one visible tagged arrival reminder, Yes/Running late/Ask me later, foreground/background/cold start and fallback when handler is suppressed. Verify backend includes the intended #118/#119 behavior, icon retention and navigation on release splits. If Google or push is excluded, prove the candidate and declaration reflect that approved exclusion. [#123 §§1–5, 7][123] · [#125 T2][125]

### A14 · Prepare GP3 reviewer accounts and scenarios

- **Scope and components.** **Deferred, open.** Prepare repeatable synthetic sender, approved traveler, funded deal, guest payer/recipient and distinct moderation/deletion fixtures. Provide English navigation and reusable credentials through Play App access. Operate one repeatable reset/provisioning path with least access.
- **Order, decisions and parallel work.** Draft in wave 1 with DEC-02 and DEC-03. Provision in wave 3 after A01, E02 and approved published feature scope. Validate through A17 with A04–A11 and A16 available. Medium. Parallel with A15 and preparation of A18.
- **Acceptance.** From a clean install reviewers reach each documented role, pickup/delivery and test checkout as applicable, a moderation example, report/block, rules and both deletion paths. Simulated proofs and funds use authorized fixtures. Reviewer credentials require neither staff access, personal proof, real money nor a one-time code delivered only to the owner. Repeat after a second review attempt. Keep credentials out of Git. [#121 §§1, 7][121] · [#122 decision 7][122] · [#123 §§5, 7][123] · [#124 closed testing][124]

### A15 · Prepare GP4 copy and package approved GP5 assets

- **Scope and components.** **GP4 deferred, open. GP5 artwork approved.** Write the EN/FR/AR short and full descriptions and sandbox release notes. Use the approved 512 px app icon, feature graphic and eight screenshots per locale from #120. Confirm captions/alt text, presentation, enabled features and intended market claims against GP4. Prepare the listing without redesigning approved artwork.
- **Order, decisions and parallel work.** Draft in wave 1 and complete in wave 3 once DEC-02, DEC-03, DEC-12 and the A02 copy / candidate scope are known. DEC-05 for final approval. Low–medium. Parallel with A14 and A18 drafts. E05 handles submission.
- **Acceptance.** Ismail approves final descriptions, captions and listing submission. Sample screenshots are synthetic, suitable in all three languages and do not promise guaranteed same-day delivery, escrow, insurance or unsupported paid visibility. Assets meet the verified format/size, count and locale requirements and appear correctly in Console. [#120 handoff and gate review][120] · [#121 §§5–6][121] · [#123 §§3–4, 7][123] · [#124 reward-only handoff][124]

### A16 · Verify sandbox payment paths and reconcile TEST providers

- **Scope and components.** Django finance, review fixtures, gateway/webhooks, Flutter hosted checkout and return, Stripe/Connect and Chargily TEST configuration, provider runbook. Confirm Ismail's December 5 EUR setup update with a synthetic traveler on the actual deployment. Correct the Chargily runbook's webhook-secret mismatch and verify actual Stripe platform/Connect endpoint separation for enabled scenarios.
- **Order, decisions and parallel work.** Wave 2 after DEC-02, DEC-03, E03 and A01. Medium–high. Parallel with A13/A15. Verify again with A08 and A14 in the integrated candidate. Keep production Connect activation in C02.
- **Acceptance.** On each reachable rail, test deposit, balance, guest pay, cancel/fail/expiry/recovery, late capture, duplicate callback and refund, settlement snapshot and DZD FX, mixed deposits as applicable, and delivery/protection/dispute/payout status without real execution. Match provider facts with server ledger, signed callback and state. Confirm credentials and provider webhook secrets stay server-only. A seeded funded case is repeatable. Any omitted rail is visibly and server-side outside the approved scope. [#121 §4][121] · [#122 decision 10][122] · [#123 §§2, 5, 7][123] · [#124 delivery money][124]

### A17 · Verify the signed AAB and the actual Play runtime

- **Scope and components.** Android bundle and Play split APKs, device lab and QA record. Match SHA, version/package and upload signer to E04, confirm actual installed Play signer, inspect manifest, tools, SDK/permission delta, artifact and API floor. Confirm 16 KB ELF and packaging for the exact candidate, including Play-generated splits and verified 16 KB execution. GP1's API 36, minSdk 24 and ELF evidence apply to its recorded hash.
- **Order, decisions and parallel work.** Wave 4 after E04 approval and artifact, A01–A16 applicable paths, and ready draft declarations. DEC-03 and DEC-05. High. Device matrix and test design can start during wave 1. Run supported device and backend scenario checks in parallel after the candidate is frozen. A18 final sign-off follows.
- **Acceptance.** Record AAB bundle validation, `PAGE_ALIGNMENT_16K`, ZIP alignment and signer of relevant Play-generated splits, and `16384` from a 16 KB runtime with compatibility mode off. Cover fresh Play install and supported ABIs/API configurations, including API 24 where Play-eligible, modern 4 KB and arm64 16 KB, with documented device catalog/coverage gaps. Exercise Android 16 edge-to-edge, gesture and three-button navigation, predictive Back, keyboard, large font, RTL/EN/FR and resizable devices. Run cold start, background and offline retry, sign-in/switch, picker/process death, secure storage, media upload, browser checkout, policies, moderation, deletion and enabled notifications on the approved signed candidate. Match TLS/WSS, provider and logs to approved destinations, with no Android debug/test-only flags, shell profiling override, unwanted permissions, dev endpoints or private provider credentials. Confirm release backup and cleartext are disabled. Review Play SDK/pre-launch findings with ownership and resolution. [#121 artifact and §§6–7][121] · [#123 §§5, 7.2–7.3][123]

### A18 · Reconcile and finalize Play declarations

- **Scope and components.** Play App Content, exact Android/backend scope, SDK and provider evidence. Use #121's worksheet and #125 corrections. Record Data safety, Financial features, IARC rating, audience, Ads, restricted App access, privacy/deletion URLs and the release facts behind each choice. Confirm Financial features “Other” for collection/disbursement against the actual prompt, and ask Play if classification stays ambiguous.
- **Order, decisions and parallel work.** Draft wave 3 alongside A14/A15. Finalize wave 4 after A02, A09–A11, A13–A17, E01 and E03. DEC-03, DEC-07, DEC-12, DEC-14 through DEC-17. Medium. E05 certifies/submits.
- **Acceptance.** Tie saved form/export, IARC results and disclosures to AAB hash and backend SHA/features/markets. Verify guest/required vs optional, actual transmission, TLS, persisted search/diagnostics/IDs, FCM before permission, photo/video sound and capture geotags before transmission, distinct initial/settlement financial sharing assumptions, hosted direct collection, account deletion and web request completion. Exclude unsupported optional claims and record the actual provider exemption evidence. Review any digital placement, sponsored labeling or SDK/permission change against Ads, billing and disclosures. [#121 §§1–7][121] · [#122 decision 7][122] · [#124 closed testing][124] · [#125 §§7–9][125]

## B. Work that can safely happen during closed testing

These are parallel test-window packages in an isolated environment. Bring any work required by the pilot's reachable flows into A before submission.

### B01 · Run tester QA and close candidate feedback

- **Scope and components.** Track activity, feedback, fixes and engagement via Play, Android and support. Prepare the production-access answers. Verify follow-up upgrades with a higher eligible version.
- **Order, decisions and parallel work.** Starts after E05. DEC-03 and DEC-05 for any changed candidate and approvals. Medium. Parallel with B02–B07 and C planning.
- **Acceptance.** Record actual continuous opted-ins, representative role/locale coverage, issue dispositions and changes. Verify feedback shows real use, including sign-in, applicable role and rail paths, and safety or accessibility fixes. With the next approved Play release validate in-place upgrade with the expected signer, rails still TEST and declarations still accurate. Maintain eligibility evidence if the 14-day requirement applies. [#122 decision 14][122] · [#123 §§4, 6–7][123] · [Google testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)

### B02 · Complete durable rights requests and access revocation

- **Scope and components.** Finish #125 T1/T2 beyond the pilot minimum. Shared Django app/web/staff rights case and authorized Go admission/revocation, FCM/installation housekeeping and Flutter local state.
- **Order, decisions and parallel work.** After A09. DEC-14, DEC-15 and DEC-17. High. Parallel with B04/B05 after agreeing erasure events and data identifiers.
- **Acceptance.** Cover Apple revocation refusal/retry across rollback, open obligations that keep only necessary records, member/guest/recipient verification and status, duplicate requests, second-device or socket cutoff, stale epoch/refresh/register races, raw token, session and binding expiry, redacted staff evidence and FID handling. Exercise enabled provider paths with the approved limits. [#125 T1–T2][125]

### B03 · Implement terminal data minimization

- **Scope and components.** Finish #125 T3. Django and Go data in PostgreSQL, recipient and guest payment side data, locations, parcel/journey, chat, reviews, reports, notifications, audit copies and exports. Set category clocks and minimum projections while preserving legitimate stable references and immutable financial meaning.
- **Order, decisions and parallel work.** After A09 and DEC-15 through DEC-17. High. Parallel with B04/B05 on separate stores after setting expiry/hold boundaries. Coordinate with C03 on finance side records.
- **Acceptance.** Track a synthetic subject marker across completed, pre/post-pickup, refunded, disputed and stale-pending cases. Due copies disappear while active-case access, necessary evidence, correct monetary reconciliation and authorized projections remain. Test guest/recipient data and re-registered account boundaries. [#125 T3][125]

### B04 · Complete object erasure and evidenced media hygiene

- **Scope and components.** Finish #125 T4/T5 for future real evidence in isolated storage. Extend worker category deadlines, pending, abandoned and orphan cleanup, attached parcel/payout objects, noncurrent versions and scoped holds. Close client/server metadata gaps and provide a safe alternate path for rejected uploads.
- **Order, decisions and parallel work.** After A10/A11 and approved media and retention policy, DEC-14 through DEC-16. High. Parallel with B02/B05. Coordinate payout object policy with C03.
- **Acceptance.** Test actual version absence or measured lifecycle under reduced privileges, partial failures, absent objects, ambiguous writes, old signed URLs, backlog fairness and hold-vs-delete race. Verify before-transmission and durable bytes for supported JPEG/PNG/WebP and any approved video containers, correct orientation, valid evidence and chosen audio handling. Cover unsupported formats and direct caller paths. [#125 T4–T5][125]

### B05 · Bound transport records and make recovery privacy-safe

- **Scope and components.** Finish #125 T7 beyond A10. Django outbox, Go email/FCM, Redis AOF/RDB, logs, restic, provider copies and recovery. Time-bound acknowledged payloads, gate retries on active authority, replay erasures/holds and observe version/backup bounds.
- **Order, decisions and parallel work.** After A10 and DEC-14, DEC-15, DEC-17. High. Parallel with B02–B04 subject to shared clock and request-state contract.
- **Acceptance.** Prove quiet streams expire at the approved age, active work recovers, duplicates stay safe, pre-erasure restore cannot send outbound before erasure replay and approvals, and operator receives bounded alerts with no sensitive payloads. Record oldest recoverable/retained copy and exercise a failed job. [#125 T7][125]

### B06 · Harden production builds and do unresolved Android coverage

- **Scope and components.** Protected owner-controlled signing path, pinned privileged Actions, tighter origin validator, candidate provenance, CI build permissions and targeted compatibility fixes established by device evidence. Use equivalent controlled signing if private-repo protected environment capability is unavailable. This work also includes an enabled push or OAuth defect discovered during the test. Clear any blocker on the active build before widening pilot access.
- **Order, decisions and parallel work.** After A12/A13/A17, DEC-04 and DEC-05 for any new build. Medium. Parallel with B02–B05. Required for production under C05.
- **Acceptance.** Wrong endpoint/fingerprint fails, privileged/release inputs are pinned and recoverable by the owner, least-access signing works, permissions/dependency changes are reviewed, and Play install, upgrades, OAuth, push and native split/runtime checks pass for any follow-up candidate. [#123 §§2, 6–7][123]

### B07 · Prepare commercial options and launch materials

- **Scope and components.** Draft corridor/role matrix, consumer document and billing variants, claims drills and legal/local translations. Reuse pilot feedback and schedule reviewer/provider work under E07. Prepare operational work in TEST or isolated staging.
- **Order, decisions and parallel work.** Starts once pilot policy and geography are known, DEC-18 through DEC-22 for selecting final variants. Medium. Parallel with B01–B06 and external reviews. Final scope follows E07.
- **Acceptance.** Drafts identify unresolved legal facts and exact target scope per route and rail. Test fixtures and public copy exclude uncleared claims. Counsel/provider evidence feeds C01–C05 and final approvals feed E08. [#122 decisions 8–14 and sign-off list][122]

## C. Mandatory before commercial launch

Where indicated, the gate applies earlier if a shipment, real evidence, live funds or broader distribution enters any track. Section B implementation may finish during the test, with live approvals kept separate.

### C01 · Enforce commercial market and consumer rules

- **Scope and components.** Server route, market and eligible service controls, Flutter, checkout, web disclosures, invoices/contracts and complaint channels. Enable cleared country pairs and directions only. Deliver applicable trader/operator disclosures, total price, fee/tax/FX, local language/accessibility, ADR, confirmation/copy, invoice and cancellation/withdrawal functions. Address any applicable Algerian registry/local hosting or EU/national obligations.
- **Order, decisions and parallel work.** Commercial wave 1 after E07 and DEC-01, DEC-06, DEC-07, DEC-18 through DEC-22. High. Parallel with C02/C03/C04 after agreeing the market/rail contract. Prep in B07.
- **Acceptance.** Verify retailer/platform/traveler responsibilities and tested lawful route and role restrictions through API and app, including unavailable markets and guest checkout. Record reviewed local-language pages and accessibility evidence, purchase confirmation, remedy and complaint tests, and correct Play country scope. [#122 decisions 1, 4, 8–12][122] · [#126 decision 2][126]

### C02 · Activate approved live physical rails and settlement safeguards

- **Scope and components.** Stripe/Connect, Chargily, bank/CCP operations, Django finance and VPS runtime. Replace the existing hard TEST gates only in the separately approved live package. Confirm the live Stripe account capability/API, including Accounts v2 work as needed by the approved platform, and approved DZD/manual paths. Reuse the Round 4 finance packages for their approved rules. Provision payout keyring, distinct live secrets, auditing and refund/payout operations.
- **Order, decisions and parallel work.** Commercial wave 1 after DEC-20, DEC-12 for physical Boost, E07 written provider/tax approval, and TEST evidence A16. High. Parallel with C01/C03 after defining ledger/archive boundaries. Separate owner approval for every activation and any live test transactions.
- **Acceptance.** Verify that any custody or escrow wording is expressly supported by the approval, exact providers and modes, server-only credentials, correct capture/refund and ledger reconciliation for deposits, balance, split currencies, FX, fees and guest pay, expiry and late capture, duplicate provider events and payout replay. Exercise the cleared live path under proper approval from intake through refund or payout and disputes, protect the 48-hour wait, late cancel/no-show policy and accepted payout currency. Audit manual evidence/refunds and role restrictions. Reconcile real provider read-back, staff records and ledger. [#121 §§4, 7][121] · [#122 decision 10][122] · [#123 §6][123] · [#124 physical money handoff][124] · [Provider runbook](PROVIDER_ACTIVATION_RUNBOOK.md)

### C03 · Release the production privacy and finance archive

- **Scope and components.** Implement #125 T6 restricted finance archive with deletable identity/evidence, and finish approval and verification of B02–B05 on live-equivalent systems. Define statutory field/expiry and provider erasure or independent-controller handoffs. Use separate authority and provider records for live and test. Remove demo data from the launch service by authorized operations.
- **Order, decisions and parallel work.** Commercial wave 1 after DEC-14–DEC-17, DEC-20, B02–B05 and E07 adviser evidence. High. Parallel with C01/C02 on distinct files once archives and needs are agreed.
- **Acceptance.** Prove a synthetic deposit, payout, reversal, dispute and refund reconcile identically before and after authorized erasure. Test late webhooks and holds, access and audit, expired provider links, Connect closure or its known blocked states, expiry of financial evidence, redacted receipts and direct/support export leakage. Verify controlled restore, rotation, storage and purge monitoring, provider lifetimes and approvals. Schedule separately authorized operations for production-only storage credentials, B2 key rotation and alert/timer setup. Update production notices and Play answers to match enabled flows. [#122 decision 13][122] · [#125 T1–T8 and §9][125]

### C04 · Enforce carriage, inspection and claims procedures

- **Scope and components.** Corridor/carrier goods rules and clear declaration/inspection instructions, refusal and safe handoff, Problems/disputes, Trust and support, duty/tax and evidence rules. Implement stronger refusal or a staff case outcome only if required by the approved real-carriage design. Link to claims, external redress and after-pickup emergency procedures.
- **Order, decisions and parallel work.** Commercial wave 1 after A07, DEC-10/DEC-11 and DEC-18–DEC-22 as applicable, E07 carrier/customs/insurer clearance. Medium for procedures, high for any pickup interlock or new staff settlement. Parallel with C01/C03 after agreeing route and evidence contracts. Any new money outcome needs a separately approved package.
- **Acceptance.** Test each permitted direction, declaration/rules snapshot, unsafe/unknown refusal and support; if approved, lock refusal and pickup against races and authorized resolution, preserve proper dispute routing after pickup, and prove no automatic fault/penalty on a report. Drill loss, damage, seizure/return, dangerous goods, complaints after 48 hours, recipients and guest payers. Publish only verified coverage and claims terms. [#122 decisions 5, 9, 11–12][122] · [#126 decision 6][126]

### C05 · Certify and stage the production candidate

- **Scope and components.** Android/Play, isolated production backend and providers, live app and notices, signing, monitoring, access controls and rollback. Keep installed test versions on their test service or explicitly planned migration. Validate OAuth consent/branding, DNS/support, monitoring, scoped object credentials, backup/recovery, protected signing, database roles and production image contents. Reuse the exact accepted candidate only if its configuration is appropriate and the release checks still apply.
- **Order, decisions and parallel work.** Commercial wave 2 after B06, C01–C04 and E07. DEC-01, DEC-04, DEC-05, DEC-12/DEC-13 as applicable, DEC-14 through DEC-22. High. Prep release record and operational evidence during the test, with final verification serialized against the settled candidate.
- **Acceptance.** If production origins or features change, use a new version and Play test it before promotion. Verify production artifact, traffic/data/finance evidence, provider readiness, no demo data, release and rollback restore drill, healthy jobs and staffed support, accurate store/media claims and declarations. Keep obsolete test clients from taking live payments. Commercial rollout requires E08. [#121 §7][121] · [#122 public release gates][122] · [#123 §6][123] · [#125 §9][125] · [Round 4 operations](ROUND4_BUILD_PLAN.md)

## D. Optional future improvements

### D01 · Free deadline-based urgency discovery

- **Scope and components.** Add a visible deadline-based sort/filter or tie-break for compatible parcels in Django discovery and Flutter, funded by no separate purchase. Avoid reward-linked prioritization without a separate approved classification.
- **Order, decisions and parallel work.** After A08 and only if DEC-12 authorizes the follow-up. Medium. Parallel with D03 or D04.
- **Acceptance.** Vary real pickup deadline, test equally for zero/positive reward, ties, stale windows, compatibility and unchanged alert eligibility unless expressly approved. Record observed conversion and time to match. [#124 decisions 1–2 and reward-only handoff][124]

### D02 · Independent digital placement and reconciliation

- **Scope and components.** Conditional on DEC-13. Play Billing catalog/client, Django server purchase verification, separate promotion entitlement and accounting, signed notification/reconciliation, Play merchant console and staff exports. For an approved regional program add market eligibility, required UX, external transaction and refund reporting and provider settlement. Physical checkout and traveler payable stay independent.
- **Order, decisions and parallel work.** After A08 and DEC-12/DEC-13 and any E06 Play program clearance. High with Play only, very high with alternative routes. Parallel with work outside matching and finance. If offered at launch the entire approved path is mandatory prior to C05, and if offered in closed testing it joins A.
- **Acceptance.** Test market eligibility from Play, both purchases independently, genuine localized prices, currency/fees/tax and supported library, pending/approved/cancelled, duplicate tokens, expiry race, failed fulfillment, offline recovery, verified once-only grant/consume, refund/reversal, authenticity and retry-safe notification, Play invoices and merchant settlement. Check license testers and no real pilot charges. No purchase event creates physical deposit credit or traveler payable. [#124 commercial options and technical handoff][124]

### D03 · Improve tester and support experience

- **Scope and components.** Short practice walkthrough, clearer feedback prompts, voluntary second review of complaints and transparency updates, via support docs, Play or staff operations as appropriate.
- **Order, decisions and parallel work.** After A06/E05. DEC-10 for added operational commitments and DEC-17 if affecting rights/support promises. Low–medium. Parallel with D01/D04 and closed-testing operations.
- **Acceptance.** Practice path is distinguishable from a real booking. Published support targets are staffed, measurable and preserve applicable deadlines and privacy. [#122 optional improvements][122]

### D04 · Higher declared-value cover or guarantee

- **Scope and components.** If requested, define expanded parcel cover with counsel and an insurer, claims operations and accurate checkout/marketing disclosures.
- **Order, decisions and parallel work.** After C04 and DEC-22 specifically approving higher cover. High. Parallel with D01/D03.
- **Acceptance.** Written coverage applies to the actual paid third-party route/mode, exclusions and claims handling are tested, costs are approved, and every claim matches the contract. [#122 decision 12 and optional improvements][122]

## E. Manual owner actions and external professional approvals

### E01 · Verify publisher, Console and key custody

- **Scope and components.** Owner verifies the Play account, identity/contact and trader prompts, account type/date and eligibility, app record and package, version history, track/device catalog, owners/permissions, both public certificate fingerprints and the recoverable upload-key path. Confirm Google Cloud/Firebase projects and existing publisher/merchant account facts.
- **Order, decisions and parallel work.** Wave 1. DEC-01, DEC-03, DEC-04. Medium. Parallel with E02/E03/A12 prep. Enrollment and actual first upload follow E04.
- **Acceptance.** Record account/track evidence, public contacts, relevant dates/prompts, approved signer arrangement and package. Test access recovery without collecting key passwords in Git or the release record. Note whether 12-for-14 applies. [#122 decision 1][122] · [#123 §§3–4][123]

### E02 · Name duty owners and establish real support

- **Scope and components.** Ismail assigns tester administration, moderation, privacy requests, legal escalation and backups for each. Set up and staff `contact@wassla.eu` and feedback channels, actual inbound mailbox/MX, sending/receiving and rights identity procedure. Gather an eligible tester cohort with cushion for dropouts and the planned country/device mix.
- **Order, decisions and parallel work.** Wave 1. DEC-01–DEC-03, DEC-09, DEC-10, DEC-17. Medium. Parallel with E01/E03 and Android prep. Required before A02/A09/A14 validation.
- **Acceptance.** Send and receive a synthetic request using the actual inbox and show acknowledgement, identity, escalation and resolution. Demonstrate response for urgent trust and compound refund/deletion cases. Record owners, backup duties and the tester plan. [#121 §§1, 6–7][121] · [#122 decisions 5, 13–14][122] · [#125 §8][125] · [#126 decision 5][126]

### E03 · Clear the pilot's real-data and provider obligations

- **Scope and components.** Privacy/commercial advisers as needed, actual controllers/providers, support, Play and Android. Confirm jurisdiction, onboarding/guest capacity, baseline hosting/DSA and ANPDP duties where applicable, notices/contract basis, rights and transfers. Obtain redacted evidence for host/backup and buckets, KYC, Firebase/FID, Google and Apple scope, mail delivery/tracking, Stripe/Chargily and bank handling, routing and staff tooling, Play/GitHub artifacts and tester administration. Map who collects, uses, receives and keeps each identifier and where.
- **Order, decisions and parallel work.** Start wave 1 alongside E01/E02. DEC-01, DEC-02, DEC-06, DEC-07, DEC-14 through DEC-17. High. Provide staged answers so independent A work can start. Full real-evidence and live-rail opinions belong in E07 unless the pilot scope brings them forward.
- **Acceptance.** Signed or recorded adviser/configuration answers on applicable duties, minimum input and proof, holding dates, third-country/provider role/transfer grounds, relevant regulator steps and exclusions. Verify with synthetic runtime evidence and use the results in A18. Unknown required authorization blocks the corresponding flow, including unavoidable tester data. [#121 E1–E7 and §7][121] · [#122 decisions 1–4, 8–9, 13][122] · [#125 §§7–9][125] · [#126 decision 2][126]

### E04 · Authorize and prepare the first signed Play test release

- **Scope and components.** Approve the exact ref, sandbox, separate deployment/config changes where needed and Android build. Run the existing manual AAB workflow on approved main, compare signer and checksum, upload as a Play draft, enroll approved signing if necessary, confirm version/certificate, collect split APKs and set the OAuth/Firebase certificate match if enabled. Authorize a regular Play internal track only if needed for A17 proof.
- **Order, decisions and parallel work.** Wave 4 after E01, A12 and candidate gates ready to build, coordinated with A13 and A17. DEC-02 through DEC-05. Medium. Parallel with final draft listing and forms. Follow A12 before signing and the authorized upload order before runtime proof.
- **Acceptance.** Record approval for each sensitive action, exact SHA/AAB/hash and allowed origins, upload and Play signer, certificate enrollment, track status and approved deployment. Confirm signed split availability and QA handoff. Validate any sideload migration/reinstall instruction and retain credentials in owner-controlled storage. [#123 §§4–5, 7.2][123]

### E05 · Submit closed release and start enrollment

- **Scope and components.** Play Console listing, App Content, draft closed release and invited group. Ismail approves effective texts and listing package, reviewer access and the declarations. The authorized operator sends the exact release for review and shares opt-in only when ready.
- **Order, decisions and parallel work.** Wave 4 after A17/A18, E04 and all applicable A gates. DEC-05 with the final pilot approvals recorded. Medium. Tester recruitment and pre-brief can run alongside A work. B01 starts after rollout.
- **Acceptance.** Console shows the intended closed track, approved markets and release, with listing and reviewer access verified. A real allowed account opts in and installs the signed test version. Log date, participation and eligible opt-ins, and keep at least 12 continuously opted in for 14 days if required. Do not infer production approval from passing the test. [#120 outstanding submission approval][120] · [#121 §7][121] · [#122 decision 14][122] · [#123 §§5–7][123] · [Google test eligibility](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)

### E06 · Obtain conditional Play classification or billing approval

- **Scope and components.** Play Support and merchant/program enrollment. Only if DEC-12 selects the mixed offer or DEC-13 selects a separately sold digital product, send the exact approved policy case or enroll the permitted billing route. Supply ranking/amount before and after, unmatched/expiry and receipt/refund examples, locales/markets and separation from delivery.
- **Order, decisions and parallel work.** Begin after conditional DEC-12/DEC-13 and separate outreach approval. Medium plus response lead time. Parallel with other A tasks. Blocks A08/A18 for a mixed closed candidate, or D02 and C05 for applicable commercial sales.
- **Acceptance.** Save written response applicable to the exact app/surface/offer, country/program terms and any enrollment/merchant approval. A general reply, silence or closed-track acceptance cannot establish classification. For digital closed tests verify license test accounts and test instruments. [#121 §4][121] · [#124 billing routes and Play evidence packet][124]

### E07 · Obtain commercial legal, provider and carriage clearance

- **Scope and components.** Ismail commissions Algerian commercial/privacy counsel, EU/local counsel for France, Spain and Germany, transport counsel, carriers, customs specialist, insurer, finance/regulatory and tax advisers, plus Stripe, Chargily and bank/CCP confirmations for enabled rails.
- **Order, decisions and parallel work.** Start during closed testing alongside B. DEC-01, DEC-14–DEC-22 as relevant. High external effort. Adviser workstreams can run in parallel using a shared proposed entity/route/rail matrix. Needed before commercial implementation is finalized and any actual activity.
- **Acceptance.** Written decisions cover controller and transfers, local registration and trader disclosures, capacity, DSA and consumer obligations, carrier/postal permissions and responsibilities, allowed goods and duties, claims/insurance, payment authority and safeguarding, chargebacks/withdrawals/refunds, accounting/invoice/VAT, traveler tax/DAC7 and retention. Resolve gaps by reducing the approved rollout or holding the affected feature/corridor. [#122 decisions 8–14 and professional sign-offs][122] · [#123 §6][123] · [#125 §9][125] · [#126 release requirements][126]

### E08 · Authorize production access and commercial rollout

- **Scope and components.** Apply for Play production access when required, submit public release and activate separately approved live routes/rails on the cleared production environment. Assign ongoing support, legal, privacy and finance operations. Obtain new owner approvals for public distribution, build, deploy/restart, switches and live provider activation as applicable.
- **Order, decisions and parallel work.** After B01 testing evidence and the applicable Console readiness requirements for the production-access application. DEC-05 covers application/rollout approval. Medium, external wait varies. The access application may proceed alongside C work once the readiness statements are supportable. Public or live activation also requires E07, C05 and all applicable commercial decisions.
- **Acceptance.** Production-access approval when applicable, verified release/program and countries, approved declarations and staged rollout/recovery record. The enabled service matches actually cleared money, carriage, claims and support scope. Confirm ongoing alert, monitoring, refund, purge and complaint ownership. [#121 §7][121] · [#122 decision 14][122] · [#123 §6][123] · [#125 §9][125]

[120]: https://github.com/is-bo/shiptripis/pull/120
[121]: https://github.com/is-bo/shiptripis/pull/121
[122]: https://github.com/is-bo/shiptripis/pull/122
[123]: https://github.com/is-bo/shiptripis/pull/123
[124]: https://github.com/is-bo/shiptripis/pull/124
[125]: https://github.com/is-bo/shiptripis/pull/125
[126]: https://github.com/is-bo/shiptripis/pull/126
