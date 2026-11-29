# Phase L2 — Catalogue places and the removal of old listing shapes

28 November 2026. Loop-end plan sections 3.5 and 7.1, decision D4, and the L2 builder brief.

## Matching and database rules

- A request names a pickup and delivery catalogue place. A journey and every leg name both
  endpoints. A match references the journey and its first and last carrying legs.
- Matching compares the locality of each journey stop with the request. An airport uses its
  active primary served locality. Preferred pins remain optional and belong to their selected
  places. They have no effect on stop selection.
- A pickup must precede drop-off on the route. The covered legs determine timing, proof,
  capacity and distance. The existing diagnostic detour and limit checks stay in the result
  with their current zero values.
- PostgreSQL requires the request, journey and leg place pairs and all three match foreign keys.
  Migrations `locations/0008`, `parcels/0014`, `matching/0008` and `trips/0013` apply the
  changes. The schema can be reversed. Reversing recreates the dropped tables and columns
  without their old contents.

## Removal inventory

| Removed | Search and disposition |
| --- | --- |
| `Trip`, `TripMedia`, `TripStopover`, `FlightTrackingSnapshot`, `Journey.legacy_trip`, `Match.trip` | Searched model names, reverse relations, table names and `trip_id` across Django, Go and Dart. The old models, admin pages, route fallback and trip-only match shape went. `Airport` stays for geography import and city naming. |
| `ProductRequest` and `product_request_retired` | Searched the model, kind, reverse accessor, error code and SQL table across source, fixtures, templates and staff helper knowledge. Removed the product-specific admin, parcel, negotiation and chat paths. `ParcelRequest.kind` stays for `MatchParcel.kind` in the app. |
| `Place.legacy_airport` | Searched the field, reverse relation and SQL column. Geography import wrote the link and uses catalogue places directly. |
| Both `schema_version` fields and branches | Searched the exact identifier across parcels, journeys, matching, discovery, finance, boosts, deals, disputes and staff code. Each request and journey writer already selected the current shape. |
| Old request origin, destination, city, weight and DZD amount | Searched the model fields and SQL columns. The current request uses places, decimal weight and EUR minor units. The chat inbox loses its always-empty route value. |

The active Django paths contain no references to the removed identifiers. Go and sqlc contain no
references to the removed database objects. In `mobile/lib`, `schema_version` defaults to zero
and its derived getters have no callers. Notifications prefer `journey_id` and tolerate a missing
`trip_id`. Chat parses a missing `route` as the same empty string. `legacy_trip_id` has no Dart
reader. The retired `product_request_retired` and `match_leg_range_missing` codes are optional
responses.

## Schema contract

The PostgreSQL 16 export removes `parcels_product`, `trips_media`, `trips_stopover`,
`trips_tracking_snapshot` and `trips_trip`, with their dependent database objects. It drops both
version columns, `legacy_airport_id`, `legacy_trip_id`, `matching_match.trip_id` and the six
old request columns.

- `parcels_delivery_v1_required` and `parcels_delivery_v1_safety` apply to every request.
  The pin route index is dropped. The two catalogue route and window indexes lose the version
  column.
- `journey_canonical_endpoints` and `journey_leg_canonical_endpoints` require both places.
- `journey_id`, `start_leg_id` and `end_leg_id` on matches are `NOT NULL`. Pending matches
  are unique by parcel and journey. The trip-only match constraint and index are removed.

The diff against main removes 528 SQL lines and adds 12. The clean export matches the
committed file after ignoring the same dump metadata as CI.

## Evidence

| Rule | Evidence |
| --- | --- |
| Current write paths use catalogue places | `test_new_creation_persists_canonical_places_without_forcing_exact_points` and `test_create_uses_canonical_places_and_locality_continuity` exercise request and journey creation. The journey route editor uses the same validated leg payload. The proposal writer sets the journey and both legs. |
| The database refuses incomplete routes | `test_model_and_database_refuse_a_request_without_its_places` and the two `RemovedShapeRefusalTests` null each required endpoint or match reference in turn. |
| Existing matching answers agree | Four differential tests passed on `dc682a5` before removal. They compare the full compatibility result, request-to-journey discovery candidates and order, posting quotes and publication with the frozen pre-L2 implementation. The frozen files and these four tests were then removed together. |
| Query counts stay flat | With 3 and 24 candidates, request-to-journeys uses five queries and journey-to-requests uses seven. The pre-L2 implementation at `8205544` returned the same counts on the same catalogue fixtures. Public serialization uses zero extra queries and 24 requests on the same unrouted road leg share one directions call. |
| Migrations reverse and reapply | `test_l11a_tracking_migration.py`, `test_phase6c_migrations.py`, `test_phase8fh1_migrations.py`, and a fresh PostgreSQL 16 migration and export after taking in G1. |
| Lint and generated files | Ruff 0.8.4, `makemigrations --check --dry-run` and `build_helper_instructions --check` pass. GitHub CI runs the full suites and Schema drift. |

## Remaining cleanup

Production Python adds 261 lines and removes 1,489, excluding tests, migrations and staff
knowledge. `evaluate_compatibility` is 438 lines, down from 645. It still handles eligibility,
stop selection, limit checks, ticket proof, timing, capacity and distance for pricing.

The mobile cleanup can remove the tolerant version and trip readers, retired error codes and
empty chat route display. The constant detour diagnostics, location endpoint index and potential
collapse of the parcel parent table are separate cleanup. Offer DZD fields and money markers are
L3 work.
