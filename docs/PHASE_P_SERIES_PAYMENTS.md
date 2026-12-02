# P-series. Payments: switching method, deposits in another currency, payout accounts

Date: 2026-12-02. Branch `claude/project-thread-vzmv4o`, one pull request into `main`.
Owner decisions of 2026-12-02, recorded in `docs/WASSLA_DISCOVERY_PRO_SPEC.md` section 24.
This package finishes what the O-series left blocked (`docs/PHASE_O_SERIES_OFFERS.md`, "Still blocked").

## What was reported and what was found

The brief (P-01 to P-07) was written outside the codebase. Each item was checked against the code
and, read-only, against the test server.

| Item | Report | Found |
| --- | --- | --- |
| P-01 | Chargily payments fail. | The server side works: test checkouts were created at the right amount (840 DA for EUR 3.00 at 280 DA/EUR) and Chargily's signed webhooks were applied. No Chargily payment was ever completed. The app was the problem (P-02). |
| P-02 | A payer cannot switch payment method. | Once a checkout was open, the shared checkout section showed only "Continue your payment" and "Check again" and hid the other rails, so a sender who opened Chargily could not switch to card. Testers deleted the parcel. The server already supports the switch (a checkout for another provider closes the open one). |
| P-03 | Changing currency after a deposit breaks acceptance. | The C1 preflight refused `funding_route_unavailable` whenever the deposit's currency was not one the traveler accepts. |
| P-04 | Payment rules block acceptance. | Same cause as P-03, plus a euro traveler without a Stripe account in production, which was reported with the same generic code. |
| P-05 | Guest payments are Stripe-only. | By design: a guest payer pays a deal balance on the rails the traveler accepts. No change. |
| P-06 | Boosts should be EUR-only with manual DZD settlement. | The premise is wrong. A boost is not bought upfront: it is added to the price and paid with the deal balance in the traveler's currency, and the traveler receives all of it (J2). Ismail kept boosts as they are. |
| P-07 | Stripe Connect is disabled. | Connect is fully built. It is off only because Stripe refuses to create connected accounts until the platform profile is acknowledged in the Stripe dashboard (Ismail's step), then server configuration (webhook, France allowlist, restart) that needs his OK. No code change. |

## What changed

### Server

- **A deposit paid in another currency pays Wassla's fee** (`apps/finance/services.py`
  `apply_posting_deposit_credit`). When the traveler has payout methods and none is in the deposit's
  currency, acceptance goes on. The credit is `min(deposit paid, deal platform total)` (commission
  plus any boost commission, `DealTermsSnapshot.platform_total_minor`). The traveler's price is
  collected in full on the traveler's own rail. Payment rows are never changed or relabelled. A
  same-currency deposit keeps today's rule, `min(deposit paid, order amount)`.
- **Agreeing still means payable.** In the cross-currency path the traveler's own rail is still
  checked by `preflight` with no deposit sources: payout profiles off, no payout currency, a euro
  traveler without a Stripe account in production, and live DZD execution off are still refused at
  acceptance.
- **`preflight`** (`apps/finance/payout_snapshots.py`) treats a credited capture in another currency as
  fee money: it is excluded from the source checks and is never the route's FX source (a DZD route
  never inherits a EUR deposit's rate) or funding source. Such a credit larger than the platform total
  is still `funding_route_unavailable`.
- **New refusal code `payout_account_required`** (409) for "production, euro payout, no Stripe
  account", which used to be the generic `funding_route_unavailable`. It comes first in
  `order_payment_options`'s reason order, and acceptance (both directions) and the balance checkout
  return it.
- **The unused deposit is refunded** when the deal is funded (`_refund_unused_deposit`, called from
  `_fund_deal_if_covered` in the funding transaction). Unused = deposit paid − refunded − credited. It
  is refunded on the deposit's own capture at that capture's frozen rate, with a stable key
  (`refund_key(attempt, "deposit_unused")`), so a replayed funding event answers the existing refund.
  It applies to a same-currency deposit larger than the agreed total too. Card refunds run
  automatically; Chargily has no refund API, so its refund waits in the staff refund queue like any
  Chargily refund. New refund reason `deposit_unused`, "Unused part of a deposit returned"
  (migration `finance.0039`, choices only, no SQL change).
- **Manual DZD payout gate** (`apps/finance/payout_manual.py` `_gate`): every applied source must still
  match the payout; the only exemption is a capture of the balance's own credit source in another
  currency while the credit stays within the platform total.
- **Order payload** (`apps/finance/serializers.py`): `deposit_credit_kind` (`""`, `price` or `fee`),
  `deposit_currency` and `deposit_unused_eur_cents` on the owner's order serializers and on
  `GET /api/deals/<id>/payment` (computed once per object). The traveler still sees only the status
  and outstanding amount.
- **`amount_below_provider_minimum`** is published by name when a converted amount is under Chargily's
  floor, instead of `provider_error`. The app already had copy for it.
