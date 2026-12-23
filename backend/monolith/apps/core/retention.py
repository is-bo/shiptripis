"""Expire ID and ticket photos 90 days after decision, or on account erasure.

A case hold always takes precedence. Delivery evidence uses the active
policy after the last linked case closes. Failed deletes remain retryable.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.conf import settings
from django.core.cache import cache
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.case_retention import (
    CLOSED_PARCELS,
    candidate_ids,
    deal_due,
    request_due,
)
from apps.core.models import RetentionHold
from apps.core.retention_policy import InvalidRetentionPolicy, retention_days
from apps.parcels.models import ParcelMedia, ParcelProof, ParcelRequest
from apps.core.storage import storage_for, store_for_bucket
from apps.deals.models import Deal
from apps.disputes.models import Dispute, DisputeEvidence
from apps.kyc.models import KycSubmission
from apps.problems.models import ShipmentProblem
from apps.trips.models import JourneyLegProof

logger = logging.getLogger(__name__)

#: How long a stored file lives after the decision it belongs to.
MEDIA_RETENTION_DAYS = 90


MEDIA_BACKLOG_KEY = "retention:media:backlog"
_NEXT_KIND = "retention:media:next_kind"


def purge_expired_media(*, now=None, limit: int = 100) -> int:
    """Round-robin across file kinds. Only actual delete attempts spend the budget."""
    if limit <= 0:
        return 0
    now = now or timezone.now()
    try:
        purged, incomplete = _purge_batch(now, limit)
    except Exception:
        cache.set(MEDIA_BACKLOG_KEY, True, timeout=None)
        logger.exception("retention.media_purge_interrupted")
        raise
    if incomplete:
        logger.error("retention.media_backlog purged=%s limit=%s", purged, limit)
        cache.set(MEDIA_BACKLOG_KEY, True, timeout=None)
    else:
        cache.delete(MEDIA_BACKLOG_KEY)
    return purged


def _purge_batch(now, limit):
    cutoff = now - timedelta(days=MEDIA_RETENTION_DAYS)
    held = _held_users()
    sources = [_due_kyc(cutoff, held), _due_ticket_proofs(cutoff, held)]
    try:
        case_cutoff = now - timedelta(days=retention_days()["delivery_media"])
    except (InvalidRetentionPolicy, NoActiveBusinessSettings):
        # Decided ID and ticket photos have a fixed period, independent of policy.
        logger.error("retention.delivery_settings_unavailable")
        case_cutoff = None
    else:
        sources.extend([
            _due_dispute_evidence(case_cutoff),
            ShipmentProblem.objects.filter(
                status=ShipmentProblem.Status.CLOSED,
                closed_at__lte=case_cutoff,
                photo_deleted_at__isnull=True,
            ).exclude(photo_key=""),
            ParcelMedia.objects.filter(
                parcel__status__in=CLOSED_PARCELS,
                parcel__updated_at__lte=case_cutoff,
                created_at__lte=case_cutoff,
            ),
        ])
    sources.append(_due_parcel_proofs(now, held, case_cutoff))

    # Scan at most one bounded page per kind, plus a lookahead for the warning.
    # Advance only past examined rows, including skips. Tiny batches rotate too.
    scan_limit = max(limit, 100)
    pages = [
        candidate_ids(qs.model._meta.label_lower, qs, scan_limit + 1, advance=False)
        for qs in sources
    ]
    first = cache.get(_NEXT_KIND, 0)
    progress = {}
    attempted = purged = inspected = 0
    for offset in range(scan_limit):
        for step in range(len(sources)):
            index = (first + step) % len(sources)
            if offset >= len(pages[index]):
                continue
            queryset, pk = sources[index], pages[index][offset]
            inspected += 1
            progress[f"retention:cursor:{queryset.model._meta.label_lower}"] = pk
            result = _purge_candidate(queryset, pk, case_cutoff, now)
            if result is None:
                continue
            attempted += 1
            purged += int(result)
            progress[_NEXT_KIND] = (index + 1) % len(sources)
            if attempted == limit:
                break
        if attempted == limit or all(len(page) <= offset + 1 for page in pages):
            break
    if progress:
        cache.set_many(progress, timeout=None)
    incomplete = case_cutoff is None or attempted != purged or inspected < sum(map(len, pages))
    return purged, incomplete


def _staged_proof_cutoff(now):
    hours = int(getattr(settings, "PARCEL_STAGED_MEDIA_TTL_HOURS", 48) or 48)
    return now - timedelta(hours=hours)


def _due_parcel_proofs(now, held, case_cutoff):
    staged_cutoff = _staged_proof_cutoff(now)
    staged = Q(parcel__isnull=True) & (
        Q(owner__deleted_at__isnull=False) | Q(created_at__lt=staged_cutoff)
    )
    if case_cutoff is None:
        return (
            ParcelProof.objects.filter(staged)
            .exclude(owner_id__in=held)
            .order_by("pk")
        )
    attached = Q(
        parcel__isnull=False,
        parcel__status__in=CLOSED_PARCELS,
        parcel__updated_at__lte=case_cutoff,
        created_at__lte=case_cutoff,
    )
    return (
        ParcelProof.objects.filter(staged | attached)
        .exclude(Q(parcel__isnull=True) & Q(owner_id__in=held))
        .order_by("pk")
    )


def _purge_parcel_proof(pk, cutoff, now):
    """Lock the parent before an attached proof; recheck stage under the lock."""
    parent_id = (
        ParcelProof.objects.filter(pk=pk, parcel__isnull=False)
        .values_list("parcel_id", flat=True)
        .first()
    )
    if parent_id is not None:
        if cutoff is None:
            return None
        request = (
            ParcelRequest.objects.select_for_update(no_key=True, of=("self",))
            .filter(pk=parent_id)
            .first()
        )
        if not request or not request_due(request, cutoff, now=now):
            return None
        row = ParcelProof.objects.select_for_update(of=("self",)).filter(pk=pk).first()
        if not row or row.parcel_id != request.pk:
            return None
    else:
        row = (
            ParcelProof.objects.select_for_update(of=("self",))
            .filter(pk=pk, parcel__isnull=True)
            .filter(
                Q(owner__deleted_at__isnull=False)
                | Q(created_at__lt=_staged_proof_cutoff(now))
            )
            .exclude(owner_id__in=_held_users())
            .first()
        )
        if not row:
            return None
    if not _delete_files(
        row, store_for_bucket(row.bucket, default="proof"), [row.object_key]
    ):
        return False
    row.delete()
    return True


@transaction.atomic
def _purge_candidate(queryset, pk, cutoff, now):
    """Return None for a protected or missing row, otherwise the deletion result."""
    model = queryset.model
    if model is ParcelProof:
        return _purge_parcel_proof(pk, cutoff, now)
    if model in (DisputeEvidence, ShipmentProblem):
        link = Q(disputes__evidence__pk=pk) if model is DisputeEvidence else Q(problems__pk=pk)
        deal = Deal.objects.select_for_update(no_key=True, of=("self",)).filter(link).first()
        if not deal or not deal_due(deal, cutoff=cutoff, now=now):
            return None
    elif model is ParcelMedia:
        request = (
            ParcelRequest.objects.select_for_update(no_key=True, of=("self",))
            .filter(media__pk=pk)
            .first()
        )
        if not request or not request_due(request, cutoff, now=now):
            return None
        queryset = queryset.filter(parcel=request)
    row = queryset.select_for_update(of=("self",)).filter(pk=pk).first()
    if not row:
        return None
    if model is KycSubmission:
        keys = (row.front_image_key, row.back_image_key, row.selfie_image_key)
        return _purge_row(row, storage_for("kyc"), keys, now)
    if model is JourneyLegProof:
        return _purge_row(row, store_for_bucket(row.bucket, default="proof"), [row.object_key], now)
    if model is DisputeEvidence:
        store = store_for_bucket(row.storage_bucket, default="dispute")
        return _purge_row(row, store, [row.storage_key], now)
    if model is ShipmentProblem:
        store = store_for_bucket(row.photo_bucket, default="dispute")
        return _purge_row(row, store, [row.photo_key], now)
    if not _delete_files(row, store_for_bucket(row.bucket, default="parcel"), [row.object_key]):
        return False
    row.delete()
    return True


def _purge_row(row, store, keys, now) -> bool:
    """Delete one row's objects and stamp it; False when storage refused."""

    if not _delete_files(row, store, keys):
        return False
    if isinstance(row, ShipmentProblem):
        ShipmentProblem.objects.filter(pk=row.pk).update(photo_deleted_at=now)
    else:
        type(row).objects.filter(pk=row.pk).update(media_deleted_at=now)
    return True


