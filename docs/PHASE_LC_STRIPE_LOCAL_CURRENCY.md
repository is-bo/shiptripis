# LC: Stripe payouts in pounds and dollars (UK, US, Canada), 2026-12-16

Owner's decision (16 Dec 2026): travelers banking in the United Kingdom, the United States and Canada
are paid by Stripe now, in their own currency. Built on PR 201 (Portugal).

## How it works
- `CONNECT_PAYOUT_CURRENCY` (config/settings/connect.py) names each Connect country's one payout
  currency: FR, DE, ES, PT euros; GB pounds; US dollars; CA Canadian dollars. The country ceiling is
  its keys. A French platform may pay accounts in these regions (Stripe "cross-border payouts",
  separate charges and transfers).
- The connected account is created with that default currency; readiness requires it and a bank in
  that currency (the column is still named `eur_bank_present`).
- Transfers are unchanged: euros, one per funding source, checked against the euro allocation.
- Stripe converts each euro Transfer on arrival in a GBP/USD/CAD account. Before the bank stage,
  `_arrived_minor` reads each transfer payment's balance transaction in the account's scope
  (`retrieve_transfer_arrival`) and sums the net amounts. The bank payout pays exactly that, in that
  currency. A reversed, unknown, wrong-account, wrong-currency, wrong-mode or zero arrival opens the
  `transfer_arrival_mismatch` hold and pays nothing; a Stripe outage defers.
- The disbursement row records the bank currency and amount; its allocations stay in euro cents, and
  the ledger stays in euros (the traveler's euro payable is discharged when Stripe says `paid`).
- Database: `fin_disbursement_rail` allows EUR, GBP, USD, CAD; the execution guard lets a euro payout
  be allocated to a non-euro disbursement and keeps the "allocations never exceed the payout" bound
  for euro disbursements only (migration 0044). Schema contract regenerated.
- Console: the payout's bank payouts show the converted amount next to the euro amount.
- App: the Stripe set-up copy no longer says "European bank account".

## Who pays the conversion
Stripe's conversion and cross-border fees are platform fees (Wassla pays Stripe's fees, as already
configured). The traveler's earnings are fixed in euros; the converted amount is Stripe's.

## Tests
`apps/finance/tests/test_stripe_local_currency.py`: the country/currency table, the bank-currency rule,
readiness (a GB account in pounds is ready, in euros is not), a full pound payout (euro transfer,
pound bank payout of the converted amount, paid, euro ledger balanced), waiting for pound balance,
four arrival mismatches held, a euro account never reads a conversion, a Canadian bank payout failure
reconciles. Existing payout execution tests pass unchanged apart from the new plan signature.

## Deploy steps (owner's OK needed; not done here)
1. Add GB, US, CA (and PT) to `STRIPE_CONNECT_ALLOWED_COUNTRIES` on the server.
2. Stripe dashboard, test then live: Connect settings, add the United Kingdom, the United States and
   Canada (and Portugal) to the countries where connected accounts can be onboarded.
3. Run one test onboarding per new country before switching it on in live.

## Switzerland (2026-12-17)
Switzerland joins in Swiss francs (`"CH": "chf"`), the same way: migration `finance/0047` adds CHF to
`fin_disbursement_rail` and to the execution guard. See PHASE_NC2_BE_NL_IT_CH_CATALOGUE.md.
