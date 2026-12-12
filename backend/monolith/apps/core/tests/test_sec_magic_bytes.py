"""S3: an upload's leading bytes decide its type, before Pillow parses it.

The browser-supplied content type is untrusted. TIFF, GIF and PSD are formats
Pillow can decode, and no upload path accepts them; the signature check in
`open_allowed_image` must refuse them before any decoder sees the bytes, even
when the label says `image/jpeg`.
"""

from io import BytesIO

import pytest
from django.core.exceptions import ValidationError
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from PIL import Image

from apps.core.storage import (
    ImageRejected,
    image_bytes_match_extension,
    jpeg_without_metadata,
)

#: Formats Pillow decodes, outside every upload allowlist, sent by their real
#: leading bytes.
UNALLOWED = {
    "tiff": b"II*\x00" + b"\x00" * 40,
    "gif": b"GIF89a" + b"\x00" * 40,
    "psd": b"8BPS\x00\x01" + b"\x00" * 40,
}


def _fail_if_opened(*args, **kwargs):
    raise AssertionError("Pillow parsed bytes outside the allowlist")


@pytest.fixture
def pillow_must_not_run(monkeypatch):
    monkeypatch.setattr("apps.core.storage.Image.open", _fail_if_opened)


@pytest.mark.parametrize("body", UNALLOWED.values(), ids=UNALLOWED.keys())
@pytest.mark.parametrize("ext", ["jpg", "png", "webp"])
def test_unallowed_signature_is_refused_before_pillow(body, ext, pillow_must_not_run):
    assert image_bytes_match_extension(body, ext) is False
    with pytest.raises(ImageRejected):
        jpeg_without_metadata(body)


def _encoded(fmt: str) -> bytes:
    out = BytesIO()
    Image.new("RGB", (2, 2), "white").save(out, format=fmt)
    return out.getvalue()


@pytest.mark.parametrize(
    ("fmt", "ext"), [("JPEG", "jpg"), ("PNG", "png"), ("WEBP", "webp")]
)
def test_real_images_of_each_allowed_format_still_pass(fmt, ext):
    body = _encoded(fmt)
    assert image_bytes_match_extension(body, ext) is True
    assert jpeg_without_metadata(body).startswith(b"\xff\xd8\xff")


@pytest.mark.django_db
@override_settings(PAYOUT_PROFILES_ENABLED=True)
@pytest.mark.parametrize("body", UNALLOWED.values(), ids=UNALLOWED.keys())
def test_payout_evidence_refuses_allowed_content_types_with_unallowed_bytes(
    body, monkeypatch
):
    from apps.finance.payout_evidence import upload_evidence
    from apps.finance.tests.factories import make_user

    from unittest.mock import Mock

    decoder = Mock(side_effect=_fail_if_opened)
    monkeypatch.setattr("apps.core.storage.Image.open", decoder)
    traveler = make_user("qa-magic-bytes@example.invalid", is_email_verified=True)
    traveler.role = "traveler"
    traveler.save(update_fields=["role"])
    for content_type in ("image/jpeg", "image/png", "image/webp"):
        with pytest.raises(ValidationError, match="valid JPEG, PNG or WebP"):
            upload_evidence(
                actor=traveler,
                upload=SimpleUploadedFile("qa.jpg", body, content_type=content_type),
            )
    decoder.assert_not_called()
