"""Whoever may open a parcel reads each product line's description (owner, 2026-12-21).

Guests and public surfaces do not, the declared value stays the sender's, and
proof files stay private to staff.
"""

from __future__ import annotations

import json

import pytest
from django.core.serializers.json import DjangoJSONEncoder
from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.blocks import block
from apps.discovery.tests.support import DiscoveryWorld, client_for
from apps.finance.tests.test_guest_payment import GuestPaymentTestCase
from apps.matching.v1_services import accept_offer
from apps.parcels.models import DeliveryRequest, ParcelProof, ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

SECRET = "Blue phone, boxed, IMEI 356938035643809"
PHONES = {"en": "Phones", "fr": "Téléphones", "ar": "هواتف"}
ELECTRONICS = {"en": "Electronics", "fr": "Électronique", "ar": "إلكترونيات"}
DOCUMENTS = {"en": "Documents", "fr": "Documents", "ar": "وثائق"}

#: The stored snapshot, declared values included.
STORED = [
    {
        "category": "electronics",
        "category_labels": ELECTRONICS,
        "subcategory": "phones",
        "subcategory_labels": PHONES,
        "description": SECRET,
        "quantity": 2,
        "total_weight_kg": "1.50",
        "total_value_eur_cents": 123_456,
    },
    {
        "category": "documents",
        "category_labels": DOCUMENTS,
        "subcategory": None,
        "subcategory_labels": None,
        "quantity": 1,
        "total_weight_kg": None,
        "total_value_eur_cents": 654_321,
    },
]
#: What anyone but the sender reads.
LINES = [
    {
        "category": "electronics",
        "category_labels": ELECTRONICS,
        "subcategory": "phones",
        "subcategory_labels": PHONES,
        "description": SECRET,
        "quantity": 2,
        "total_weight_kg": "1.50",
    },
    {
        "category": "documents",
        "category_labels": DOCUMENTS,
        "subcategory": None,
        "subcategory_labels": None,
        "description": "",
        "quantity": 1,
        "total_weight_kg": None,
    },
]

PROOF_ID = 987_654_321
PROOF_VALUES = (str(PROOF_ID), "Upload the receipt 4711", "bucket-4711", "object-4711")


def _keys(value):
    if isinstance(value, dict):
        for key, child in value.items():
            yield key
            yield from _keys(child)
    elif isinstance(value, list):
        for item in value:
            yield from _keys(item)


def _body(response) -> str:
    return json.dumps(response.data, cls=DjangoJSONEncoder, ensure_ascii=False)


