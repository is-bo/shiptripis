from __future__ import annotations

import base64
from hashlib import sha256
from unittest.mock import Mock, call

import pytest
from django.test import override_settings

from apps.core.storage import (
    image_bytes_match_extension,
    reset_storage_clients,
    s3_client,
    storage_for,
)


_ONE_PIXEL_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)


def test_image_bytes_match_declared_extension():
    assert image_bytes_match_extension(_ONE_PIXEL_PNG, "png") is True
    assert image_bytes_match_extension(_ONE_PIXEL_PNG, "jpg") is False


def test_non_image_bytes_are_rejected():
    assert image_bytes_match_extension(b"not-an-image", "jpg") is False


@override_settings(S3_USE_PATH_STYLE=False)
def test_s3_client_honors_virtual_hosted_style():
    reset_storage_clients()
    try:
        assert s3_client().meta.config.s3["addressing_style"] == "virtual"
    finally:
        reset_storage_clients()


@pytest.fixture
def payout_client(monkeypatch):
    client = Mock()
    monkeypatch.setattr("apps.core.storage._client_for", lambda credential: client)
    with override_settings(
        S3_BUCKET_PAYOUT="private-payout",
        PAYOUT_S3_ACCESS_KEY="test-access",
        PAYOUT_S3_SECRET_KEY="test-secret",
    ):
        yield client


def test_payout_put_can_replay_only_the_same_bytes_without_an_s3_precondition(
    payout_client,
):
    body = b"encrypted evidence envelope"
    key = f"payout/account-documents/{sha256(body).hexdigest()}"
    store = storage_for("payout")
    store.put(key, body, "application/octet-stream")
    store.put(key, body, "application/octet-stream")

    expected = call(
        Bucket="private-payout",
        Key=key,
        Body=body,
        ContentType="application/octet-stream",
    )
    assert payout_client.put_object.call_args_list == [expected, expected]


def test_payout_put_refuses_different_bytes_at_the_same_key(payout_client):
    first = b"encrypted evidence envelope"
    key = f"payout/transfer-receipts/{sha256(first).hexdigest()}"
    store = storage_for("payout")

    with pytest.raises(ValueError, match="Payout object key"):
        store.put(key, b"different envelope", "application/octet-stream")

    payout_client.put_object.assert_not_called()


#: A PNG with a valid signature and header and a corrupt IDAT chunk — the shape
#: a photo cut short by a flaky mobile upload arrives in. Pillow's PNG plugin
#: raises `SyntaxError` on it: a builtin, not an image error, and so not in any
#: reasonable list of "image exceptions". It escaped the validator as an
#: unhandled exception and turned an ordinary bad upload into an HTTP 500 on
#: every endpoint that accepts an image, which is how it reached a deployment.
_CORRUPT_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8Dwn4"
    "EIwEQdZaNKAVeoAgQOFVIYAAAAAElFTkSuQmCC"
)


def test_a_corrupt_image_is_refused_rather_than_raising():
    # The whole property: a judgement about untrusted bytes answers False. It
    # does not raise, whatever the decoder decides to throw.
    assert image_bytes_match_extension(_CORRUPT_PNG, "png") is False
    assert image_bytes_match_extension(_CORRUPT_PNG, "jpg") is False


def test_truncated_and_empty_bodies_are_refused_rather_than_raising():
    signature_only = _ONE_PIXEL_PNG[:8]
    for candidate in (b"", signature_only, _ONE_PIXEL_PNG[:20], _ONE_PIXEL_PNG[:1]):
        assert image_bytes_match_extension(candidate, "png") is False


def test_ordinary_storage_limits_are_independent_of_the_probe():
    store = storage_for("parcel")
    config = store.client.meta.config
    assert (config.connect_timeout, config.read_timeout) == (5, 30)
    assert config.retries["mode"] == "standard"
    assert config.retries["total_max_attempts"] == 3
    probe = store.probe_client.meta.config
    assert (probe.connect_timeout, probe.read_timeout) == (2, 3)
    assert probe.retries["total_max_attempts"] == 1
