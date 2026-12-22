"""Product proofs: staged privately once, attached once per required line."""

from __future__ import annotations

import logging
from datetime import timedelta
from io import BytesIO
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.conf import settings
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from PIL import Image
from pypdf import PdfWriter
from pypdf.generic import ArrayObject, DictionaryObject, NameObject, NumberObject, TextStringObject
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.finance.models import PaymentOrder
from apps.parcels.models import (
    DeliveryRequest,
    ParcelCategory,
    ParcelMedia,
    ParcelProof,
)

from .test_fp_posting import CREATE_URL, _PostingFixtures

STAGE_URL = reverse("parcels-proof-stage")
PROMPT = {
    "en": "Show the prescription",
    "fr": "Montrez l'ordonnance",
    "ar": "أظهر الوصفة",
}


def _jpeg() -> bytes:
    out = BytesIO()
    Image.new("RGB", (8, 8), (200, 10, 10)).save(out, format="JPEG")
    return out.getvalue()


def _png() -> bytes:
    out = BytesIO()
    Image.new("RGB", (8, 8), (10, 10, 200)).save(out, format="PNG")
    return out.getvalue()


def _pdf(*, pages: int = 1, active: bool = False) -> bytes:
    writer = PdfWriter()
    for _ in range(pages):
        writer.add_blank_page(width=72, height=72)
    if active:
        action = DictionaryObject()
        action[NameObject("/S")] = NameObject("/JavaScript")
        action[NameObject("/JS")] = TextStringObject("app.alert(1)")
        writer._root_object[NameObject("/OpenAction")] = action
    out = BytesIO()
    writer.write(out)
    return out.getvalue()


class _ProofStore:
    def __init__(self):
        self.puts = []
        self.deleted = []

    def require_bucket(self):
        return "shiptrip-parcel-test"

    def put(self, object_key, body, mime_type):
        self.puts.append((object_key, body, mime_type))

    def delete(self, object_key):
        self.deleted.append(object_key)


