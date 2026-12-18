"""Parcel details and photo links must always agree on their audience."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from unittest.mock import patch

import pytest
from django.core.management import call_command
from django.db import connection, transaction
from django.test import TestCase, TransactionTestCase
from django.urls import reverse
from django.utils import timezone

from apps.accounts.blocks import block
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.models import Deal
from apps.discovery.tests.support import client_for
from apps.finance.tests.factories import build_scenario
from apps.matching.models import Match
from apps.parcels.models import DeliveryRequest, ParcelMedia, ParcelRequest

Status = ParcelRequest.Status


@pytest.mark.usefixtures("simulated_stripe")
class ParcelAudienceTests(TestCase):
    def setUp(self):
        seed_business_settings()
        self.world = build_scenario(prefix="audience")
        self.parcel = self.world.delivery_request
        photo = ParcelMedia.objects.create(
            parcel=self.parcel, uploaded_by=self.world.sender,
            bucket="parcel-test", object_key="photo.jpg",
        )
        self.detail = reverse("parcels-detail", args=[self.parcel.pk])
        self.photo = reverse("parcels-media-url", args=[self.parcel.pk, photo.pk])

    def check_access(self, user, expected, *, exact=False):
        client = client_for(user)
        with self.subTest(viewer=user, expected=expected), patch("apps.parcels.views.s3_client") as store:
            store.return_value.generate_presigned_url.return_value = "https://storage.invalid/signed"
            detail = client.get(self.detail)
            photo = client.get(self.photo)
            assert detail.status_code == expected, detail.data
            assert photo.status_code == expected, photo.data
            if expected != 200:
                store.assert_not_called()
                if expected == 403:
                    assert detail.data == {"detail": "This request is not available."}
                    assert photo.data["code"] == "not_authorized"
            elif user != self.world.sender:
                assert "tracking_number" not in detail.data
                if exact:
                    assert "private_label" in detail.data["pickup_location"]
                else:
                    assert "private_label" not in detail.data["pickup_location"]
                    assert "latitude" not in detail.data["delivery_location"]

    def test_strangers_need_a_current_listing_and_targets_are_private(self):
        for status in Status.values:
            for target in (None, self.world.traveler):
                with self.subTest(status=status, targeted=bool(target)):
                    ParcelRequest.objects.filter(pk=self.parcel.pk).update(
                        status=status, target_traveler=target,
                    )
                    self.check_access(None, 401)
                    self.check_access(self.world.sender, 200)
                    listed = status == Status.OPEN and target is None
                    hidden = status in (
                        Status.PENDING_APPROVAL, Status.REJECTED,
                    )
                    self.check_access(self.world.outsider, 200 if listed else 403)
                    self.check_access(
                        self.world.traveler,
                        200 if listed or (target and not hidden) else 403,
                    )

    def test_pending_and_past_negotiations_keep_history(self):
        match = self.world.propose().match
        block(blocker=self.world.sender, blocked_id=self.world.traveler.pk)
        for status in (Match.Status.PENDING, Match.Status.CANCELLED):
            Match.objects.filter(pk=match.pk).update(status=status)
            for parcel_status in Status.values:
                ParcelRequest.objects.filter(pk=self.parcel.pk).update(status=parcel_status)
                self.check_access(
                    self.world.traveler,
                    403
                    if parcel_status
                    in (Status.PENDING_APPROVAL, Status.REJECTED)
                    else 200,
                )

    def test_active_deal_overrides_a_stale_open_status_and_keeps_history(self):
        deal = self.world.accept()
        # FP: acceptance funds the deal from the posting payment, so its
        # traveler now sees the exact addresses; nobody else does.
        assert deal.funded_at is not None
        ParcelRequest.objects.filter(pk=self.parcel.pk).update(status=Status.OPEN)
        self.check_access(self.world.outsider, 403)
        block(blocker=self.world.traveler, blocked_id=self.world.sender.pk)
        self.check_access(self.world.traveler, 200, exact=True)
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.CANCELLED)
        for status in Status.values:
            ParcelRequest.objects.filter(pk=self.parcel.pk).update(status=status)
            self.check_access(
                self.world.traveler,
                403
                if status in (Status.PENDING_APPROVAL, Status.REJECTED)
                else 200,
                exact=True,
            )

    def test_blocks_in_either_direction_suppress_new_access(self):
        block(blocker=self.world.sender, blocked_id=self.world.traveler.pk)
        block(blocker=self.world.outsider, blocked_id=self.world.sender.pk)
        for viewer in (self.world.traveler, self.world.outsider):
            for target in (None, viewer):
                ParcelRequest.objects.filter(pk=self.parcel.pk).update(target_traveler=target)
                self.check_access(viewer, 403)

    def test_expired_deadline_or_moderation_hides_an_open_listing(self):
        request = DeliveryRequest.objects.filter(pk=self.parcel.pk)
        request.update(deadline_at=timezone.now())
        self.check_access(self.world.outsider, 403)
        request.update(deadline_at=self.parcel.deadline_at, hidden_at=timezone.now())
        self.check_access(self.world.outsider, 403)
        self.check_access(self.world.sender, 200)


@patch("apps.parcels.management.commands.purge_staged_parcel_media.s3_client")
class StagedPhotoPurgeTests(TransactionTestCase):
    def setUp(self):
        seed_business_settings()
        self.world = build_scenario(prefix="purge")
        self.photo = ParcelMedia.objects.create(
            uploaded_by=self.world.sender, bucket="parcel-test", object_key="staged.jpg",
        )
        ParcelMedia.objects.filter(pk=self.photo.pk).update(
            created_at=timezone.now() - timedelta(days=30)
        )

    def test_purge_skips_a_photo_being_claimed(self, store):
        def purge():
            try:
                with connection.cursor() as cursor:
                    cursor.execute("SET lock_timeout = '2s'")
                call_command("purge_staged_parcel_media")
            finally:
                connection.close()

        with ThreadPoolExecutor(max_workers=1) as pool, transaction.atomic():
            ParcelMedia.objects.filter(pk=self.photo.pk).update(parcel=self.world.delivery_request)
            pool.submit(purge).result(timeout=10)
        self.photo.refresh_from_db()
        assert self.photo.parcel_id == self.world.delivery_request.pk
        store.return_value.delete_object.assert_not_called()

    def test_a_failed_delete_keeps_the_photo_until_a_retry_succeeds(self, store):
        delete = store.return_value.delete_object
        delete.side_effect = [TimeoutError(), None]
        call_command("purge_staged_parcel_media")
        assert ParcelMedia.objects.filter(pk=self.photo.pk).exists()
        call_command("purge_staged_parcel_media")
        assert not ParcelMedia.objects.filter(pk=self.photo.pk).exists()
        assert delete.call_count == 2
