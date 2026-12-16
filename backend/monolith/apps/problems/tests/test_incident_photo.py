"""Private incident evidence and upload races, with no object store connection."""

from hashlib import sha256
from io import BytesIO
from unittest.mock import patch

import pytest
from botocore.exceptions import EndpointConnectionError
from django.core.exceptions import PermissionDenied
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from PIL import Image
from rest_framework.test import APIClient

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.core.tests.test_stored_images_without_metadata import (
    animated_png,
    bomb_png,
    corrupt_jpeg,
    metadata_left,
    photo_with_gps,
    transparent_png,
)
from apps.problems.models import ShipmentProblem
from apps.problems.photos import photo_url
from apps.problems.services import ProblemError, close_problem
from apps.trips.tests.test_l5a_progress import client_for

from .test_l9a_problems import ProblemWorld, deal_row

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def image(body=None, mime="image/jpeg"):
    return SimpleUploadedFile("private.jpg", body if body is not None else photo_with_gps(), mime)


class IncidentPhotoTests(ProblemWorld, TestCase):
    def setUp(self):
        self.build_problem_world()
        report = self.report(self.traveler_client, ShipmentProblem.Kind.PICKUP_REFUSED, "Wrong item")
        assert report.status_code == 201
        self.problem = ShipmentProblem.objects.get()
        self.url = reverse("deal-problem-photo", args=(self.deal.pk, self.problem.pk))
        self.store = self.enterContext(patch("apps.problems.photos.storage_for")).return_value
        self.store.require_bucket.return_value = "private-evidence"

    def upload(self, photo, *, client=None, url=None):
        return (client or self.traveler_client).post(
            url or self.url, {"photo": photo}, format="multipart"
        )

    def test_one_upright_jpeg_without_metadata_no_write_or_media_exposure_on_retry(self):
        original = deal_row(self.deal)
        body = photo_with_gps(orientation=6)
        first = self.upload(image(body))
        assert first.status_code == 201
        assert first.json()["problem"]["has_photo"] is True
        self.problem.refresh_from_db()
        key, stored, content_type = self.store.put.call_args.args
        assert content_type == "image/jpeg" and self.problem.photo_key == key
        assert self.problem.photo_sha256 == sha256(stored).hexdigest()
        assert metadata_left(stored) == []
        with Image.open(BytesIO(stored)) as decoded:
            assert decoded.size == (600, 800)
        replay = self.upload(image(body))
        assert replay.status_code == 200 and replay.json() == first.json()
        changed = self.upload(image(transparent_png(), "image/png"))
        assert changed.status_code == 409 and changed.json()["code"] == "problem_photo_already_attached"
        self.store.put.assert_called_once()
        self.store.delete.assert_not_called()
        assert deal_row(self.deal) == original
        for response in (first.json(), self.read(self.sender_client), self.read(self.traveler_client)):
            for secret in (key, self.problem.photo_sha256, self.problem.photo_bucket, "photo_url"):
                assert secret not in str(response)

    def test_only_the_reporter_on_this_deal_and_an_eligible_kind(self):
        assert self.upload(image(), client=APIClient()).status_code in (401, 403)
        for client in (client_for(self.other_sender), self.sender_client):
            assert self.upload(image(), client=client).status_code == 404
        other_url = reverse("deal-problem-photo", args=(self.deal_b.pk, self.problem.pk))
        assert self.upload(image(), url=other_url).status_code == 404
        other = self.report(self.traveler_client, ShipmentProblem.Kind.OTHER).json()["problem"]
        url = reverse("deal-problem-photo", args=(self.deal.pk, other["id"]))
        assert self.upload(image(), url=url).json()["code"] == "problem_photo_not_allowed"
        self.store.put.assert_not_called()

    def test_rejects_multiple_forged_oversize_animated_or_invalid_images(self):
        for photo in (
            [image(), image()], image(corrupt_jpeg()), image(transparent_png()), image(bomb_png(), "image/png"),
            image(animated_png(), "image/png"), image(photo_with_gps(), "video/mp4"),
        ):
            assert self.upload(photo).json()["code"] == "problem_photo_invalid"
        with patch("apps.problems.photos.MAX_UPLOAD_BYTES", 100):
            assert self.upload(image()).status_code == 413
        self.store.put.assert_not_called()

    def test_duplicate_that_loses_a_race_deletes_only_its_own_copy(self):
        def finish_other_upload(key, body, content_type):
            ShipmentProblem.objects.filter(pk=self.problem.pk).update(
                photo_key=f"problems/{self.problem.pk}/winner.jpg",
                photo_bucket="private-evidence",
                photo_sha256=sha256(body).hexdigest(),
                photo_attached_at=timezone.now(),
            )

        self.store.put.side_effect = finish_other_upload
        assert self.upload(image(transparent_png(), "image/png")).status_code == 200
        self.problem.refresh_from_db()
        key, stored, mime = self.store.put.call_args.args
        assert mime == "image/jpeg" and stored.startswith(b"\xff\xd8")
        assert key != self.problem.photo_key
        self.store.delete.assert_called_once_with(key)

    def test_closure_during_upload_prevents_attachment_and_cleans_up_the_private_object(self):
        staff = self.staff_user("close@example.com", AdminRole.OPS)
        self.store.put.side_effect = lambda *args: close_problem(
            problem_id=self.problem.pk, actor=staff, reason="Handled"
        )
        assert self.upload(image()).json()["code"] == "problem_already_closed"
        assert self.upload(image()).json()["code"] == "problem_already_closed"
        self.store.put.assert_called_once()
        self.store.delete.assert_called_once_with(self.store.put.call_args.args[0])
        self.problem.refresh_from_db()
        assert not self.problem.has_photo and self.problem.photo_attached_at is None

    def test_storage_error_does_not_publish_a_key_or_prevent_a_retry(self):
        self.store.put.side_effect = EndpointConnectionError(endpoint_url="https://hidden.invalid")
        failure = self.upload(image())
        assert failure.status_code == 503 and "hidden" not in str(failure.json())
        self.store.delete.assert_called_once_with(self.store.put.call_args.args[0])
        self.store.put.side_effect = None
        assert self.upload(image()).status_code == 201

    @patch("apps.problems.photos.store_for_bucket")
    def test_open_incident_keeps_staff_access_when_retention_settings_break(self, signing):
        from apps.core.case_retention import delivery_media_expired
        from apps.core.retention_policy import InvalidRetentionPolicy

        assert self.upload(image()).status_code == 201
        self.deal.status = "cancelled"
        self.deal.cancelled_at = timezone.now()
        self.deal.save(update_fields=["status", "cancelled_at"])
        staff = self.staff_user("review@example.com", AdminRole.TRUST)
        signing.return_value.presigned_get.return_value = "https://signed.invalid/private"
        with patch("apps.core.case_retention.retention_days", side_effect=InvalidRetentionPolicy):
            assert delivery_media_expired(deal=self.deal)
            assert photo_url(problem_id=self.problem.pk, actor=staff) == "https://signed.invalid/private"
            assert AdminAuditLog.objects.filter(actor=staff, action="problem.photo_viewed").exists()
            ShipmentProblem.objects.filter(pk=self.problem.pk).update(photo_deleted_at=timezone.now())
            with self.assertRaises(ProblemError) as gone:
                photo_url(problem_id=self.problem.pk, actor=staff)
            assert gone.exception.http_status == 410
        signing.assert_called_once()

    @override_settings(DISPUTE_EVIDENCE_URL_TTL_SECONDS=3600)
    @patch("apps.problems.photos.store_for_bucket")
    def test_short_private_link_requires_both_permissions_and_independent_staff(self, signing):
        assert self.upload(image()).status_code == 201
        self.problem.refresh_from_db()
        for role in (AdminRole.SUPPORT, AdminRole.OPS):
            with self.assertRaises(ProblemError) as denied:
                photo_url(problem_id=self.problem.pk, actor=self.staff_user(f"{role}@example.com", role))
            assert denied.exception.http_status == 403
        for party in (self.sender, self.traveler):
            party.is_staff = True
            party.save(update_fields=["is_staff"])
            assign_admin_roles(party, [AdminRole.TRUST])
            with self.assertRaises(PermissionDenied):
                photo_url(problem_id=self.problem.pk, actor=party)
        signing.assert_not_called()
        staff = self.staff_user("review@example.com", AdminRole.TRUST)
        signing.return_value.presigned_get.return_value = "https://signed.invalid/private"
        assert photo_url(problem_id=self.problem.pk, actor=staff) == "https://signed.invalid/private"
        signing.assert_called_once_with(self.problem.photo_bucket, default="dispute")
        signing.return_value.presigned_get.assert_called_once_with(self.problem.photo_key, expires_in=300)
        audit = AdminAuditLog.objects.get(action="problem.photo_viewed")
        assert audit.actor_id == staff.pk and audit.target_id == str(self.problem.pk)
        assert self.problem.photo_key not in str(audit.metadata)
        ShipmentProblem.objects.filter(pk=self.problem.pk).update(photo_deleted_at=timezone.now())
        with self.assertRaises(ProblemError) as gone:
            photo_url(problem_id=self.problem.pk, actor=staff)
        assert gone.exception.http_status == 410
        signing.assert_called_once()
