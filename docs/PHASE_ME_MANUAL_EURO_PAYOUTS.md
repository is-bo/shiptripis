# Manual EUR payouts (W7, 2026-12-16)

## What and why

Travelers whose bank is in a country Stripe Connect cannot pay to (AE, TR, CN,
QA, SA, MA, TN) can now be paid their EUR earnings by hand. The sender pays
Wassla by card in EUR as usual; the money stays with Wassla; staff send the
exact EUR amount to the traveler's bank by international bank transfer and
record the transfer receipt, exactly like the existing manual DZD (dinar)
payouts. There is no currency conversion and no FX snapshot.

The countries live in one constant `MANUAL_EUR_COUNTRIES` in
`apps/finance/payout_manual_eur.py`, so adding GB, US or CA later edits one
tuple. Nothing assumes the list is fixed.

## Design

### One manual rail by currency

The manual rail is generalised by currency instead of cloned:

- `TravelerPayoutMethod` (one row per traveler and currency now, unique
  `(traveler, currency)` for non-empty currencies): the EUR row's `method` is
  `stripe_connect` for a Stripe country and `manual` for a manual country;
  DZD stays `manual`.
- `PayoutMethodVersion`: rail `manual` allows DZD or EUR with no Stripe
  account; `stripe_transfer` stays EUR.
- `Payout` snapshot pairing accepts `method="manual", payout_currency="EUR",
  payout_amount_exponent=2`, no Stripe account and no FX fields.
- `PayoutAttempt` allows `rail="manual"` with DZD or EUR.
- The existing PostgreSQL relation guards in migrations 0013, 0014, 0017 and
  0024 are currency-agnostic and still hold for a manual EUR method; the
  method/rail trigger compares `m.method` to the version rail, which matches
  when the EUR row is `manual`.
- New migration `apps/finance/migrations/0045_manual_eur_payouts.py`.

### Bank details and validation

`DzdPayoutProfileRevision` (class and table names kept) now stores both
manual profile shapes: `currency` (`DZD` default or `EUR`), `bank_country`,
encrypted `iban_encrypted`, `bic_encrypted`, `bank_name_encrypted` and
`iban_last_four`. A check constraint keeps each row exclusively one shape.
`validate_manual_eur_bank` (pure, in `payout_manual_eur.py`) validates the
country, normalizes and checks the BIC (8 or 11 alphanumerics, positions 5-6
equal the bank country) and the account: an ISO 13616 mod-97 IBAN whose prefix
is the bank country for IBAN countries (AE, TR, QA, SA, TN; GB kept ready), or
a 6-34 character letters/digits account number for countries outside the
SWIFT IBAN registry (CN, MA). Names are validated as for DZD. A bank document
image or PDF is attached with the existing `account_document` upload endpoint
(`payout_evidence.py` now accepts a plain PDF bank document). Duplicate-account
detection uses a new keyed fingerprint (`manual_eur_account_fingerprint`).

### Policy switch

`payments.payout.manual_eur_enabled` is parsed by `PayoutPolicy`; a revision
that never set it reads as on (no money moves on this rail without a staff
review and a staff-sent transfer), so no seed revision is needed. It is editable in the staff Business settings page as a
new audited settings version (`PayoutSettingsForm`, audit
`settings.version_created`). Read at the moment of the action:
when off, new manual EUR preference setups, new manual EUR profile submissions
and new funding onto a manual EUR method are refused with
`manual_eur_payouts_disabled`; staff can still pay out already-funded manual
EUR payouts.

### Member API

- `set_preference` switches the EUR row to `manual` with a manual version
  (rail `manual`, currency EUR, country, status `setup_required`) for a manual
  country, and back to `stripe_connect` / `stripe_transfer` for a Stripe
  country. A country in neither list keeps `CountryUnsupported` (response
  extended with `manual_countries` while the switch is on).
- `POST/GET /api/payouts/profiles/eur-manual` mirrors the DZD profile endpoint:
  holder names, `bank_country`, `iban` (IBAN or plain account number), `bic`,
  `bank_name`, `proof_reference`, `expected_revision`, consent. It creates the
  EUR revision, a new method version, sets `pending_review`, and writes the
  same audit rows as DZD.
- The mobile `eur` rail object gains `rail` (`stripe_connect` | `manual`),
  `manual_countries` (empty when the switch is off) and, on the manual rail,
  DZD-like state/ready/blocking reasons with `configure_eur_manual` /
  `replace_eur_manual_profile` actions and an allowlisted profile summary
  (reference, review_state, iban_last_four, bank_country, submitted_at). Full
  IBAN, BIC and bank name never appear in member payloads.

