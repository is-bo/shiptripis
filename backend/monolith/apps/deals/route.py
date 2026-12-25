"""The funded route, projected for a Deal party.

The sender has paid a traveler to carry a parcel along a route and, until I1A,
could not see it. This module answers that: the ordered legs that actually carry
*this* parcel, their transport mode, their canonical endpoints and their
scheduled times.

Three boundaries define it.

**Only this Deal's legs.** The traveler's Journey may carry several parcels over
several segments. The projection is built from `DealLegAllocation` -- the legs
this Deal's capacity is reserved on -- so it discloses the route the sender's
parcel takes and not the traveler's itinerary.

**Only after funding.** Before funding there is no funded route and the
pre-funding privacy ladder in `apps.matching.public_contract` governs what a
counterparty may see. This returns `None` until `funded_at` exists.

**Identifiers, places and times only.** No polyline, no route metadata, no
airport metadata, no proof, no measured distance or duration, no capacity and no
sight of the traveler's other allocations. The one addition (L3A) is the
handover window and note of the two stops this parcel uses, which spec 5.1
reserves for exactly this audience. `apps.trips.serializers` withholds
exactly that set from a non-owner and this projection is built from the frozen
snapshot rather than by relaxing that serializer.

Canonical `Place` rows are a public catalogue, so their labels are safe, and so
is where the city or airport is on a map: the app draws the way between them on
its own Earth. The position is the catalogue's, to about a kilometre, and says
nothing the city's name does not. Legacy version-1 journeys have no Places, only user-owned `Location` rows; those are
projected at their **coarse** public label, never the private one and never with
a position, not even the coarse one, because a leg endpoint is the traveler's own meeting detail and is not part of what
funding unlocks to the sender.
"""

from __future__ import annotations

from datetime import timedelta

from .arrival import parse_instant
from .models import Deal

BASIS_FUNDED_SNAPSHOT = "funded_snapshot"


def funded_route(*, deal: Deal, viewer_id: int | None):
    """The ordered carrying route, or `None` when it must not be shown.

    Served from `Deal.arrival_snapshot["route"]`, which was frozen inside the
    funding transaction. That is what makes the sender's view historically
    accurate: it is the route the money was taken against, not whatever the
    Journey rows say today.

    A Deal funded before I1A without historical route evidence returns None.
    Current allocated legs cannot establish what the booked route was.
    """

    if viewer_id not in (deal.sender_id, deal.traveler_id):
        return None
    if deal.funded_at is None:
        return None

    frozen = (deal.arrival_snapshot or {}).get("route")
    if isinstance(frozen, list) and frozen:
        from apps.trips.schedule_changes import pickup_shift

        shift = pickup_shift(deal)
        legs = [row for row in frozen if isinstance(row, dict)]
        legs.sort(key=lambda row: (row.get("position", 0), row.get("leg_id", 0)))
        return {
            "basis": BASIS_FUNDED_SNAPSHOT,
            "journey_id": deal.journey_id,
            "legs": [_snapshot_leg(row, deal) for row in legs],
            "handover_stops": [
                _snapshot_stop(row, shift=shift)
                for row in (deal.arrival_snapshot or {}).get("handover_stops") or []
                if isinstance(row, dict)
            ],
        }
    # Current Journey rows are not historical evidence. Pre-I1 bookings without
    # a frozen route are honestly unavailable, even if allocations still exist.
    return None


def _snapshot_leg(row: dict, deal: Deal) -> dict:
    depart = row.get("depart_at")
    arrive = row.get("arrive_at")
    return {
        "leg_id": row.get("leg_id"),
        "position": row.get("position"),
        "mode": row.get("mode"),
        "origin": _endpoint(
            place_id=row.get("origin_place_id"),
            location_id=row.get("origin_location_id"),
            deal=deal,
        ),
        "destination": _endpoint(
            place_id=row.get("destination_place_id"),
            location_id=row.get("destination_location_id"),
            deal=deal,
        ),
        "depart_at": parse_instant(depart) if isinstance(depart, str) else None,
        "arrive_at": parse_instant(arrive) if isinstance(arrive, str) else None,
        "carries_parcel": True,
    }


