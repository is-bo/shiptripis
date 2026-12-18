"""A retried posting must never reserve a second payment or consume another photo."""

from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from unittest.mock import patch

from django.db import connections
from django.test import TestCase, TransactionTestCase
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.finance.models import PaymentOrder
from apps.parcels.models import DeliveryRequest, ParcelMedia

from .catalogue_seed import seed_parcel_categories
from .test_fp_posting import CREATE_URL, _PostingFixtures


@patch("apps.core.redis_bus.publish_after_commit")
class PostingRetryTests(_PostingFixtures, TestCase):
    def test_replay_returns_the_original_order_and_pricing(self, publish):
        body = self._payload(idempotency_key="post-one")
        first = self.client.post(CREATE_URL, body, format="json")
        assert first.status_code == 201, first.data
        # DRF normalises decimal inputs and whitespace before comparison.
        body["length_cm"] = "30"
        body["title"] += " "
        with patch("apps.parcels.views.quote_posting_price") as quote:
            retry = self.client.post(CREATE_URL, body, format="json")
        assert retry.status_code == 200, retry.data
        assert retry.data["id"] == first.data["id"]
        assert retry.data["pricing"] == first.data["pricing"]
        assert retry.data["posting_deposit"] == first.data["posting_deposit"]
        assert retry.data["item_photo_media_id"] == body["item_photo_media_id"]
        assert "client_operation_key" not in retry.data
        assert "client_operation_hash" not in retry.data
        assert "client_operation_pricing" not in retry.data
        assert PaymentOrder.objects.count() == DeliveryRequest.objects.count() == 1
        quote.assert_not_called()
        publish.assert_called_once()

    def test_changed_terms_or_photo_conflict_without_charging_again(self, _publish):
        body = self._payload(idempotency_key="post-one")
        assert self.client.post(CREATE_URL, body, format="json").status_code == 201
        other_photo = self._photo()
        for change in (
            {"products": [{**body["products"][0], "total_weight_kg": "3.00"}]},
            {"item_photo_media_id": other_photo.pk},
            {"title": "Different package"},
        ):
            response = self.client.post(CREATE_URL, body | change, format="json")
            assert response.status_code == 409
            assert response.data["code"] == "idempotency_key_reused"
            assert response.data["parcel_id"] == DeliveryRequest.objects.get().pk
            assert set(response.data) == {"code", "detail", "parcel_id"}
        other_photo.refresh_from_db()
        assert other_photo.parcel_id is None
        assert PaymentOrder.objects.count() == DeliveryRequest.objects.count() == 1

    def test_a_refused_posting_leaves_the_key_and_photo_free(self, _publish):
        body = self._payload(idempotency_key="post-one")
        body["products"][0]["total_weight_kg"] = "100.01"
        assert self.client.post(CREATE_URL, body, format="json").status_code == 400
        assert not DeliveryRequest.objects.exists()
        body["products"][0]["total_weight_kg"] = "2.00"
        created = self.client.post(CREATE_URL, body, format="json")
        assert created.status_code == 201, created.data
        assert PaymentOrder.objects.get().amount_eur_cents == (
            created.data["pricing"]["economics"]["sender_total_minor"]
        )

    def test_two_senders_can_use_the_same_key_but_not_each_others_photo(self, _publish):
        body = self._payload(idempotency_key="same-key")
        assert self.client.post(CREATE_URL, body, format="json").status_code == 201
        self.sender = User.objects.create_user(
            username="second@example.com",
            email="second@example.com",
            full_name="Second Sender",
            is_email_verified=True,
        )
        self.client.force_authenticate(user=self.sender)
        denied = self.client.post(CREATE_URL, body, format="json")
        assert denied.status_code == 400
        assert "item_photo_media_id" in denied.data
        assert "parcel_id" not in denied.data
        assert self._create(idempotency_key="same-key").status_code == 201
        assert PaymentOrder.objects.count() == DeliveryRequest.objects.count() == 2
        conflict = self.client.post(CREATE_URL, body, format="json")
        assert conflict.status_code == 409
        assert conflict.data["parcel_id"] == DeliveryRequest.objects.get(sender=self.sender).pk

    def test_key_length_is_bounded_and_optional(self, _publish):
        assert self._create(idempotency_key="a" * 65).status_code == 400
        assert self._create(idempotency_key="a" * 64).status_code == 201
        assert self._create().status_code == 201
        assert self._create().status_code == 201
        assert DeliveryRequest.objects.count() == 3


class ConcurrentPostingTests(_PostingFixtures, TransactionTestCase):
    @patch("apps.core.redis_bus.publish_after_commit")
    def test_parallel_retries_post_once(self, _publish):
        seed_business_settings()
        seed_parcel_categories()
        body = self._payload(idempotency_key="same-key")
        barrier = Barrier(2)

        def post():
            client = APIClient()
            client.force_authenticate(user=self.sender)
            try:
                barrier.wait(timeout=10)
                return client.post(CREATE_URL, body, format="json")
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(post) for _ in range(2)]
            responses = [future.result(timeout=20) for future in futures]
        assert sorted(r.status_code for r in responses) == [200, 201]
        request = DeliveryRequest.objects.get()
        assert {r.data["id"] for r in responses} == {request.pk}
        assert PaymentOrder.objects.get().delivery_request_id == request.pk
        assert ParcelMedia.objects.get().parcel_id == request.pk
