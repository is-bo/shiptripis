# M4. Matching fixes: pickup dates, partial matches, "I can carry this"

Date: 2026-12-01. Branch `claude/project-thread-3m2jy2`, one pull request into `main`.
Owner decision of 2026-12-01 (option 1, recorded in `docs/WASSLA_DISCOVERY_PRO_SPEC.md` section 22).
This package covers M2 of the phone test 2 plan and replaces M3 (see "Board" below).

## The three problems and their causes

| Problem | Cause found |
| --- | --- |
| **Pickup dates too strict.** A trip that leaves after the parcel's "ready until" time was refused. | The engine took the boarding leg's departure as the handover moment, so the departure itself had to fall inside the ready window. Both candidate scans also required the travel dates to overlap the ready window before the engine even ran. |
| **Geography too strict.** A Jijel → Paris parcel never saw an Algiers → Paris flight, and nothing said why. | Matching is by catalogue locality: a trip must stop in both parcel cities. There was no notion of "another city in the same country", and the phone showed one generic sentence for every route refusal. Spelling and language variants were not a cause: places are catalogue ids, and airports already map to the city they serve. |
| **"I can carry this" failed.** | The server answered 409 for any route or date difference. A request aimed at the traveler was listed to them but answered 404. The phone showed "detour" copy for a place the catalogue could not match, failed silently for a guest, and showed the outcome only in a passing snackbar. |

## What changed

### Pickup dates (server)

- One rule, `_stop_presence` in `apps/matching/compatibility.py`: the traveler can take a parcel at a
  stop from the latest of now, their arrival there and the stop's own handover window start, until the
  earliest of their departure and the window end. A direct fit needs a moment inside both that and the
  sender's ready window. The match's pickup time is the last such moment.
- A stop where that time is over (for example its handover window ended, the trip leaves later) fails
  `route_time_order_feasible`: no parcel change can fix it, so it is never a partial match.
- The candidate scans no longer filter on date overlap; a possible date fit only orders the scan.

### Partial matches (server)

- `CompatibilityResult.discoverable`: a direct fit, or a result whose only failures are the sender's
  to fix (`ADJUSTABLE_CODES`: the two date codes and the two new city codes).
- `evaluate_route_alternative`: when the only failures are route-stop codes, the trip's own stops in the
  parcel's two countries are tried, closest first, keeping the direction (a boarding stop nearer the
  parcel's origin than its destination, a drop-off nearer the destination). Each pair is judged by the
  full engine on a copy of the parcel, so the verdict is exactly the one the sender gets after updating.
  The first pair that fits, or only has date differences, is returned with `pickup_city_differs` /
  `delivery_city_differs` and is never `compatible`.
- `suggested_parcel_update` builds `parcel_update`, the exact parcel fields that make the row a direct
  fit (the trip's stop cities, the traveler's time at the boarding stop, the drop-off arrival as the
  deadline), from public facts only.
- Find Travelers rows carry `differences`, `route_difference` (card place and whole-kilometre
  straight-line gap per side) and `parcel_update`; the page carries `direct_total`. Partial rows have no
  `proposal` and offer `update_parcel`. Direct fits come first under every sort, then same-route date
  differences, then other-stop rows by distance. The Matches tier and the traveler's
  compatible-requests rows use the same engine and show the same partial rows.
- Proposals, quotes, acceptance and trip-fit alerts stay exact-only.
- Listing: a request whose ready window has passed stays listed until its deadline, because its sender
  can still change the dates.

### The sender updates their own parcel (server)

- `PATCH /api/parcels/<id>` (`update_delivery_request`): pickup city, delivery city, ready window,
  deadline. Sender only, confirmed email, request `open` with no live deal. Under the request lock the
  merged values pass the same validators as posting (`validate_route_places`, `validate_ready_window`,
  now shared with create). A changed city clears that side's preferred meeting point. The sender's
  pending proposals are withdrawn and their negotiations cancelled (`MatchEvent` reason
  `parcel_updated` with the changed fields; `OFFER_UPDATED` published after commit). A new deadline
  recomputes the Boost ranking, whose expiry is the deadline. Money, deposit, Boost amount, tracking
  number and codes are untouched.
- Refusals: `parcel_update_forbidden` (403), `parcel_has_deal` and `parcel_not_updatable` with
  `parcel_status` (409), field errors (400).

### "I can carry this" (server)

- Accepted for a direct fit or a partial match; the answer lists `differences`. A request aimed at the
  traveler can be answered. The push reads "A traveler is interested in carrying your parcel".

### Phone

