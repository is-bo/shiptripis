"""Query-time lifecycle: elapsed inventory never depends on a worker tick.

A later leg remains sellable. Pickup is evidence of travel beginning; a clock
alone is not. Funded dependencies retain their lifecycle and frozen snapshots.
"""
from django.db.models import Case, CharField, Exists, OuterRef, Q, Value, When
from django.utils import timezone

from .models import Journey, JourneyLeg


def with_lifecycle(queryset, *, at=None):
    from apps.deals.activity import activity_q
    from apps.deals.models import Deal

    at = at or timezone.now()
    legs = JourneyLeg.objects.filter(journey_id=OuterRef("pk"))
    deals = Deal.objects.filter(journey_id=OuterRef("pk"), funded_at__isnull=False)
    return queryset.alias(
        # A parcel boards at a stop, so a later departure is remaining inventory.
        remaining_inventory=Exists(legs.filter(depart_at__gt=at)),
        travel_begun=Exists(deals.filter(pickup_confirmed_at__isnull=False)),
        funded_dependency=Exists(deals.filter(activity_q("active"))),
        unfinished_leg=Exists(legs.filter(Q(arrive_at__isnull=True) | Q(arrive_at__gt=at))),
        any_leg=Exists(legs),
    ).annotate(lifecycle_status=Case(
        When(~Q(status__in=[Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS]), then="status"),
        When(Q(status=Journey.Status.IN_PROGRESS) | Q(travel_begun=True), then=Case(
            When(any_leg=True, unfinished_leg=False, then=Value(Journey.Status.COMPLETED)),
            default=Value(Journey.Status.IN_PROGRESS),
        )),
        When(remaining_inventory=False, funded_dependency=False, then=Value(Journey.Status.EXPIRED)),
        default="status", output_field=CharField(),
    ))


def discoverable(queryset, *, at=None):
    """Journeys a member may find and offer on right now.

    A paused journey is not discoverable (spec 5.7), whoever paused it; this
    is the one filter every scan, listing and the Matches tier shares.

    It reads the stored status, not `lifecycle_status`: with a departure still
    ahead the two agree on this answer. Such a leg is unfinished (the database
    refuses an arrival before the departure), so the trip is neither expired nor
    completed. Postgres can estimate a stored column, and with an estimate it
    joins the scan once instead of rereading every member for every trip.
    """

    return with_lifecycle(queryset, at=at).filter(
        status__in=[Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS],
        remaining_inventory=True,
        paused_at__isnull=True,
    )
