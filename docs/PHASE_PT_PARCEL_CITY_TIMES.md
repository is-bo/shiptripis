# PT: a parcel's times on its cities' clocks

Follow-up from HANDOFF 0.8 (S/T-series, 2026-12-02). Trip legs already read and take times in each
stop's own time zone; a parcel's pickup window and deadline, and the search cards, still used the
phone's clock. This package moves them to the cities' clocks with the same tools. No business rule,
price or matching result changed: the server stores and compares the same instants as before.

## The rule

- The pickup window (`ready_window_start`, `ready_window_end`) is on the **pickup city's** clock.
- The deadline (`deadline_at`) and an arrival compared with it are on the **delivery city's** clock.
- A trip's departure on a search card is on the clock of the trip's **first stop**.
- With no zone (a place the server could not place), the phone's clock stands in, as before.

## Server

`time_zone` (the existing `Place.time_zone`, a city-level fact already public on trip stops) is added
to the four place projections the phone reads for requests and cards: the request's
`pickup_place`/`delivery_place` (`apps/parcels/serializers.py`), the matching candidate's places
(`apps/matching/discovery.py`), `card_place` (`apps/locations/city_names.py`) and `locality_block`
(`apps/discovery/places.py`, the locality's zone). Tests pinning those key sets gained the key.

## Phone

- Posting and editing (`request_create_screen.dart`): the form keeps instants; the date and time
  pickers, the pickup chips (`pickupQuickWindowsIn`) and the deadline chips (`deadlineEndOfDayIn`)
  work in wall time at the pickup or delivery city and convert with `PlaceClock`. "Local time in
  {city}" shows under "Ready until" and the deadline when that city's clock differs from the phone.
- Request detail: window and deadline on their cities' clocks, with "Local time in {city}" beneath
  when it differs.
- Search: the request card and its sheet, Home's "matches for your parcel" deadline, the matched
  request rows on a journey, trip cards' departure date, the Find Travelers candidate card, the
  "update your parcel" sheet and "arrives before your deadline".

## Not changed

Code, payout, chat, notification and other event times stay on the phone's clock: they record when
something happened, not a time at a place.

## PT-2: a deal's times (2026-12-02, second pull request)

A funded deal's legs and handover windows, and schedule changes, now read on the cities' clocks too:

- Server: `time_zone` on a deal route endpoint (`apps/deals/route.py`); `origin_time_zone` and
  `destination_time_zone` on each leg of a schedule change; `pickup_time_zone` and
  `delivery_time_zone` on the sender's change; `delivery_time_zone` on each parcel of the traveler's
  change, read for all parcels in one query.
- Phone: the deal's route (departure on its origin's clock, each arrival on its destination's), the
  handover windows (on the stop's clock), and every before/after row of a schedule change
  (`TimeDiffRow(zone:)`), for both the sender and the traveler.

## Checks

`flutter analyze` clean; `flutter test` and the discovery, matching, parcels and locations backend
suites, results in the pull request. New tests: the chips on the pickup city's clock, a deadline chip
at the delivery city's end of day, the zone-less fallback, and the request detail showing the
deadline on the delivery city's clock with its "Local time in" line.