@pytest.mark.usefixtures("simulated_stripe")
@patch("apps.core.redis_bus.publish_after_commit")
class ProductProofTests(_PostingFixtures, TestCase):
    def _stage(self, body: bytes, content_type: str, name: str = "proof"):
        store = _ProofStore()
        with patch("apps.parcels.proofs.storage_for", return_value=store):
            response = self.client.post(
                STAGE_URL,
                {"file": SimpleUploadedFile(name, body, content_type=content_type)},
                format="multipart",
            )
        return response, store

    def _require_proof(self, key: str = "medicine", **overrides):
        fields = {
            "proof_mode": ParcelCategory.ProofMode.REQUIRED,
            "proof_prompt_en": PROMPT["en"],
            "proof_prompt_fr": PROMPT["fr"],
            "proof_prompt_ar": PROMPT["ar"],
            "requires_approval": False,
        }
        fields.update(overrides)
        ParcelCategory.objects.filter(key=key).update(**fields)

    def _make_proof(self, owner=None, **overrides) -> ParcelProof:
        fields = {
            "owner": owner or self.sender,
            "bucket": "shiptrip-parcel-test",
            "object_key": f"parcel-proofs/{uuid4().hex}.jpg",
            "mime_type": "image/jpeg",
        }
        fields.update(overrides)
        return ParcelProof.objects.create(**fields)

    def _line(self, key: str = "medicine", **overrides) -> dict:
        line = {
            "category": key,
            "quantity": 1,
            "total_weight_kg": "1.00",
            "total_value_eur_cents": 1_000,
        }
        line.update(overrides)
        return line

    def _assert_no_proof_leak(self, payload, *proofs):
        text = str(payload)
        secrets = [*PROMPT.values(), *(proof.object_key for proof in proofs)]
        assert all(secret not in text for secret in secrets)
        for line in payload.get("products", []):
            assert not ({"proof_id", "proof", "prompt", "proof_prompt"} & set(line))

    def test_stage_accepts_jpeg_png_and_pdf_and_records_owner(self, _publish):
        cases = (
            (_jpeg(), "image/jpeg", "proof.jpg", "image/jpeg"),
            (_png(), "image/png", "proof.png", "image/png"),
            (_pdf(), "application/pdf", "proof.pdf", "application/pdf"),
        )
        for body, content_type, name, expected_mime in cases:
            with self.subTest(content_type=content_type):
                response, store = self._stage(body, content_type, name)
                assert response.status_code == 201, response.data
                assert set(response.data) == {"id"}
                proof = ParcelProof.objects.get(pk=response.data["id"])
                assert proof.owner_id == self.sender.pk
                assert (
                    proof.parcel_id,
                    proof.line_index,
                    proof.prompt,
                ) == (None, None, {})
                assert (proof.bucket, proof.mime_type) == (
                    "shiptrip-parcel-test",
                    expected_mime,
                )
                assert len(store.puts) == 1 and store.deleted == []
                key, stored_body, put_mime = store.puts[0]
                assert key == proof.object_key and put_mime == expected_mime
                assert 0 < len(stored_body) <= 10 * 1024 * 1024
                if expected_mime == "application/pdf":
                    assert stored_body == body
        assert ParcelProof.objects.count() == 3

    def test_stage_accepts_harmless_pdf_features_and_refuses_forms_and_encryption(
        self, _publish
    ):
        def layout_and_uri(writer, page):
            elem = DictionaryObject(
                {
                    NameObject("/Type"): NameObject("/StructElem"),
                    NameObject("/S"): NameObject("/P"),
                    NameObject("/A"): DictionaryObject({NameObject("/O"): NameObject("/Layout")}),
                }
            )
            writer._root_object[NameObject("/StructTreeRoot")] = DictionaryObject(
                {NameObject("/Type"): NameObject("/StructTreeRoot"), NameObject("/K"): ArrayObject([elem])}
            )
            writer._root_object[NameObject("/OpenAction")] = ArrayObject(
                [page.indirect_reference, NameObject("/Fit")]
            )
            page[NameObject("/Annots")] = ArrayObject(
                [
                    DictionaryObject(
                        {
                            NameObject("/Type"): NameObject("/Annot"),
                            NameObject("/Subtype"): NameObject("/Link"),
                            NameObject("/Rect"): ArrayObject([NumberObject(0)] * 4),
                            NameObject("/A"): DictionaryObject(
                                {NameObject("/S"): NameObject("/URI"), NameObject("/URI"): TextStringObject("https://example.com")}
                            ),
                        }
                    )
                ]
            )

        def signed_like(writer, page):
            sig = writer._add_object(
                DictionaryObject(
                    {
                        NameObject("/Type"): NameObject("/Annot"),
                        NameObject("/Subtype"): NameObject("/Widget"),
                        NameObject("/FT"): NameObject("/Sig"),
                        NameObject("/Rect"): ArrayObject([NumberObject(0)] * 4),
                    }
                )
            )
            page[NameObject("/Annots")] = ArrayObject([sig])
            writer._root_object[NameObject("/AcroForm")] = DictionaryObject(
                {NameObject("/Fields"): ArrayObject([sig]), NameObject("/SigFlags"): NumberObject(3)}
            )

        def build(change=None, *, owner_only=False):
            writer = PdfWriter()
            page = writer.add_blank_page(72, 72)
            if change is not None:
                change(writer, page)
            if owner_only:
                writer.encrypt(user_password="", owner_password="secret", algorithm="AES-256")
            out = BytesIO()
            writer.write(out)
            return out.getvalue()

        ok, store = self._stage(build(layout_and_uri), "application/pdf", "proof.pdf")
        assert ok.status_code == 201, ok.data
        assert len(store.puts) == 1
        for bad in (build(signed_like), build(owner_only=True)):
            resp, bad_store = self._stage(bad, "application/pdf", "proof.pdf")
            assert resp.status_code == 400 and resp.data["code"] == "proof_invalid"
            assert bad_store.puts == []

    def test_stage_refuses_unsupported_invalid_and_active_files(self, _publish):
        cases = (
            (b"hello", "text/plain", "proof_type_unsupported"),
            (_jpeg(), "image/webp", "proof_type_unsupported"),
            (_jpeg(), "image/png", "proof_invalid"),
            (_png(), "image/jpeg", "proof_invalid"),
            (b"not a pdf", "application/pdf", "proof_invalid"),
            (_pdf(pages=0), "application/pdf", "proof_invalid"),
            (_pdf(active=True), "application/pdf", "proof_invalid"),
        )
        for body, content_type, expected_code in cases:
            with self.subTest(content_type=content_type, expected_code=expected_code):
                response, store = self._stage(body, content_type)
                assert response.status_code == 400, response.data
                assert response.data["code"] == expected_code
                assert store.puts == []
        assert ParcelProof.objects.count() == 0

    def test_missing_unnecessary_and_unusable_proofs_leave_no_request_or_order(
        self, _publish
    ):
        self._require_proof()
        staged = self._make_proof()
        other = User.objects.create_user(
            username="proof-owner@example.com",
            email="proof-owner@example.com",
            full_name="Proof Owner",
            is_email_verified=True,
        )
        foreign = self._make_proof(owner=other)
        expired = self._make_proof()
        ttl_hours = int(
            getattr(settings, "PARCEL_STAGED_MEDIA_TTL_HOURS", 48) or 48
        )
        ParcelProof.objects.filter(pk=expired.pk).update(
            created_at=timezone.now() - timedelta(hours=ttl_hours, minutes=1)
        )
        cases = (
            ([self._line("medicine")], "required"),
            ([self._line("other", proof_id=staged.pk)], "proof_not_required"),
            ([self._line("medicine", proof_id=999_999)], "proof_unavailable"),
            ([self._line("medicine", proof_id=foreign.pk)], "proof_unavailable"),
            ([self._line("medicine", proof_id=expired.pk)], "proof_expired"),
        )
        for products, code in cases:
            with self.subTest(code=code, products=products):
                response = self._create(products=products)
                assert response.status_code == 400, response.data
                assert response.data["products"][0]["proof_id"][0].code == code
                assert DeliveryRequest.objects.count() == 0
                assert PaymentOrder.objects.count() == 0
        for proof in (staged, foreign, expired):
            proof.refresh_from_db()
            assert (
                proof.parcel_id,
                proof.line_index,
                proof.prompt,
            ) == (None, None, {})
        assert ParcelMedia.objects.filter(parcel__isnull=False).count() == 0

    def test_duplicate_and_already_attached_proofs_are_refused(self, _publish):
        self._require_proof()
        proof = self._make_proof()
        duplicate = self._create(
            products=[
                self._line("medicine", proof_id=proof.pk),
                self._line("medicine", proof_id=proof.pk),
            ]
        )
        assert duplicate.status_code == 400, duplicate.data
        assert duplicate.data["products"][1]["proof_id"][0].code == "duplicate_proof"
        assert "proof_id" not in duplicate.data["products"][0]
        assert PROMPT["en"] not in str(duplicate.data)
        assert proof.object_key not in str(duplicate.data)
        assert DeliveryRequest.objects.count() == 0
        assert PaymentOrder.objects.count() == 0
        proof.refresh_from_db()
        assert (proof.parcel_id, proof.line_index, proof.prompt) == (None, None, {})

        first = self._create(products=[self._line("medicine", proof_id=proof.pk)])
        assert first.status_code == 201, first.data
        reused = self._create(products=[self._line("medicine", proof_id=proof.pk)])
        assert reused.status_code == 400, reused.data
        assert (
            reused.data["products"][0]["proof_id"][0].code
            == "proof_already_attached"
        )
        assert DeliveryRequest.objects.count() == 1
        assert PaymentOrder.objects.count() == 1

    def test_proofs_attach_once_per_required_line_and_photo_and_reads_stay_clean(
        self, _publish
    ):
        self._require_proof()
        first_proof = self._make_proof()
        second_proof = self._make_proof()
        photo = self._photo()
        posted = self._create(
            products=[
                self._line("other"),
                self._line("medicine", proof_id=first_proof.pk),
                self._line("medicine", proof_id=second_proof.pk),
            ],
            item_photo_media_id=photo.pk,
        )
        assert posted.status_code == 201, posted.data
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        for proof, line_index in ((first_proof, 1), (second_proof, 2)):
            proof.refresh_from_db()
            assert proof.parcel_id == parcel.pk
            assert proof.line_index == line_index
            assert proof.prompt == PROMPT
        photo.refresh_from_db()
        assert photo.parcel_id == parcel.pk
        assert posted.data["item_photo_media_id"] == photo.pk
        assert parcel.media.count() == 1
        assert ParcelMedia.objects.filter(parcel_id=parcel.pk).count() == 1
        assert [line["category"] for line in posted.data["products"]] == [
            "other",
            "medicine",
            "medicine",
        ]
        assert all(
            not ({"proof_id", "proof", "prompt", "proof_prompt"} & set(line))
            for line in parcel.products
        )

        detail = self.client.get(reverse("parcels-detail", args=[parcel.pk]))
        assert detail.status_code == 200, detail.data
        listed = self.client.get(reverse("parcels-list"))
        assert listed.status_code == 200, listed.data
        rows = listed.json()
        row = next(item for item in rows if item["id"] == parcel.pk)
        for payload in (posted.data, detail.data, row):
            self._assert_no_proof_leak(payload, first_proof, second_proof)

    def test_proof_stays_required_when_approval_is_off(self, _publish):
        self._require_proof("medicine", requires_approval=False)
        missing = self._create(products=[self._line("medicine")])
        assert missing.status_code == 400, missing.data
        assert missing.data["products"][0]["proof_id"][0].code == "required"
        assert DeliveryRequest.objects.count() == 0
        assert PaymentOrder.objects.count() == 0

        proof = self._make_proof()
        posted = self._create(products=[self._line("medicine", proof_id=proof.pk)])
        assert posted.status_code == 201, posted.data
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.requires_approval is True
        proof.refresh_from_db()
        assert proof.parcel_id == parcel.pk and proof.prompt == PROMPT

    def test_idempotent_create_replays_before_attach_and_hashes_proof_id(self, _publish):
        self._require_proof()
        proof = self._make_proof()
        other = self._make_proof()
        body = self._payload(
            products=[self._line("medicine", proof_id=proof.pk)],
            idempotency_key="proof-create-one",
        )
        first = self.client.post(CREATE_URL, body, format="json")
        assert first.status_code == 201, first.data
        retry = self.client.post(CREATE_URL, body, format="json")
        assert retry.status_code == 200, retry.data
        assert retry.data["id"] == first.data["id"]
        assert DeliveryRequest.objects.count() == 1
        assert PaymentOrder.objects.count() == 1
        proof.refresh_from_db()
        assert proof.parcel_id == first.data["id"]
        assert ParcelProof.objects.filter(parcel_id=first.data["id"]).count() == 1

        changed = body | {"products": [self._line("medicine", proof_id=other.pk)]}
        conflict = self.client.post(CREATE_URL, changed, format="json")
        assert conflict.status_code == 409, conflict.data
        assert conflict.data["code"] == "idempotency_key_reused"
        other.refresh_from_db()
        assert (other.parcel_id, other.line_index) == (None, None)

    def test_a_retry_after_a_proof_refusal_attaches_the_staged_proof(self, _publish):
        self._require_proof()
        proof = self._make_proof()
        failed = self._create(products=[self._line("medicine")])
        assert failed.status_code == 400, failed.data
        proof.refresh_from_db()
        assert (proof.parcel_id, proof.line_index, proof.prompt) == (None, None, {})
        posted = self._create(products=[self._line("medicine", proof_id=proof.pk)])
        assert posted.status_code == 201, posted.data
        proof.refresh_from_db()
        assert proof.parcel_id == posted.data["id"]
        assert (proof.line_index, proof.prompt) == (0, PROMPT)
        assert DeliveryRequest.objects.count() == 1
        assert PaymentOrder.objects.count() == 1

    def test_proof_id_accepts_only_bigint_positive_ids(self, _publish):
        line = self._line("other")
        too_large = self._draft_quote(products=[line | {"proof_id": 2**63}])
        assert too_large.status_code == 400, too_large.data
        assert "proof_id" in too_large.data["products"][0]
        at_max = self._draft_quote(products=[line | {"proof_id": 2**63 - 1}])
        assert at_max.status_code == 200, at_max.data
        posted = self._create(products=[self._line("other", proof_id=2**63)])
        assert posted.status_code == 400, posted.data
        assert "proof_id" in posted.data["products"][0]
        assert DeliveryRequest.objects.count() == 0
        assert PaymentOrder.objects.count() == 0

    def test_stage_denied_for_unauthenticated_and_unverified_users(self, _publish):
        store = _ProofStore()
        with patch("apps.parcels.proofs.storage_for", return_value=store):
            self.client.force_authenticate(user=None)
            anonymous = self.client.post(
                STAGE_URL,
                {
                    "file": SimpleUploadedFile(
                        "proof.jpg", _jpeg(), content_type="image/jpeg"
                    )
                },
                format="multipart",
            )
            unverified = User.objects.create_user(
                username="proof-unverified@example.com",
                email="proof-unverified@example.com",
                full_name="Unverified Sender",
                is_email_verified=False,
            )
            self.client.force_authenticate(user=unverified)
            denied = self.client.post(
                STAGE_URL,
                {
                    "file": SimpleUploadedFile(
                        "proof.jpg", _jpeg(), content_type="image/jpeg"
                    )
                },
                format="multipart",
            )
        assert anonymous.status_code in (401, 403)
        assert denied.status_code == 403
        assert denied.data["code"] == "email_verification_required"
        assert store.puts == [] and store.deleted == []
        assert ParcelProof.objects.count() == 0
        for response in (anonymous, denied):
            assert "parcel-proofs/" not in str(response.data)

    def test_stage_refuses_multiple_files_and_oversize_uploads(self, _publish):
        store = _ProofStore()
        with patch("apps.parcels.proofs.storage_for", return_value=store):
            separate_fields = self.client.post(
                STAGE_URL,
                {
                    "file": SimpleUploadedFile(
                        "a.jpg", _jpeg(), content_type="image/jpeg"
                    ),
                    "extra": SimpleUploadedFile(
                        "b.jpg", _jpeg(), content_type="image/jpeg"
                    ),
                },
                format="multipart",
            )
            repeated_field = self.client.post(
                STAGE_URL,
                {
                    "file": [
                        SimpleUploadedFile(
                            "a.jpg", _jpeg(), content_type="image/jpeg"
                        ),
                        SimpleUploadedFile(
                            "b.jpg", _jpeg(), content_type="image/jpeg"
                        ),
                    ]
                },
                format="multipart",
            )
            oversize = self.client.post(
                STAGE_URL,
                {
                    "file": SimpleUploadedFile(
                        "big.jpg",
                        b"x" * (10 * 1024 * 1024 + 1),
                        content_type="image/jpeg",
                    )
                },
                format="multipart",
            )
        for response in (separate_fields, repeated_field):
            assert response.status_code == 400, response.data
            assert response.data["code"] == "proof_multiple_files"
        assert oversize.status_code == 400, oversize.data
        assert oversize.data["code"] == "proof_file_too_large"
        assert store.puts == [] and store.deleted == []
        assert ParcelProof.objects.count() == 0
        for response in (separate_fields, repeated_field, oversize):
            text = str(response.data)
            assert "parcel-proofs/" not in text
            assert "shiptrip-parcel-test" not in text

    def test_stage_strips_image_metadata(self, _publish):
        exif = Image.Exif()
        exif[0x010F] = "SecretCamMake"
        out = BytesIO()
        Image.new("RGB", (8, 8), (200, 10, 10)).save(
            out, format="JPEG", exif=exif
        )
        body = out.getvalue()
        assert b"SecretCamMake" in body
        response, store = self._stage(body, "image/jpeg", "proof.jpg")
        assert response.status_code == 201, response.data
        assert len(store.puts) == 1
        stored_body = store.puts[0][1]
        assert b"SecretCamMake" not in stored_body
        with Image.open(BytesIO(stored_body)) as stored:
            assert stored.size == (8, 8)
            assert not stored.getexif()
        assert ParcelProof.objects.count() == 1

    def test_stage_storage_failure_stages_nothing_and_hides_paths(self, _publish):
        store = _ProofStore()

        def fail_put(object_key, body, mime_type):
            raise RuntimeError(
                f"private bucket shiptrip-parcel-test refused {object_key}"
            )

        with (
            patch("apps.parcels.proofs.storage_for", return_value=store),
            patch.object(store, "put", side_effect=fail_put),
        ):
            response = self.client.post(
                STAGE_URL,
                {
                    "file": SimpleUploadedFile(
                        "proof.jpg", _jpeg(), content_type="image/jpeg"
                    )
                },
                format="multipart",
            )
        assert response.status_code == 503, response.data
        assert response.data["code"] == "proof_storage_unavailable"
        assert store.puts == [] and store.deleted == []
        assert ParcelProof.objects.count() == 0
        text = str(response.data)
        assert "parcel-proofs/" not in text
        assert "shiptrip-parcel-test" not in text

    def test_stage_database_failure_deletes_stored_object_and_hides_paths(
        self, _publish
    ):
        store = _ProofStore()

        def fail_create(**kwargs):
            raise RuntimeError(
                f"database failed for {kwargs['object_key']} on shiptrip-parcel-test"
            )

        with (
            patch("apps.parcels.proofs.storage_for", return_value=store),
            patch.object(ParcelProof.objects, "create", side_effect=fail_create),
        ):
            response = self.client.post(
                STAGE_URL,
                {
                    "file": SimpleUploadedFile(
                        "proof.jpg", _jpeg(), content_type="image/jpeg"
                    )
                },
                format="multipart",
            )
        assert response.status_code == 503, response.data
        assert response.data["code"] == "proof_storage_unavailable"
        assert len(store.puts) == 1
        object_key = store.puts[0][0]
        assert object_key.startswith("parcel-proofs/")
        assert store.deleted == [object_key]
        assert ParcelProof.objects.count() == 0
        text = str(response.data)
        assert object_key not in text
        assert "shiptrip-parcel-test" not in text


