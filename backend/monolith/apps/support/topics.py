"""The deliveries a support conversation is about, as either side may see them."""

from __future__ import annotations

from datetime import datetime

from django.db.models import Q
from django.utils import timezone

from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.disputes.services import can_open_dispute
from apps.locations.city_names import request_city
from apps.locations.models import attach_served_mappings
from apps.matching.find_travelers import first_name
from apps.parcels import tracking
from apps.parcels.projection import parcel_category, parcel_title

from .models import SupportMessage

#: How many deliveries the app offers to attach.
RECENT = 10

_ROUTE = (
    "delivery_request__pickup_place__parent",
    "delivery_request__delivery_place__parent",
    "delivery_request__pickup_location",
    "delivery_request__delivery_location",
)


def deals_of(member_id: int):
    """The paid deliveries of a member: the only ones a message may be about."""

    return Deal.objects.filter(
        Q(sender_id=member_id) | Q(traveler_id=member_id), funded_at__isnull=False
    ).select_related("sender", "traveler", *_ROUTE)


def recent_deals(member_id: int) -> list[Deal]:
    return list(deals_of(member_id).order_by("-created_at", "-pk")[:RECENT])


def active_dispute(deal_id: int) -> Dispute | None:
    return (
        Dispute.objects.filter(deal_id=deal_id, status__in=Dispute.ACTIVE_STATUSES)
        .order_by("-pk")
        .first()
    )


def cards(deals: list[Deal], member_id: int, now: datetime | None = None) -> dict[int, dict]:
    """One card per delivery, by id. The dispute rule is the dispute service's own."""

    if not deals:
        return {}
    now = now or timezone.now()
    attach_served_mappings(
        place
        for deal in deals
        for place in (deal.delivery_request.pickup_place, deal.delivery_request.delivery_place)
    )
    disputes: dict[int, Dispute] = {}
    disputes_by_deal: dict[int, list[Dispute]] = {}
    for dispute in Dispute.objects.filter(deal__in=deals).order_by("pk"):
        disputes[dispute.deal_id] = dispute
        disputes_by_deal.setdefault(dispute.deal_id, []).append(dispute)
    result = {}
    for deal in deals:
        request = deal.delivery_request
        dispute = disputes.get(deal.pk)
        is_sender = deal.sender_id == member_id
        openable = can_open_dispute(
            deal=deal,
            viewer_id=member_id,
            at=now,
            disputes=disputes_by_deal.get(deal.pk, ()),
        )
        result[deal.pk] = {
            "id": deal.pk,
            "tracking_number": tracking.for_deal(deal),
            "title": parcel_title(request),
            "category": parcel_category(request),
            "pickup_city": request_city(request, "pickup_place", "pickup_location"),
            "delivery_city": request_city(request, "delivery_place", "delivery_location"),
            "status": deal.status,
            "role": "sender" if is_sender else "traveler",
            "other_name": first_name((deal.traveler if is_sender else deal.sender).full_name),
            "delivered_at": deal.delivery_confirmed_at,
            "can_open_dispute": openable,
            "dispute_deadline": deal.protection_ends_at if openable else None,
            "dispute": (
                {
                    "id": dispute.pk,
                    "status": dispute.status,
                    "active": dispute.status in Dispute.ACTIVE_STATUSES,
                }
                if dispute is not None
                else None
            ),
        }
    return result


def available_buttons(card: dict | None) -> tuple[str, ...]:
    """The buttons staff can send about a delivery now."""

    if card is None:
        return ()
    buttons = [SupportMessage.Button.OPEN_DELIVERY.value]
    if card["dispute"] is not None and card["dispute"]["active"]:
        buttons.insert(0, SupportMessage.Button.ADD_EVIDENCE.value)
    elif card["can_open_dispute"]:
        buttons.insert(0, SupportMessage.Button.OPEN_DISPUTE.value)
    return tuple(buttons)
