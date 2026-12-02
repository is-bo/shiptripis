# UI-series: trip details, selected filters, carousels and Home

Owner request of 2026-12-02 (UI-01 to UI-04), built from Ismail's prompt and two reference mockups,
adapted to the app's own tokens, components and data. Spec addendum section 26 records the two
decisions that change written behaviour. No business logic changed.

## UI-01: trip details as an itinerary

Both trip sheets now share `lib/features/common/trip_details.dart`:

- `TravelerPanel`: avatar, first name once, "Identity verified", rating or "New", completed
  deliveries. The traveler's name is no longer the sheet title (title: "Trip details").
- `ItineraryTimeline`: one dot per stop on a vertical line (sun-filled ends, hollow middle stops),
  the city in strong type with its country only when the country changes, the IATA code when there
  is one. First stop "Departure at", middle stops "Arrival at" and "Departure at" with a "Transfer
  time" pill, last stop "Final arrival at" ("Arrival at" when the trip continues). Between stops, a
  pill with the mode and the leg's elapsed length. A date line appears only where the local day
  changes (so overnight legs are explicit). "Times are local to each city" shows when the clocks
  differ from the phone or from each other.
- `CapacityPanel`: "Space left" and the traveler's price line.

Times are read at each stop's own clock. To make that possible the public trip card
(`GET /api/discovery/trips`) and the Find Travelers route stops now carry the stop city's
`time_zone` (from `Place.time_zone`, S/T-series). It is a city-level fact; both payloads stay
allowlisted and tested (`test_listings`, `test_phase_j4_find_travelers`).

- Listing sheet (`_TripPreviewSheet`): "Post a parcel for this route" is pinned in the sheet footer
  above the safe area, primary when the sender has no open parcel, secondary when "Choose one of your
  parcels" lists theirs. Opened from Browse with a city or country filter, the searched part of the
  trip is marked ("Your parcel boards here", "Your parcel gets off here") and the rest is faded, not
  hidden; the same part is what the request form pre-fills (S/T-series).
- Find Travelers sheet (`_TripDetailSheet`): the drawn route is the parcel's part of the trip, with
  "The trip starts earlier" / "The trip continues after" when it is longer. A partial match also shows
  "Your parcel: Paris → Jijel", the sender's own route, above the traveler's. The partial notice, the
  reasons, the checks and the footer actions are unchanged.

## UI-02: selected states readable

- Root cause: the corridor chip set its foreground through `DefaultTextStyle`, but `InlineRoute`
  takes an explicit style and arrow colour, so the selected chip painted dark text on navy. The chip
  now builds its content from its own foreground and arrow colours (white on navy when selected).
- The shared `ChoiceChip` theme (quick journey and transfer lengths, request chips, boost and deposit
  chips) selected state was a faint tint; it is now the navy fill with white label and ink border,
  resolved per state in `chipTheme`, disabled chips still grey. `_SortPill` and the Browse filter
  pills were already readable.

## UI-03: horizontal rows

- Root cause: Home's list had the page gutter as its padding, so a sideways row was laid out inside
  the gutter and cut at that line. Home's list now has no side padding; every ordinary child is
  wrapped in `PageGutter`, and the rows (`CorridorChips`, `HorizontalCards`, `PeopleSkeleton`)
  span the screen with the gutter inside their own scroll view: the first item sits on the page
  margin and the last scrolls fully into view.
- `HorizontalCards` sizes a card as the available width minus a 48 px peek (at most 340 px); a lone
  card takes the full width. Trips (or parcels) leaving soon use it on Home; Browse stays a list.

## UI-04: Home

- Order: role switch, verify notice, Needs you, In progress, Matches for you, Trips leaving soon
  (chips and carousel), the member's own requests or journeys, the public-profile offer, People.
- One primary action: the pinned "Send a parcel" / "Add a journey". The Matches and listing empty
  states no longer repeat it. Matches for you is absent when nothing is posted, and a one-line notice
  while waiting for a fit. The member's own empty section is one line, "No active deliveries".
- The guest welcome card is shorter, with "How it works" as a text button.