class TravelerProductLinesTests(DiscoveryWorld, TestCase):
    def setUp(self):
        self.build_discovery_world()
        DeliveryRequest.objects.filter(pk=self.request.pk).update(products=STORED)
        # Re-read: an instance loaded before the update would refuse a later save.
        self.request = DeliveryRequest.objects.get(pk=self.request.pk)
        ParcelProof.objects.create(
            pk=PROOF_ID,
            owner=self.sender,
            parcel_id=self.request.pk,
            line_index=0,
            prompt={"en": "Upload the receipt 4711"},
            bucket="bucket-4711",
            object_key="object-4711",
            mime_type="image/jpeg",
        )
        self.detail_url = reverse("parcels-detail", args=[self.request.pk])

    def assert_no_proof(self, response):
        body = _body(response)
        for value in PROOF_VALUES:
            self.assertNotIn(value, body)
        self.assertEqual([k for k in _keys(response.data) if "proof" in k], [])

    def test_a_traveler_reading_an_open_parcel_gets_the_lines_without_values(self):
        reader = self.new_traveler("lines-reader@example.com")

        response = client_for(reader).get(self.detail_url)

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["products"], LINES)
        for key in ("declared_value_eur_cents", "tracking_number", "requires_approval"):
            self.assertNotIn(key, response.data)
        self.assert_no_proof(response)

    def test_a_proposal_shows_the_lines_before_accepting(self):
        offer = self.propose()

        response = client_for(self.traveler).get(
            reverse("matches-detail", args=[offer.match_id])
        )

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["parcel"]["products"], LINES)
        self.assertNotIn("total_value_eur_cents", _body(response))
        self.assert_no_proof(response)

    def test_the_deal_detail_has_the_lines_and_the_list_row_does_not(self):
        deal = accept_offer(pending_offer=self.propose(), actor=self.traveler).deal
        card = {"title": "Canonical request", "category": "documents", "weight_kg": "2.00"}

        for viewer in (self.traveler, self.sender):
            with self.subTest(viewer=viewer):
                detail = client_for(viewer).get(reverse("deals-detail", args=[deal.pk]))
                self.assertEqual(detail.status_code, 200, detail.data)
                self.assertEqual(detail.data["parcel"], {**card, "products": LINES})
                self.assertNotIn("total_value_eur_cents", _body(detail))
                self.assert_no_proof(detail)

                listed = client_for(viewer).get(reverse("deals-list"))
                self.assertEqual(listed.status_code, 200, listed.data)
                self.assertEqual(
                    listed.data["results"][0]["parcel"], {**card, "item_photo_media_id": None}
                )
                self.assertNotIn(SECRET, _body(listed))

    def test_a_parcel_awaiting_approval_or_rejected_stays_unreadable(self):
        reader = self.new_traveler("lines-approval@example.com")
        for status, flagged in (
            (ParcelRequest.Status.PENDING_APPROVAL, True),
            (ParcelRequest.Status.REJECTED, True),
            (ParcelRequest.Status.AWAITING_DEPOSIT, True),
        ):
            with self.subTest(status=status):
                ParcelRequest.objects.filter(pk=self.request.pk).update(
                    status=status, requires_approval=flagged
                )
                response = client_for(reader).get(self.detail_url)
                self.assertEqual(response.status_code, 403)
                self.assertEqual(response.data, {"detail": "This request is not available."})

    def test_blocked_unrelated_and_signed_out_viewers_are_refused(self):
        signed_out = APIClient().get(self.detail_url)
        self.assertEqual(signed_out.status_code, 401)
        self.assertNotIn(SECRET, _body(signed_out))

        blocked = self.new_traveler("lines-blocked@example.com")
        block(blocker=self.sender, blocked_id=blocked.pk)
        self.assertEqual(client_for(blocked).get(self.detail_url).status_code, 403)

        # Once a traveler holds the parcel, an unrelated member may not open it.
        accept_offer(pending_offer=self.propose(), actor=self.traveler)
        self.assertEqual(client_for(self.other).get(self.detail_url).status_code, 403)

    def test_no_public_surface_carries_a_description(self):
        self.opt_in(self.sender)
        profile = self.sender.public_profile
        urls = (
            reverse("discovery-requests"),
            reverse("discovery-person", args=[profile.public_id]),
        )

        for viewer, client in (("guest", APIClient()), ("member", client_for(self.other))):
            for url in urls:
                with self.subTest(viewer=viewer, url=url):
                    response = client.get(url)
                    self.assertEqual(response.status_code, 200, response.data)
                    body = _body(response)
                    # The parcel is on the page, so an absence means something.
                    self.assertIn("Canonical request", body)
                    for forbidden in (SECRET, '"description"', '"products"'):
                        self.assertNotIn(forbidden, body)


class GuestPayerProductLinesTests(GuestPaymentTestCase):
    def test_the_guest_payment_data_and_page_carry_no_product_line(self):
        DeliveryRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            products=STORED
        )

        data = self.guest.get(reverse("finance-guest-payment", args=[self.token]))

        self.assertEqual(data.status_code, 200, data.data)
        body = _body(data)
        self.assertNotIn(SECRET, body)
        self.assertNotIn('"products"', body)
        # This payload's own `description` is the platform's wording for the payment.
        self.assertNotIn("Blue phone", data.data["description"])

        page = self.guest.get(reverse("payment-guest-page", args=[self.token]))
        self.assertEqual(page.status_code, 200)
        self.assertNotIn("Blue phone", page.content.decode())