def _delete_files(row, store, keys):
    for key in keys:
        if not key:
            continue
        try:
            store.delete(key)
        except Exception as exc:  # noqa: BLE001 - the next run retries the row
            if _already_gone(exc):
                continue
            logger.warning(
                "retention.media_purge_failed model=%s row=%s",
                type(row).__name__,
                row.pk,
            )
            return False
    return True


def _already_gone(exc: Exception) -> bool:
    """A delete that failed only because the object is already gone."""

    response = getattr(exc, "response", None) or {}
    return str(response.get("Error", {}).get("Code", "")) in {"NoSuchKey", "404"}


def _held_users():
    """Use subqueries so a run never loads the entire active case list."""
    disputes = Deal.objects.filter(
        disputes__status__in=Dispute.ACTIVE_STATUSES
    ).order_by()
    orders = RetentionHold.objects.filter(released_at__isnull=True)
    return orders.values("user_id").union(
        disputes.values("sender_id"), disputes.values("traveler_id"), all=True
    )


def _due_kyc(cutoff, held):
    return (
        KycSubmission.objects.filter(media_deleted_at__isnull=True)
        .filter(
            Q(
                status__in=(
                    KycSubmission.Status.APPROVED,
                    KycSubmission.Status.REJECTED,
                ),
                reviewed_at__lt=cutoff,
            )
            | Q(status=KycSubmission.Status.EXPIRED, updated_at__lt=cutoff)
            | Q(
                status__in=(
                    KycSubmission.Status.APPROVED,
                    KycSubmission.Status.REJECTED,
                ),
                reviewed_at__isnull=True,
                updated_at__lt=cutoff,
            )
            # A deleted account's submissions go whatever their status: there
            # is no member left for whom they could still be pending. A merely
            # disabled account keeps them: disabling can be undone.
            | Q(user__deleted_at__isnull=False)
        )
        .exclude(user_id__in=held)
        .order_by("pk")
    )


