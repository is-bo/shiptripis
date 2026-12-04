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

from .models import Deal


def tracking_for_deal(*, deal: Deal, viewer_id: int | None) -> list[dict] | None:
    """The events of the Deal's funded legs, or `None` when it must not be shown.

    Every state is structural (a report exists, a later report superseded the
    step, or neither), so nothing here reads a clock.
    """

    if viewer_id not in (deal.sender_id, deal.traveler_id):
        return None
    if deal.funded_at is None:
        return None
    frozen = (deal.arrival_snapshot or {}).get("route")
    if not isinstance(frozen, list) or not frozen:
        return None

    from apps.trips.models import JourneyLeg, JourneyLegProgress
    from apps.trips.progress import leg_events, superseded_events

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
        if leg is None:
            continue
        out.append(
            {
                "leg_id": leg.pk,
                "position": leg.position,
                "mode": leg.mode,
                "events": leg_events(leg, live=live, superseded=superseded),
            }
        )
    return out
