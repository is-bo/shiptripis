"""Who may open a trip, a price check and an address (2026-12-23)."""

from __future__ import annotations

import pytest
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.blocks import block, unblock
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import fund_scenario
from apps.finance.tests.factories import build_scenario
from apps.trips.models import Journey

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


class TripPrivacyTests(TestCase):
    def setUp(self):
        self.world = build_scenario(prefix="trip-privacy")
        self.journey = self.world.journey
        self.sender = client_for(self.world.sender)
        self.body = {
            "parcel_id": self.world.delivery_request.pk,
            "journey_id": self.journey.pk,
        }
        self.leg = {"start_leg_id": self.world.leg.pk, "end_leg_id": self.world.leg.pk}

    def quote(self):
        return self.sender.post("/api/matches/quote", self.body, format="json")

    def test_a_price_check_answers_only_for_a_trip_the_sender_could_find(self):
        assert self.quote().status_code == 200
        found = Journey.objects.filter(pk=self.journey.pk)
        for hidden in (
            {"status": Journey.Status.DRAFT},
            {"status": Journey.Status.CANCELLED},
            {"status": Journey.Status.ACTIVE, "paused_at": timezone.now()},
        ):
            found.update(**hidden)
            assert self.quote().status_code == 404, hidden

    def test_a_proposal_to_a_closed_trip_says_nothing_about_it(self):
        for status in (Journey.Status.DRAFT, Journey.Status.CANCELLED):
            Journey.objects.filter(pk=self.journey.pk).update(status=status)
            response = self.sender.post(
                "/api/matches/propose", {**self.body, **self.leg}, format="json"
            )
            assert response.status_code == 409, response.data
            assert response.data["code"] == "journey_not_active"
            assert not response.data.get("rejection_codes")

    def test_a_block_either_way_hides_the_trip_its_price_and_its_reviews(self):
        traveler, sender = self.world.traveler, self.world.sender
        pages = (
            f"/api/journeys/{self.journey.pk}",
            f"/api/discovery/trips/{self.journey.pk}/reviews",
        )
        for blocker, blocked in ((traveler, sender), (sender, traveler)):
            assert self.sender.get(pages[0]).status_code == 200
            block(blocker=blocker, blocked_id=blocked.pk)
            for url in pages:
                assert self.sender.get(url).status_code == 404, url
            assert self.quote().status_code == 404
            assert client_for(traveler).get(pages[0]).status_code == 200
            unblock(blocker=blocker, blocked_id=blocked.pk)


class AddressAfterADealTests(TestCase):
    def test_the_traveler_reads_the_exact_address_only_while_the_deal_stands(self):
        world = fund_scenario(self.client, prefix="address-after")
        url = f"/api/parcels/{world.delivery_request.pk}"
        traveler = client_for(world.traveler)

        assert "private_label" in traveler.get(url).data["pickup_location"]
        for status in (
            Deal.Status.CANCELLED,
            Deal.Status.REFUNDED,
            Deal.Status.PARTIALLY_REFUNDED,
        ):
            Deal.objects.filter(pk=world.deal.pk).update(status=status)
            answer = traveler.get(url)
            assert answer.status_code == 200
            for end in ("pickup_location", "delivery_location"):
                assert "private_label" not in answer.data[end], (status, end)
        assert "private_label" in client_for(world.sender).get(url).data["pickup_location"]
