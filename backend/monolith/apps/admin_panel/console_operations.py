"""Shared delivery stages and permission-scoped console detail data."""

from django.db.models import (
    Case, CharField, Count, Exists, OuterRef, Prefetch, Q, Value, When
)

from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.handover.models import DealHandoverCode
from apps.handover.services import handover_permissions_for, LIVE_CODES_PREFETCH_ATTR
from apps.problems.models import ShipmentProblem


#: What a delivery is waiting for, in the order staff read it: a list's tabs, the
#: groups of a trip. The first rule of `with_delivery_state` that fits decides.
STAGES = (
    "Issue",
    "Awaiting confirmation",
    "To collect",
    "With the traveler",
    "Delivered",
    "Closed",
)


def with_delivery_state(queryset):
    """Deals with ``stage`` (one of `STAGES`), their open cases and their live codes."""

    S = Deal.Status
    return queryset.annotate(
        has_live_problem=Exists(
            ShipmentProblem.objects.filter(
                deal_id=OuterRef("pk"), status__in=ShipmentProblem.LIVE_STATUSES
            )
        ),
        has_open_dispute=Exists(
            Dispute.objects.filter(
                deal_id=OuterRef("pk"), status__in=Dispute.ACTIVE_STATUSES
            )
        ),
    ).annotate(
        stage=Case(
            When(
                status__in=(S.CANCELLED, S.EXPIRED, S.REFUNDED, S.PARTIALLY_REFUNDED),
                then=Value("Closed"),
            ),
            When(
                Q(has_live_problem=True) | Q(has_open_dispute=True) | Q(status=S.DISPUTED),
                then=Value("Issue"),
            ),
            When(
                status__in=(
                    S.OFFER_ACCEPTED, S.PAYMENT_REQUIRED, S.PAYMENT_FAILED, S.FUNDED
                ),
                then=Value("Awaiting confirmation"),
            ),
            When(
                status=S.PICKUP_READY, pickup_confirmed_at__isnull=True,
                then=Value("To collect"),
            ),
            When(
                status__in=(S.PICKED_UP, S.IN_TRANSIT, S.DELIVERY_READY),
                delivery_confirmed_at__isnull=True,
                then=Value("With the traveler"),
            ),
            default=Value("Delivered"),
            output_field=CharField(),
        )
    ).prefetch_related(
        Prefetch(
            "handover_codes",
            queryset=DealHandoverCode.objects.filter(
                status__in=DealHandoverCode.LIVE_STATUSES
            )
            .only("id", "deal_id", "kind", "status")
            .order_by("pk"),
            to_attr=LIVE_CODES_PREFETCH_ATTR,
        )
    )


def stage_counts() -> dict[str, int]:
    rows = with_delivery_state(Deal.objects.all()).order_by().values_list("stage")
    return dict(rows.annotate(n=Count("pk")))


def handover_actions(deal):
    sender = handover_permissions_for(deal=deal, viewer_id=deal.sender_id)
    traveler = handover_permissions_for(deal=deal, viewer_id=deal.traveler_id)
    return (
        ("Sender can see the pickup code", sender["can_reveal_pickup_code"]),
        ("Sender can see the delivery code", sender["can_reveal_delivery_code"]),
        ("Traveler can enter the pickup code", traveler["can_submit_pickup_code"]),
        ("Traveler can enter the delivery code", traveler["can_submit_delivery_code"]),
    )
