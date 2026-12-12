"""Delete stored ID and ticket images and dispute media once they are no longer needed.

Owner decision of 2026-12-03: the ID photos, selfies, ticket photos and
dispute photos and videos are deleted 90 days after the decision on them; the
decision rows stay. Keeping the files forever is the privacy exposure the rule
removes, and keeping the rows is what support, finance and the law still rely
on. A member who deletes their account loses their ID photos, selfie and
ticket photos at the next run, within an hour.

Delivery evidence uses the active policy after the last linked case closes.
Storage failures leave records unstamped, ready for retry.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.core.case_retention import candidate_ids, deal_due, request_due
from apps.core.models import RetentionHold
from apps.core.retention_policy import retention_days
from apps.parcels.models import ParcelMedia, ParcelRequest
from apps.core.storage import storage_for, store_for_bucket
from apps.deals.models import Deal
from apps.disputes.models import Dispute, DisputeEvidence
from apps.kyc.models import KycSubmission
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
    held = _parties_with_active_disputes()
    held.update(
        RetentionHold.objects.filter(released_at__isnull=True).values_list(
            "user_id", flat=True
        )
    )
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
    )
    purged = 0
    budget = limit
    for queryset, store_for_row, keys_for_row in sources:
        ids = candidate_ids(queryset.model._meta.label_lower, queryset, budget)
        for pk in ids:
            with transaction.atomic():
                if queryset.model is DisputeEvidence:
                    deal = (
                        Deal.objects.select_for_update(no_key=True, of=("self",))
                        .filter(disputes__evidence__pk=pk)
                        .first()
                    )
                    if not deal or not deal_due(deal, cutoff=case_cutoff):
                        continue
                row = queryset.select_for_update(of=("self",)).filter(pk=pk).first()
                if row and _purge_row(row, store_for_row(row), keys_for_row(row), now):
                    purged += 1
        budget -= len(ids)
        if budget <= 0:
            break
    if budget:
        purged += _purge_attached_media(case_cutoff, budget)
    return purged


def _purge_row(row, store, keys, now) -> bool:
    """Delete one row's objects and stamp it; False when storage refused."""

    if not _delete_files(row, store, keys):
        return False
    type(row).objects.filter(pk=row.pk, media_deleted_at__isnull=True).update(
        media_deleted_at=now
    )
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


def _parties_with_active_disputes() -> set[int]:
    """Everyone whose media is held: a party to a deal with an open dispute."""

    parties: set[int] = set()
    for sender_id, traveler_id in Deal.objects.filter(
        disputes__status__in=Dispute.ACTIVE_STATUSES
    ).values_list("sender_id", "traveler_id"):
        parties.update((sender_id, traveler_id))
    return parties


def _due_kyc(cutoff, held: set[int]):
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


def _due_ticket_proofs(cutoff, held: set[int]):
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
        .filter(Q(dispute__resolved_at__lt=cutoff) | Q(dispute__closed_at__lt=cutoff))
        .order_by("pk")
    )


def _purge_attached_media(cutoff, limit):
    candidates = ParcelMedia.objects.filter(
        parcel__status__in=(
            ParcelRequest.Status.COMPLETED,
            ParcelRequest.Status.EXPIRED,
            ParcelRequest.Status.CANCELLED,
        ),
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
            if not request or not request_due(request, cutoff):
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
                cutoff=now - timedelta(days=days["contacts"]), limit=limit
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
