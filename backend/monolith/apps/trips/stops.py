"""Stop options of a Journey route (spec 5.1).

A stop is a node of the leg chain: position 0 is where the first leg departs
and position ``n`` is where the last leg arrives. Each stop may accept pickup,
drop-off, both or neither, and may carry a handover window and a short note.
A stop with no stored row accepts both, so a journey written before L3A, or
without options, behaves exactly as it did.

Two facts are inherent rather than chosen: nothing can be dropped off at the
first stop (nothing has been picked up yet) and nothing can be picked up at
the last one. Payloads therefore publish the *effective* options, and the
write rules refuse the two choices that would leave an end stop serving
nothing it was asked to.

T2 adds refused routes: a trip carries every pickup -> drop-off pair by
default, and the traveler may switch pairs off. Whether a pair is carried is
decided only by :func:`route_is_excluded`, which matching, partial-match
alternatives and the read payload all read.
"""

from __future__ import annotations

from rest_framework import serializers

from .models import Journey, JourneyStopDetail

STOP_INVALID_CODE = "journey_stop_invalid"
ROUTES_INVALID_CODE = "journey_routes_invalid"


def _refuse(reason: str, index: int, field: str, message: str) -> None:
    raise serializers.ValidationError(
        {
            "code": STOP_INVALID_CODE,
            "reason": reason,
            "stops": {index: {field: message}},
        }
    )


def _refuse_routes(reason: str, index: int | None, message: str) -> None:
    payload = {"code": ROUTES_INVALID_CODE, "reason": reason}
    if index is None:
        payload["detail"] = message
    else:
        payload["excluded_routes"] = {index: message}
    raise serializers.ValidationError(payload)


def _is_default(stop: dict) -> bool:
    return (
        stop["accepts_pickup"]
        and stop["accepts_dropoff"]
        and not stop["handover_note"]
        and stop["window_start"] is None
        and stop["window_end"] is None
    )


def validate_stops(stops: list[dict], legs: list[dict]) -> list[dict]:
    """Check the requested stop options against the validated, ordered legs.

    Returns the rows worth storing: a stop left at its defaults is not
    stored, because no row already means "accepts both, no note".
    """

    last = len(legs)
    seen: set[int] = set()
    rows: list[dict] = []
    for index, stop in enumerate(stops):
        position = stop["position"]
        if position > last:
            _refuse(
                "stop_position_unknown",
                index,
                "position",
                f"This route has stops 0 to {last}.",
            )
        if position in seen:
            _refuse(
                "stop_position_duplicated",
                index,
                "position",
                "Each stop can appear only once.",
            )
        seen.add(position)
        if position == 0 and stop["accepts_dropoff"] and not stop["accepts_pickup"]:
            _refuse(
                "first_stop_dropoff_only",
                index,
                "accepts_pickup",
                "Nothing can be dropped off where the trip starts.",
            )
        if position == last and stop["accepts_pickup"] and not stop["accepts_dropoff"]:
            _refuse(
                "last_stop_pickup_only",
                index,
                "accepts_dropoff",
                "Nothing can be picked up where the trip ends.",
            )
        start, end = stop["window_start"], stop["window_end"]
        if (start is None) != (end is None):
            _refuse(
                "stop_window_incomplete",
                index,
                "window_end" if end is None else "window_start",
                "A handover window needs both a start and an end.",
            )
        if start is not None:
            if end <= start:
                _refuse(
                    "stop_window_invalid",
                    index,
                    "window_end",
                    "The handover window must end after it starts.",
                )
            arrives = legs[position - 1].get("arrive_at") if position > 0 else None
            leaves = legs[position]["depart_at"] if position < last else None
            if (arrives is not None and start < arrives) or (
                leaves is not None and end > leaves
            ):
                _refuse(
                    "stop_window_outside_stop",
                    index,
                    "window_start",
                    "The handover window must fit between arriving at and "
                    "leaving this stop.",
                )
        if not _is_default(stop):
            rows.append(dict(stop))
    rows.sort(key=lambda row: row["position"])
    return rows