Removed with what they replaced: `_LegRow`, `_DetailedRouteStops`, `_TripSchedule`, the trust
container in the Find Travelers sheet, and eleven strings no screen uses any more.

## Differences from the reference mockups

- Home keeps the app's header, the Sending/Traveling switch and the pinned sun button instead of a
  hero card with its own button: a second "Send a parcel" is exactly what UI-04 removes, and the
  pinned button stays reachable at any scroll depth. Navigation stays Home, Deliveries, Chat, Profile.
- No traveler photos: public photos are not shown in the app yet (P3A/P3B); the avatar shows the
  initial with the verified badge.
- No "spots left" count, "Documents, small packages" line or "3 available": Wassla has no such data.
  Capacity shows the real free kilos and the traveler's price.
- Cards keep their existing content (route, modes, departure day, space left, price, deliveries).

## Screens

Rendered from the real widgets with the app's fonts (widget-test golden rig, not committed), at
360 px unless marked, in English, French and Arabic.

| Screen | EN | FR | AR |
| --- | --- | --- | --- |
| Home, France → Algeria selected | [en](screenshots/ui-series/home_filter_en.png) | [fr](screenshots/ui-series/home_filter_fr.png) | [ar](screenshots/ui-series/home_filter_ar.png) |
| Home, carousel scrolled to the end | [en](screenshots/ui-series/home_carousel_end_en.png) | [fr](screenshots/ui-series/home_carousel_end_fr.png) | [ar](screenshots/ui-series/home_carousel_end_ar.png) |
| Home, nothing listed and nothing posted | [en](screenshots/ui-series/home_empty_en.png) | [fr](screenshots/ui-series/home_empty_fr.png) | [ar](screenshots/ui-series/home_empty_ar.png) |
| Trip details, one overnight flight | [en](screenshots/ui-series/trip_single_en.png) | [fr](screenshots/ui-series/trip_single_fr.png) | [ar](screenshots/ui-series/trip_single_ar.png) |
| Trip details, Oran → Marseille → Lyon | [en](screenshots/ui-series/trip_multi_en.png) | [fr](screenshots/ui-series/trip_multi_fr.png) | [ar](screenshots/ui-series/trip_multi_ar.png) |
| Same, scrolled to capacity and the pinned button | [en](screenshots/ui-series/trip_multi_scrolled_en.png) | [fr](screenshots/ui-series/trip_multi_scrolled_fr.png) | [ar](screenshots/ui-series/trip_multi_scrolled_ar.png) |
| Trip details from a partial match | [en](screenshots/ui-series/partial_en.png) | [fr](screenshots/ui-series/partial_fr.png) | [ar](screenshots/ui-series/partial_ar.png) |
| Home at 320 px | [en](screenshots/ui-series/home_en_320.png) | | [ar](screenshots/ui-series/home_ar_320.png) |
| Trip details at 320 px | [en](screenshots/ui-series/trip_multi_en_320.png) | | [ar](screenshots/ui-series/trip_multi_ar_320.png) |

## Tests

- New: `mobile/test/ui01_trip_details_test.dart` (local clocks per city, transfer and leg lengths,
  overnight date line, the parcel's part, continues before and after, six long stops at 320 px and in
  Arabic at 1.3x text, the pinned footer) and `mobile/test/ui_home_test.dart` (chip colours as
  painted, light and dark `ChoiceChip`, carousel edges, no overflow at 320 and 412 px and in Arabic,
  one primary action, Matches absent or waiting, active delivery, guest Home).
- Rewritten to the new layout: `phase_j6_ux_acceptance_test` (the schedule row became the timeline;
  "Identity verified" appears in the panel and in the checks), `l4b_traveler_pricing_test` (no
  separate "Price" row), `l2b_browse_test` (scroll before tapping a parcel in the taller sheet),
  `l2b_home_discovery_test` (Matches absent with nothing posted), `phase_j81_ui_remediation_test`
  (finders scoped to the card now that chips print country names above it), `k5_request_budget_test`
  (the fake server answers the discovery reads with valid shapes; trips are read on the first
  screen now that they sit higher; the cold total stays 8).
- Backend: `test_listings` (stop allowlist and zones), `test_phase_j4_find_travelers` (stop
  allowlist).
