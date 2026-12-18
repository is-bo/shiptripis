from datetime import timedelta
from decimal import Decimal
from unittest.mock import patch
from uuid import uuid4

from django.contrib.admin.sites import AdminSite
from django.core.exceptions import ValidationError
from django.db import IntegrityError, transaction
from django.test import RequestFactory, SimpleTestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient, APITestCase

from apps.accounts.models import User
from apps.core.business_settings import get_active_business_settings
from apps.locations.models import Country, Location, Place
from apps.finance.tests.factories import place_for
from apps.matching.policy import Phase2Policy
from apps.parcels.models import DeliveryRequest, ParcelMedia, ParcelRequest
from apps.parcels.admin import ParcelRequestAdmin


def _make_user(email: str = "sender@example.com") -> User:
    user = User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name="Sen Der",
        phone="+213555000222",
        wilaya="16",
        is_email_verified=True,  # a sender posts only once verified (L18A)
    )
    return user


def _auth_client(user: User) -> APIClient:
    c = APIClient()
    c.force_authenticate(user=user)
    return c


class ParcelRequestAdminTests(SimpleTestCase):
    def test_parent_admin_cannot_create_bare_parent_rows(self):
        admin = ParcelRequestAdmin(ParcelRequest, AdminSite())
        assert admin.has_add_permission(RequestFactory().get("/admin/parcels/")) is False


def _make_location(
    owner: User,
    *,
    city: str,
    suffix: str,
    country_code: str = "FR",
) -> Location:
    return Location.objects.create(
        owner=owner,
        created_by=owner,
        kind=Location.Kind.EXACT_ADDRESS,
        normalized_label=f"12 {suffix} Street, {city}",
        public_label=city,
        private_label=f"Apartment 4, 12 {suffix} Street, {city}",
        city=city,
        region="",
        country_code=country_code,
        latitude="48.856600",
        longitude="2.352200",
        coarse_latitude="48.850000",
        coarse_longitude="2.350000",
        source="manual",
        precision=Location.Precision.ROOFTOP,
    )


def _product_line(
    category: str,
    *,
    subcategory: str | None = None,
    weight: str | None = "2.50",
    value_eur_cents: int = 12_500,
) -> dict:
    line = {
        "category": category,
        "quantity": 1,
        "total_value_eur_cents": value_eur_cents,
    }
    if subcategory is not None:
        line["subcategory"] = subcategory
    if weight is not None:
        line["total_weight_kg"] = weight
    return line


def _delivery_v1_payload(pickup: Location, delivery: Location, **overrides) -> dict:
    now = timezone.now()
    base = {
        "pickup_location_id": pickup.id,
        "delivery_location_id": delivery.id,
        "ready_window_start": (now + timedelta(days=1)).isoformat(),
        "ready_window_end": (now + timedelta(days=1, hours=2)).isoformat(),
        "deadline_at": (now + timedelta(days=3)).isoformat(),
        "products": [_product_line("electronics", subcategory="phones")],
        "length_cm": "20.00",
        "width_cm": "10.00",
        "height_cm": "5.00",
        "title": "Documents for Algiers",
        "description": "A sealed folder of personal documents.",
        "handling_notes": "Keep dry.",
        "fragile": False,
        "description_is_accurate": True,
        "item_is_legal": True,
        "no_prohibited_goods": True,
        "declared_value_is_accurate": True,
        "customs_responsibilities_understood": True,
    }
    base.update(overrides)
    return base


def _staged_item_photo(user: User) -> ParcelMedia:
    """One uploaded-but-unclaimed item photo, ready for a create call.

    Every V1 request needs one (Phase 8F-B), and a staged row is single-use,
    so this mints a fresh one per payload rather than sharing a fixture.
    """

    return ParcelMedia.objects.create(
        parcel=None,
        uploaded_by=user,
        purpose=ParcelMedia.Purpose.ITEM_PHOTO,
        bucket="shiptrip-parcel-test",
        object_key=f"parcels/staged/{user.pk}/{uuid4().hex}.jpg",
        content_type="image/jpeg",
        bytes=1024,
    )


