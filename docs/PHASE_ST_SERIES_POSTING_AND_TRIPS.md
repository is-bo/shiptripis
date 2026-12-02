# S/T-series. Parcel posting and trip creation (S-01, S-02, T-01, T-02)

Date: 2026-12-02. Branch `claude/project-thread-ex9ycr`, one pull request into `main`.
Owner decisions of 2026-12-02, recorded in `docs/WASSLA_DISCOVERY_PRO_SPEC.md` section 25.
The brief was written outside the codebase; each item was checked against the code before building.
The M-series matching, O-series offers and P-series payments are unchanged.

## What was reported and what was found

| Item | Report | Found |
| --- | --- | --- |
| S-01 | Documents ask for weight, size and a description. | True on the phone and on the server: `actual_weight_kg` and `description` were required for every category. Pricing, the minimum, capacity and the "has room for" claim all read the stored weight; there was no documents rule anywhere. |
| S-02 | Posting takes too many inputs. | Posting from a trip pre-filled the whole trip (first to last stop) even when the sender searched one part of it; cities were always searched again; pickup dates needed two pickers each time; everything was lost when the form was left. Category was the fifth field of the parcel step. |
| T-01 | Every later leg is typed from scratch. | The next leg already started at the previous stop (stops, not legs, are edited), but its departure was empty and an earlier change left later legs silently overlapping until publish. |
| T-02 | No journey length; arrival typed by hand. | True. And every time on the phone was the phone's own clock: a traveler in Algiers entering a Paris arrival saw and typed Algiers time. The server stores instants (UTC) and never had a place's time zone. |

## What changed

### Server

- **Documents** (`apps/parcels`): `effective_weight_kg(category, actual_weight_kg)` in `services.py` is
  the one rule. Documents are stored, priced and matched at the policy weight step
  (`Phase2Policy.weight_increment_kg`, 0.5 kg); every other category keeps its own weight. The create
  serializer and the draft quote (`pricing_api.py`, new optional `category`) accept documents with no
  weight, no size and an empty description, and refuse a weight (`documents_have_no_weight`) or any
  size (`documents_have_no_dimensions`), so a hidden field typed earlier can never price a documents
  request. Other categories still require a weight and a description. `DeliveryRequest.clean()` no
  longer requires a description for documents. No migration: the column stays required and holds the
  step.
- **Matching** (`apps/matching`): a documents request with no volume is not "volume unverified"; the
  "has room for X kg" claim is not made for documents; the candidate request and the match parcel
  summary carry `category` so the phone can say "Documents" instead of a weight.
- **Place time zones** (`apps/locations/time_zones.py`, new): `time_zone_for(country, lat, lon)` gives
  the IANA zone of a catalogue place: Africa/Algiers, Europe/Paris, Europe/Madrid, Europe/Berlin, and
  the overseas parts of France and Spain by coordinates (Canary Islands, Guadeloupe, Martinique, French
  Guiana, Réunion, Mayotte). Names are canonical zones, not links, because the phone's database drops
  links. `Place.time_zone` is a read-only property; geography search and every journey leg stop return
  `time_zone`. A country outside the list returns null and the phone falls back to its own clock.
- The AI helper knowledge (deliveries, pricing, app walkthrough) carries the documents rule and the new
  posting and trip flows.

### Phone

- **Place clock** (`core/time/place_clock.dart`, new; `timezone` package with the full database):
  converts between an instant and the wall time at a place. A skipped time (spring forward) moves past
  the gap; a repeated time (fall back) takes its first reading. `LocaleFormats` takes an optional zone,
  so a time is formatted at its place.
