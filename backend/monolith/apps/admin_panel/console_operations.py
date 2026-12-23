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
        ("Sender can view pickup code", sender["can_reveal_pickup_code"]),
        ("Sender can view delivery code", sender["can_reveal_delivery_code"]),
        ("Traveler can submit pickup code", traveler["can_submit_pickup_code"]),
        ("Traveler can submit delivery code", traveler["can_submit_delivery_code"]),
    )


def delivery_finance(request, deal):
    """Expose each financial record only to its own console capability."""
    from django.urls import reverse

    from apps.finance.models import PaymentOrder, PaymentRefund, Payout
    from .permissions import has_admin_permission

    def may(*caps):
        return any(has_admin_permission(request.user, cap) for cap in caps)

    # A balance can credit earlier orders on this same parcel. Never follow
    # snapshot identifiers outside the sender and parcel boundary.
    def with_attempts(queryset):
        return queryset.prefetch_related("attempts") if may("view_payment_attempts") else queryset

    balances = (
        list(with_attempts(deal.payment_orders.all()))
        if may(
            "view_payment_orders",
            "view_payment_attempts",
            "issue_refunds",
            "settle_manual_refunds",
        )
        else []
    )
    source_ids = set()
    for balance in balances:
        if balance.credit_source_id:
            source_ids.add(balance.credit_source_id)
        source_ids.update(balance.terms_snapshot.get("boost_order_ids", ()))
    sources = list(
        with_attempts(PaymentOrder.objects.filter(
            pk__in=source_ids,
            delivery_request_id=deal.delivery_request_id,
            owner_id=deal.sender_id,
            purpose__in=(
                PaymentOrder.Purpose.POSTING_DEPOSIT,
                PaymentOrder.Purpose.BOOST,
            ),
        ))
    )
    all_orders = {order.pk: order for order in [*balances, *sources]}
    orders = []
    if may("view_payment_orders", "view_payment_attempts"):
        for order in all_orders.values():
            attempts = []
            if may("view_payment_attempts"):
                attempts = [
                    {
                        "label": f"{attempt.get_provider_display()} · {attempt.get_status_display()}",
                        "amount": attempt.amount_eur_cents,
                        "url": reverse(
                            "admin_console:payment-detail", args=(attempt.pk,)
                        ),
                    }
                    for attempt in order.attempts.all()
                ]
            orders.append(
                {
                    "label": "Delivery balance"
                    if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE else order.get_purpose_display(),
                    "status": order.get_status_display(),
                    "reference": order.public_reference,
                    "amount": order.amount_eur_cents,
                    "captured": order.paid_eur_cents,
                    "credited": order.credited_eur_cents
                    if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE else None,
                    "is_balance": order.purpose == PaymentOrder.Purpose.DEAL_BALANCE,
                    "attempts": attempts,
                }
            )
    refunds = []
    if may("issue_refunds", "settle_manual_refunds"):
        refunds = [
            {
                "label": refund.get_status_display(),
                "url": reverse("admin_console:refund-detail", args=(refund.pk,)),
            }
            for refund in PaymentRefund.objects.filter(order_id__in=all_orders)
        ]
    payout = None
    if may("view_payouts"):
        record = Payout.objects.filter(deal=deal).first()
        if record:
            payout = {
                "label": record.get_status_display(),
                "url": reverse("admin_console:payout-detail", args=(record.pk,)),
            }
    return {
        "orders": orders,
        "refunds": refunds,
        "payout": payout,
        "terms": getattr(deal, "terms", None) if may("view_finance_summary") else None,
    }
