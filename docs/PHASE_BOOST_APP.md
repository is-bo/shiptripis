# Boost payment in the app (2026-12-18)

Flutter side of the paid Boost (PR #227 into `codex/wassla-next`), companion to backend PR #228.
The API was confirmed with #228. No backend change, no migration, no switch.

## Rules (Ismail, 2026-12-18)

- Payment comes before applying. A new Boost or an increase takes effect only after the server
  confirms its payment.
- Increases only. The sender pays the difference (delta) plus its fee, in the parcel's posting
  currency, and keeps the already paid Boost and its locked commission rate.
- No lowering, removing or cancelling a Boost separately.
- Extending the deadline keeps the paid Boost at no extra cost.
- A full refund of an unmatched request includes the fees and the Boost.
- No Boost charge at acceptance.

## What the app does

- `GET /api/parcels/<id>/boost` carries the paid Boost, the current economics and the server's
  `pending_payment` quote. The Boost screen shows the active Boost until its payment is confirmed.
- The sender reviews the server's quote (increase, fee, total, target and traveler total) and pays
  through the shared checkout. No amount is computed on the client. Editing the amount asks the
  server for a new quote.
- A `409 checkout_in_progress` or `payment_under_review` while changing the target reloads and
  returns to the server's pending checkout, including after editing an existing quote.
- A mismatch refresh reloads the payment order and the Boost state once, without looping.
- A malformed quote (wrong identity, not editable, or a target that differs from the request) is
  refused, the screen reloads and shows the refresh notice.
- After payment the receipt shows the active Boost outcome, and request pricing re-reads on the
  request live event so a Boost payment that finishes after leaving checkout is reflected.
- An unpaid quote is never shown as an active Boost.

## Decisions and checks

An applied Boost stays visible until payment is confirmed, retries reuse the pending order, and
the refund prompt uses the server's remaining refundable amount in the original currency.

`mobile/test/boost_payment_test.dart` covers the quote review, dinars resume, mismatch, hosted
outcomes, blocked edit (`checkout_in_progress` and `payment_under_review`), mismatch refresh
without looping and malformed quote.

Screenshots live outside git as
`boost-{new,increase,checkout,confirming,cancelled,failed,receipt}-{en,ar}-{light,dark}.png`.
