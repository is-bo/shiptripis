"""Stage a private product proof before the parcel request exists."""

from __future__ import annotations

import re
from io import BytesIO

from pypdf import PdfReader
from pypdf.generic import IndirectObject, NameObject
from rest_framework import status
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.accounts.permissions import EmailVerifiedToWrite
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
_PDF_HEADER = re.compile(rb"%PDF-(?:1\.[0-7]|2\.0)(?:\r\n|\r|\n)")

# Any of these names as a dictionary key or name value marks embedded content,
# encryption, forms, scripts or active actions. Stored PDFs are served only as
# attachments later; this keeps them passive before they ever reach storage.
_FORBIDDEN_PDF_NAMES = frozenset(
    {
        "/3D",
        "/3DView",
        "/A",
        "/AA",
        "/AF",
        "/AcroForm",
        "/Action",
        "/Collection",
        "/EmbeddedFile",
        "/EmbeddedFiles",
        "/Encrypt",
        "/FileAttachment",
        "/Filespec",
        "/GoTo3DView",
        "/GoToE",
        "/GoToR",
        "/ImportData",
        "/JS",
        "/JavaScript",
        "/Launch",
        "/Movie",
        "/OpenAction",
        "/Rendition",
        "/RichMedia",
        "/Screen",
        "/Sound",
        "/SubmitForm",
        "/URI",
        "/Widget",
        "/XFA",
    }
)
_MAX_PDF_OBJECTS = 250_000


def _refuse(code: str, detail: str, http_status: int = status.HTTP_400_BAD_REQUEST):
    return Response({"code": code, "detail": detail}, status=http_status)


def _assert_passive_pdf_objects(root) -> None:
    stack = [root]
    seen: set[int] = set()
    visited = 0
    while stack:
        visited += 1
        if visited > _MAX_PDF_OBJECTS:
            raise ValueError("PDF has too many objects.")
        obj = stack.pop()
        if isinstance(obj, IndirectObject):
            obj = obj.get_object()
        if isinstance(obj, NameObject):
            if obj in _FORBIDDEN_PDF_NAMES:
                raise ValueError("PDF uses an active or embedded feature.")
            continue
        if isinstance(obj, dict):
            if id(obj) in seen:
                continue
            seen.add(id(obj))
            for key, value in obj.items():
                if key in _FORBIDDEN_PDF_NAMES:
                    raise ValueError("PDF uses an active or embedded feature.")
                stack.append(value)
        elif isinstance(obj, list):
            if id(obj) in seen:
                continue
            seen.add(id(obj))
            stack.extend(obj)


def _validate_pdf(body: bytes) -> None:
    if _PDF_HEADER.match(body) is None:
        raise ValueError("Invalid PDF header.")
    tail = body.rstrip(b" \t\r\n\f")
    if not tail.endswith(b"%%EOF") or (
        len(tail) > 5 and tail[-6] not in b"\r\n"
    ):
        raise ValueError("Invalid PDF end marker.")

    reader = PdfReader(BytesIO(body), strict=True)
    if reader.is_encrypted or "/Encrypt" in reader.trailer:
        raise ValueError("Encrypted PDFs are not accepted.")
    _assert_passive_pdf_objects(reader.trailer)
    for _page in reader.pages:
        pass


class ParcelProofStageView(APIView):
    permission_classes = (IsAuthenticated, EmailVerifiedToWrite)
    parser_classes = (MultiPartParser,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "media_upload"

    def post(self, request: Request) -> Response:
        upload = request.FILES.get("file")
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
            ext = "jpg" if expected == "JPEG" else "png"
            mime_type = declared
        elif declared == "application/pdf":
            try:
                _validate_pdf(body)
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
