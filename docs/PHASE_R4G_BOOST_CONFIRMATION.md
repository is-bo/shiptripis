# Traveler confirmation after a lower Boost

A traveler's counteroffer keeps the amount they agreed to receive, including the Boost. The server
uses the same calculation for this amount, the offer screen and the final deal. Migration 0010 adds
one nullable field on the offer. It does not change base pricing or earlier deals.

## When an offer changes

The traveler app sends the previous offer's displayed total with a counter. A changed total while
the price sheet is open requires another review. The server calculates the new offer under the
request, match and offer locks.

If the sender tries to accept below the traveler's last agreed amount, the server refuses with
`traveler_confirmation_required`. The refusal creates no deal, payment, reservation or payout.
It records one reminder for the traveler per offer and proposed total. The reminder opens the
negotiation and carries no amounts. Confirmation, expiry, replacement or a restored price retires it.
An equal or higher total needs no additional confirmation.

The traveler may confirm the displayed total at `POST /api/offers/<id>/confirm-total`. Only the
traveler who made the pending counter may do so. A stale total returns the current figures for a fresh
decision. A successful confirmation tells the sender to reload the offer. The sender still has to
accept it. The traveler can instead propose a different price once after the cut, or withdraw.

## Verification

The matching tests cover removal, reductions, restored prices, increases, stale views, authorization,
duplicate attempts, new prices and notification resolution. Push tests cover English, French and Arabic.
App tests cover both sides of the negotiation, a further cut during confirmation or price entry and
the link from the reminder. Both screens were inspected at 360 × 800 in English and Arabic.
