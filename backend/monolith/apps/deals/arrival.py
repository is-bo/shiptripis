"""Phase I1A: the funded arrival basis and the payout floor.

Two separate facts are kept separate here, because conflating them is how a
delivery marketplace loses money:

``the parcel was delivered``
    A verified delivery code, consumed by `apps.handover`. This is the only
    thing that starts the protection window.

``the payout may be released``
    `apps.finance.payout_release`, gated on *both* the protection window and
    the arrival floor below.

**Why a floor exists at all.** Protection is measured forward from the actual
delivery, so the earlier a delivery is confirmed the earlier the money moves. A
traveler who can make the platform believe they delivered on day one of a
fifteen-day schedule can collect on day three, before the sender has any real
chance to notice a problem. The funded schedule is the natural brake: whatever
else happens, this Deal does not pay out before the arrival its two parties
agreed to when the money was taken.

**Why it is frozen.** The floor is read from `Deal.arrival_snapshot` and
`Deal.funded_scheduled_arrival_floor_at`, both written once inside the funding
transaction. Nothing in this module re-reads a `Journey` or `JourneyLeg` row
after funding. Journey edits are already refused while a Deal exists
(`apps.trips.services.journey_editability`), so the snapshot is belt and
braces -- but it is the belt that holds if an operator, a data migration or a
future feature ever moves a leg time under a live Deal.
"""

from __future__ import annotations

from datetime import datetime

from django.utils import timezone

from .models import Deal

#: The version stamped into every snapshot this module writes. Bump it only
#: alongside a documented change to what the keys mean; the reader below must
#: keep understanding every version it has ever written.
ARRIVAL_POLICY_VERSION = "i1a.v1"

#: Where a funded arrival instant may come from, most specific first. The value
#: is stored in `arrival_snapshot["basis"]` so an audit can reproduce it.
BASIS_MATCH_DELIVERY = "match_delivery_interpolation"
BASIS_ALLOCATED_LEG_ARRIVAL = "allocated_leg_arrival"
BASIS_MATCHED_END_LEG_ARRIVAL = "matched_end_leg_arrival"
BASIS_UNAVAILABLE = "unavailable"

#: Provenance values. `funding` is the only one this module writes; the other is
#: written by the I1A backfill migration and never by application code.
PROVENANCE_FUNDING = "funding"
PROVENANCE_LEGACY_MATCH_SNAPSHOT = "legacy_match_snapshot_v1"


# --- the funded snapshot ------------------------------------------------------


def build_funding_snapshot(
    *,
    deal: Deal,
    match,
    journey,
    journey_legs,
    allocations,
    at: datetime,
) -> tuple[datetime | None, dict]:
    """Freeze this Deal's arrival basis and its carrying route.

    Returns `(floor_instant_or_None, snapshot)`. Called once, from
    `apps.deals.lifecycle.snapshot_on_funding`, inside the funding transaction
    while the whole aggregate is held.

    The instant is resolved in this order, most specific first:

    1. ``match.compatibility_snapshot["delivery_at"]`` -- the server's own
       interpolated arrival at *this sender's* delivery anchor, computed by
       `apps.matching.compatibility` when the match was made and never
       recomputed. It is the instant the compatibility decision was actually
       taken against, which makes it the honest answer to "what arrival did
       these two parties agree to?".
    2. The latest ``arrive_at`` among the legs this Deal's capacity is allocated
       on -- the parcel's last carrying leg.
    3. The matched ``end_leg.arrive_at``.

    If none of the three yields an instant the snapshot records
    `basis="unavailable"` and the floor is `None`. A null floor is not a
    fabricated one: `payout_release_gate_at` then reduces to the pre-I1A rule,
    which is exactly the behaviour such a Deal had before.

    Where a future phase replaces the single `arrive_at` with a *window*, the
    floor takes the window's **end**. The floor exists to resist early-delivery
    abuse, so it must never be reducible by widening a schedule.
    """

    allocated_leg_ids = {row.journey_leg_id for row in allocations}
    legs_by_id = {leg.pk: leg for leg in journey_legs}
    carrying = [
        legs_by_id[leg_id] for leg_id in allocated_leg_ids if leg_id in legs_by_id
    ]
    carrying.sort(key=lambda leg: (leg.position, leg.pk))

    snapshot: dict = {
        "policy_version": ARRIVAL_POLICY_VERSION,
        "provenance": PROVENANCE_FUNDING,
        "snapshot_at": at.isoformat(),
        "stored_timezone": "UTC",
        "journey_id": getattr(journey, "pk", None),
        "match_id": getattr(match, "pk", None),
        "matching_version": str(getattr(match, "matching_version", "") or ""),
        "route": [_leg_snapshot(leg) for leg in carrying],
        "handover_stops": _handover_stops_snapshot(journey, carrying),
    }

    instant, basis, leg = _resolve_scheduled_arrival(
        match=match, carrying=carrying, legs_by_id=legs_by_id
    )
    snapshot["basis"] = basis
    snapshot["scheduled_arrival_at"] = instant.isoformat() if instant else None
    snapshot["arrival_leg_id"] = leg.pk if leg is not None else None
    snapshot["arrival_leg_position"] = leg.position if leg is not None else None
    return instant, snapshot


