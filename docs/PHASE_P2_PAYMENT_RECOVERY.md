# P2: payment recovery and unpaid parcels (N-02, N-06)

Second-round test findings of 2026-12-02, first group. Ismail approved the review's recommendations
(addendum section 27). Built by the lead (Opus) with DeepSeek at max effort.

## N-02: the Chargily checkout could not be opened, and the payer was trapped

**Root cause, from the test server's own records (read-only).** Chargily's test API answers
`checkout_url` with `http://pay.chargily.dz/test/checkouts/<id>/pay`. The app opens only `https`
links, so it showed "We couldn't open the checkout page". The order then read as `resumable`, the
screen showed the error and "A checkout is already open" together, and Continue handed back the same
`http` link, which failed again. The payer was stuck until the checkout expired (30 minutes). Stripe
opened normally at the same time. `https://pay.chargily.dz/...` serves the same page with a valid
certificate.

Server:

- `ChargilyGateway.create_checkout` (`apps/finance/providers/chargily.py`) upgrades an `http://`
  link to `https://`, and refuses any link that is still not `https` or has no host with the existing
  `ProviderError("Chargily did not return a usable checkout.")`.
- **Start over.** `POST /api/payments/orders/<reference>/checkout` takes `"restart": true`. A restart
  never hands back the payer's own open checkout: the gate answers "settle", the old checkout is
  closed at its provider first, and a new one opens (201, new link). This is the path a tap on
  another rail already took, so no second close mechanism exists. A payment taken through the old
  checkout is recorded instead (`order_not_collectable`); one settling, or a checkout its provider
  cannot close, answers 409 `checkout_in_progress` with no link. The guest checkout has no restart
  (the open checkout belongs to the member who owns the order).

Phone (`checkout_section.dart`):

- A valid link is opened in the browser app, then, if that fails, in an in-app browser tab: still the
  provider's own page, never a payment form inside Wassla.
- The open checkout is one card, never an error on top of "already open": "Your payment is waiting"
  with Continue payment, Start over, Check again and the other rails under "Pay another way". After a
  failed open the same card reads "We couldn't open the payment page" with Try again, Start over and
  Copy payment link (only for a valid `https` link). A server refusal (for example 409 after Start
  over) shows above the card as before. One checkout call runs at a time.

## N-06: an unpaid parcel looked like a published one

- **Boost only once the request is published** (`open`), the rule of J7E. The server refuses a Boost
  on an unpaid request (`boost_request_not_active`), reports `can_edit` / `can_edit_boost` false
  until it is open, and no longer accepts `boost_eur_cents` when a request is created (the strict
  create serializer answers 400). The constant those checks used is renamed
  `PRE_COMMITMENT_STATUSES`: it still decides `can_cancel` and the saved request terms, which keep
  allowing an unpaid request.
- The phone's unpaid request shows "Not published yet" at the top, the status "Deposit unpaid", no
  Boost card and no "Travelers you've approached"; its button reads "Continue payment" when a deposit
  checkout is open, otherwise "Pay deposit". Cancel stays.
- Checked (read only): the sender's Home matches and discovery include only `open` requests.

## Tests rewritten to the new rule

Boost at creation or before the deposit was allowed by the old rule; these tests now set the Boost
after the deposit publishes the request, or assert the refusal: `boosts/tests/test_j2_boost.py`,
`parcels/tests/test_j2_posting.py` and `test_phase_j63_request_boost_total.py` (create with a Boost is
a 400; the deposit ceiling is tested without one), `finance/tests/test_j2_pricing_deposit_guest.py`,
`test_p_series_cross_currency_deposit.py`, `test_j2_h5_regression.py`. The AI helper's pricing notes
say the same (`INSTRUCTIONS.txt` regenerated).

New: `finance/tests/test_p2_checkout_restart.py` (seven restart cases), two link cases in
`test_chargily.py`, and `mobile/test/p2_payment_recovery_test.dart` (launch fallback, failed card,
copy, Start over, double tap, `http` link, the unpaid detail, 360 px English and Arabic).

## Decisions

- Start over replaces the review's "Cancel this checkout": cancelling alone would leave the payer
  on the same screen with nothing to tap, and Start over does the cancel as its first step.
- No new migration, setting or endpoint.

## Not done here

Nothing is deployed. A real Chargily test payment on a phone is owed once Ismail approves the deploy
and a phone build. The other second-round groups (push and photo, offers, posting, trips) are
separate packages.

## Screenshots

`docs/screenshots/p2/`: `waiting-en/ar`, `failed-en/ar`, `unpaid-top-en/ar`, `unpaid-en/ar`
(360 px, captured with `--dart-define=P2_SCREENSHOTS=true`).
