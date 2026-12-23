"""Shared memory-only upload handler and durable stored-object cleanup.

Every photo owner registered in `PHOTO_OWNERS` shares one cleanup rule:
"delete object K once no row names it", executed by the existing
`profile_photo_object_delete` `ScheduledJob`:

- an upload records its check job (an hour later) before writing to storage,
  covering a failed write, a lost commit acknowledgement and a crash;
- replacing, removing or purging a row records the release job inside the same
  transaction as the decision, then attempts one immediate delete after commit;
- the job retries until storage confirms, an object already gone counts as
  deleted, an object still named by its owner row is never deleted, and a key
  with an unknown prefix is never deleted.
"""

from __future__ import annotations

import hashlib
import logging
from contextlib import contextmanager
from dataclasses import asdict, dataclass
from datetime import timedelta
from io import BytesIO

from PIL import Image
from botocore.exceptions import BotoCoreError, ClientError
from django.apps import apps
from django.conf import settings
from django.core.files.uploadedfile import InMemoryUploadedFile
from django.core.files.uploadhandler import FileUploadHandler
from django.db import transaction
from django.utils import timezone

from apps.core.storage import (
    ImageRejected,
    StorageNotConfigured,
    jpeg_without_metadata,
    make_key,
    storage_for,
    store_for_bucket,
)

logger = logging.getLogger(__name__)

#: The private media store, Django's own credential (G4).
PHOTO_STORE = "media"
#: The upload limit shared by private photos.
MAX_UPLOAD_BYTES = 10 * 1024 * 1024
#: What a multipart body may add around the photo (boundaries, part headers).
MULTIPART_ALLOWANCE = 64 * 1024
#: An upload's own cleanup job runs this long after it starts: by then the
#: upload has long committed (the object is named, so it stays) or failed.
UPLOAD_CHECK_DELAY = timedelta(hours=1)
#: The cleanup job's retry budget (~10 days with backoff capped at 6 hours).
CLEANUP_MAX_ATTEMPTS = 48
#: Kept unchanged so existing job keys need no migration.
OBJECT_JOB_PREFIX = "profile_photo_object"

PHOTO_TOO_LARGE = "profile_photo_too_large"

#: How long a member's link to a photo in a conversation works.
MESSAGE_PHOTO_URL_TTL_SECONDS = 600

#: key prefix -> (app model label, key field name, bucket field name).
PHOTO_OWNERS: dict[str, tuple[str, str, str]] = {
    "profile-photos": ("accounts.ProfilePhoto", "object_key", "bucket"),
    "chat-photos": ("chat.ChatMessage", "photo_key", "photo_bucket"),
    "support-photos": ("support.SupportMessage", "photo_key", "photo_bucket"),
}


class PhotoRefused(Exception):
    """A refused photo write, with a stable code, an HTTP status and extras."""

    def __init__(self, code: str, detail: str, *, status: int = 400, **extra):
        super().__init__(detail)
        self.code = code
        self.detail = detail
        self.status = status
        self.extra = extra

    @property
    def payload(self) -> dict:
        return {"code": self.code, "detail": self.detail, **self.extra}


def too_large() -> PhotoRefused:
    return PhotoRefused(
        PHOTO_TOO_LARGE, "File exceeds 10 MiB.", status=413, max_bytes=MAX_UPLOAD_BYTES
    )


class PhotoUploadHandler(FileUploadHandler):
    """Memory-only upload handler with a 10 MiB cap, never touching the disk.

    Django's default handlers spill a file part to a temporary file once the
    body passes `FILE_UPLOAD_MAX_MEMORY_SIZE`, which a valid photo near the limit
    does, so the original, metadata and all, would touch the disk. This one
    keeps every byte in memory and refuses as soon as the body or the files in
    it pass the limit, before reading on.
    """

    def __init__(self, request=None):
        super().__init__(request)
        self.received = 0

    def handle_raw_input(self, input_data, META, content_length, boundary, encoding=None):
        if content_length > MAX_UPLOAD_BYTES + MULTIPART_ALLOWANCE:
            raise too_large()

    def new_file(self, *args, **kwargs):
        super().new_file(*args, **kwargs)
        self.file = BytesIO()

    def receive_data_chunk(self, raw_data, start):
        self.received += len(raw_data)
        if self.received > MAX_UPLOAD_BYTES:
            raise too_large()
        self.file.write(raw_data)

    def file_complete(self, file_size):
        self.file.seek(0)
        return InMemoryUploadedFile(
            file=self.file,
            field_name=self.field_name,
            name=self.file_name,
            content_type=self.content_type,
            size=file_size,
            charset=self.charset,
            content_type_extra=self.content_type_extra,
        )