def _handover_stops_snapshot(journey, carrying) -> list[dict]:
    """The traveler's options at the two stops this parcel uses (L3A).

    Frozen with the route so the parties see the handover window and note the
    deal was funded against. The funding transaction holds the journey, and a
    journey's stop options can only change while it is still editable, which
    no funded journey is.
    """

    if not carrying or journey is None:
        return []
    from apps.trips.models import JourneyStopDetail

    pickup = int(carrying[0].position)
    dropoff = int(carrying[-1].position) + 1
    details = {
        row.position: row
        for row in JourneyStopDetail.objects.filter(
            journey_id=journey.pk, position__in=(pickup, dropoff)
        )
    }
    stops = []
    for role, position in (("pickup", pickup), ("dropoff", dropoff)):
        row = details.get(position)
        stops.append(
            {
                "role": role,
                "position": position,
                "handover_note": row.handover_note if row else "",
                "window_start": (
                    row.window_start.isoformat() if row and row.window_start else None
                ),
                "window_end": (
                    row.window_end.isoformat() if row and row.window_end else None
                ),
            }
        )
    return stops


def _leg_snapshot(leg) -> dict:
    """One carrying leg, frozen. Identifiers and times only.

    No polyline, no route metadata, no airport metadata, no capacity and no
    distance: those are the traveler's private route detail, and
    `apps.trips.serializers` already withholds them from a non-owner. The
    sender's funded route is built from what is here and nothing else.
    """

    return {
        "leg_id": leg.pk,
        "position": int(leg.position),
        "mode": leg.mode,
        "origin_place_id": leg.origin_place_id,
        "destination_place_id": leg.destination_place_id,
        "origin_location_id": leg.origin_id,
        "destination_location_id": leg.destination_id,
        "depart_at": leg.depart_at.isoformat() if leg.depart_at else None,
        "arrive_at": leg.arrive_at.isoformat() if leg.arrive_at else None,
    }


def _resolve_scheduled_arrival(*, match, carrying, legs_by_id):
    snapshot = getattr(match, "compatibility_snapshot", None) or {}
    raw = snapshot.get("delivery_at")
    if isinstance(raw, str) and raw:
        parsed = parse_instant(raw)
        if parsed is not None:
            # The interpolated instant belongs to whichever leg carries the
            # delivery anchor; the last carrying leg is that leg by
            # construction, and is recorded for audit rather than used.
            return parsed, BASIS_MATCH_DELIVERY, (carrying[-1] if carrying else None)
    with_arrival = [leg for leg in carrying if leg.arrive_at is not None]
    if with_arrival:
        leg = max(with_arrival, key=lambda row: row.arrive_at)
        return leg.arrive_at, BASIS_ALLOCATED_LEG_ARRIVAL, leg
    end_leg = legs_by_id.get(getattr(match, "end_leg_id", None))
    if end_leg is not None and end_leg.arrive_at is not None:
        return end_leg.arrive_at, BASIS_MATCHED_END_LEG_ARRIVAL, end_leg
    return None, BASIS_UNAVAILABLE, None


def parse_instant(raw: str) -> datetime | None:
    from django.utils.dateparse import parse_datetime

    parsed = parse_datetime(raw)
    if parsed is None:
        return None
    if timezone.is_naive(parsed):
        return timezone.make_aware(parsed, timezone.get_default_timezone())
    return parsed


# --- the payout floor ---------------------------------------------------------


def payout_release_gate_at(deal: Deal) -> datetime | None:
    """The earliest instant this Deal's payout may become eligible.

    ``max(delivery_confirmed_at + protection_window, funded_arrival_floor)``

    Stated as the two stored columns rather than as durations, because both of
    them were already computed and written once:
    `Deal.protection_ends_at` at delivery confirmation and
    `Deal.funded_scheduled_arrival_floor_at` at funding. Recomputing either from
    a duration here would give two places that can disagree.

    Returns `None` before a delivery is confirmed: there is no gate instant yet,
    only an unstarted protection window.
    """

    protection = deal.protection_ends_at
    if protection is None:
        return None
    floor = deal.funded_scheduled_arrival_floor_at
    if floor is None or floor <= protection:
        return protection
    return floor


def payout_release_gate_basis(deal: Deal) -> str:
    """Which of the two constraints is the binding one. 32 chars or fewer."""

    gate = payout_release_gate_at(deal)
    if gate is None:
        return ""
    floor = deal.funded_scheduled_arrival_floor_at
    if floor is not None and gate == floor and floor > (deal.protection_ends_at):
        return "schedule_floor"
    return "delivery_protection"


def payout_floor_projection(*, deal: Deal, at: datetime | None = None) -> dict:
    """The two constraints on payout timing, and which one binds.

    Both parties may read it: the traveler needs to know when they will be paid
    and the sender needs to know how long their money stays protected.
    """

    at = at or timezone.now()
    gate = payout_release_gate_at(deal)
    return {
        "protection_ends_at": deal.protection_ends_at,
        "funded_scheduled_arrival_floor_at": deal.funded_scheduled_arrival_floor_at,
        "payout_eligible_from": gate,
        "basis": payout_release_gate_basis(deal) or None,
        "gate_open": bool(gate is not None and at >= gate),
        "server_time": at,
    }