def _create_v1_delivery(
    sender: User,
    pickup: Location,
    delivery: Location,
    **overrides,
) -> DeliveryRequest:
    now = timezone.now()
    values = {
        "sender": sender,
        "kind": ParcelRequest.Kind.DELIVERY,
        "pickup_place": pickup.canonical_place,
        "delivery_place": delivery.canonical_place,
        "pickup_location": pickup,
        "delivery_location": delivery,
        "item_type": ParcelRequest.ItemType.DOCUMENTS,
        "description": "A sealed folder.",
        "deadline_at": now + timedelta(days=3),
        "ready_window_start": now + timedelta(days=1),
        "ready_window_end": now + timedelta(days=1, hours=2),
        "actual_weight_kg": "2.50",
        "length_cm": "30.00",
        "width_cm": "20.00",
        "height_cm": "5.00",
        "declared_value_eur_cents": 12_500,
        "traveler_reward_eur_cents": 3_000,
        "title": "Documents",
        "category": ParcelRequest.ItemType.DOCUMENTS,
        "description_is_accurate": True,
        "item_is_legal": True,
        "no_prohibited_goods": True,
        "declared_value_is_accurate": True,
        "customs_responsibilities_understood": True,
    }
    values.update(overrides)
    return DeliveryRequest.objects.create(**values)


def _current_delivery(sender: User, **overrides) -> DeliveryRequest:
    """A request in the one shape the server stores, with its own two places."""

    pickup = place_for(_make_location(sender, city="Paris", suffix=f"P{uuid4().hex[:6]}"))
    delivery = place_for(
        _make_location(sender, city="Algiers", suffix=f"D{uuid4().hex[:6]}", country_code="DZ")
    )
    return _create_v1_delivery(sender, pickup, delivery, **overrides)


