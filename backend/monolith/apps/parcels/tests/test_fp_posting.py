"""Posting a request at the fixed price (FP, 2026-12-17).

**The server sets the price.** The traveler's reward is the formula's suggested
price for the request's own route, weight and dates; Wassla's fee goes on top.
A client never sends a reward, and a request is created unpublished with one
posting payment order for the whole amount.

**The price is frozen.** It is stored on the posting order at creation and every
later read answers from there, so a settings change never restates it.

**A Boost is set only after publishing.** The create contract refuses it.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.boosts.models import BoostIntentEvent
from apps.core.party_money import SENDER, seen_by
from apps.core import channels
from apps.finance.models import PaymentOrder
from apps.finance.tests.factories import pay_posting_in_full
from apps.notifications.models import Notification
from apps.locations.models import Country, Place
from apps.parcels.models import DeliveryRequest, ParcelMedia, ParcelRequest

CREATE_URL = reverse("parcels-delivery-v1-create")
QUOTE_URL = reverse("parcels-pricing-quote")


class _PostingFixtures:
    def setUp(self):
        self.sender = User.objects.create_user(
            username="j2post-sender@example.com",
            email="j2post-sender@example.com",
            password="Sup3rStrongPass!",
            full_name="J2 Sender",
            is_email_verified=True,  # a sender posts only once verified (L18A)
        )
        self.client = APIClient()
        self.client.force_authenticate(user=self.sender)

        france = Country.objects.create(
            code="FR",
            name="France",
            source="j2post",
            source_id="j2post-fr",
            source_version="j2post",
        )
        algeria = Country.objects.create(
            code="DZ",
            name="Algeria",
            source="j2post",
            source_id="j2post-dz",
            source_version="j2post",
        )
        self.pickup_place = Place.objects.create(
            country=france,
            place_type=Place.PlaceType.LOCALITY,
            source="j2post",
            source_id="locality-paris",
            source_version="j2post",
            name="Paris",
            latitude=Decimal("48.856614"),
            longitude=Decimal("2.352222"),
        )
        self.delivery_place = Place.objects.create(
            country=algeria,
            place_type=Place.PlaceType.LOCALITY,
            source="j2post",
            source_id="locality-algiers",
            source_version="j2post",
            name="Algiers",
            latitude=Decimal("36.737232"),
            longitude=Decimal("3.086472"),
        )

    # -- helpers ----------------------------------------------------------

    def _photo(self) -> ParcelMedia:
        return ParcelMedia.objects.create(
            parcel=None,
            uploaded_by=self.sender,
            purpose=ParcelMedia.Purpose.ITEM_PHOTO,
            bucket="shiptrip-parcel-test",
            object_key=f"parcels/staged/{self.sender.pk}/{uuid4().hex}.jpg",
            content_type="image/jpeg",
            bytes=2048,
        )

    def _payload(self, **overrides) -> dict:
        now = timezone.now()
        body = {
            "pickup_place_id": self.pickup_place.pk,
            "delivery_place_id": self.delivery_place.pk,
            "ready_window_start": (now + timedelta(days=1)).isoformat(),
            "ready_window_end": (now + timedelta(days=1, hours=2)).isoformat(),
            "deadline_at": (now + timedelta(days=3)).isoformat(),
            "products": [
                {
                    "category": "electronics",
                    "subcategory": "phones",
                    "quantity": 1,
                    "total_weight_kg": "2.50",
                    "total_value_eur_cents": 12_500,
                },
            ],
            "length_cm": "30.00",
            "width_cm": "20.00",
            "height_cm": "15.00",
            "title": "Documents for Algiers",
            "description": "A sealed folder of personal documents.",
            "handling_notes": "",
            "fragile": False,
            "description_is_accurate": True,
            "item_is_legal": True,
            "no_prohibited_goods": True,
            "declared_value_is_accurate": True,
            "customs_responsibilities_understood": True,
            "item_photo_media_id": self._photo().pk,
        }
        body.update(overrides)
        return body

    def _create(self, **overrides):
        return self.client.post(CREATE_URL, self._payload(**overrides), format="json")

    def _draft_quote(self, **overrides):
        now = timezone.now()
        body = {
            "pickup_place_id": self.pickup_place.pk,
            "delivery_place_id": self.delivery_place.pk,
            "products": [
                {
                    "category": "other",
                    "quantity": 1,
                    "total_weight_kg": "2.50",
                    "total_value_eur_cents": 12_500,
                },
            ],
            "ready_window_end": (now + timedelta(days=1, hours=2)).isoformat(),
            "deadline_at": (now + timedelta(days=3)).isoformat(),
        }
        body.update(overrides)
        return self.client.post(QUOTE_URL, body, format="json")



def _expected_price(test) -> dict:
    """The fixed price for the fixtures' draft, from the server's own formula."""

    from apps.matching.posting_pricing import draft_request, quote_posting_price

    now = timezone.now()
    return quote_posting_price(
        delivery_request=draft_request(
            pickup_place=test.pickup_place,
            delivery_place=test.delivery_place,
            actual_weight_kg=Decimal("2.50"),
            length_cm=Decimal("30.00"),
            width_cm=Decimal("20.00"),
            height_cm=Decimal("15.00"),
            ready_window_end=now + timedelta(days=1, hours=2),
            deadline_at=now + timedelta(days=3),
        )
    ).as_dict()


@patch("apps.core.redis_bus.publish_after_commit")
class FixedPricePostingTests(_PostingFixtures, TestCase):
    # -- the price, before anything is written -----------------------------

    def test_a_draft_is_priced_at_the_suggested_price_with_the_fee_on_top(
        self, _publish
    ):
        from apps.matching.pricing import calculate_pricing_quote
        from apps.matching.policy import Phase2Policy
        from apps.core.business_settings import get_active_business_settings
        from apps.matching.posting_pricing import draft_request, estimate_request_route

        res = self._draft_quote()

        assert res.status_code == 200, res.data
        now = timezone.now()
        draft = draft_request(
            pickup_place=self.pickup_place,
            delivery_place=self.delivery_place,
            actual_weight_kg=Decimal("2.50"),
            ready_window_end=now + timedelta(days=1, hours=2),
            deadline_at=now + timedelta(days=3),
        )
        estimate = estimate_request_route(draft)
        formula = calculate_pricing_quote(
            delivery_request=draft,
            matched_distance_meters=estimate.distance_meters,
            matched_distance_method=estimate.method,
            added_distance_meters=0,
            estimated_arrival_at=draft.ready_window_end,
            policy=Phase2Policy.from_settings(get_active_business_settings()),
        )
        reward = formula.recommended_reward_eur_cents
        assert reward > formula.minimum_reward_eur_cents
        rate = get_active_business_settings().commission_rate_bps
        # One figure: what the sender pays, Wassla's fee inside and not named.
        assert res.data["economics"] == {
            "sender_total_minor": reward - (-reward * rate // 10_000)
        }
        for gone in ("minimum_reward_eur_cents", "recommended_reward_eur_cents",
                     "traveler_reward_eur_cents", "commission_rate_bps",
                     "chosen_reward_eur_cents", "deposit", "boost"):
            assert gone not in res.data
        assert DeliveryRequest.objects.count() == 0

    # -- posting -----------------------------------------------------------

    def test_posting_fixes_the_reward_and_asks_for_the_whole_amount(self, _publish):
        expected = _expected_price(self)

        res = self._create()

        assert res.status_code == 201, res.data
        assert res.data["status"] == ParcelRequest.Status.AWAITING_DEPOSIT
        reward = expected["traveler_reward_eur_cents"]
        assert "traveler_reward_eur_cents" not in res.data
        assert res.data["pricing"]["economics"] == {
            "sender_total_minor": expected["economics"]["sender_total_minor"]
        }
        order = PaymentOrder.objects.get(
            delivery_request_id=res.data["id"],
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        assert order.amount_eur_cents == expected["economics"]["sender_total_minor"]
        assert res.data["posting_deposit"]["amount_eur_cents"] == order.amount_eur_cents
        assert seen_by(SENDER, order.terms_snapshot["posting_price"]) == res.data["pricing"]
        assert DeliveryRequest.objects.get(pk=res.data["id"]).traveler_reward_eur_cents == reward

    def test_a_reward_or_deposit_from_the_client_is_refused(self, _publish):
        for field in (
            "sender_proposed_reward_eur_cents",
            "traveler_reward_eur_cents",
            "posting_deposit_eur_cents",
        ):
            with self.subTest(field):
                res = self._create(**{field: 100})
                assert res.status_code == 400, res.data
                assert field in res.data
        assert DeliveryRequest.objects.count() == 0
        assert PaymentOrder.objects.count() == 0

    def test_the_price_read_back_is_the_frozen_one(self, _publish):
        from apps.core.business_settings import get_active_business_settings

        created = self._create().data
        active = get_active_business_settings()
        type(active).objects.filter(pk=active.pk).update(
            commission_rate_bps=active.commission_rate_bps + 1_000
        )

        res = self.client.get(reverse("parcels-pricing", args=[created["id"]]))

        assert res.status_code == 200, res.data
        assert res.data["price"] == created["pricing"]
        assert res.data["payment"]["amount_eur_cents"] == (
            created["pricing"]["economics"]["sender_total_minor"]
        )
        assert res.data["actions"] == {
            "can_pay": True,
            "can_edit_boost": False,
            "can_extend_deadline": False,
            "can_cancel": True,
        }
        assert res.data["deadline_passed"] is False
        assert res.data["auto_refund_at"] is None

    def test_the_posting_payment_cannot_be_repriced(self, _publish):
        created = self._create().data
        url = reverse("finance-posting-deposit", args=[created["id"]])

        res = self.client.post(url, {"amount_eur_cents": 300}, format="json")

        assert res.status_code == 405
        read = self.client.get(url)
        assert read.status_code == 200, read.data
        assert read.data["price"] == created["pricing"]
        assert read.data["order"]["amount_eur_cents"] == (
            created["pricing"]["economics"]["sender_total_minor"]
        )
        assert "quote" not in read.data and "timing_mode" not in read.data

    # -- Boost -------------------------------------------------------------

    def test_a_boost_posted_with_the_request_is_refused(self, _publish):
        """J7E: Boost is offered only once the request is published."""
        res = self._create(boost_eur_cents=800)

        assert res.status_code == 400, res.data
        assert "boost_eur_cents" in res.data
        assert DeliveryRequest.objects.count() == 0
        assert BoostIntentEvent.objects.count() == 0

    def test_the_refusal_covers_every_boost_amount(self, _publish):
        # The field is not part of the create contract, so the policy band
        # never gets to judge the amount.
        for amount in (50, 0, 100_000_000):
            with self.subTest(amount):
                res = self._create(boost_eur_cents=amount)
                assert res.status_code == 400, res.data
                assert "boost_eur_cents" in res.data
        assert DeliveryRequest.objects.count() == 0

    def test_no_boost_is_the_default_and_writes_no_event(self, _publish):
        res = self._create()

        assert res.status_code == 201, res.data
        assert res.data["is_boosted"] is False
        assert DeliveryRequest.objects.get(pk=res.data["id"]).boost_eur_cents == 0
        assert BoostIntentEvent.objects.count() == 0


@pytest.mark.usefixtures("simulated_stripe")
class LiveNoticeOnlyAfterPaymentTests(_PostingFixtures, TestCase):
    """The sender is told the request is live only once the payment succeeds."""

    def _notices(self):
        return Notification.objects.filter(
            recipient=self.sender, channel=channels.PARCEL_CREATED
        )

    def test_posting_tells_nobody_until_the_payment_publishes_the_request(self):
        with self.captureOnCommitCallbacks(execute=True):
            response = self._create()
        self.assertEqual(response.status_code, 201, response.data)
        request = DeliveryRequest.objects.get(pk=response.data["id"])
        self.assertEqual(request.status, ParcelRequest.Status.AWAITING_DEPOSIT)
        self.assertFalse(self._notices().exists())

        with self.captureOnCommitCallbacks(execute=True):
            pay_posting_in_full(request)

        notice = self._notices().get()
        self.assertEqual(notice.payload["status"], ParcelRequest.Status.OPEN)
