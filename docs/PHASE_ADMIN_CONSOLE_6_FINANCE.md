# Staff console 6 · Finance

Based on #251. Luna implemented the console and regression tests. Astra reviewed the changes, authorization, financial invariants and concurrency separately and ran the cross-screen demonstrations. No change to settlement services, provider configuration, permissions, schema or the ledger.

## Acceptance record

| Scenario | Evidence |
| --- | --- |
| 19 · Investigate | Open **Unresolved → Investigate** for a simulated amount mismatch on attempt 40. The list uses the same attention query as the worklist. Review the order and provider amounts, the reason and available action before confirmation. Provider details are secondary. See FinanceOperationsTests. |
| 20 · Refund | **Payment** shows a DZD charge. **Refund** shows a separate completed €25 return. The refund page links to its own original attempt when authorized. See ConsoleDisputeFinanceTests for confirmation, audit and refusal outside the dispute workflow. Manual settlement remains separate. Only success confirms money returned. |
| 21 · Manual transfer | Compare **Processing**, **Settled**, **Blocked** and **Method**. The profile review identifies bank evidence type, keeps sensitive fields masked and uses the existing protected evidence view. A transfer needs the authorized operator, a prepared instruction, evidence and a settlement attestation. Stripe has no manual completion shortcut. |
| 22 · Duplicates | The demo below and test_manual_cancel, test_manual_cancel_guard, test_manual_cancel_reconciliation, test_manual_cancel_console and the PostgreSQL manual race test cover refusal, replay, simultaneous requests, stale versions, lock ordering and rollback. |
| 23 · Environment | Registers default to the configured environment. Other environments show history with direct writes refused. Filtered links retain validated parameters. Methods belong to the traveler and span environments, labeled on Overview. See test_finance_registers and the operator navigation and exception tests. |
| 24 · Currencies | **Processing** shows 15,600 DZD at the frozen 260 DZD per euro alongside the €60 ledger obligation. The DZD payment detail uses provider units and exponent. No totals combine unlike currencies. |
| 25 · Differences | **Reconciliation** preserves six comparisons, mismatched rows, differences, scope and limits. Tables scroll within labeled keyboard regions. The operator test injects a discrepancy and checks the raised state. |

## Unsent transfers, using isolated test records

1. **Dinar before → confirmation → cancel refused**. Attempt 1 of payout 19 was processing. The claiming operator omitted the bank confirmation. The server refused the request and left its version and status unchanged. After confirmation and a reason, the instruction was canceled. Funding reservations were released and the payout was eligible again. The traveler was always owed the €60. Payout 20 remained genuinely settled in this simulation.
2. **Euro before → confirmation → euro owed**. The €60 manual settlement for payout 21 had been recorded in error. Its original posting and receipt remained. One reversal linked to the original, one cancellation was audited and a new payment was required.
3. **Owed register, ledger and reconciliation → repaid → after register, ledger and reconciliation**. A new instruction, sequence 2, completed through the local test harness. It created one new payout posting. The previous attempt remained canceled. No bank or provider received an instruction.

| Snapshot | Settled | Outstanding | Settlement row mismatches | Difference |
| --- | ---: | ---: | ---: | ---: |
| Before | €120 | €230 | 0 | €0 |
| Processing canceled | €120 | €230 | 0 | €0 |
| Erroneous settlement reversed | €60 | €290 | 0 | €0 |
| Valid replacement settled | €120 | €230 | 0 | €0 |

The figures cover the full TEST fixture. The separate finance review traced the locked actor and current role, fresh verification, own-case, mode, hold, dispute and allocation checks, version and sequence checks, original ledger leg reversal, release and audit in the existing transaction. The console never supplies a replacement amount. The helper cannot cancel. See [the cancellation handoff](handoff/UNSENT_MANUAL_PAYOUTS.md).

## Boost and access