class DeliveryV1CreateTests(APITestCase):
    def setUp(self):
        self.sender = _make_user("v1-sender@example.com")
        self.client = _auth_client(self.sender)
        self.pickup = _make_location(self.sender, city="Paris", suffix="Pickup")
        self.delivery = _make_location(
            self.sender,
            city="Algiers",
            suffix="Delivery",
            country_code="DZ",
        )
        france = Country.objects.create(
            code="FR",
            name="France",
            source="phase8c-test",
            source_id="country-fr",
            source_version="phase8c",
        )
        algeria = Country.objects.create(
            code="DZ",
            name="Algeria",
            source="phase8c-test",
            source_id="country-dz",
            source_version="phase8c",
        )
        self.pickup_place = Place.objects.create(
            country=france,
            place_type=Place.PlaceType.LOCALITY,
            source="phase8c-test",
            source_id="locality-paris",
            source_version="phase8c",
            name="Paris",
        )
        self.delivery_place = Place.objects.create(
            country=algeria,
            place_type=Place.PlaceType.LOCALITY,
            source="phase8c-test",
            source_id="locality-algiers",
            source_version="phase8c",
            name="Algiers",
        )
        self.pickup.canonical_place = self.pickup_place
        self.pickup.save(update_fields=["canonical_place", "updated_at"])
        self.delivery.canonical_place = self.delivery_place
        self.delivery.save(update_fields=["canonical_place", "updated_at"])

    def _canonical_payload(self, *, include_locations=False, **overrides):
        payload = _delivery_v1_payload(self.pickup, self.delivery)
        if not include_locations:
            payload.pop("pickup_location_id")
            payload.pop("delivery_location_id")
        payload.update(
            pickup_place_id=self.pickup_place.pk,
            delivery_place_id=self.delivery_place.pk,
            item_photo_media_id=_staged_item_photo(self.sender).pk,
        )
        payload.update(overrides)
        return payload

    def test_requires_authentication(self):
        response = APIClient().post(
            reverse("parcels-delivery-v1-create"),
            _delivery_v1_payload(self.pickup, self.delivery),
            format="json",
        )
        assert response.status_code == 401

    def test_location_only_creation_is_rejected(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            _delivery_v1_payload(self.pickup, self.delivery),
            format="json",
        )

        assert response.status_code == 400
        assert "pickup_place_id" in response.data
        assert "delivery_place_id" in response.data
        assert DeliveryRequest.objects.count() == 0

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_new_creation_persists_canonical_places_without_forcing_exact_points(
        self, publish
    ):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(),
            format="json",
        )

        assert response.status_code == 201, response.data
        parcel = DeliveryRequest.objects.get()
        assert parcel.pickup_place == self.pickup_place
        assert parcel.delivery_place == self.delivery_place
        assert parcel.pickup_location is None
        assert parcel.delivery_location is None
        assert response.data["pickup_place"]["id"] == self.pickup_place.pk
        # The app shows the window on the clock of the city it happens in.
        assert response.data["pickup_place"]["time_zone"] == "Europe/Paris"
        assert response.data["delivery_place"]["time_zone"] == "Africa/Algiers"
        assert response.data["pickup_location"] is None
        publish.assert_called_once()

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_route_alerts_are_recorded_only_once_the_posting_payment_publishes(
        self, publish
    ):
        from apps.finance.models import PaymentOrder, ScheduledJob
        from apps.finance.tests.factories import (
            pay_posting_in_full,
            simulated_stripe_rail,
        )

        alert_jobs = ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.DISCOVERY_ROUTE_ALERTS
        )
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(),
            format="json",
        )
        assert response.status_code == 201, response.data
        # Fixed price: the request waits for its full payment, so nothing fans out.
        assert response.data["status"] == ParcelRequest.Status.AWAITING_DEPOSIT
        assert not alert_jobs.exists()

        order = PaymentOrder.objects.get(
            delivery_request_id=response.data["id"],
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        with simulated_stripe_rail():
            pay_posting_in_full(order.delivery_request)
        assert ParcelRequest.objects.get(pk=response.data["id"]).status == (
            ParcelRequest.Status.OPEN
        )
        assert list(alert_jobs.values_list("key", flat=True)) == [
            f"discovery_route_alerts:request:{response.data['id']}"
        ]

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_canonical_creation_accepts_scoped_preferred_points(self, publish):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(include_locations=True),
            format="json",
        )

        assert response.status_code == 201, response.data
        parcel = DeliveryRequest.objects.get()
        assert parcel.pickup_location == self.pickup
        assert parcel.delivery_location == self.delivery
        assert response.data["pickup_location"]["private_label"].startswith(
            "Apartment 4"
        )
        publish.assert_called_once()

    def test_canonical_creation_requires_both_places(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(delivery_place_id=None),
            format="json",
        )

        assert response.status_code == 400
        assert "delivery_place_id" in response.data
        assert DeliveryRequest.objects.count() == 0

    def test_rejects_unconfirmed_safety_declaration(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(no_prohibited_goods=False),
            format="json",
        )
        assert response.status_code == 400
        assert "no_prohibited_goods" in response.data
        assert DeliveryRequest.objects.count() == 0

    def test_rejects_legacy_dzd_input(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(base_amount_dzd=99_999),
            format="json",
        )
        assert response.status_code == 400
        assert "base_amount_dzd" in response.data
        assert DeliveryRequest.objects.count() == 0

    def test_rejects_location_owned_by_another_user(self):
        other = _make_user("location-owner@example.com")
        private_location = _make_location(
            other,
            city="Lyon",
            suffix="Secret",
        )
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(pickup_location_id=private_location.pk),
            format="json",
        )
        assert response.status_code == 400
        assert "pickup_location_id" in response.data
        assert DeliveryRequest.objects.count() == 0

    def test_rejects_incomplete_dimensions_and_invalid_window(self):
        """A partial set is refused; the message names the group, not a side.

        Three identical "this field is required" errors on `length_cm`,
        `width_cm` and `height_cm` are what the device QA saw as an
        unexplained bounce back to the parcel step, because the form had no
        input bound to those keys. One `dimensions` error is the whole story
        and lands where the user is looking.
        """

        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(width_cm=None),
            format="json",
        )
        assert response.status_code == 400
        assert "dimensions" in response.data
        assert DeliveryRequest.objects.count() == 0

        now = timezone.now()
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(
                ready_window_start=(now + timedelta(days=2)).isoformat(),
                ready_window_end=(now + timedelta(days=1)).isoformat(),
            ),
            format="json",
        )
        assert response.status_code == 400
        assert "ready_window_end" in response.data

    # -- documents: an envelope with no weight of its own -----------------

    def _policy_weight_step(self):
        return Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg

    def _documents_payload(self, **overrides) -> dict:
        payload = self._canonical_payload(
            products=[_product_line("documents", weight=None)]
        )
        for field in (
            "length_cm",
            "width_cm",
            "height_cm",
            "description",
        ):
            payload.pop(field)
        payload.update(overrides)
        return payload

    def _draft_quote(self, **body):
        now = timezone.now()
        payload = {
            "pickup_place_id": self.pickup_place.pk,
            "delivery_place_id": self.delivery_place.pk,
            "ready_window_end": (now + timedelta(days=1, hours=2)).isoformat(),
            "deadline_at": (now + timedelta(days=3)).isoformat(),
            **body,
        }
        return self.client.post(
            reverse("parcels-pricing-quote"), payload, format="json"
        )

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_a_documents_request_needs_no_weight_dimensions_or_description(
        self, _publish
    ):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._documents_payload(),
            format="json",
        )

        assert response.status_code == 201, response.data
        parcel = DeliveryRequest.objects.get()
        assert parcel.actual_weight_kg == self._policy_weight_step()
        assert parcel.description == ""
        assert parcel.length_cm is None
        assert parcel.width_cm is None
        assert parcel.height_cm is None

    def test_a_documents_request_refuses_a_weight(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._documents_payload(
                products=[_product_line("documents", weight="2.50")]
            ),
            format="json",
        )

        assert response.status_code == 400
        assert (
            response.data["products"][0]["total_weight_kg"][0].code
            == "documents_have_no_weight"
        )
        assert DeliveryRequest.objects.count() == 0

    def test_a_documents_request_refuses_a_dimension(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._documents_payload(length_cm="20.00"),
            format="json",
        )

        assert response.status_code == 400
        assert (
            response.data["length_cm"][0].code == "documents_have_no_dimensions"
        )
        assert DeliveryRequest.objects.count() == 0

    def test_a_physical_parcel_still_needs_a_weight_but_no_description(self):
        missing_weight = self._canonical_payload()
        missing_weight["products"][0].pop("total_weight_kg")
        response = self.client.post(
            reverse("parcels-delivery-v1-create"), missing_weight, format="json"
        )
        assert response.status_code == 400
        assert (
            response.data["products"][0]["total_weight_kg"][0].code == "required"
        )

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_the_description_is_optional_for_every_category(self, _publish):
        # Owner decision 2026-12-02: the title is the "What's inside?" line.
        for payload in (
            self._without(self._canonical_payload(), "description"),
            self._canonical_payload(description=""),
        ):
            response = self.client.post(
                reverse("parcels-delivery-v1-create"), payload, format="json"
            )
            assert response.status_code == 201, response.data
        assert list(DeliveryRequest.objects.values_list("description", flat=True)) == [
            "",
            "",
        ]

    def test_electronics_needs_its_size_and_the_box_is_rejected(self):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._without(
                self._canonical_payload(),
                "length_cm",
                "width_cm",
                "height_cm",
            ),
            format="json",
        )
        assert response.status_code == 400
        assert response.data["dimensions"][0].code == "dimensions_required"
        assert response.data["dimensions"][0] == (
            "An electronics item needs its size: length, width and height."
        )

        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(
                products=[_product_line("small_box")]
            ),
            format="json",
        )
        assert response.status_code == 400
        assert (
            response.data["products"][0]["category"][0].code == "invalid_category"
        )
        assert DeliveryRequest.objects.count() == 0

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_electronics_with_its_size_is_accepted_and_the_box_is_rejected(
        self, _publish
    ):
        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(),
            format="json",
        )
        assert response.status_code == 201, response.data

        response = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._canonical_payload(products=[_product_line("small_box")]),
            format="json",
        )
        assert response.status_code == 400
        assert (
            response.data["products"][0]["category"][0].code == "invalid_category"
        )
        assert DeliveryRequest.objects.count() == 1

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_clothing_and_other_keep_their_size_optional(self, _publish):
        lines = {
            "clothing": _product_line("clothing", subcategory="clothes"),
            "other": _product_line("other"),
        }
        for category, line in lines.items():
            with self.subTest(category=category):
                response = self.client.post(
                    reverse("parcels-delivery-v1-create"),
                    self._without(
                        self._canonical_payload(products=[line]),
                        "length_cm",
                        "width_cm",
                        "height_cm",
                    ),
                    format="json",
                )
                assert response.status_code == 201, response.data

        partial = self.client.post(
            reverse("parcels-delivery-v1-create"),
            self._without(
                self._canonical_payload(products=[lines["clothing"]]),
                "length_cm",
                "height_cm",
            ),
            format="json",
        )
        assert partial.status_code == 400
        assert "dimensions" in partial.data

    @staticmethod
    def _without(payload: dict, *fields: str) -> dict:
        for field in fields:
            payload.pop(field)
        return payload

    def test_a_documents_draft_quote_prices_at_the_policy_step(self):
        documents = self._draft_quote(
            products=[_product_line("documents", weight=None)]
        )
        weighted = self._draft_quote(
            products=[
                _product_line("other", weight=str(self._policy_weight_step()))
            ]
        )

        assert documents.status_code == 200, documents.data
        assert weighted.status_code == 200, weighted.data
        # Same price; the weight strings differ only in trailing zeros
        # (the policy step is 0.5, a posted "0.50" keeps two decimals).
        documents_data = dict(documents.data)
        weighted_data = dict(weighted.data)
        assert Decimal(documents_data.pop("actual_weight_kg")) == Decimal(
            weighted_data.pop("actual_weight_kg")
        ) == self._policy_weight_step()
        assert documents_data == weighted_data

    def test_a_documents_draft_quote_refuses_a_weight(self):
        response = self._draft_quote(
            products=[_product_line("documents", weight="2.50")]
        )

        assert response.status_code == 400
        assert (
            response.data["products"][0]["total_weight_kg"][0].code
            == "documents_have_no_weight"
        )

    def test_a_physical_draft_quote_still_needs_a_weight(self):
        response = self._draft_quote(products=[_product_line("other", weight=None)])

        assert response.status_code == 400
        assert (
            response.data["products"][0]["total_weight_kg"][0].code == "required"
        )

    def test_electronics_draft_quote_needs_its_size_and_the_box_is_rejected(self):
        response = self._draft_quote(
            products=[
                _product_line("electronics", subcategory="phones", weight="2.00")
            ]
        )
        assert response.status_code == 400
        assert response.data["dimensions"][0].code == "dimensions_required"
        assert response.data["dimensions"][0] == (
            "An electronics item needs its size: length, width and height."
        )

        response = self._draft_quote(
            products=[_product_line("small_box", weight="2.00")]
        )
        assert response.status_code == 400
        assert (
            response.data["products"][0]["category"][0].code == "invalid_category"
        )

    def test_a_clothing_draft_quote_without_size_is_priced(self):
        response = self._draft_quote(
            products=[
                _product_line("clothing", subcategory="clothes", weight="2.00")
            ]
        )

        assert response.status_code == 200, response.data

    def test_a_draft_quote_carries_the_weight_story(self):
        """S2: 2 kg measuring 40x30x25 cm prices as 5 kg at the 6,000 divisor."""

        response = self._draft_quote(
            products=[
                _product_line("electronics", subcategory="phones", weight="2.00")
            ],
            length_cm="40.00",
            width_cm="30.00",
            height_cm="25.00",
        )

        assert response.status_code == 200, response.data
        assert response.data["actual_weight_kg"] == "2.00"
        assert response.data["volumetric_weight_kg"] == "5.000"
        assert response.data["chargeable_weight_kg"] == "5.000"

    def test_model_and_database_refuse_a_request_without_its_places(self):
        with self.assertRaises(ValidationError):
            _create_v1_delivery(
                self.sender, self.pickup, self.delivery, pickup_place=None
            )

        valid = _create_v1_delivery(self.sender, self.pickup, self.delivery)
        for field in ("pickup_place", "delivery_place"):
            with self.subTest(field=field):
                with self.assertRaises(IntegrityError), transaction.atomic():
                    DeliveryRequest.objects.filter(pk=valid.pk).update(**{field: None})