# --- photos sent in a conversation --------------------------------------------


class PhotoInvalid(Exception):
    """Not one readable image within the limit."""


class PhotoStorageUnavailable(Exception):
    """The private store cannot take or return the photo now."""


@dataclass(frozen=True, slots=True)
class ReceivedPhoto:
    """One uploaded image, not decoded yet. ``sha256`` is of the bytes received,
    so the same photo sent again is recognised before any work is done on it."""

    body: bytes
    sha256: str


@dataclass(frozen=True, slots=True)
class StoredPhoto:
    bucket: str
    key: str
    sha256: str
    width: int
    height: int

    def fields(self) -> dict:
        """The message columns that name it."""

        return {f"photo_{name}": value for name, value in asdict(self).items()}


def received(files) -> ReceivedPhoto | None:
    """The request's one file, under ``photo``, or None when there is none."""

    uploads = [upload for name in files for upload in files.getlist(name)]
    if not uploads:
        return None
    if len(uploads) > 1 or not files.getlist("photo"):
        raise PhotoInvalid("Send exactly one image under 'photo'.")
    body = uploads[0].read(MAX_UPLOAD_BYTES + 1)
    if len(body) > MAX_UPLOAD_BYTES:
        raise PhotoInvalid("Photo exceeds 10 MiB.")
    return ReceivedPhoto(body, hashlib.sha256(body).hexdigest())


@contextmanager
def stored(prefix: str, photo: ReceivedPhoto | None):
    """Clean and store ``photo`` for the write inside the block.

    Yields the `StoredPhoto` to name on a row, or None without a photo. Open it
    outside the transaction. On the way out, whatever happened, an object that
    no committed row names is deleted; its job covers a crash.
    """

    if photo is None:
        yield None
        return
    try:
        clean = jpeg_without_metadata(photo.body)
    except ImageRejected as exc:
        raise PhotoInvalid("File content is not a valid image.") from exc
    with Image.open(BytesIO(clean)) as image:
        width, height = image.size
    store = storage_for(PHOTO_STORE)
    key = make_key(prefix, "jpg")
    try:
        bucket = store.require_bucket()
        schedule_object_check(
            bucket, key, purpose="upload", run_at=timezone.now() + UPLOAD_CHECK_DELAY
        )
        store.put(key, clean, "image/jpeg")
    except Exception as exc:
        # The provider's message names buckets and keys: log it, never send it.
        logger.exception("conversation photo upload failed")
        raise PhotoStorageUnavailable("Photo storage is temporarily unavailable.") from exc
    try:
        yield StoredPhoto(bucket, key, photo.sha256, width, height)
    finally:
        delete_now_if_unreferenced(bucket, key)


def member_view(message) -> dict | None:
    """``{url, width, height}`` of a message's photo, signed for this answer."""

    if not message.photo_key:
        return None
    try:
        url = store_for_bucket(message.photo_bucket, default=PHOTO_STORE).presigned_get(
            message.photo_key, expires_in=MESSAGE_PHOTO_URL_TTL_SECONDS
        )
    except Exception:  # noqa: BLE001 - logged; never worth failing the conversation
        logger.exception("conversation photo presign failed", extra={"message_id": message.pk})
        return None
    return {"url": url, "width": message.photo_width, "height": message.photo_height}


def read(message) -> bytes:
    """The stored image itself. Raises `PhotoStorageUnavailable`."""

    try:
        return store_for_bucket(message.photo_bucket, default=PHOTO_STORE).get(message.photo_key)
    except (StorageNotConfigured, BotoCoreError, ClientError) as exc:
        raise PhotoStorageUnavailable("Photo storage is temporarily unavailable.") from exc


