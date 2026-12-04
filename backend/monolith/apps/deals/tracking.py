"""The live tracking of a funded Deal's carrying legs, for its two parties (R3).

The funded route (`apps.deals.route`) is the frozen answer to *which* legs carry
this parcel. This projection answers *how far along* each of those legs is: the
traveler's reports, their own time estimate, and the contractual time the two
parties agreed to.

Three boundaries, the same as the funded route's:

**Only this Deal's legs, in snapshot order.** A traveler's journey may carry
several parcels; the sender sees the events of the legs their own parcel rides
and nothing else.

**Only after funding.** Before funding there is no funded route and no party
relationship to disclose to.

**No names, no foreign ids.** The route already names the places, so an event
carries only its leg id and its times. Nothing about another Deal or another
parcel is reachable from here.

Supersession is computed over the **whole journey**, not this Deal's legs: a
report on a later leg of the trip answers every earlier question, whether the
sender's own parcel rides that leg or not.
"""

from __future__ import annotations

from datetime import datetime

from .models import Deal


def tracking_for_deal(
    *, deal: Deal, viewer_id: int | None, now: datetime | None = None
) -> list[dict] | None:
    """The events of the Deal's funded legs, or `None` when it must not be shown.

    `now` is the caller's clock; the states here are structural (a report
    exists, a later report superseded the event, or neither), so no state
    depends on it today. It keeps the call shape of the other projections.
    """

    if viewer_id not in (deal.sender_id, deal.traveler_id):
        return None
    if deal.funded_at is None:
        return None
    frozen = (deal.arrival_snapshot or {}).get("route")
    if not isinstance(frozen, list) or not frozen:
        return None

    from apps.trips.models import JourneyLeg, JourneyLegProgress
    from apps.trips.progress import planned_at, superseded_events

    legs = list(
        JourneyLeg.objects.filter(journey_id=deal.journey_id).order_by("position", "pk")
    )
    by_id = {leg.pk: leg for leg in legs}
    live = {
        (row.leg_id, row.kind): row
        for row in JourneyLegProgress.objects.filter(
            leg__journey_id=deal.journey_id, retracted_at__isnull=True
        )
    }
    superseded = superseded_events(legs, live)

    out = []
    rows = sorted(
        (row for row in frozen if isinstance(row, dict)),
        key=lambda row: (row.get("position", 0), row.get("leg_id", 0)),
    )
    for row in rows:
        leg = by_id.get(row.get("leg_id"))
        if leg is None or leg.journey_id != deal.journey_id:
            continue
        events = []
        kinds = (
            ("at_port", "departed", "arrived")
            if leg.mode == JourneyLeg.Mode.SEA
            else ("departed", "arrived")
        )
        for kind in kinds:
            report = live.get((leg.pk, kind))
            if report is not None:
                state = "confirmed"
            elif (leg.pk, kind) in superseded:
                state = "not_reported"
            else:
                state = "pending"
            events.append(
                {
                    "kind": kind,
                    "scheduled_at": planned_at(leg, kind),
                    # The traveler's estimate only; never the contractual time.
                    "expected_at": (
                        leg.expected_depart_at
                        if kind == "departed"
                        else leg.expected_arrive_at
                        if kind == "arrived"
                        else None
                    ),
                    "confirmed_at": report.reported_at if report is not None else None,
                    "state": state,
                }
            )
        out.append(
            {
                "leg_id": leg.pk,
                "position": leg.position,
                "mode": leg.mode,
                "events": events,
            }
        )
    return out