class DeliveryV1PrivacyAndAuthorizationTests(APITestCase):
    def setUp(self):
        self.sender = _make_user("privacy-sender@example.com")
        self.traveler = _make_user("privacy-traveler@example.com")
        self.outsider = _make_user("privacy-outsider@example.com")
        self.pickup = place_for(
            _make_location(self.sender, city="Paris", suffix="Private")
        )
        self.delivery = place_for(
            _make_location(
                self.sender,
                city="Algiers",
                suffix="Recipient",
                country_code="DZ",
            )
        )
        self.open_request = _create_v1_delivery(
            self.sender,
            self.pickup,
            self.delivery,
        )
        self.targeted_request = _create_v1_delivery(
            self.sender,
            self.pickup,
            self.delivery,
            target_traveler=self.traveler,
        )

    def test_owner_receives_private_location_fields(self):
        response = _auth_client(self.sender).get(
            reverse("parcels-detail", args=[self.open_request.pk])
        )
        assert response.status_code == 200
        assert response.data["pickup_location"]["private_label"].startswith(
            "Apartment 4"
        )
        assert "latitude" in response.data["pickup_location"]
        assert "provider_metadata" in response.data["pickup_location"]

    def test_other_user_receives_only_coarse_location_fields(self):
        response = _auth_client(self.outsider).get(
            reverse("parcels-detail", args=[self.open_request.pk])
        )
        assert response.status_code == 200
        pickup = response.data["pickup_location"]
        assert pickup["public_label"] == "Paris"
        assert pickup["coarse_latitude"] == "48.850000"
        for exact_field in (
            "normalized_label",
            "private_label",
            "latitude",
            "longitude",
            "provider_place_id",
            "provider_metadata",
        ):
            assert exact_field not in pickup

    def test_only_owner_or_target_can_read_targeted_request(self):
        target_response = _auth_client(self.traveler).get(
            reverse("parcels-detail", args=[self.targeted_request.pk])
        )
        assert target_response.status_code == 200
        assert "private_label" not in target_response.data["pickup_location"]

        outsider_response = _auth_client(self.outsider).get(
            reverse("parcels-detail", args=[self.targeted_request.pk])
        )
        assert outsider_response.status_code == 403