def staff_url(message) -> str:
    """A short link for one staff view. Raises `PhotoStorageUnavailable`."""

    try:
        return store_for_bucket(message.photo_bucket, default=PHOTO_STORE).presigned_get(
            message.photo_key,
            expires_in=int(settings.DISPUTE_EVIDENCE_URL_TTL_SECONDS),
            content_disposition="inline",
        )
    except (StorageNotConfigured, BotoCoreError, ClientError) as exc:
        raise PhotoStorageUnavailable("Photo storage is temporarily unavailable.") from exc


def is_expired(message) -> bool:
    """The size stays on the row after the photo is cleared, to say it was there."""

    return not message.photo_key and message.photo_width is not None


# --- deleting -----------------------------------------------------------------


def _owner_for_key(key: str) -> tuple[type, str, str]:
    if not isinstance(key, str) or "/" not in key:
        raise ValueError(f"Unknown photo key prefix: {key!r}")
    prefix = key.split("/", 1)[0]
    entry = PHOTO_OWNERS.get(prefix)
    if entry is None:
        raise ValueError(f"Unknown photo key prefix: {prefix!r}")
    model_label, key_field, bucket_field = entry
    return apps.get_model(model_label), key_field, bucket_field


def _already_gone(exc: Exception) -> bool:
    response = getattr(exc, "response", None) or {}
    return str(response.get("Error", {}).get("Code", "")) in {"NoSuchKey", "404"}


def delete_if_unreferenced(bucket: str, key: str) -> str:
    """Delete object ``key`` unless its owner row names it.

    Raises `ValueError` for an unknown prefix (never deleting anything) and
    propagates storage errors so the caller's job can retry.
    """

    model, key_field, _bucket_field = _owner_for_key(key)
    if model.objects.filter(**{key_field: key}).exists():
        return "referenced"
    try:
        store_for_bucket(bucket, default=PHOTO_STORE).delete(key)
    except Exception as exc:
        if not _already_gone(exc):
            raise
    return "deleted"


def delete_now_if_unreferenced(bucket: str, key: str) -> None:
    try:
        delete_if_unreferenced(bucket, key)
    except Exception:  # noqa: BLE001 - the durable job retries it
        logger.warning("stored photo object delete failed; its job retries", exc_info=True)


def schedule_object_check(bucket: str, key: str, *, purpose: str, run_at) -> None:
    from apps.finance.models import ScheduledJob
    from apps.finance.services import schedule_job

    schedule_job(
        kind=ScheduledJob.Kind.PROFILE_PHOTO_OBJECT_DELETE,
        key=f"{OBJECT_JOB_PREFIX}:{purpose}:{key}",
        run_at=run_at,
        payload={"bucket": bucket, "key": key},
        max_attempts=CLEANUP_MAX_ATTEMPTS,
    )


def release_object(bucket: str, key: str) -> None:
    """A row stopped naming ``key``: delete the object once nothing does.

    The job is recorded in the caller's transaction, so it exists exactly when
    the decision does; after commit, one immediate attempt is the fast path.
    """

    if not key:
        return
    schedule_object_check(bucket, key, purpose="release", run_at=timezone.now())
    transaction.on_commit(lambda: delete_now_if_unreferenced(bucket, key))


def handle_object_delete_job(payload: dict) -> str:
    """The ``profile_photo_object_delete`` job. Retried until storage confirms."""

    from apps.finance.jobs import PermanentJobError, RetryableJobError

    key = payload.get("key")
    try:
        _owner_for_key(key)
    except ValueError:
        raise PermanentJobError(
            "Not a registered photo key.", code="profile_photo_key_invalid"
        ) from None
    try:
        return delete_if_unreferenced(str(payload.get("bucket") or ""), key)
    except Exception:
        logger.warning("stored photo object delete failed", exc_info=True)
        raise RetryableJobError(
            "Photo storage did not confirm the delete.",
            code="profile_photo_storage_unavailable",
        ) from None
