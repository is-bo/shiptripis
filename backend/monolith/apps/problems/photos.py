"""One private still per incident, accessible only through a staff review."""

from __future__ import annotations

import hashlib
import logging

from botocore.exceptions import BotoCoreError, ClientError
from django.conf import settings
from django.db import transaction
from django.db.models import Q
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.admin_panel.permissions import refuse_own_subject
from apps.admin_panel.services import record_admin_action
from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.phase4_policy import InvalidPhase4Policy, phase4_policy
from apps.core.storage import (
    ImageRejected,
    StorageNotConfigured,
    ext_for_content_type,
    image_bytes_match_extension,
    jpeg_without_metadata,
    make_key,
    storage_for,
    store_for_bucket,
)

from . import services
from .models import ShipmentProblem

logger = logging.getLogger(__name__)
MAX_UPLOAD_BYTES = 10 * 1024 * 1024
STORAGE_ERRORS = (StorageNotConfigured, BotoCoreError, ClientError)


def storage_unavailable():
    return services.ProblemError(
        "problem_photo_unavailable", "Photo storage is temporarily unavailable.", http_status=503
    )


def clean_photo(files):
    """The one uploaded photo as a JPEG without metadata, or the refusal."""

    policy = phase4_policy().disputes
    limit = min(MAX_UPLOAD_BYTES, policy.max_evidence_bytes)
    invalid = services.ProblemError(
        "problem_photo_invalid", "Attach one JPEG or PNG photo.", http_status=400
    )
    too_large = services.ProblemError(
        "problem_photo_too_large", "This photo exceeds the size limit.", http_status=413, max_bytes=limit
    )
    if len(files) != 1 or len(files.getlist("photo")) != 1:
        raise invalid
    upload = files["photo"]
    content_type = (upload.content_type or "").lower()
    if content_type not in ("image/jpeg", "image/png") or content_type not in policy.allowed_evidence_content_types:
        raise invalid
    if upload.size > limit:
        raise too_large
    body = upload.read(limit + 1)
    if len(body) > limit:
        raise too_large
    if not image_bytes_match_extension(body, ext_for_content_type(content_type)):
        raise invalid
    try:
        clean = jpeg_without_metadata(body)
    except ImageRejected:
        raise invalid from None
    if len(clean) > limit:
        raise too_large
    return clean


def _upload_target(reports):
    problem = get_object_or_404(reports)
    if problem.status not in ShipmentProblem.LIVE_STATUSES:
        raise services.ProblemError(services.ALREADY_CLOSED, "This report is already closed.")
    if problem.kind not in ShipmentProblem.PHOTO_KINDS or problem.photo_deleted_at:
        raise services.ProblemError("problem_photo_not_allowed", "This report does not accept photos.")
    return problem


def _replay(problem, digest):
    if problem.photo_sha256 != digest:
        raise services.ProblemError("problem_photo_already_attached", "This report already has a photo.")
    return problem, False


def _attach(request, deal_id, problem_id):
    actor_id = request.user.pk
    reports = ShipmentProblem.objects.filter(
        Q(deal__sender_id=actor_id) | Q(deal__traveler_id=actor_id),
        pk=problem_id, deal_id=deal_id, reported_by_id=actor_id,
    )
    problem = _upload_target(reports)
    body = clean_photo(request.FILES)
    digest = hashlib.sha256(body).hexdigest()
    if problem.has_photo:
        return _replay(problem, digest)

    store = storage_for("dispute")
    bucket = store.require_bucket()
    key = make_key(f"problems/{problem.pk}", "jpg")
    attached = False
    try:
        store.put(key, body, "image/jpeg")
        # As in staff closure, lock only the report. Check again after the upload.
        with transaction.atomic():
            problem = _upload_target(reports.select_for_update(of=("self",)))
            if problem.has_photo:
                return _replay(problem, digest)
            problem.photo_bucket = bucket
            problem.photo_key = key
            problem.photo_sha256 = digest
            problem.photo_attached_at = timezone.now()
            problem.save(update_fields=[
                "photo_bucket", "photo_key", "photo_sha256", "photo_attached_at", "updated_at"
            ])
        attached = True
        return problem, True
    finally:
        if not attached:
            # A random key per attempt means a losing retry can delete only its own object.
            try:
                store.delete(key)
            except STORAGE_ERRORS:
                logger.error("Incident photo cleanup failed for problem %s", problem_id)


class ProblemPhotoView(APIView):
    permission_classes = (IsAuthenticated,)
    parser_classes = (MultiPartParser,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "dispute_evidence"

    def post(self, request, pk, problem_id):
        try:
            problem, created = _attach(request, pk, problem_id)
        except services.ProblemError as exc:
            return Response(exc.as_payload(), status=exc.http_status)
        except (*STORAGE_ERRORS, NoActiveBusinessSettings, InvalidPhase4Policy):
            return Response(storage_unavailable().as_payload(), status=503)
        return Response(
            {"problem": services.problem_row(problem, viewer_id=request.user.pk)},
            status=201 if created else 200,
        )


def photo_url(*, problem_id: int, actor) -> str:
    services._require_manager(actor, "view_evidence")
    problem = ShipmentProblem.objects.select_related("deal").filter(pk=problem_id).first()
    if problem is None:
        raise services.ProblemError(services.NOT_FOUND, "No such problem report.", http_status=404)
    refuse_own_subject(actor.pk, problem.deal.sender_id, problem.deal.traveler_id)
    from apps.core.case_retention import delivery_media_expired

    if problem.photo_deleted_at or delivery_media_expired(deal=problem.deal, staff_review=True):
        raise services.ProblemError("problem_photo_deleted", "This photo has been deleted.", http_status=410)
    if not problem.has_photo or not problem.photo_bucket or not problem.photo_key.startswith(f"problems/{problem.pk}/"):
        raise services.ProblemError("problem_photo_missing", "This report has no photo.", http_status=404)
    ttl = min(300, max(1, int(getattr(settings, "DISPUTE_EVIDENCE_URL_TTL_SECONDS", 300) or 300)))
    try:
        url = store_for_bucket(problem.photo_bucket, default="dispute").presigned_get(
            problem.photo_key, expires_in=ttl
        )
    except STORAGE_ERRORS:
        raise storage_unavailable() from None
    record_admin_action(
        actor=actor, action="problem.photo_viewed", target=problem,
        reason="Review incident evidence", metadata={"kind": problem.kind},
    )
    return url
