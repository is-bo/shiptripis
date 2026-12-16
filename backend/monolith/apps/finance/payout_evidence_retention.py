"""Retention of encrypted payout documents. Financial records remain immutable."""

import logging
from datetime import timedelta

from django.core.exceptions import ValidationError
from django.db import transaction
from django.utils import timezone

from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.case_retention import candidate_ids, deal_due, on_hold
from apps.core.models import RetiredObject
from apps.core.retention_policy import InvalidRetentionPolicy, retention_days
from apps.core.storage import storage_for
from apps.deals.models import Deal

from .models import (
    DzdPayoutProfileRevision,
    ManualPayoutReceipt,
    Payout,
    PayoutEvidence,
    PayoutEvent,
)

logger = logging.getLogger(__name__)


class EvidenceExpired(ValidationError):
    """The accounting reference remains valid but the image cannot be used."""


def require_available_evidence(evidence):
    """Caller locks the evidence before reading it or attaching it to a case."""
    try:
        days = retention_days()["payment_evidence"]
    except (NoActiveBusinessSettings, InvalidRetentionPolicy):
        raise ValidationError("The evidence retention period is unavailable.") from None
    now = timezone.now()
    if _retired(evidence) or _due(
        evidence, now=now, cutoff=now - timedelta(days=days)
    ):
        raise EvidenceExpired("The retention period for this image has ended.")


def _retired(evidence):
    return RetiredObject.objects.filter(scope="payout", object_id=evidence.pk).exists()


def _due(evidence, *, now, cutoff, locked_ids=None):
    if evidence.created_at > cutoff:
        return False
    if on_hold(evidence.owner_id) or _profile_needed(evidence, cutoff):
        return False
    if ManualPayoutReceipt.objects.filter(
        evidence=evidence, recorded_at__gt=cutoff
    ).exists():
        return False
    if PayoutEvent.objects.filter(evidence=evidence, recorded_at__gt=cutoff).exists():
        return False
    for deal in _linked_deals(evidence.pk):
        if locked_ids is not None and deal.pk not in locked_ids:
            return False  # A case attached while the worker was acquiring locks.
        if not deal_due(deal, cutoff=cutoff, now=now):
            return False
    return True


def _profile_needed(evidence, cutoff):
    """A preference toggle does not retire an approved or pending destination."""
    profiles = DzdPayoutProfileRevision.objects.filter(
        evidence=evidence
    ).select_related("method__traveler", "method__current_version")
    for profile in profiles:
        latest = profile.reviews.order_by("-pk").first()
        if profile.submitted_at > cutoff or (latest and latest.created_at > cutoff):
            return True
        method = profile.method
        # Initial setup can be waiting on this method before any revision
        # is attached to the payout. A correction request still needs its proof.
        if (
            method.current_version_id
            and method.current_version.dzd_profile_revision_id == profile.pk
            and Payout.objects.filter(
                traveler_id=method.traveler_id, method=Payout.Method.MANUAL,
                payout_currency=profile.currency, active_instruction_version__method=method,
            ).exclude(status__in=(Payout.Status.PAID, Payout.Status.CANCELLED)).exists()
        ):
            return True
        deleted_at = method.traveler.deleted_at
        if deleted_at:
            if deleted_at > cutoff:
                return True
            continue
        if (
            method.current_version_id
            and method.current_version.dzd_profile_revision_id == profile.pk
        ):
            if not latest or latest.status == "approved":
                return True
        else:
            successor = (
                method.dzd_revisions.filter(sequence__gt=profile.sequence)
                .order_by("sequence")
                .first()
            )
            if not successor or successor.submitted_at > cutoff:
                return True
    return False


def _linked_deals(evidence_id):
    """A cheque can support multiple payouts, including superseded instructions."""
    # Keep these joins separate. An OR across attempts, events and amendments
    # would multiply every payout's history for each file in the batch.
    links = (
        "events",
        "attempts__manual_receipts",
        "dzd_profile_revision",
        "method_version__dzd_profile_revision",
        "active_instruction_version__dzd_profile_revision",
        "attempts__instruction_version__dzd_profile_revision",
        "instruction_amendments__old_version__dzd_profile_revision",
        "instruction_amendments__new_version__dzd_profile_revision",
        "instruction_confirmations__new_version__dzd_profile_revision",
    )
    sources = [
        Payout.objects.filter(**{f"{link}__evidence_id": evidence_id})
        .order_by()
        .values("deal_id")
        for link in links
    ]
    ids = sources[0].union(*sources[1:], all=True)
    return Deal.objects.filter(pk__in=ids).order_by("pk")


@transaction.atomic
def _purge_one(pk, *, now, cutoff):
    # Confirm locks the deal before the evidence. Follow that order, then
    # recheck every link under the lock shared with attach, review and read.
    locked_ids = set(
        _linked_deals(pk).select_for_update(no_key=True).values_list("pk", flat=True)
    )
    evidence = PayoutEvidence.objects.select_for_update(no_key=True).get(pk=pk)
    if _retired(evidence) or not _due(evidence, now=now, cutoff=cutoff, locked_ids=locked_ids):
        return False
    try:
        storage_for("payout").delete(evidence.object_key)
    except Exception as exc:  # Failed deletes stay retryable.
        from apps.core.retention import _already_gone

        if not _already_gone(exc):
            logger.warning("retention.payout_evidence_purge_failed row=%s", pk)
            return True
    RetiredObject.objects.create(scope="payout", object_id=pk, deleted_at=now)
    return True


def purge_payment_evidence(*, now, days, limit):
    """Try at most limit private deletes. Never rewrite a financial record."""
    if limit <= 0:
        return 0
    cutoff = now - timedelta(days=days)
    retired = RetiredObject.objects.filter(scope="payout").values("object_id")
    candidates = (
        PayoutEvidence.objects.filter(
            logical_store="payout", upload_state="complete", created_at__lte=cutoff
        )
        .exclude(object_key="")
        .exclude(pk__in=retired)
    )
    return sum(
        _purge_one(pk, now=now, cutoff=cutoff)
        for pk in candidate_ids("payout", candidates, limit)
    )