### Funding, snapshot, release and execution

- `choose_method` still picks by currency; `preflight` refuses a manual EUR
  method with `manual_eur_payouts_disabled` when the switch is off.
- `create_snapshot` decides `Payout.method` from the method row/version rail:
  manual EUR stores method `manual`, currency EUR, exponent 2, no FX, the
  frozen profile revision, and blocks on `payout_setup_required` until
  `approved_profile(profile)`.
- `payout_release`, `payout_setup_reconciliation` and `payout_mobile` handle
  manual EUR payouts on the staff list, never arming automatic Stripe
  execution. `payout_sweeper` and Stripe execution keep filtering
  `method="stripe_transfer"`.
- `payout_manual` generalises its gate: DZD keeps the Chargily FX checks and
  `PAYOUT_DZD_EXECUTION_ENABLED`; EUR requires Stripe EUR sources matching
  `payout_source_matches`, no FX fields, and is not gated by the DZD flag.
  Attempts use the payout currency; ledger posting is identical (EUR cents).

### Staff console

- The manual payout queue (`finance/manual-dzd`, now including a `manual`
  rail filter) shows both DZD and EUR manual payouts with currency shown
  everywhere (`€123.45` vs `12,345 DZD`).
- The manual payout detail page handles EUR profiles: masked destination
  (bank country, IBAN last four), audited reveal of holder, IBAN/account,
  SWIFT/BIC, bank name and bank country behind `view_payout_sensitive`, bank
  document wording, and the instruction "Send by international bank transfer
  in EUR; Wassla pays its sending fee (SHA)".
- Payout method reviews include EUR profiles, show the bank document (image or
  PDF link), keep the name consistency check against the approved ID and the
  same own-case refusals. The reveal response and audit work as for DZD.
- Person profile payouts history and readiness labels show manual EUR payouts
  and receipts.

### Mobile app

- Choosing EUR payouts shows Stripe countries and manual countries; picking a
  manual country saves the preference and opens the new "EUR payouts by bank
  transfer" screen (`eur_manual_setup_screen.dart`), modelled on the DZD setup
  screen: holder names, fixed bank country, IBAN or account number, SWIFT/BIC,
  bank name, bank document upload, validation, revision conflict handling,
  loading/error/offline states, RTL, and the fee and staff-review notices.
- The EUR card shows the manual status (setup, under review, needs attention /
  correction / rejected, ready, inactive), masked last four of the account and
  the configure/replace actions.
- All new strings exist in English, French and Arabic.

## Tests

- `apps/finance/tests/test_manual_eur_payouts.py`: validation table (valid
  IBANs for AE/TR/QA/SA/TN, bad checksum, another country's IBAN, CN/MA
  account numbers, BIC length/country, Stripe and DZ refused), preference
  switching, profile submission + audit rows + duplicate account + reused
  proof + switch off + non-manual country, API payload privacy, review
  decisions, funding preflight/refusal/snapshot fields and block rules,
  execution prepare/begin/confirm with receipts and ledger, foreign-currency
  provenance refusal, FX-field refusal, Stripe execution never picking manual
  EUR, and each new/changed database constraint refusing a wrong row.
- `apps/admin_panel/tests/test_manual_eur_console.py`: manual list and detail
  currency display, audited reveal and capabilities, EUR profile review with
  bank document and reveal, and editing the policy switch with audit.
- Mobile widget tests in `test/manual_eur_payout_test.dart`: country list and
  navigation, status card, form submission, validation, Arabic RTL and offline
  state.
- Whole `apps/finance` and `apps/admin_panel` suites and the touched mobile
  tests were run.

## Operator steps

1. Deploy migration `finance/0045_manual_eur_payouts`. The policy switch
   `payments.payout.manual_eur_enabled` reads as on until staff set it; it can be switched off (or on) in Business settings with a reason, which
   writes an audited new settings version.
2. A traveler chooses EUR payouts and one of AE, TR, CN, QA, SA, MA or TN,
   submits bank details and a bank document. Finance reviews the profile in
   Payout method reviews (identity attestation and name check as for DZD).
3. Once a funded payout is released, it appears on the manual queue. An
   operator claims it, starts the transfer, reveals the bank details (audited),
   sends the exact EUR amount by international bank transfer with SHA (Wassla
   pays the sending fee), uploads the transfer receipt and confirms settlement.
4. The EUR obligation is discharged in the ledger when settlement is recorded.