def validate_excluded_routes(
    routes: list[dict], legs: list[dict], stops: list[dict]
) -> list[list[int]]:
    """Check the refused routes against the validated legs and stop options.

    Returns the pairs worth storing, sorted. A pair the client leaves out is
    one the trip carries, so only the refusals are stored. At least one route
    must remain: the loop below cannot pick the first or leave the last stop
    as an end a parcel cannot use, so those two inherent facts need no check.
    """

    last = len(legs)
    seen: set[tuple[int, int]] = set()
    refused: list[list[int]] = []
    for index, route in enumerate(routes):
        pickup, dropoff = route["pickup"], route["dropoff"]
        if not 0 <= pickup <= last or not 0 <= dropoff <= last:
            _refuse_routes(
                "route_position_unknown",
                index,
                f"This route has stops 0 to {last}.",
            )
        if pickup >= dropoff:
            _refuse_routes(
                "route_order_invalid",
                index,
                "A route must drop off after its pickup.",
            )
        if (pickup, dropoff) in seen:
            _refuse_routes(
                "route_duplicated",
                index,
                "Each route can appear only once.",
            )
        seen.add((pickup, dropoff))
        refused.append([pickup, dropoff])

    options = {row["position"]: row for row in stops}
    for pickup in range(last):
        pickup_row = options.get(pickup)
        if pickup_row is not None and not pickup_row["accepts_pickup"]:
            continue
        for dropoff in range(pickup + 1, last + 1):
            dropoff_row = options.get(dropoff)
            if (pickup, dropoff) not in seen and (
                dropoff_row is None or dropoff_row["accepts_dropoff"]
            ):
                return sorted(refused)
    _refuse_routes(
        "no_route_left",
        None,
        "Keep at least one route the stops can carry.",
    )


def route_is_excluded(journey: Journey, pickup: int, dropoff: int) -> bool:
    """Whether this trip refuses to carry the pickup -> drop-off pair."""

    return [pickup, dropoff] in (journey.excluded_routes or [])


def effective_stops(
    journey: Journey, *, legs: list, include_handover_detail: bool
) -> list[dict]:
    """Every stop of the route with what it really accepts.

    ``legs`` are the journey's legs in route order (prefetched by the caller),
    and the stop rows come from the ``stop_details`` prefetch.
    """

    if not legs:
        return []
    details: dict[int, JourneyStopDetail] = {
        row.position: row for row in journey.stop_details.all()
    }
    last = len(legs)
    stops = []
    for position in range(last + 1):
        place = legs[0].origin_place if position == 0 else legs[position - 1].destination_place
        row = details.get(position)
        entry = {
            "position": position,
            "place_id": place.pk if place is not None else None,
            "accepts_pickup": position < last and (row is None or row.accepts_pickup),
            "accepts_dropoff": position > 0 and (row is None or row.accepts_dropoff),
        }
        if include_handover_detail:
            entry.update(
                {
                    "handover_note": row.handover_note if row else "",
                    "window_start": (
                        row.window_start.isoformat()
                        if row and row.window_start
                        else None
                    ),
                    "window_end": (
                        row.window_end.isoformat() if row and row.window_end else None
                    ),
                }
            )
        stops.append(entry)
    return stops


def effective_routes(journey: Journey, *, legs: list) -> list[dict]:
    """Every ordered pair of stops, in order, with whether this trip carries it."""

    stops = effective_stops(journey, legs=legs, include_handover_detail=False)
    return [
        {
            "pickup": pickup["position"],
            "dropoff": dropoff["position"],
            "enabled": (
                pickup["accepts_pickup"]
                and dropoff["accepts_dropoff"]
                and not route_is_excluded(
                    journey, pickup["position"], dropoff["position"]
                )
            ),
        }
        for pickup in stops
        for dropoff in stops
        if pickup["position"] < dropoff["position"]
    ]