class ParcelListTests(APITestCase):
    def setUp(self):
        self.user = _make_user()
        self.other = _make_user(email="other@example.com")
        self.client = _auth_client(self.user)

    def test_lists_only_mine(self):
        _current_delivery(self.user)
        _current_delivery(self.other)
        r = self.client.get(reverse("parcels-list"))
        assert r.status_code == 200
        assert len(r.data) == 1
        assert r.data[0]["sender_id"] == self.user.id


class ParcelCancelTests(APITestCase):
    def setUp(self):
        self.user = _make_user()
        self.other = _make_user(email="other@example.com")
        self.client = _auth_client(self.user)
        self.parcel = _current_delivery(self.user)

    @patch("apps.parcels.views.redis_bus.publish_after_commit")
    def test_owner_can_cancel_open(self, pub):
        r = self.client.post(reverse("parcels-cancel", args=[self.parcel.pk]))
        assert r.status_code == 200
        assert r.data["status"] == "cancelled"
        pub.assert_called_once()
        assert pub.call_args.args[0] == "parcel.cancelled"

    def test_non_owner_forbidden(self):
        c = _auth_client(self.other)
        r = c.post(reverse("parcels-cancel", args=[self.parcel.pk]))
        assert r.status_code == 403

    def test_cannot_cancel_delivered(self):
        self.parcel.status = ParcelRequest.Status.DELIVERED
        self.parcel.save(update_fields=["status"])
        r = self.client.post(reverse("parcels-cancel", args=[self.parcel.pk]))
        assert r.status_code == 409

    def test_404_for_unknown(self):
        r = self.client.post(reverse("parcels-cancel", args=[9999]))
        assert r.status_code == 404


