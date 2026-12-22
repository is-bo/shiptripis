# Staff console 3 · Navigation and Overview

The sidebar groups existing staff routes by task. On smaller screens the Menu disclosure takes its place. The header shows the active environment, staff identity and an authorized list search. Cross-record search follows in phase 7.

Overview reads the shared worklist once. It reuses the verification totals and keeps failed or unavailable queues out of the cleared list. Restricted queues stay hidden. Open a queue from Overview or its work email to reach the same filter. The paid approval list carries validated filters and pagination through the parcel and its decision. Work email settings and helper access remain available under Administration.

## Local screenshots

These are full-page browser captures with synthetic records. The previous views use the phase 2 code. Counts and elapsed times reflect the local fixture clock.

| Page | Desktop | Mobile |
| --- | --- | --- |
| overview | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/overview-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/overview-390.png) |
| parcels | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/parcels-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/parcels-390.png) |
| before overview | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/before-overview-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/before-overview-390.png) |
| before parcels | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/before-parcels-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-shell/before-parcels-390.png) |

## Checks and remaining work

- Five role cases cover the sidebar. All 98 named console routes reverse and resolve. Existing server checks remain authoritative.
- PostgreSQL coverage includes partial queue failure, the single worklist pass, helper parity, alert delivery eligibility and parcel review returns. The combined navigation, inbox, row, helper and queue selection passed 51 tests and 43 subtests.
- Keyboard and layout checks covered 360, 390, 1024, 1025 and 1440 px. Phone rows have field labels and a real link. Wide tables can scroll within the table container.
- The next phases update individual records, list wording and domain-specific return links. No schema change, live provider check, email delivery or deployment.
