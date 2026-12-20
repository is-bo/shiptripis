# Staff console 4 · Operations

The three lists use the existing tracking and route data. Staff can open connected records within their permissions. Delivery and Trip tabs are checked on the server. Named return links copy only validated list filters. The address and case links in the following examples use synthetic data.

## What to verify

- Scenarios 4–6. Search by tracking number and follow a Delivery to its people, parcel and trip. Check Tracking, Cases and the restricted Payments and Audit views. See StaffSearchTests, test_console_delivery.py and test_console_parcel.py.
- Scenarios 7–9. Trip 16 has three deliveries. Camera equipment crosses both legs and has an escalated problem. Printed documents travel on the first leg only. The spare lens travels on the second only. The filters follow actual allocations for deliveries belonging to this trip. Each leg has 4 kg reserved. The first has 8 kg free and the second has 4 kg free. See test_console_trip.py.
- The itinerary shows Beauty & care partially accepted with Perfumes declined. The matching test test_a_declined_child_blocks_a_mixed_parcel_and_its_acceptance checks the refusal through acceptance.
- A failed increase leaves a €5 Boost active. In the funded example, €25 plus two €6.25 payments cover a €37.50 delivery, including €10 Boost and €2.50 Boost fee. The credited balance is covered by those payments. The separate unmatched example returns all three captures. See test_paid_boost.py and the two console tests above.
- The product disclosure uses saved line totals. Restricted line descriptions and proof remain within the existing authorized review. Staff hiding a listing does not cancel a delivery.
- test_console_operations_queries.py compares actual rendered queries at one and at least 20 rows for the three lists and trip deliveries. Browser checks included 360 px, both sides of the menu breakpoint and desktop. The tabs wrap at phone sizes. Order links go to attempts because the console has no separate order page.

## Local screenshots

| Page | Desktop | Mobile |
| --- | --- | --- |
| delivery | [1440 px](screenshots/admin-operations/delivery-1440.png) | [390 px](screenshots/admin-operations/delivery-390.png) |
| delivery payments | [1440 px](screenshots/admin-operations/delivery-payments-1440.png) | [390 px](screenshots/admin-operations/delivery-payments-390.png) |
| delivery tracking | [1440 px](screenshots/admin-operations/delivery-tracking-1440.png) | [390 px](screenshots/admin-operations/delivery-tracking-390.png) |
| delivery cases | [1440 px](screenshots/admin-operations/delivery-cases-1440.png) | [390 px](screenshots/admin-operations/delivery-cases-390.png) |
| deliveries | [1440 px](screenshots/admin-operations/deliveries-1440.png) | [390 px](screenshots/admin-operations/deliveries-390.png) |
| delivery audit | [1440 px](screenshots/admin-operations/delivery-audit-1440.png) | [390 px](screenshots/admin-operations/delivery-audit-390.png) |
| parcel | [1440 px](screenshots/admin-operations/parcel-1440.png) | [390 px](screenshots/admin-operations/parcel-390.png) |
| boost pending | [1440 px](screenshots/admin-operations/boost-pending-1440.png) | [390 px](screenshots/admin-operations/boost-pending-390.png) |
| boost funded | [1440 px](screenshots/admin-operations/boost-funded-1440.png) | [390 px](screenshots/admin-operations/boost-funded-390.png) |
| boost refund | [1440 px](screenshots/admin-operations/boost-refund-1440.png) | [390 px](screenshots/admin-operations/boost-refund-390.png) |
| trip | [1440 px](screenshots/admin-operations/trip-1440.png) | [390 px](screenshots/admin-operations/trip-390.png) |
| leg one | [1440 px](screenshots/admin-operations/leg-one-1440.png) | [390 px](screenshots/admin-operations/leg-one-390.png) |
| leg two | [1440 px](screenshots/admin-operations/leg-two-1440.png) | [390 px](screenshots/admin-operations/leg-two-390.png) |
| itinerary | [1440 px](screenshots/admin-operations/itinerary-1440.png) | [390 px](screenshots/admin-operations/itinerary-390.png) |
| requests | [1440 px](screenshots/admin-operations/requests-1440.png) | [390 px](screenshots/admin-operations/requests-390.png) |
| verification | [1440 px](screenshots/admin-operations/verification-1440.png) | [390 px](screenshots/admin-operations/verification-390.png) |
| trips | [1440 px](screenshots/admin-operations/trips-1440.png) | [390 px](screenshots/admin-operations/trips-390.png) |
| parcels | [1440 px](screenshots/admin-operations/parcels-1440.png) | [390 px](screenshots/admin-operations/parcels-390.png) |
| before deliveries | [1440 px](screenshots/admin-operations/before-deliveries-1440.png) | [390 px](screenshots/admin-operations/before-deliveries-390.png) |
| before delivery | [1440 px](screenshots/admin-operations/before-delivery-1440.png) | [390 px](screenshots/admin-operations/before-delivery-390.png) |
| before trips | [1440 px](screenshots/admin-operations/before-trips-1440.png) | [390 px](screenshots/admin-operations/before-trips-390.png) |
| before trip | [1440 px](screenshots/admin-operations/before-trip-1440.png) | [390 px](screenshots/admin-operations/before-trip-390.png) |
| before parcels | [1440 px](screenshots/admin-operations/before-parcels-1440.png) | [390 px](screenshots/admin-operations/before-parcels-390.png) |
| before parcel | [1440 px](screenshots/admin-operations/before-parcel-1440.png) | [390 px](screenshots/admin-operations/before-parcel-390.png) |

The previous views use the phase 3 code. The additional Boost examples were seeded after the baseline. These are synthetic browser previews with simulated providers. No device, provider or deployment checks. Support and review decisions follow in phase 5.