@pytest.mark.django_db
def test_stage_pdf_parser_logs_never_leak_private_marker(caplog):
    marker = "PRIVATE-PDF-BODY-7f3a9c"
    sender = User.objects.create_user(
        username="proof-quiet@example.com",
        email="proof-quiet@example.com",
        full_name="Quiet Sender",
        is_email_verified=True,
    )
    client = APIClient()
    client.force_authenticate(user=sender)
    store = _ProofStore()

    def fail_with_logs(*args, **kwargs):
        logger = logging.getLogger("pypdf._reader")
        logger.warning("raw bytes discarded: %s", marker)
        logger.error("cannot read: %s", marker)
        raise ValueError(marker)

    with (
        patch("apps.core.pdf.PdfReader", side_effect=fail_with_logs),
        patch("apps.parcels.proofs.storage_for", return_value=store),
        caplog.at_level(logging.WARNING),
    ):
        response = client.post(
            STAGE_URL,
            {
                "file": SimpleUploadedFile(
                    "proof.pdf", _pdf(), content_type="application/pdf"
                )
            },
            format="multipart",
        )
    assert response.status_code == 400, response.data
    assert response.data["code"] == "proof_invalid"
    assert marker not in str(response.data)
    assert marker not in caplog.text
    assert store.puts == [] and store.deleted == []
    assert ParcelProof.objects.count() == 0
