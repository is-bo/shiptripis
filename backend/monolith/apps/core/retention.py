"""Expire ID and ticket photos 90 days after decision, or on account erasure.

A ticket nobody reviewed expires 90 days after its departure. Parcel photos and
proofs that were uploaded but never posted go after a short grace period. A case
hold always takes precedence. Delivery evidence uses the active policy after the
last linked case closes. Failed deletes remain retryable. Mailed codes and staff
sessions go a day after they expire.
"""

from __future__ import annotations

import logging
from datetime import timedelta

from django.conf import settings
from django.contrib.sessions.models import Session
from django.core.cache import cache
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from apps.accounts.models import EmailChallenge, EmailVerificationCode, PasswordResetCode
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
from apps.handover.models import PickupDifference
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
            PickupDifference.objects.filter(
                created_at__lte=case_cutoff, photo_deleted_at__isnull=True
            ),
        ])
    sources.extend(_due_parcel_files(model, now, held, case_cutoff) for model in _FILE_OWNER)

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


#: Files staged before their parcel exists, and who uploaded them.
_FILE_OWNER = {ParcelMedia: "uploaded_by", ParcelProof: "owner"}


def _staged(model, now):
    """Uploaded but never posted: past the grace period, or its owner is gone."""
    cutoff = now - timedelta(hours=settings.PARCEL_STAGED_MEDIA_TTL_HOURS)
    return Q(parcel__isnull=True) & (
        Q(**{f"{_FILE_OWNER[model]}__deleted_at__isnull": False}) | Q(created_at__lt=cutoff)
    )


def _due_parcel_files(model, now, held, case_cutoff):
    due = _staged(model, now) & ~Q(**{f"{_FILE_OWNER[model]}_id__in": held})
    if case_cutoff is not None:
        due |= Q(
            parcel__status__in=CLOSED_PARCELS,
            parcel__updated_at__lte=case_cutoff,
            created_at__lte=case_cutoff,
        )
    return model.objects.filter(due).order_by("pk")


def _purge_parcel_file(model, pk, cutoff, now):
    """Lock the parent before an attached file; recheck stage under the lock."""
    parent_id = model.objects.filter(pk=pk).values_list("parcel_id", flat=True).first()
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
        row = (
            model.objects.select_for_update(of=("self",))
            .filter(pk=pk, parcel_id=parent_id, created_at__lte=cutoff)
            .first()
        )
    else:
        # A row that posting is claiming right now is left for the next run.
        row = (
            model.objects.select_for_update(of=("self",), skip_locked=True)
            .filter(_staged(model, now), pk=pk)
            .exclude(**{f"{_FILE_OWNER[model]}_id__in": _held_users()})
            .first()
        )
    if not row:
        return None
    store = store_for_bucket(row.bucket, default="proof" if model is ParcelProof else "parcel")
    keys = [row.object_key]
    if model is ParcelMedia:
        keys.append(row.small_object_key)
    if not _delete_files(row, store, keys):
        return False
    row.delete()
    return True


#: Files that belong to a delivery's case, and how a deal reaches them.
_CASE_LINK = {
    DisputeEvidence: "disputes__evidence__pk",
    ShipmentProblem: "problems__pk",
    PickupDifference: "pickup_differences__pk",
}


@transaction.atomic
def _purge_candidate(queryset, pk, cutoff, now):
    """Return None for a protected or missing row, otherwise the deletion result."""
    model = queryset.model
    if model in _FILE_OWNER:
        return _purge_parcel_file(model, pk, cutoff, now)
    link = _CASE_LINK.get(model)
    if link:
        deal = Deal.objects.select_for_update(no_key=True, of=("self",)).filter(**{link: pk}).first()
        if not deal or not deal_due(deal, cutoff=cutoff, now=now):
            return None
    row = queryset.select_for_update(of=("self",)).filter(pk=pk).first()
    if not row:
        return None
    if model is KycSubmission:
        keys = (row.front_image_key, row.back_image_key, row.selfie_image_key)
        return _purge_row(row, storage_for("kyc"), keys, now)
    if model is JourneyLegProof:
        store = store_for_bucket(row.bucket, default="proof")
        if row.status != JourneyLegProof.Status.PENDING:
            return _purge_row(row, store, [row.object_key], now)
        # No decision to keep, and a row without its ticket would wait for staff forever.
        if not _delete_files(row, store, [row.object_key]):
            return False
        row.delete()
        return True
    if model is DisputeEvidence:
        store = store_for_bucket(row.storage_bucket, default="dispute")
        return _purge_row(row, store, [row.storage_key], now)
    store = store_for_bucket(row.photo_bucket, default="dispute")
    return _purge_row(row, store, [row.photo_key], now)


def _purge_row(row, store, keys, now) -> bool:
    """Delete one row's objects and stamp it; False when storage refused."""

    if not _delete_files(row, store, keys):
        return False
    if isinstance(row, (ShipmentProblem, PickupDifference)):
        type(row).objects.filter(pk=row.pk).update(photo_deleted_at=now)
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
    problems = Deal.objects.filter(
        problems__status__in=(
            ShipmentProblem.Status.ESCALATED,
            ShipmentProblem.Status.ACKNOWLEDGED,
        )
    ).order_by()
    orders = RetentionHold.objects.filter(released_at__isnull=True)
    return orders.values("user_id").union(
        disputes.values("sender_id"),
        disputes.values("traveler_id"),
        problems.values("sender_id"),
        problems.values("traveler_id"),
        all=True,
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
            | Q(status=JourneyLegProof.Status.PENDING, leg__depart_at__lt=cutoff)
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


def purge_expired_access(*, now=None) -> None:
    """Delete mailed codes and staff sessions a day after they expire.

    The latest code of an account decides which one is valid, so the day keeps
    an older code from becoming the latest while it could still be alive.
    Also scrubs finished account-deleted completion email addresses and clears
    expired banned-email hashes in bounded updates.
    """
    from apps.accounts.deletion import BANNED_EMAIL_BLOCK_DURATION, DELETED_EMAIL_DOMAIN
    from apps.accounts.models import AccountDeletionRequest
    from apps.notifications.models import OutboundMessage

    now = now or timezone.now()
    cutoff = now - timedelta(days=1)
    for model in (PasswordResetCode, EmailVerificationCode, EmailChallenge):
        model.objects.filter(expires_at__lt=cutoff).delete()
    Session.objects.filter(expire_date__lt=cutoff).delete()

    scrub_ids = list(
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.SECURITY_EVENT,
            context__event="account_deleted",
        )
        .filter(
            Q(status__in=(OutboundMessage.Status.DISPATCHED, OutboundMessage.Status.CANCELLED))
            | Q(status=OutboundMessage.Status.FAILED, updated_at__lt=now - timedelta(days=7))
        )
        .exclude(to_email__endswith=f"@{DELETED_EMAIL_DOMAIN}")
        .order_by("pk")
        .values_list("pk", flat=True)[:500]
    )
    if scrub_ids:
        OutboundMessage.objects.filter(pk__in=scrub_ids).update(
            to_email=f"deleted@{DELETED_EMAIL_DOMAIN}"
        )

    expired_ban_ids = list(
        AccountDeletionRequest.objects.filter(
            completed_at__lt=now - BANNED_EMAIL_BLOCK_DURATION
        )
        .exclude(banned_email_hash="")
        .order_by("pk")
        .values_list("pk", flat=True)[:500]
    )
    if expired_ban_ids:
        AccountDeletionRequest.objects.filter(pk__in=expired_ban_ids).update(
            banned_email_hash=""
        )
