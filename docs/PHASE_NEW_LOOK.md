# New look · app

Follows the 68 screens Ismail approved on 2026-12-22. App only: no server change, migration, deployment or
build. It sits on [#257](https://github.com/is-bo/shiptripis/pull/257), which merges first.

## Rules that must stay

- One plain next step a page. [DESIGN.md](../DESIGN.md) holds colors, type, cards and icons.
- The Earth is the dotted one, only for a parcel on its way, the opening pages and the arrival. Nothing
  moves on a page at rest.
- The route page turns the same Earth to the real cities (`design/route_earth.dart`). Its map button shows
  only when the server sends the position of every city; without them the flight page is unchanged.
- The place of the plane comes from times and the steps the traveler confirmed. No word says "live" or
  "followed", and a step nobody confirmed is asked, not shown.
- The traveler never sees the delivery code. Amounts and deadlines are the server's.
- French joins its small words in `core/format/sentences.dart`; an Arabic route in one text goes through
  `routeWords`.

## What the server should add

Nothing blocks the merge. Each line removes a workaround or a gap on a page.

| Where | Add | Today |
| --- | --- | --- |
| Delivery list (`DealSummarySerializer`) | countries, leg times, item photo id, rating and verified flag of the other person, product categories | Home reads one delivery in full; the cards leave the rest out, and medicine shows the general icon |
| Match and offer (`_MatchParcelMini`) | pickup window, deadline, item photo id | the page where a traveler says yes reads the request as well |
| Public parcel cards (`discovery/listings.py`) | item photo | the list shows the kind of parcel; the photo shows once the parcel is opened |
| Route ends (`_place_summary` in `deals/route.py`) | position of the catalogue city or airport, in its own pull request | the map button stays hidden |
| My trips list | progress of the trip under way | one extra read for that trip |

## Checks

Unit and widget tests, the three languages, light and dark, 320x568 at 200% text, and an independent review.
Startup, frame rate, heat, memory and screen readers still need a real phone.