- The AI helper skill (instructions and knowledge files) carries the new code, the fee-credit rule,
  the leftover refund and the new refund reason.

### Phone

- **"Or pay another way"** (`features/requests/checkout_section.dart`): with a checkout open, the
  screen keeps "Continue your payment" and "Check again" and lists the other available rails under a
  heading. A tap opens that rail; the server closes the open checkout. Guest, settling, in-progress and
  under-review states are unchanged. It covers the deposit screen and the deal payment screen, and is
  reachable from the "still confirming" screen through its existing "Back to payment".
- **`payout_account_required`** is mapped: the traveler gets "Set up your euro payout account" with the
  "Set up EUR payouts" button to their payout methods; the sender gets "The traveler isn't ready to be
  paid yet"; the checkout and payment options say the traveler must finish their euro payout account.
- The sender's copy for `funding_route_unavailable` no longer says the deposit cannot pay this
  traveler: "Payment isn't possible for this traveler right now. Choose another traveler, or cancel
  your request to get your deposit back in full."
- **Deal payment screen**: a fee credit is labelled "Your deposit (counts toward Wassla's fee)" with a
  notice that the traveler still gets their full price; an unused part says it is refunded in the
  deposit's currency once the delivery is paid in full (and, for dinars, that Wassla's team sends it).
- 14 new strings in English, French and Arabic; one replaced string removed.

## Tests rewritten to the new rule

| Test | Old assertion | New assertion |
| --- | --- | --- |
| `test_f1_payout_method_set_race.py::test_full_deposit_in_another_currency_waits_for_the_switch_and_pays_the_fee` (was `..._does_not_credit`) | acceptance refused `funding_route_unavailable`, no deal | deal `payment_required`, credit = platform total, outstanding = sender total − credit, no refund before funding |
| `test_posting_deposit.py::test_a_deposit_in_another_currency_pays_the_fee_and_acceptance_goes_on` (was `test_a_deposit_blocks_incompatible_acceptance_without_moving_funds`) | 409 `funding_route_unavailable`, nothing created | 201, credit = min(paid, platform total), deposit stays paid, no refund before funding |
| `test_posting_deposit.py::test_mixed_capture_is_returned_and_the_credited_deposit_stays_applied` | traveler enabled DZD too; the DZD capture was returned because the EUR credit did not match | traveler stays EUR-only, so the DZD capture is an unaccepted currency and is returned; the old scenario is now fundable |
| `test_posting_deposit.py::test_a_credited_dzd_deposit_prices_the_remaining_checkout_and_frozen_payout` | exactly one rail offered | the Chargily row is found among the offered rails (the EUR rail is now offered too) |
| `mobile/test/checkout_screen_test.dart` resumable tests (EN, AR) | the rail list is hidden | "Or pay another way" lists the other rail, not the open one, and a tap sends that provider |
| `mobile/test/o01_offer_refusal_test.dart` sender `funding_route_unavailable` | "your deposit can't pay this traveler" | "Payment isn't possible for this traveler right now" |

New: `apps/finance/tests/test_p_series_cross_currency_deposit.py` (17 tests: Chargily deposit with a
EUR traveler, deposits smaller than, equal to and larger than the fee, Stripe deposit with a DZD
traveler and its manual payout, both acceptance directions, `payout_account_required` in production,
same-currency regression and excess refund, a credit above the platform total, release before
funding, a boosted deal, the payload fields and the provider-minimum code) and
`mobile/test/p_series_payment_test.dart` (parsing, the deposit notices at 360 px in English and
Arabic, the checkout reason).

## Judgment calls

- `deposit_credit_kind` is read from the traveler's currently enabled payout methods. If the traveler
  changes currency after acceptance the label can change; the amounts do not.
- A traveler who changes currency after acceptance can make a same-currency credit become a foreign
  one larger than the fee; the balance checkout then refuses `funding_route_unavailable` and the sender
  can cancel for a full refund. This is the existing C1 behaviour.
- The leftover is refunded at funding, not at acceptance, so an unfunded deal releases the whole credit
  to a later traveler with no refund in between.

## Stripe Connect (P-07)

No code change. Order of steps:

1. Ismail completes the Connect platform profile in the Stripe test dashboard (marketplace, platform
   pays fees and covers losses, Stripe-hosted onboarding, Express dashboard) and accepts the
   responsibilities.
2. With his OK for each step: create the Connect webhook (secret kept on the server), switch Connect
   on for France only, restart, and onboard one synthetic French traveler. Sending payouts stays off.

## Checks

See the pull request for the CI run. Locally: the new and rewritten finance files, the O-series,
provider currency, checkout gate, J2, manual payout, concurrency, guest payment, invariants, payout
execution, control plane, recovery and boost files; `ruff`; `makemigrations --check`; `flutter analyze`
and the touched and related phone tests. `task check-drift` runs in CI (the migration is a no-op in
SQL).