- Find Travelers: direct fits, then "Other trips that could work" (header only when a direct row is
  above it); with no direct fit, one notice: "No traveler matches your parcel exactly yet. N trips could
  work if you change your parcel." A partial card shows a pill and its first difference; the trip sheet
  lists every difference and offers one button ("Change delivery to Constantine", "Change pickup to
  Algiers", "Change my parcel's dates", "Update my parcel to fit").
- The confirm sheet shows before → after for each changed field (route arrow mirrored in Arabic), and
  what follows: the old meeting point removed (when a city changes), sent offers withdrawn, price,
  deposit and Boost unchanged. After the update the list is read again and, when the trip now fits, the
  offer sheet opens.
- "I can carry this" shows its outcome inline on the card, including the "the sender will need to change
  their parcel" case, explains each refusal with its own sentence on both entry paths (pickup stop,
  delivery stop, wrong order, trip already left, place unavailable, dates), and no longer fails silently
  for a guest.
- The posting form sends offset-aware instants (`toUtc()`), so a pickup time typed in Algeria is the
  same instant on the server.

## Judgment calls for Ismail

1. A partial row names the other city and the straight-line distance between the two catalogue cities
   ("Pickup would move to Algiers (290 km away)"). Section 4.2 of the addendum forbids distance and detour
   figures on public surfaces because they could reveal a private address; this one is between two
   named cities and reveals nothing private. Tell me if you would rather drop the number.
2. Travelers also see partial matches in their lists (labelled, after direct fits), and can send
   "I can carry this" on them. The sender still decides and proposes.
3. The reward is not re-checked against the new route's minimum when the parcel changes; the minimum
   is enforced when the sender proposes.
4. Route alerts and trip-fit alerts are not sent again after a parcel change.
5. The pickup time frozen on a deal at funding is now the last moment the handover can happen, which
   can be before the departure. It drives the late-cancellation cutoff and the no-show window, as before.

## Found outside this package (fixed afterwards)

- `cancel_delivery_request` refused any request that ever had a deal (`deals.exists()`). An unpaid deal
  that expired puts the request back to `open`, and its sender then could not cancel it ("must use the
  Deal cancellation workflow", but that deal is dead). Fixed on 2026-12-01 with Ismail's approval, in a
  follow-up pull request: only a live deal (`ACTIVE_DEAL_STATUSES`) blocks the cancel, as on the update
  path. The expired deal's balance order already handed the deposit credit back
  (`_release_deposit_credit`), so the cancel refunds the deposit in full, once
  (`test_cancelling_after_an_expired_unpaid_deal_refunds_in_full`).

## Verification

- Server (PostgreSQL, serial): `apps/matching apps/parcels apps/discovery apps/ratings apps/trips
  apps/deals`, 1143 passed. Ruff clean. No migration, so no schema drift.
- Phone: `flutter analyze --fatal-infos` clean, `dart format` clean, `l10n_untranslated.json` `{}`,
  `flutter test` 1858 passed; the 4 failures are the known Windows-only checks in `s1a` and `s1b`
  (line endings and path separators), which pass on Linux CI.
- New tests: `apps/matching/tests/test_route_alternatives.py`, `apps/parcels/tests/test_parcel_update.py`,
  `mobile/test/find_travelers_partial_test.dart`, plus cases added to the discovery, j4, j5, j7b, l2b,
  egs and l13a suites.
- Tests rewritten to the new rule: `test_phase_j7b_route_matching.py` date and closed-stop-window cases
  (a trip leaving after "ready until" now fits; a passed stop window is a route-time failure), j7b quote
  test (quotes stay exact-only and answer with `differences`).

## Phone test (two accounts)

Sender A and traveler B, both ID-checked, B with an approved ticket where needed.

1. A posts Jijel → Paris, ready today 09:00–12:00. B publishes Algiers → Paris leaving today 18:00.
   On A's Find Travelers the trip is under "Other trips that could work" with the pill "Other pickup city" and "Pickup would move to Algiers (290 km away)".
2. A opens it, taps "Change pickup to Algiers", checks Jijel → Algiers on the confirm sheet, confirms.
   The list refreshes and the offer sheet opens. Send the offer.
3. A posts Algiers → Paris ready 09:00–12:00; B's flight leaves at 18:00. It is a direct fit (the
   handover happens before the flight).
4. A sets a deadline before B's arrival. The row reads "Change my parcel's dates"; after the update it
   is a direct fit.
5. On B's phone, open A's parcel in "Parcels looking for a traveler" and tap "I can carry this" with the
   Algiers flight: B sees "We told the sender. They can change their parcel to fit your trip and then send you an offer."; A gets "A traveler is interested in
   carrying your parcel".
6. Repeat 1 and 2 with the phone in Arabic at a small size: the arrow reads right to left, nothing hides
   behind the keyboard or the bottom bar.

## Board

M4 is new. M2 (route and date failures explained on the phone) is delivered here: one formatter,
`rejectionReasons`, serves "I can carry this" and focused Find Travelers. M3 (other departure cities,
browse only, original request never edited) is replaced by the owner's decision of 2026-12-01: the
sender edits their own request instead.