- **Documents** (`features/requests/request_create_screen.dart`): category comes first as chips. With
  documents the description, weight, size and fragile fields are hidden; their text is kept so
  switching back restores it, but nothing hidden is validated, shown as an error or sent; fragile is
  sent false; the declared value is optional (empty or 0 is accepted); an empty title becomes
  "Documents" (cleared again on switching away only if unchanged). The photo, the five declarations and the optional handling notes
  stay. Everywhere a request's weight was shown (request detail and preview, browse and candidate
  cards, journey detail, negotiation header) a documents request shows "Documents", through one helper
  `requestWeightLabel`.
- **Posting from a trip** (`domain/public_discovery.dart` `tripSegmentFor`): the form opens with the
  part of the trip that matches the browse filter (the stop of the searched city or, else, the first
  stop in the searched country for pickup; a later stop the same way for delivery, else first to last).
  Pickup dates are never taken from the trip. The trip's stops show as chips under pickup and delivery
  (delivery offers only stops after the pickup).
- **Recent cities**: without a trip, up to four recent cities from the sender's own requests show as
  chips (city-level catalogue places only, never a preferred point or address; none while loading or on
  error).
- **Quick times** (`request_quick_times.dart`, new): pickup chips Today (from the next quarter hour to
  23:59, hidden after 23:45), Tomorrow (08:00 to 20:00), Next 7 days, Choose dates; deadline chips Same
  day, Next day, Within 3 days (23:59 of that day), Choose. They fill editable fields and add no rule.
  Day arithmetic uses calendar constructors, so a clock change never shifts a day.
- **Kept draft** (`request_draft_store.dart`, new): leaving the form keeps every input in memory for
  the same account ("We kept what you entered last time.", "Start over"); a ready photo is kept with its
  single-use media id and idempotency key, an upload in flight comes back as "Retry". A successful post
  clears it; a failed post keeps the form as before. A form opened from a trip starts fresh and does
  not overwrite the kept draft until it is left itself.
