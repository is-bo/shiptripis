"""A different parcel at pickup, taken anyway.

The traveler declares it (new photo, what changed, the responsibility
statement), and the sender answers. The rules:

* **The pickup code waits for the sender.** While an answer is waiting, the
  code is neither shown nor accepted (`apps.handover.services`).
* **Some parcels can only be refused.** An item staff must approve first, an
  item not accepted at the destination, and a parcel more than
  `WEIGHT_TOLERANCE_KG` over the posted weight.
* **Nothing else moves.** The price, the request and `Deal.status` stay as they
  are; the row and its photo say what was handed over.

Lock order: the photo is stored first, then the Deal aggregate, then the row.
"""

from __future__ import annotations

import hashlib
import logging
from dataclasses import dataclass
from decimal import Decimal

from django.conf import settings
from django.db import transaction
from django.utils import timezone

from apps.core import channels, redis_bus
from apps.core.event_resources import deal_resources
from apps.core.financial_locks import lock_deal_lifecycle
from apps.core.storage import make_key, storage_for, store_for_bucket
from apps.deals import lifecycle
from apps.deals.models import Deal, DealEvent
from apps.parcels import tracking

from .models import PickupDifference
from .services import HandoverError, NotAuthorized, assert_pickup_open

logger = logging.getLogger(__name__)

Status = PickupDifference.Status

#: How much heavier than posted a parcel may be. The price was fixed on the
#: posted weight, so anything beyond needs a new request.
WEIGHT_TOLERANCE_KG = Decimal("1.00")

NOT_ALLOWED = "pickup_difference_not_allowed"
INVALID = "pickup_difference_invalid"
NEEDS_APPROVAL = "needs_approval"
CATEGORY_UNAVAILABLE = "category_unavailable"
TOO_HEAVY = "too_heavy"


@dataclass(frozen=True, slots=True)
class Changes:
    """What the traveler says is different. None or blank: the same as posted."""

    packaging_changed: bool = False
    items: int | None = None
    weight_kg: Decimal | None = None
    category: str = ""
    subcategory: str = ""


def _invalid(message: str) -> HandoverError:
    return HandoverError(message, code=INVALID)


def _refuse(reason: str, message: str, **details) -> HandoverError:
    return HandoverError(message, code=NOT_ALLOWED, reason=reason, **details)


def _posted_items(request) -> int | None:
    quantities = [
        line.get("quantity")
        for line in request.products or ()
        if isinstance(line, dict)
    ]
    return sum(quantities) if quantities and all(quantities) else None


def _replacement(request, changes: Changes) -> tuple[str, dict]:
    """The catalogue key and labels of another item, if it may travel at all."""

    from apps.parcels.catalogue import (
        category_labels,
        category_tree,
        effective_approval,
        effective_weight,
    )
    from apps.parcels.models import ParcelCategory

    tree = category_tree(
        country_code=request.delivery_place.country_id, root_keys=[changes.category]
    )
    if not tree:
        raise _refuse(
            CATEGORY_UNAVAILABLE, "This kind of item is not accepted for this delivery."
        )
    root, children = tree[0]
    child = next((row for row in children if row.key == changes.subcategory), None)
    if changes.subcategory and child is None:
        raise _refuse(
            CATEGORY_UNAVAILABLE, "This kind of item is not accepted for this delivery."
        )
    if (
        child is None
        and children
        and effective_weight(root)[0] != ParcelCategory.WeightMode.ENVELOPE
    ):
        raise _invalid("Choose what kind of item it is.")
    if effective_approval(root, child):
        raise _refuse(
            NEEDS_APPROVAL, "Wassla must approve this kind of item before it travels."
        )
    chosen = child or root
    return chosen.key, category_labels(chosen)