The [Operations examples](PHASE_ADMIN_CONSOLE_4_OPERATIONS.md) use the same records. **Boost failed** shows the €6.25 failed increase on parcel 32, leaving €5 active. **Boost paid** shows the second €6.25 capture on parcel 33. A €25 posting plus two €6.25 captures fund one €37.50 delivery, including €10 Boost and €2.50 in Boost fees. **Boost refund** shows one of the three successful refunds on unmatched parcel 34. The other two are the €25 posting and first €6.25 capture. The investigation screenshot uses a temporary rolled-back anomaly on attempt 40.

Support-only staff lack the Finance destination and cannot use the protected financial actions. Focused checks include the access and shell tests, destination approval, CSRF, authorization changes, queue scope, reconciliation, query ceilings and manual EUR and DZD flows. Full suites run on GitHub. All examples are synthetic, including proof previews. No live settings, real transfers, real email, device tests or deployment.

## Browser evidence

Open individual captures at their original width. The two **view** entries show the confirmation area at normal scale. The other records are full pages. The before views use #251. The final pages were also checked at 360 px.

| Screen | 1440 px | 390 px |
| --- | --- | --- |
| overview | [1440 px](screenshots/admin-finance/overview-1440.png) | [390 px](screenshots/admin-finance/overview-390.png) |
| unresolved | [1440 px](screenshots/admin-finance/unresolved-1440.png) | [390 px](screenshots/admin-finance/unresolved-390.png) |
| investigate | [1440 px](screenshots/admin-finance/investigate-1440.png) | [390 px](screenshots/admin-finance/investigate-390.png) |
| payments | [1440 px](screenshots/admin-finance/payments-1440.png) | [390 px](screenshots/admin-finance/payments-390.png) |
| payment | [1440 px](screenshots/admin-finance/payment-1440.png) | [390 px](screenshots/admin-finance/payment-390.png) |
| refunds | [1440 px](screenshots/admin-finance/refunds-1440.png) | [390 px](screenshots/admin-finance/refunds-390.png) |
| refund | [1440 px](screenshots/admin-finance/refund-1440.png) | [390 px](screenshots/admin-finance/refund-390.png) |
| payouts | [1440 px](screenshots/admin-finance/payouts-1440.png) | [390 px](screenshots/admin-finance/payouts-390.png) |
| register | [1440 px](screenshots/admin-finance/register-1440.png) | [390 px](screenshots/admin-finance/register-390.png) |
| manual | [1440 px](screenshots/admin-finance/manual-1440.png) | [390 px](screenshots/admin-finance/manual-390.png) |
| processing | [1440 px](screenshots/admin-finance/processing-1440.png) | [390 px](screenshots/admin-finance/processing-390.png) |
| settled | [1440 px](screenshots/admin-finance/settled-1440.png) | [390 px](screenshots/admin-finance/settled-390.png) |
| blocked | [1440 px](screenshots/admin-finance/blocked-1440.png) | [390 px](screenshots/admin-finance/blocked-390.png) |
| methods | [1440 px](screenshots/admin-finance/methods-1440.png) | [390 px](screenshots/admin-finance/methods-390.png) |
| method | [1440 px](screenshots/admin-finance/method-1440.png) | [390 px](screenshots/admin-finance/method-390.png) |
| exceptions | [1440 px](screenshots/admin-finance/exceptions-1440.png) | [390 px](screenshots/admin-finance/exceptions-390.png) |
| reconciliation | [1440 px](screenshots/admin-finance/reconciliation-1440.png) | [390 px](screenshots/admin-finance/reconciliation-390.png) |
| exports | [1440 px](screenshots/admin-finance/exports-1440.png) | [390 px](screenshots/admin-finance/exports-390.png) |
| dinar before | [1440 px](screenshots/admin-finance/dinar-before-1440.png) | [390 px](screenshots/admin-finance/dinar-before-390.png) |
| view dinar before | [1440 px](screenshots/admin-finance/view-dinar-before-1440.png) | [390 px](screenshots/admin-finance/view-dinar-before-390.png) |
| cancel refused | [1440 px](screenshots/admin-finance/cancel-refused-1440.png) | [390 px](screenshots/admin-finance/cancel-refused-390.png) |
| dinar owed | [1440 px](screenshots/admin-finance/dinar-owed-1440.png) | [390 px](screenshots/admin-finance/dinar-owed-390.png) |
| euro before | [1440 px](screenshots/admin-finance/euro-before-1440.png) | [390 px](screenshots/admin-finance/euro-before-390.png) |
| view euro before | [1440 px](screenshots/admin-finance/view-euro-before-1440.png) | [390 px](screenshots/admin-finance/view-euro-before-390.png) |
| euro owed | [1440 px](screenshots/admin-finance/euro-owed-1440.png) | [390 px](screenshots/admin-finance/euro-owed-390.png) |
| owed register | [1440 px](screenshots/admin-finance/owed-register-1440.png) | [390 px](screenshots/admin-finance/owed-register-390.png) |
| owed ledger | [1440 px](screenshots/admin-finance/owed-ledger-1440.png) | [390 px](screenshots/admin-finance/owed-ledger-390.png) |
| owed reconcile | [1440 px](screenshots/admin-finance/owed-reconcile-1440.png) | [390 px](screenshots/admin-finance/owed-reconcile-390.png) |
| repaid | [1440 px](screenshots/admin-finance/repaid-1440.png) | [390 px](screenshots/admin-finance/repaid-390.png) |
| after register | [1440 px](screenshots/admin-finance/after-register-1440.png) | [390 px](screenshots/admin-finance/after-register-390.png) |
| after ledger | [1440 px](screenshots/admin-finance/after-ledger-1440.png) | [390 px](screenshots/admin-finance/after-ledger-390.png) |
| after reconcile | [1440 px](screenshots/admin-finance/after-reconcile-1440.png) | [390 px](screenshots/admin-finance/after-reconcile-390.png) |
| accounts | [1440 px](screenshots/admin-finance/accounts-1440.png) | [390 px](screenshots/admin-finance/accounts-390.png) |
| boost failed | [1440 px](screenshots/admin-finance/boost-failed-1440.png) | [390 px](screenshots/admin-finance/boost-failed-390.png) |
| boost paid | [1440 px](screenshots/admin-finance/boost-paid-1440.png) | [390 px](screenshots/admin-finance/boost-paid-390.png) |
| boost refund | [1440 px](screenshots/admin-finance/boost-refund-1440.png) | [390 px](screenshots/admin-finance/boost-refund-390.png) |
| Before · overview | [1440 px](screenshots/admin-finance/before-overview-1440.png) | [390 px](screenshots/admin-finance/before-overview-390.png) |
| Before · investigate | [1440 px](screenshots/admin-finance/before-investigate-1440.png) | [390 px](screenshots/admin-finance/before-investigate-390.png) |
| Before · payment | [1440 px](screenshots/admin-finance/before-payment-1440.png) | [390 px](screenshots/admin-finance/before-payment-390.png) |
| Before · refund | [1440 px](screenshots/admin-finance/before-refund-1440.png) | [390 px](screenshots/admin-finance/before-refund-390.png) |
| Before · processing | [1440 px](screenshots/admin-finance/before-processing-1440.png) | [390 px](screenshots/admin-finance/before-processing-390.png) |
| Before · settled | [1440 px](screenshots/admin-finance/before-settled-1440.png) | [390 px](screenshots/admin-finance/before-settled-390.png) |
| Before · method | [1440 px](screenshots/admin-finance/before-method-1440.png) | [390 px](screenshots/admin-finance/before-method-390.png) |
| Before · reconciliation | [1440 px](screenshots/admin-finance/before-reconciliation-1440.png) | [390 px](screenshots/admin-finance/before-reconciliation-390.png) |

### Follow-up checks

The first CI run exposed three refund fixture failures and a Finance overview test with no operator. The shared helper examples now use the related payment's environment just as the refund service does. Existing queue cardinality, privacy, email, audit and query assertions remain in place. The overview test supplies its signed-in reviewer and separately denies a Support user. An unknown environment remains available as read-only history. A mismatch between a refund and its payment blocks manual settlement.

The [1025 px reconciliation view](screenshots/admin-finance/view-owed-reconcile-1025.png) shows the wider state column at the sidebar breakpoint. The six comparisons and totals remain unchanged.