def _due_ticket_proofs(cutoff, held):
    return (
        JourneyLegProof.objects.filter(media_deleted_at__isnull=True)
        .filter(
            Q(
                status__in=(
                    JourneyLegProof.Status.APPROVED,
                    JourneyLegProof.Status.REJECTED,
                ),
                reviewed_at__lt=cutoff,
            )
            | Q(leg__journey__traveler__deleted_at__isnull=False)
        )
        .exclude(leg__journey__traveler_id__in=held)
        .order_by("pk")
    )


def _due_dispute_evidence(cutoff):
    return (
        DisputeEvidence.objects.filter(media_deleted_at__isnull=True)
        .exclude(storage_key="")
        .filter(Q(dispute__resolved_at__lte=cutoff) | Q(dispute__closed_at__lte=cutoff))
        .order_by("pk")
    )


def purge_case_data(*, now=None, limit=100):
    """Independent bounded passes keep one unavailable store from blocking the rest."""
    from apps.core.contact_retention import purge_chat, purge_contacts, purge_support
    from apps.finance.payout_evidence_retention import purge_payment_evidence

    now = now or timezone.now()
    days = retention_days()
    for name, run in (
        (
            "chat",
            lambda: purge_chat(
                now=now, cutoff=now - timedelta(days=days["chat"]), limit=limit
            ),
        ),
        (
            "support",
            lambda: purge_support(
                now=now, cutoff=now - timedelta(days=days["chat"]), limit=limit
            ),
        ),
        (
            "contacts",
            lambda: purge_contacts(
                now=now, cutoff=now - timedelta(days=days["contacts"]), limit=limit
            ),
        ),
        (
            "payment_evidence",
            lambda: purge_payment_evidence(
                now=now, days=days["payment_evidence"], limit=limit
            ),
        ),
    ):
        try:
            run()
        except Exception:
            logger.exception("retention.purge_failed class=%s", name)
