# T2: which routes a trip carries, the city's airports, and the biggest parcel (N-08, N-09)

Second-round test findings of 2026-12-02, group T2, plus the trip side of S2's size decision
("biggest parcel I accept", deferred from #98). Built by DeepSeek workers at max effort (server and
app in parallel against one contract), planned, reviewed and integrated by the lead (Opus). Nothing is
deployed by this change.

## N-08: "Where can you carry parcels?"

A trip with three or more stops (for example Jijel, Algiers, Paris) offers every ordered pickup to
drop-off pair: Jijel to Algiers, Jijel to Paris, Algiers to Paris. The traveler can switch pairs off.
Switching off Jijel to Algiers does not stop a Jijel to Paris parcel, which still rides that leg.
Every pair is on by default and at least one must stay on. Capacity is unchanged: a parcel's real
weight counts on every leg it rides.

- **Server.** `Journey.excluded_routes` (JSON, sorted `[pickup, dropoff]` stop positions, default
  empty). The whole-route write (`JourneyRouteWriteSerializer`, create and edit) takes
  `excluded_routes: [{"pickup": i, "dropoff": j}]`; left out of an edit it goes back to "every route
  on", like the other route options. Refusals answer `journey_routes_invalid` with a `reason`:
  `route_position_unknown`, `route_order_invalid`, `route_duplicated`, `no_route_left`. The one rule
  for "is this pair carried" is `apps.trips.stops.route_is_excluded`; matching's
  `stop_services_allow_handover` and the partial-match alternatives both read it, and the read
  payload gains `routes` (every pair with `enabled`). The console's journey page lists the routes not
  carried.
- **App.** In trip posting and editing, after the route editor and only for three stops or more: the
  title, an itinerary line ("Jijel — Drive — Algiers — Flight — Paris"), presets (All routes,
  International only, To my final destination, Custom; a preset that would change nothing is hidden),
  one tick per pair marked Domestic or International, the last pair locked with a short explanation,
  and "2 of 3 routes on". Choices are held by stop identity, so inserting, removing or reordering
  stops never moves a choice onto another pair. The trip page says "Carries parcels: ..." only when a
  route is off.
- **Removed.** The per-stop "Accept pickups here" and "Accept drop-offs here" switches in the stop
  sheet (the routes section replaces them; the sheet keeps the meeting window and the note), with
  their draft fields, payload keys, read fields and strings. The server still accepts and stores the
  per-stop options (dropping those columns needs an approved cleanup task).

## N-09: the airport picker opens on the city's airports

Choosing the airport for a flight stop now opens the picker on that city's own airports, without
typing ("Airports for Paris"), each with its code. A city with exactly one airport gets it chosen as
soon as the city is picked, shown with the usual "Change" button. A city with none shows "No airport
found for Paris. Search for the nearest one." The search box works underneath in every case. An
airport belongs to a city when the catalogue resolves it to that city or the search was anchored on
it (`search_context.id`, now read as `CanonicalPlace.searchContextId`).

## Biggest parcel I accept

`Journey.max_parcel_size`: `""` (any, shown as null), `small` or `medium`, with a CHECK constraint.
Written with the whole route, shown on the trip page ("Biggest parcel: Medium (about 40 × 30 × 20
cm)") when not Any. Matching's `item_accepted_by_traveler` gains `size_accepted`; the size class comes
from `apps.parcels.services.parcel_size_class` (sides longest first against 30 × 20 × 15 and
40 × 30 × 20; documents are small; a parcel without dimensions is never refused for size). It replaces
the per-leg "space in litres" field in the app, which is removed with its validation and strings. The
server's `capacity_volume_l` column stays until an approved cleanup task.

## Schema

Migration `trips.0014` adds the two columns and the constraint; `backend/contracts/sql/schema.sql` is
regenerated.

## Tests

- Server: `apps/trips/tests/test_t2_routes_and_size.py`, `apps/matching/tests/test_t2_matching_routes_and_size.py`,
  the item-check assertions in `test_l3a_matching.py`.
- App: `test/t2_route_choices_test.dart` (section hidden for two stops, presets, Custom, last pair
  locked, positions after inserting and removing a stop, edit prefill, size payload and prefill, no
  volume field, the airport picker cases) and the updated route-model and sea-screen tests.
