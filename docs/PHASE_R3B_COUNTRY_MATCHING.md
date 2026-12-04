# Round 3 phone findings: a trip between the parcel's two countries is a partial match

- **Date:** 2026-12-03.
- **Source:** Ismail's phone test (round 3): "I posted a parcel from Algeria to Spain and a trip from
  Algeria to Spain but it didn't even show me any options." Guide: `audit/round3/country-matching.md`.
- **Branch:** `claude/r3-country-matching`, one pull request into `main`. Server only.

## Cause

`_alternative_stop_pairs` (`apps/matching/compatibility.py`), added with partial matches (#86), asked
more than the rule. Besides "a stop in each of the parcel's countries, boarding before drop-off", it
required the boarding stop to be nearer the parcel's origin than its destination and the drop-off
nearer the destination than the origin. Between two countries that hides real trips: for a parcel
Algiers to Barcelona, a trip Algiers to Seville was refused because Seville is about 805 km from Algiers
and 829 km from Barcelona. A test with real coordinates shows 7 of the 12 country pairs could lose trips
this way.

## Fix

The two distance comparisons now apply only to a domestic parcel, where they are what keeps a reversed
trip out (a Paris to Lyon parcel never gets a Lyon to Paris trip). Between two countries each stop's
country and the route order already fix the direction. Everything else is unchanged: closest stops
first, the "X km away" difference, stop permissions, excluded routes, and the full compatibility check
of every candidate. Proposals, quotes and acceptance stay exact-only: the sender updates their parcel to
the trip's city (existing flow, which keeps price, deposit and Boost and withdraws pending offers), then
proposes.

## Tests

- `test_route_alternatives.py`: the owner's case (Algiers to Barcelona parcel, Algiers to Seville
  flight) is shown, cannot propose until updated, offers the update to Seville and is an exact match
  after it; the traveler sees the same parcel; all 12 ordered pairs of DZ, FR, ES and DE; the 4 domestic
  controls (reversed trip still refused, same-direction trip still found).
- New `test_shared_capacity_contract.py`, no production change: one capacity per leg, counted on every
  leg a parcel covers (Jijel to Algiers to Paris, 10 kg). A 6 kg Jijel to Paris parcel leaves 4 kg on
  Algiers to Paris; disjoint legs reuse the space; unequal leg capacities; a stop without a pickup window
  still matches. This is the contract the step-by-step trip form relies on when the traveler types the
  capacity once.