def _snapshot_stop(row: dict, *, shift: timedelta = timedelta()) -> dict:
    """The pickup or drop-off stop's handover window and note.

    This is the only payload that ever carries a stop's handover note to
    anyone but the traveler (spec 5.1): a party of this deal, after funding.
    An accepted schedule change shifts the pickup window sent here without
    touching the frozen snapshot.
    """

    start = row.get("window_start")
    end = row.get("window_end")
    window_start = parse_instant(start) if isinstance(start, str) else None
    window_end = parse_instant(end) if isinstance(end, str) else None
    if row.get("role") == "pickup" and shift:
        if window_start is not None:
            window_start = window_start + shift
        if window_end is not None:
            window_end = window_end + shift
    return {
        "role": row.get("role"),
        "position": row.get("position"),
        "handover_note": row.get("handover_note") or "",
        "window_start": window_start,
        "window_end": window_end,
    }


def _endpoint(*, place_id, location_id, deal: Deal):
    """Resolve one frozen endpoint id to a display summary.

    The snapshot stores identities, not labels. A `Place` identity is immutable
    and its display label is not, so resolving the label at read time is the
    correct direction: the sender sees the current name of the same place rather
    than a label that was correct months ago.
    """

    cache = _resolver_cache(deal)
    if place_id is not None:
        return cache["places"].get(place_id)
    if location_id is not None:
        return cache["locations"].get(location_id)
    return None


def preload_route_endpoints(deals) -> None:
    """Load every frozen route endpoint for `deals` in at most three queries."""

    from apps.locations.models import Location, Place, attach_served_mappings

    place_ids: set[int] = set()
    location_ids: set[int] = set()
    for deal in deals:
        if deal.funded_at is None:
            continue
        for row in (deal.arrival_snapshot or {}).get("route") or []:
            if not isinstance(row, dict):
                continue
            for key, sink in (
                ("origin_place_id", place_ids),
                ("destination_place_id", place_ids),
                ("origin_location_id", location_ids),
                ("destination_location_id", location_ids),
            ):
                value = row.get(key)
                if isinstance(value, int):
                    sink.add(value)
    rows = (
        list(Place.objects.filter(pk__in=place_ids).select_related("parent"))
        if place_ids
        else []
    )
    attach_served_mappings(rows)
    places = {place.pk: _place_summary(place) for place in rows}
    locations = (
        {
            row.pk: _location_summary(row)
            for row in Location.objects.filter(pk__in=location_ids)
        }
        if location_ids
        else {}
    )
    cache = {"places": places, "locations": locations}
    for deal in deals:
        deal._i1a_route_endpoints = cache  # noqa: SLF001 - per-request read cache


def _resolver_cache(deal: Deal) -> dict:
    """One query for places and one for locations, per Deal, per request."""

    cached = getattr(deal, "_i1a_route_endpoints", None)
    if cached is None:
        preload_route_endpoints([deal])
        cached = deal._i1a_route_endpoints  # noqa: SLF001
    return cached


def _place_summary(place) -> dict | None:
    from apps.locations.city_names import city_name

    if place is None:
        return None
    # The app names an airport by this field, as the city it serves. The
    # catalogue's parent is that city only by luck: it is a region in Canada.
    served_city = city_name(place) if place.place_type == place.PlaceType.AIRPORT else ""
    return {
        "kind": "place",
        "id": place.pk,
        "name": place.display_name,
        "display_label": place.display_label,
        "place_type": place.place_type,
        "iata_code": place.iata_code or None,
        "country_code": place.country_id,
        "parent_name": served_city
        or (place.parent.display_name if place.parent_id and place.parent else None),
        "time_zone": place.time_zone,
        "latitude": _catalogue_degrees(place.latitude),
        "longitude": _catalogue_degrees(place.longitude),
    }


def _catalogue_degrees(value) -> float | None:
    """A catalogue coordinate at city precision. For `Place` rows only."""

    return None if value is None else round(float(value), 2)


def _location_summary(location) -> dict | None:
    """Legacy version-1 endpoints, at coarse precision only.

    A `Location` is a member's own point, so it is named and never placed.
    """

    if location is None:
        return None
    return {
        "kind": "coarse_location",
        "id": location.pk,
        "name": location.public_label or location.city,
        "display_label": location.public_label or location.city,
        "place_type": "",
        "iata_code": None,
        "country_code": location.country_code,
        "parent_name": None,
    }