class ParcelDetailTests(APITestCase):
    def setUp(self):
        self.user = _make_user()
        self.client = _auth_client(self.user)
        self.delivery = _current_delivery(self.user)

    def test_delivery_detail_carries_none_of_the_removed_fields(self):
        r = self.client.get(reverse("parcels-detail", args=[self.delivery.pk]))
        assert r.status_code == 200
        removed = {
            "origin",
            "destination",
            "pickup_city",
            "delivery_city",
            "weight_kg",
            "base_amount_dzd",
            "schema_version",
            "product_url",
            "store_name",
            "product_price_dzd",
        }
        assert removed.isdisjoint(r.data)
        assert r.data["pickup_place"]["id"] == self.delivery.pickup_place_id

    def test_404_for_unknown(self):
        r = self.client.get(reverse("parcels-detail", args=[9999]))
        assert r.status_code == 404


class ParcelMediaPrivacyTests(APITestCase):
    """Regression — media serializer must NOT leak storage bucket/object_key."""

    def setUp(self):
        self.user = _make_user("media-priv@example.com")
        self.client = _auth_client(self.user)
        self.delivery = _current_delivery(self.user)
        ParcelMedia.objects.create(
            parcel=self.delivery,
            bucket="parcels-private",
            object_key="users/42/some-uuid.jpg",
            content_type="image/jpeg",
            bytes=12345,
        )

    def test_detail_does_not_leak_storage_keys(self):
        r = self.client.get(reverse("parcels-detail", args=[self.delivery.pk]))
        assert r.status_code == 200
        assert r.data["media"], "expected media in response"
        m = r.data["media"][0]
        assert "bucket" not in m
        assert "object_key" not in m
        # but useful fields are still there
        assert m["content_type"] == "image/jpeg"
        assert m["bytes"] == 12345