def _judge(request, changes: Changes) -> dict:
    """The row's fields for a difference that may travel, or the refusal."""

    from apps.parcels.approval import selected_flag

    posted_items = _posted_items(request)
    posted_weight = request.actual_weight_kg
    items = None if changes.items == posted_items else changes.items
    weight = None if changes.weight_kg == posted_weight else changes.weight_kg
    if not (changes.packaging_changed or items or weight or changes.category):
        raise _invalid("Say what is different from the posted parcel.")
    # Staff approved exactly what was posted; only its wrapping may differ.
    if (items or weight or changes.category) and selected_flag(request):
        raise _refuse(
            NEEDS_APPROVAL, "Wassla approved the posted parcel, not this one."
        )
    category, labels = ("", {})
    if changes.category:
        category, labels = _replacement(request, changes)
    heaviest = posted_weight + WEIGHT_TOLERANCE_KG
    if weight is not None and weight > heaviest:
        raise _refuse(
            TOO_HEAVY,
            "This parcel is too heavy for the price that was paid.",
            max_weight_kg=str(heaviest),
        )
    return {
        "packaging_changed": changes.packaging_changed,
        "items": items,
        "posted_items": posted_items,
        "weight_kg": weight,
        "posted_weight_kg": posted_weight,
        "category": category,
        "category_labels": labels,
    }


def _live(deal_id: int) -> PickupDifference | None:
    return (
        PickupDifference.objects.select_for_update(of=("self",))
        .filter(deal_id=deal_id, status__in=PickupDifference.LIVE_STATUSES)
        .first()
    )


def _close(row: PickupDifference, status: str, event: str, *, actor_id: int) -> None:
    row.status = status
    row.closed_at = timezone.now()
    row.save(update_fields=["status", "closed_at"])
    lifecycle.record_event(
        row.deal, event, {"difference_id": row.pk}, actor_id=actor_id
    )


def _refresh_both(row: PickupDifference, *, actor_id: int) -> None:
    """An open delivery screen reads the new state. No push."""

    redis_bus.publish_after_commit(
        channels.DEAL_UPDATED,
        deal_resources(row.deal),
        targets=[row.deal.sender_id, row.deal.traveler_id],
        actor_id=actor_id,
        idempotency_key=f"pickup_difference:{row.pk}:{row.status}",
    )


def declare(
    *, deal_id: int, actor_id: int, changes: Changes, photo: bytes
) -> tuple[PickupDifference, bool]:
    """The traveler takes a different parcel. Returns the row and if it is new.

    ``photo`` is a cleaned JPEG. A retry of the same photo and changes returns
    the live row; anything else replaces it, and the sender answers again.
    """

    deal = Deal.objects.select_related(
        "delivery_request__delivery_place"
    ).get(pk=deal_id)
    # Before the upload, so a refusal stores nothing. Judged again under the lock.
    _assert_traveler(deal, actor_id)
    _judge(deal.delivery_request, changes)

    digest = hashlib.sha256(photo).hexdigest()
    store = storage_for("dispute")
    bucket = store.require_bucket()
    key = make_key(f"handover/{deal_id}", "jpg")
    kept = False
    try:
        store.put(key, photo, "image/jpeg")
        with transaction.atomic():
            aggregate = lock_deal_lifecycle(deal_id)
            deal = aggregate.deal
            _assert_traveler(deal, actor_id)
            fields = _judge(aggregate.request_graph.request, changes)
            live = _live(deal_id)
            if live is not None:
                if live.photo_sha256 == digest and all(
                    getattr(live, name) == value for name, value in fields.items()
                ):
                    return live, False
                live.deal = deal
                _close(
                    live, Status.WITHDRAWN,
                    DealEvent.Kind.PICKUP_DIFFERENCE_WITHDRAWN, actor_id=actor_id,
                )
            row = PickupDifference.objects.create(
                deal=deal,
                photo_bucket=bucket,
                photo_key=key,
                photo_sha256=digest,
                agreement_version=PickupDifference.AGREEMENT_VERSION,
                **fields,
            )
            lifecycle.record_event(
                deal,
                DealEvent.Kind.PICKUP_DIFFERENCE_DECLARED,
                {"difference_id": row.pk},
                actor_id=actor_id,
            )
            redis_bus.publish_after_commit(
                channels.HANDOVER_PICKUP_DIFFERENCE,
                {**deal_resources(deal), "tracking_number": tracking.for_deal(deal)},
                targets=[deal.sender_id],
                actor_id=actor_id,
                idempotency_key=f"pickup_difference:{row.pk}:waiting",
            )
        kept = True
        return row, True
    finally:
        if not kept:
            try:
                store.delete(key)
            except Exception:  # noqa: BLE001 - never hide the refusal behind the cleanup
                logger.exception("handover.unused_photo_not_deleted deal=%s", deal_id)


