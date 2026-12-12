# C1 · Stripe EUR only

**Off by default.** No activation, live credentials, dashboard changes or
external transactions. All local exercises use synthetic data.

When enabled, a new commercial payment must use Stripe in euros. The same rule
covers guest selection, direct checkout, deposit credit, balance funding,
checkout recovery and payout execution. A changed country list prevents a new
commitment to an unsupported destination. Existing callbacks, reconciliation
and refunds retain their original payment identity. The DZD sandbox stays
available with the switch off.

The commercial deployment setting is independent of provider and business
switches. A live configuration must have both Stripe webhook credentials,
Connect and payout execution, an explicit country list, a platform account and
an approved configuration digest. A second rail or manual DZD execution
invalidates that configuration. The separate approval value binds the reviewed
platform, API version, country list and credential set. It must be provisioned
through controlled deployment settings following approval. No automatic
generation, secret logging or fallback to a different payment method.

The digest detects configuration changes. It does not establish Stripe approval
or check who controls the deployment settings. Before any future activation,
confirm the operator, merchant and Connect model, countries, KYC, taxes, receipt
requirements, fees, dispute process and authorized credential custody. Close or
reconcile outstanding pilot obligations before cutover. Exercise charge, payout,
refund and webhook recovery with the approved provider setup separately.