- **Trip editor** (`features/journeys/journey_route_draft.dart`, `journey_route_editor.dart`):
  - Journey length chips per mode (flight 1 h to 4 h, drive 30 min to 8 h, sea 6 h to 20 h) and
    "Other" (hours and minutes). The arrival is departure plus the length, as real elapsed time; the
    leg says "Calculated from a 2 h journey". Typing an arrival switches the leg to manual ("Entered by
    you · 2 h 10 min"); changing the departure then keeps that arrival.
  - From the second leg: transfer chips "On arrival", 30 min, 1 h, 1 h 30, 2 h, 3 h, "Other", which set
    the departure after the previous arrival (the date follows past midnight). "Continue the trip" adds
    a leg from the last stop. "Time here" shows the gap at each stop.
  - Every time is shown and picked in its stop's own zone: a departure at the departure stop, an
    arrival at the arrival stop, a handover window at its stop. When that zone differs from the phone's
    the field says "Local time in Paris".
  - A later leg that now leaves before the previous one lands is marked at once (its departure shows
    "This leg departs before the previous one lands."), with "Recalculate from the arrival" right
    under it: the later legs move,
    keeping their lengths and transfers, the walk stopping at the first leg that no longer overlaps; a
    snackbar says how many moved. Nothing moves without that tap, and publishing stays blocked as
    before.
  - Journey detail and Change times show leg times in their stops' zones.
- Whole hours read "2h" ("2 h", "2 س") instead of "2h 0m" wherever a duration is shown, boosts
  included.
- 24 new strings in English, French and Arabic.

## Tests rewritten to the new rule

| Test | Old assertion | New assertion |
| --- | --- | --- |
| `test_j2_posting.py`, `test_l18a_email_gate.py`, `test_parcels.py`, `test_phase8fb_item_photo.py`, `test_posting_deposit.py`, `test_phase_j7b_route_matching.py` fixtures | posted `documents` with a weight | post `small_box` (a weight with documents is now refused); the assertions are unchanged |
| `test_l3a_matching.py` volume caveat | every request without a volume is "volume unverified" | documents are not; a small box still is |
| `mobile/test/phase8fb_request_form_test.dart` | drafts posted as documents with a weight and a size; the title and the photo retry were on the first screen | the drafts are small boxes; the test scrolls to the title and the retry, now below the category chips |
| `mobile/test/canonical_location_contract_test.dart` | a documents draft with a weight | a small box draft (the test is about the route fields) |
| `mobile/test/phase_j92_money_quote_test.dart` | the stale-quote guard compared a fixed weight | it also compares the category and accepts no weight for documents |

New: `apps/locations/tests/test_place_time_zone.py` (mainland, overseas and edge places; every launch
catalogue place has a valid zone), documents tests in `test_parcels.py` (create with no weight, size or
description; refusals; the stored step; the draft quote), `test_phase_j4_find_travelers.py`
(no weight claim for documents), `test_v1_matching.py` and `test_l3a_matching.py` (category in the
payloads), `test_geography.py` and `test_l3a_routes.py` (`time_zone` in search and legs);
`mobile/test/core/place_clock_test.dart` (summer and winter offsets, the gap and the overlap, every
zone round trip, overnight and cross-zone legs, a drive across the clock change, formatting),
`mobile/test/st_request_posting_test.dart` (documents, category switching, title, segment function,
stop and recent-city chips, every quick-time chip and the 23:45 rule, the kept draft, surfaces) and
`mobile/test/st_journey_timing_test.dart` plus additions to `phase8fa_route_model_test.dart`
(durations, transfers, overnight, Algiers to Paris in summer and winter, manual mode, the conflict and
recalculation).

## Screens at 360 px

Rendered from the real widgets with the app's fonts (widget-test golden rig, not committed), English
and Arabic:

| Screen | English | Arabic |
| --- | --- | --- |
| Parcel step, documents | [en](screenshots/st-series/parcel_documents_en.png) | [ar](screenshots/st-series/parcel_documents_ar.png) |
| Route step opened from a trip | [en](screenshots/st-series/route_trip_en.png) | [ar](screenshots/st-series/route_trip_ar.png) |
| Timing step, Today and Next day chips | [en](screenshots/st-series/timing_chips_en.png) | [ar](screenshots/st-series/timing_chips_ar.png) |
| Trip editor, Oran to Marseille to Lyon with an overlap | [en](screenshots/st-series/conflict_en.png) | [ar](screenshots/st-series/conflict_ar.png) |

Looking at them led to three fixes: the declared value is marked optional for documents, the trip-stop
chips got room below them, and the overlap message was shown twice (once is enough, with the fix under
it).

## Judgment calls

- **Documents weight.** Documents are priced and counted at the existing 0.5 kg weight step: the price
  any item up to 0.5 kg already had, so no new pricing or capacity policy. It counts 0.5 kg against the
  traveler's space, which is conservative. The admin console shows the stored 0.5 kg.
- **Durations are elapsed time.** A 2 h flight leaving Algiers at 10:00 lands at 13:00 Paris time in
  summer and 12:00 in winter; a 3 h drive across the spring clock change lands an hour later on the
  clock. A manual arrival is an instant: changing a stop's city keeps the instant and shows it in the
  new zone.
- **Request times stay on the phone's clock.** Pickup windows and deadlines, and the discovery cards,
  are still entered and shown in the phone's own zone, as before. Only trip legs use place zones.
  (Since moved to the cities' clocks: `PHASE_PT_PARCEL_CITY_TIMES.md`.)
- **Recalculation does not move handover windows**; a window outside its leg is reported by the
  existing checks.
- **The phone's zone database** covers the years the `timezone` package ships (to 2037); a newer
  package version is needed before then.

## Checks

See the pull request for the CI run. Locally: the whole Flutter suite, `flutter analyze --fatal-infos`,
`dart format`, `flutter gen-l10n` (no diff); the parcels, matching, locations, trips, finance deposit,
discovery, deals and admin files touched or related; `ruff check`; `makemigrations --check` (no
migration). `task check-drift` runs in CI (no schema change).
