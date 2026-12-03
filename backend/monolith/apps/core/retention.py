"""Delete stored ID and ticket images and dispute media once they are no longer needed.

Owner decision of 2026-12-03: the ID photos, selfies, ticket photos and
dispute photos and videos are deleted 90 days after the decision on them; the
decision rows stay. Keeping the files forever is the privacy exposure the rule
removes, and keeping the rows is what support, finance and the law still rely
on. A member who deletes their account loses their ID photos, selfie and
ticket photos at the next run, within an hour.

**Held while a case is open.** Nothing of a sender or traveler who is party to
a deal with a dispute in `Dispute.ACTIVE_STATUSES` is purged: the file is
evidence in a live case, and deleting it would destroy what the other side
relies on. Dispute media itself follows its own dispute.

**The keys stay.** After the objects are deleted, `media_deleted_at` is
stamped on the row and the storage keys remain: they are the record of what
existed, and the stamp is what keeps a later run from trying again. A row
whose delete fails keeps its stamp empty and is retried by the next run.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.db.models import Q
from django.utils import timezone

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
            _due_dispute_evidence(cutoff),
            lambda evidence: store_for_bucket(
                evidence.storage_bucket, default="dispute"
            ),
            lambda evidence: (evidence.storage_key,),
        ),
    )
    purged = 0
    budget = limit
    for queryset, store_for_row, keys_for_row in sources:
        attempted = 0
        for row in queryset[:budget]:
            attempted += 1
            if _purge_row(row, store_for_row(row), keys_for_row(row), now):
                purged += 1
        budget -= attempted
        if budget <= 0:
            break
    return purged


def _purge_row(row, store, keys, now) -> bool:
    """Delete one row's objects and stamp it; False when storage refused."""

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
    type(row).objects.filter(pk=row.pk, media_deleted_at__isnull=True).update(
        media_deleted_at=now
    )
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
            # A deleted account's submissions go whatever their status: there
            # is no member left for whom they could still be pending.
            | Q(user__deleted_at__isnull=False)
            | Q(user__is_active=False)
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
            | Q(leg__journey__traveler__is_active=False)
        )
        .exclude(leg__journey__traveler_id__in=held)
        .order_by("pk")
    )


def _due_dispute_evidence(cutoff):
    return (
        DisputeEvidence.objects.filter(media_deleted_at__isnull=True)
        .exclude(storage_key="")
        .filter(
            Q(dispute__resolved_at__lt=cutoff) | Q(dispute__closed_at__lt=cutoff)
        )
        .order_by("pk")
    )
