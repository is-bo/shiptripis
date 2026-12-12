"""Eligibility shared by every case-linked privacy sweep.

Callers lock the case before checking. A cursor is only a scheduling hint. It
must never be used as proof that a row is eligible for erasure.
"""

from django.core.cache import cache
from django.db.models import Q

from apps.chat.models import ChatMessageReport
from apps.core.models import RetentionHold
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.finance.models import (
    FinanceHold,
    PaymentAttempt,
    PaymentOrder,
    PaymentProviderEvent,
    PaymentRefund,
    Payout,
)
from apps.finance.operations import payment_attention_queryset
from apps.parcels.models import ParcelRequest
from apps.problems.models import ShipmentProblem

CLOSED_DEALS = (
    Deal.Status.COMPLETED,
    Deal.Status.EXPIRED,
    Deal.Status.CANCELLED,
    Deal.Status.REFUNDED,
    Deal.Status.PARTIALLY_REFUNDED,
)


def candidate_ids(scope, queryset, limit):
    """Rotate past long holds and failed deletes. Each pass reads at most limit keys."""
    if limit <= 0:
        return []
    key = f"retention:cursor:{scope}"
    after = cache.get(key, 0)
    ids = queryset.order_by("pk").values_list("pk", flat=True)
    batch = list(ids.filter(pk__gt=after)[:limit])
    if after and len(batch) < limit:
        batch.extend(ids.filter(pk__lte=after)[: limit - len(batch)])
    cache.set(key, batch[-1] if batch else 0, timeout=None)
    return batch


def on_hold(user_id):
    return RetentionHold.objects.filter(
        user_id=user_id, released_at__isnull=True
    ).exists()


def payments_due(orders, *, cutoff, payouts=None):
    """The provider and staff must have finished every obligation, including the deposit."""
    if orders.exclude(
        status__in=(
            PaymentOrder.Status.PAID,
            PaymentOrder.Status.REFUNDED,
            PaymentOrder.Status.PARTIALLY_REFUNDED,
            PaymentOrder.Status.CANCELLED,
        ),
        updated_at__lte=cutoff,
    ).exists():
        return False
    attempts = PaymentAttempt.objects.filter(order__in=orders)
    if attempts.exclude(
        status__in=PaymentAttempt.TERMINAL_STATUSES, updated_at__lte=cutoff
    ).exists():
        return False
    if payment_attention_queryset(attempts).exists():
        return False
    result = PaymentProviderEvent.ProcessingResult
    if (
        PaymentProviderEvent.objects.filter(
            Q(order__in=orders) | Q(attempt__in=attempts)
        )
        .exclude(processing_result__in=(result.APPLIED, result.IGNORED))
        .exists()
    ):
        return False
    if (
        PaymentRefund.objects.filter(order__in=orders)
        .exclude(
            status=PaymentRefund.Status.SUCCEEDED,
            requires_manual_action=False,
            succeeded_at__lte=cutoff,
        )
        .exists()
    ):
        return False
    holds = Q(source_attempt__in=attempts)
    if payouts is not None:
        if payouts.exclude(
            status__in=(Payout.Status.PAID, Payout.Status.CANCELLED),
            updated_at__lte=cutoff,
        ).exists():
            return False
        holds |= Q(payout__in=payouts) | Q(
            account_id__in=payouts.values("stripe_account_id")
        )
    return (
        not FinanceHold.objects.filter(holds).exclude(cleared_at__lte=cutoff).exists()
    )


def deal_due(deal, *, cutoff):
    """A missing closure, ongoing case or recent release protects all related data."""
    if deal.status not in CLOSED_DEALS:
        return False
    closed = deal.completed_at or deal.cancelled_at or deal.updated_at
    if closed > cutoff or (
        deal.protection_ends_at and deal.protection_ends_at > cutoff
    ):
        return False
    if RetentionHold.objects.filter(
        user_id__in=(deal.sender_id, deal.traveler_id), released_at__isnull=True
    ).exists():
        return False
    if deal.disputes.exclude(
        Q(status=Dispute.Status.RESOLVED, resolved_at__lte=cutoff)
        | Q(status=Dispute.Status.CLOSED, closed_at__lte=cutoff)
    ).exists():
        return False
    if deal.problems.exclude(
        status=ShipmentProblem.Status.CLOSED, closed_at__lte=cutoff
    ).exists():
        return False
    if (
        ChatMessageReport.objects.filter(message__match_id=deal.match_id)
        .exclude(decided_at__lte=cutoff)
        .exists()
    ):
        return False
    if deal.arrival_reports.exclude(decided_at__lte=cutoff).exists():
        return False
    if deal.finance_holds.exclude(cleared_at__lte=cutoff).exists():
        return False
    orders = PaymentOrder.objects.filter(
        Q(deal_id=deal.pk) | Q(credited_into__deal_id=deal.pk)
    )
    return payments_due(
        orders, cutoff=cutoff, payouts=Payout.objects.filter(deal_id=deal.pk)
    )


def request_due(request, cutoff):
    return (
        request.status
        in (
            ParcelRequest.Status.COMPLETED,
            ParcelRequest.Status.EXPIRED,
            ParcelRequest.Status.CANCELLED,
        )
        and request.updated_at <= cutoff
        and not on_hold(request.sender_id)
        and all(
            deal_due(deal, cutoff=cutoff)
            for deal in Deal.objects.select_for_update(no_key=True)
            .filter(delivery_request_id=request.pk)
            .order_by("pk")
        )
        and payments_due(
            PaymentOrder.objects.filter(delivery_request_id=request.pk), cutoff=cutoff
        )
    )
