"""Trip console projections using the shared delivery and reservation rules."""

from django.db.models import Count, IntegerField, OuterRef, Prefetch, Q, Subquery, Value
from django.db.models.functions import Coalesce

from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.problems.models import ShipmentProblem

from .console_operations import delivery_stage, with_delivery_state


STAGES = (
    "Issue",
    "Awaiting confirmation",
    "To collect",
    "With the traveler",
    "Delivered",
    "Closed",
)


def journey_metrics(queryset):
    deals = (
        Deal.objects.filter(journey_id=OuterRef("pk")).order_by().values("journey_id")
    )
    issues = deals.filter(
        Q(problems__status__in=ShipmentProblem.LIVE_STATUSES)
        | Q(disputes__status__in=Dispute.ACTIVE_STATUSES)
        | Q(status=Deal.Status.DISPUTED)
    ).exclude(
        status__in=(
            Deal.Status.CANCELLED,
            Deal.Status.EXPIRED,
            Deal.Status.REFUNDED,
            Deal.Status.PARTIALLY_REFUNDED,
        )
    )
    return queryset.annotate(
        delivery_count=Coalesce(
            Subquery(
                deals.annotate(n=Count("pk")).values("n")[:1],
                output_field=IntegerField(),
            ),
            Value(0),
        ),
        issue_count=Coalesce(
            Subquery(
                issues.annotate(n=Count("pk", distinct=True)).values("n")[:1],
                output_field=IntegerField(),
            ),
            Value(0),
        ),
    )


def journey_deliveries(journey, leg=None, *, may_view_cases=False):
    queryset = with_delivery_state(
        Deal.objects.filter(journey=journey).select_related(
            "sender",
            "delivery_request__pickup_place__parent",
            "delivery_request__pickup_place__country",
            "delivery_request__delivery_place__parent",
            "delivery_request__delivery_place__country",
            "delivery_request__pickup_location",
            "delivery_request__delivery_location",
        )
    ).order_by("-updated_at", "-pk")
    if leg is not None:
        queryset = queryset.filter(leg_allocations__journey_leg_id=leg.pk).distinct()
    if may_view_cases:
        queryset = queryset.prefetch_related(
            Prefetch(
                "problems",
                queryset=ShipmentProblem.objects.filter(
                    status__in=ShipmentProblem.LIVE_STATUSES
                ),
                to_attr="console_live_problems",
            ),
            Prefetch(
                "disputes",
                queryset=Dispute.objects.filter(status__in=Dispute.ACTIVE_STATUSES),
                to_attr="console_live_disputes",
            ),
        )
    groups = {stage: [] for stage in STAGES}
    for deal in queryset:
        groups[delivery_stage(deal)].append(deal)
    return [(stage, rows) for stage, rows in groups.items() if rows]
