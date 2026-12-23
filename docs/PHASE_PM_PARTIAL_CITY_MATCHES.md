# Partial city matches at the paid price, and "posted" only after payment (2026-12-17)

Two findings from Ismail's test of app 1.0.4.

## 1. "Posted" before paying

The app showed its "Posted" popup as soon as the request was saved, while it was still waiting for
its posting payment. It now shows it only when no payment is owed; a paid request ends on the payment
result screen ("Your parcel is published"). The server was already right: posting publishes
`parcel.created` to the sender as the actor (no inbox row, no push), and the "Your request is live"
notice is sent only when the posting payment is captured. A regression test now proves it
(`LiveNoticeOnlyAfterPaymentTests`).

## 2. A trip in other cities of the same countries

Owner decision (Ismail, 2026-12-17): partial matching stays, and the price stays exactly what the
sender paid at posting, with no extra charge and no refund of any difference.

Since the fixed price (PR 213) the route could not change after posting, so a city-partial trip was a
dead end: no button, and the fallback "We can't work out which part of this journey fits your
parcel" showed. Now:

- `PATCH /api/parcels/<id>` accepts `pickup_place_id` and `delivery_place_id` again. A place may move
  only to another city in the same country (`route_country_changed`, 400, otherwise), and since 2026-12-23
  not so far that the route would cost much more (`route_too_far`, addendum section 30). The reward, the
  posting payment and the Boost are untouched, so every offer still equals the paid price
  (`posting_payment_economics`). The old city's meeting point is cleared, and the sender's pending
  proposals are withdrawn as for any parcel change.
- The trip sheet offers "Change pickup to X", "Change delivery to X" or "Update my parcel to fit"; the
  confirm sheet shows old and new cities and says the price stays the same, where the parcel is handed
  over and collected, and that sent offers are withdrawn. The partial lines read "This trip leaves
  from X, N km from your pickup city" instead of "Pickup would move to X". The "route fixed" notice
  and its strings are removed.

Tests rewritten from "no route edits after posting" to the new rule: `test_parcel_update.py`,
`test_route_alternatives.py`, `test_fp_deadline_choice.py` (one assertion), and the mobile
`find_travelers_partial_test.dart`, `ux_discovery_problems_test.dart`, `phase_j5_find_travelers_test.dart`,
`l2b_home_discovery_test.dart` (copy).

Screenshots, 360 px: `docs/screenshots/fp/partial-trip-sheet-{en,ar}.png`,
`docs/screenshots/fp/partial-confirm-{en,ar}.png`.
