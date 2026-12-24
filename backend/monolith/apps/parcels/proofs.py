"""Stage a private product proof before the parcel request exists."""

from __future__ import annotations

from datetime import timedelta

from django.conf import settings
from django.utils import timezone
from django.views.decorators.debug import sensitive_variables
from rest_framework import serializers, status
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.accounts.permissions import AccountNotLeavingToWrite, EmailVerifiedToWrite
from apps.core.pdf import validate_pdf
from apps.core.storage import (
    ImageRejected,
    evidence_without_metadata,
    make_key,
    storage_for,
)

from .models import ParcelProof

MAX_UPLOAD_BYTES = 10 * 1024 * 1024
MAX_IMAGE_PIXELS = 20_000_000
_IMAGE_FORMATS = {"image/jpeg": "JPEG", "image/png": "PNG"}


def _refuse(code: str, detail: str, http_status: int = status.HTTP_400_BAD_REQUEST):
    return Response({"code": code, "detail": detail}, status=http_status)


def attach_product_proofs(
    parcel, products: list[dict], *, proof_prompts: list[dict | None]
) -> None:
    """Attach each line's staged proof once, locking rows in pk order."""

    line_errors = [{} for _ in products]
    requested: list[tuple[int, int]] = []
    seen: set[int] = set()
    for index, (line, prompt) in enumerate(zip(products, proof_prompts, strict=True)):
        proof_id = line.get("proof_id")
        if prompt is None:
            if proof_id is not None:
                line_errors[index]["proof_id"] = [
                    serializers.ErrorDetail(
                        "This product line does not require a proof.",
                        code="proof_not_required",
                    )
                ]
            continue
        if proof_id is None:
            line_errors[index]["proof_id"] = [
                serializers.ErrorDetail("This field is required.", code="required")
            ]
        elif proof_id in seen:
            line_errors[index]["proof_id"] = [
                serializers.ErrorDetail(
                    "Each proof may only be attached once.", code="duplicate_proof"
                )
            ]
        else:
            seen.add(proof_id)
            requested.append((index, proof_id))
    if any(line_errors):
        raise serializers.ValidationError({"products": line_errors})
    if not requested:
        return

    locked = {
        proof.pk: proof
        for proof in ParcelProof.objects.select_for_update()
        .filter(pk__in=[proof_id for _, proof_id in requested])
        .order_by("pk")
    }
    ttl_hours = int(getattr(settings, "PARCEL_STAGED_MEDIA_TTL_HOURS", 48) or 48)
    cutoff = timezone.now() - timedelta(hours=ttl_hours)
    attached: list[ParcelProof] = []
    for index, proof_id in requested:
        proof = locked.get(proof_id)
        error = None
        if proof is None or proof.owner_id != parcel.sender_id:
            error = serializers.ErrorDetail(
                "This proof is not available. Upload it again.",
                code="proof_unavailable",
            )
        elif proof.parcel_id is not None:
            error = serializers.ErrorDetail(
                "This proof is already attached to a request.",
                code="proof_already_attached",
            )
        elif proof.created_at < cutoff:
            error = serializers.ErrorDetail(
                "This proof has expired. Upload it again.",
                code="proof_expired",
            )
        if error is not None:
            line_errors[index]["proof_id"] = [error]
            continue
        proof.parcel_id = parcel.pk
        proof.line_index = index
        proof.prompt = dict(proof_prompts[index])
        attached.append(proof)
    if any(line_errors):
        raise serializers.ValidationError({"products": line_errors})
    ParcelProof.objects.bulk_update(attached, ["parcel", "line_index", "prompt"])


class ParcelProofStageView(APIView):
    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite, EmailVerifiedToWrite)
    parser_classes = (MultiPartParser,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "media_upload"

    @sensitive_variables()
    def post(self, request: Request) -> Response:
        uploads = request.FILES.getlist("file")
        if len(uploads) > 1 or len(request.FILES) > 1:
            return _refuse("proof_multiple_files", "Send exactly one file.")
        upload = uploads[0] if uploads else None
        if upload is None:
            return _refuse("proof_file_missing", "Send the file under the 'file' field.")
        if upload.size is not None and upload.size > MAX_UPLOAD_BYTES:
            return _refuse("proof_file_too_large", "File exceeds 10 MiB.")
        body = upload.read(MAX_UPLOAD_BYTES + 1)
        if len(body) > MAX_UPLOAD_BYTES:
            return _refuse("proof_file_too_large", "File exceeds 10 MiB.")
        if not body:
            return _refuse("proof_invalid", "File is empty.")

        declared = str(upload.content_type or "").split(";", 1)[0].strip().lower()
        if declared in _IMAGE_FORMATS:
            expected = _IMAGE_FORMATS[declared]
            try:
                clean_body, fmt = evidence_without_metadata(
                    body, max_pixels=MAX_IMAGE_PIXELS
                )
            except ImageRejected:
                return _refuse(
                    "proof_invalid",
                    "File is not a valid image of the declared type.",
                )
            if fmt != expected:
                return _refuse(
                    "proof_invalid",
                    "File is not a valid image of the declared type.",
                )
            if len(clean_body) > MAX_UPLOAD_BYTES:
                return _refuse("proof_file_too_large", "File exceeds 10 MiB.")
            ext = "jpg" if expected == "JPEG" else "png"
            mime_type = declared
        elif declared == "application/pdf":
            try:
                validate_pdf(body, strict=True)
            except Exception:
                return _refuse("proof_invalid", "File is not a safe, valid PDF.")
            clean_body = body
            ext = "pdf"
            mime_type = declared
        else:
            return _refuse(
                "proof_type_unsupported",
                "Only JPEG, PNG and PDF files are allowed.",
            )

        try:
            store = storage_for("proof")
            bucket = store.require_bucket()
            object_key = make_key("parcel-proofs", ext)
            store.put(object_key, clean_body, mime_type)
        except Exception:
            return _refuse(
                "proof_storage_unavailable",
                "Proof storage is temporarily unavailable.",
                status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        try:
            proof = ParcelProof.objects.create(
                owner=request.user,
                prompt={},
                bucket=bucket,
                object_key=object_key,
                mime_type=mime_type,
            )
        except Exception:
            try:
                store.delete(object_key)
            except Exception:
                pass
            return _refuse(
                "proof_storage_unavailable",
                "Proof upload is temporarily unavailable.",
                status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return Response({"id": proof.pk}, status=status.HTTP_201_CREATED)
