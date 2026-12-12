"""Expire ID and ticket photos 90 days after decision, or on account erasure.

A case hold always takes precedence. Delivery evidence uses the active
policy after the last linked case closes. Failed deletes remain retryable.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.core.case_retention import (
    CLOSED_PARCELS,
    candidate_ids,
    deal_due,
    request_due,
)
from apps.core.models import RetentionHold
from apps.core.retention_policy import retention_days
from apps.parcels.models import ParcelMedia, ParcelRequest
from apps.core.storage import storage_for, store_for_bucket
from apps.deals.models import Deal
from apps.disputes.models import Dispute, DisputeEvidence
from apps.kyc.models import KycSubmission
from apps.problems.models import ShipmentProblem
from apps.trips.models import JourneyLegProof

logger = logging.getLogger(__name__)

#: How long a stored file lives after the decision it belongs to.
MEDIA_RETENTION_DAYS = 90


def purge_expired_media(*, now=None, limit: int = 100) -> int:
    """Delete up to ``limit`` rows' files and stamp each row; return the count.

    Rows are taken oldest-first within each kind and the run stops at ``limit``
    attempts, so one broken store cannot make a run unbounded. Each row is
    independent: a storage failure logs the row's id and moves on.
    """

    if limit <= 0:
        return 0
    now = now or timezone.now()
    cutoff = now - timedelta(days=MEDIA_RETENTION_DAYS)
    held = _held_users()
    case_cutoff = now - timedelta(days=retention_days()["delivery_media"])

    kyc_store = storage_for("kyc")
    sources = (
        (
            _due_kyc(cutoff, held),
            lambda _submission: kyc_store,
            lambda submission: (
                submission.front_image_key,
                submission.back_image_key,
                submission.selfie_image_key,
            ),
        ),
        (
            _due_ticket_proofs(cutoff, held),
            lambda proof: store_for_bucket(proof.bucket, default="proof"),
            lambda proof: (proof.object_key,),
        ),
        (
            _due_dispute_evidence(case_cutoff),
            lambda evidence: store_for_bucket(
                evidence.storage_bucket, default="dispute"
            ),
            lambda evidence: (evidence.storage_key,),
        ),
        (
            ShipmentProblem.objects.filter(
                status=ShipmentProblem.Status.CLOSED,
                closed_at__lte=case_cutoff,
                photo_deleted_at__isnull=True,
            ).exclude(photo_key=""),
            lambda problem: store_for_bucket(problem.photo_bucket, default="dispute"),
            lambda problem: (problem.photo_key,),
        ),
    )
    purged = 0
    budget = limit
    for queryset, store_for_row, keys_for_row in sources:
        ids = candidate_ids(queryset.model._meta.label_lower, queryset, budget)
        for pk in ids:
            with transaction.atomic():
                if queryset.model in (DisputeEvidence, ShipmentProblem):
                    link = (
                        Q(disputes__evidence__pk=pk)
                        if queryset.model is DisputeEvidence
                        else Q(problems__pk=pk)
                    )
                    deal = (
                        Deal.objects.select_for_update(no_key=True, of=("self",))
                        .filter(link)
                        .first()
                    )
                    if not deal or not deal_due(deal, cutoff=case_cutoff, now=now):
                        continue
                row = queryset.select_for_update(of=("self",)).filter(pk=pk).first()
                if row and _purge_row(row, store_for_row(row), keys_for_row(row), now):
                    purged += 1
        budget -= len(ids)
        if budget <= 0:
            break
    if budget:
        purged += _purge_attached_media(case_cutoff, budget, now)
    return purged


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


def _purge_attached_media(cutoff, limit, now):
    candidates = ParcelMedia.objects.filter(
        parcel__status__in=CLOSED_PARCELS,
        parcel__updated_at__lte=cutoff,
        created_at__lte=cutoff,
    )
    removed = 0
    for pk in candidate_ids("parcel", candidates, limit):
        with transaction.atomic():
            request = (
                ParcelRequest.objects.select_for_update(no_key=True, of=("self",))
                .filter(media__pk=pk)
                .first()
            )
            if not request or not request_due(request, cutoff, now=now):
                continue
            media = (
                candidates.select_for_update(of=("self",))
                .filter(pk=pk, parcel=request)
                .first()
            )
            if media and _delete_files(
                media,
                store_for_bucket(media.bucket, default="parcel"),
                [media.object_key],
            ):
                media.delete()
                removed += 1
    return removed


def purge_case_data(*, now=None, limit=100):
    """Independent bounded passes keep one unavailable store from blocking the rest."""
    from apps.core.contact_retention import purge_chat, purge_contacts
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
