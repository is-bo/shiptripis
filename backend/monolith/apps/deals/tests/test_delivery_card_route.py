"""Delivery card route labels: cities on the Deal list, never exact points.

The Home "In progress" card and the Deliveries tab read `GET /api/deals`; a
list row now carries the two public city labels so the card can show the route
instead of the generic "Deliveries" title. The labels follow the card rule
(`apps.locations.city_names`): the catalogue place wins, an airport names the
city it serves, and a preferred meeting point — public or private — is never
the source.
"""

from __future__ import annotations

import json

import pytest

from django.db import connection
from django.test import Client, TestCase
from django.test.utils import CaptureQueriesContext
from rest_framework.test import APIClient

from apps.deals.serializers import _request_city
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.tests.factories import (
    make_location,
    pay_order_with_mock,
    ready_for_test_eur,
)
from apps.matching.tests.test_phase8dr_offer_locks import CanonicalOfferFixture
from apps.matching.v1_services import accept_offer
from apps.parcels.models import DeliveryRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


class DealCardRouteTests(CanonicalOfferFixture, TestCase):
    algerian_wilayas = True

    def setUp(self):
        enable_mock_rail()
        self.build_world()
        # An airport endpoint must still name the city it serves.
        self.request.pickup_place = self.cdg
        self.request.save(update_fields=["pickup_place"])
        self.traveler.is_email_verified = True
        self.traveler.save(update_fields=["is_email_verified"])
        ready_for_test_eur(self.traveler)
        offer = self.propose()
        self.deal = accept_offer(pending_offer=offer, actor=self.traveler).deal
        from apps.finance.models import PaymentOrder

        pay_order_with_mock(
            Client(),
            PaymentOrder.objects.get(
                deal=self.deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
            ),
        )
        self.deal.refresh_from_db()

    def _rows(self, user) -> list[dict]:
        response = client_for(user).get("/api/deals")
        assert response.status_code == 200, response.data
        return response.json()["results"]

    def test_both_parties_get_the_public_cities_on_the_list_row(self):
        for user in (self.sender, self.traveler):
            with self.subTest(user=user.email):
                [row] = self._rows(user)
                assert row["id"] == self.deal.pk
                assert row["pickup_city"] == "Paris"
                assert row["delivery_city"] == "Jijel"

    def test_a_preferred_point_never_enters_the_city_labels(self):
        secret = make_location(
            "Flat 4, 12 Rue Privée",
            "48.8566",
            "2.3522",
            country_code="FR",
        )
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            pickup_location=secret
        )

        [row] = self._rows(self.sender)

        assert row["pickup_city"] == "Paris"
        assert "pickup_location" not in row
        assert "delivery_location" not in row
        text = json.dumps(row)
        for leaked in (
            secret.public_label,
            secret.private_label,
            secret.normalized_label,
            "coarse_latitude",
            "latitude",
        ):
            assert leaked not in text

    def test_a_legacy_row_without_a_place_uses_its_coarse_public_label(self):
        location = make_location("Algiers", "36.7538", "3.0588")
        request = DeliveryRequest(
            pickup_place=None,
            pickup_location=location,
            delivery_place=None,
            delivery_location=None,
        )

        assert _request_city(request, "pickup_place", "pickup_location") == "Algiers"
        assert _request_city(request, "delivery_place", "delivery_location") == ""

    def test_airport_city_labels_cost_no_query_per_deal(self):
        sender = client_for(self.sender)

        def queries():
            with CaptureQueriesContext(connection) as captured:
                response = sender.get("/api/deals")
            assert response.status_code == 200, response.data
            return len(captured.captured_queries)

        queries()  # warm
        one = queries()
        journey, flight, drive = self._journey(self.traveler, origin=self.cdg)
        request = self._request(self.cdg, self.jijel, title="Second airport deal")
        offer = self.propose(
            delivery_request=request,
            journey=journey,
            start_leg_id=flight.pk,
            end_leg_id=drive.pk,
        )
        accept_offer(pending_offer=offer, actor=self.traveler)

        assert queries() == one