def _assert_traveler(deal: Deal, actor_id: int) -> None:
    if actor_id != deal.traveler_id:
        raise NotAuthorized("Only the traveler can take a different parcel.")
    assert_pickup_open(deal)


@transaction.atomic
def answer(
    *, deal_id: int, difference_id: int, actor_id: int, confirm: bool
) -> PickupDifference:
    """The sender says whether this is their parcel. Repeating an answer is safe."""

    deal = lock_deal_lifecycle(deal_id).deal
    if actor_id != deal.sender_id:
        raise NotAuthorized("Only the sender can confirm the parcel.")
    assert_pickup_open(deal)
    row = _row(deal, difference_id)
    target = Status.CONFIRMED if confirm else Status.DECLINED
    if row.status == target:
        return row
    if row.status != Status.WAITING:
        raise HandoverError(
            "The traveler changed this. Look at it again.",
            code="pickup_difference_closed",
        )
    _close(
        row,
        target,
        DealEvent.Kind.PICKUP_DIFFERENCE_CONFIRMED
        if confirm
        else DealEvent.Kind.PICKUP_DIFFERENCE_DECLINED,
        actor_id=actor_id,
    )
    _refresh_both(row, actor_id=actor_id)
    return row


@transaction.atomic
def withdraw(*, deal_id: int, difference_id: int, actor_id: int) -> PickupDifference:
    """The traveler goes back to the posted parcel. Repeating it is safe."""

    deal = lock_deal_lifecycle(deal_id).deal
    _assert_traveler(deal, actor_id)
    row = _row(deal, difference_id)
    if row.status in PickupDifference.LIVE_STATUSES:
        _close(
            row, Status.WITHDRAWN,
            DealEvent.Kind.PICKUP_DIFFERENCE_WITHDRAWN, actor_id=actor_id,
        )
        _refresh_both(row, actor_id=actor_id)
    return row


def withdraw_on_refusal(deal: Deal, *, actor_id: int) -> None:
    """Refusing the parcel ends an acceptance of it. The caller holds the Deal."""

    row = _live(deal.pk)
    if row is not None:
        row.deal = deal
        _close(
            row, Status.WITHDRAWN,
            DealEvent.Kind.PICKUP_DIFFERENCE_WITHDRAWN, actor_id=actor_id,
        )


def _row(deal: Deal, difference_id: int) -> PickupDifference:
    row = (
        PickupDifference.objects.select_for_update(of=("self",))
        .filter(pk=difference_id, deal_id=deal.pk)
        .first()
    )
    if row is None:
        raise HandoverError("No such parcel photo.", code="pickup_difference_not_found")
    row.deal = deal
    return row


def photo_url(row: PickupDifference, *, staff_review: bool = False) -> tuple[str, int]:
    """A short-lived link. The caller has checked who is asking."""

    from apps.core.case_retention import delivery_media_expired

    if not row.has_photo or delivery_media_expired(
        deal=row.deal, staff_review=staff_review
    ):
        raise HandoverError("This photo has expired.", code="media_expired")
    ttl = int(getattr(settings, "PARCEL_MEDIA_URL_TTL_SECONDS", 300) or 300)
    url = store_for_bucket(row.photo_bucket, default="dispute").presigned_get(
        row.photo_key, expires_in=ttl
    )
    return url, ttl


def staff_photo_url(*, difference_id: int, actor) -> str:
    """The photo for staff handling the case; every opening is audited."""

    from apps.admin_panel.permissions import refuse_own_subject
    from apps.admin_panel.services import record_admin_action

    row = PickupDifference.objects.select_related("deal").get(pk=difference_id)
    refuse_own_subject(actor.pk, row.deal.sender_id, row.deal.traveler_id)
    url, _ = photo_url(row, staff_review=True)
    record_admin_action(
        actor=actor,
        action="handover.difference_photo_viewed",
        target=row,
        reason="Review the parcel taken at pickup",
        reference=tracking.for_deal(row.deal),
    )
    return url
