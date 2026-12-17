"""O-01: a price is agreed only for a traveler who can be paid.

An offer is proposed at the request's fixed price. If the traveler has payout
methods, one of them must accept the currency the sender paid in: a EUR-paid
request needs an enabled EUR method, a DZD-paid request an enabled DZD method,
otherwise `payment_currency_not_accepted`. A traveler with no method yet is
not refused at propose; acceptance asks them to choose one
(`payout_preference_required`).
"""

from __future__ import annotations

import pytest

from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient

from apps.deals.models import Deal, DealLegAllocation
from apps.finance.models import PaymentOrder, TravelerPayoutMethod
from apps.finance.payout_profiles import set_preference
from apps.finance.tests.factories import (
    build_scenario,
    enable_test_chargily,
    pay_posting_in_full,
)
from apps.matching.models import Match, MatchEvent, Offer
from apps.parcels.models import ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PREFERENCE_REQUIRED = "payout_preference_required"
CURRENCY_NOT_ACCEPTED = "payment_currency_not_accepted"


class PayoutCurrencyGateTests(TestCase):
    prefix = "o01"

    def setUp(self):
        # The scenario factory gives the traveler an enabled EUR method while
        # the simulated Stripe rail and payout profiles are on.
        self.scenario = build_scenario(prefix=self.prefix)

    def client_for(self, user) -> APIClient:
        client = APIClient()
        client.force_authenticate(user=user)
        return client

    def disable_eur(self, traveler) -> None:
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler,
            currency="EUR",
            enabled=False,
            expected_revision=eur.revision,
        )

    def enable_dzd(self, traveler) -> None:
        enable_test_chargily()
        set_preference(
            actor=traveler,
            currency="DZD",
            enabled=True,
            expected_revision=0,
        )

    def propose(self, scenario, *, body: dict | None = None):
        return self.client_for(scenario.sender).post(
            reverse("matches-propose-v1"),
            {
                "parcel_id": scenario.delivery_request.pk,
                "journey_id": scenario.journey.pk,
                "start_leg_id": scenario.leg.pk,
                "end_leg_id": scenario.leg.pk,
                **(body or {}),
            },
            format="json",
        )

    def accept(self, actor, offer_id: int):
        return self.client_for(actor).post(
            reverse("offers-accept", args=[offer_id]), {}, format="json"
        )

    def assert_refused_currency(self, response) -> None:
        assert response.status_code == 409, response.data
        assert response.data["code"] == CURRENCY_NOT_ACCEPTED
        assert not Offer.objects.exists()
        assert not Match.objects.exists()
        assert not MatchEvent.objects.exists()

    def test_eur_paid_parcel_refuses_a_dzd_only_traveler_at_propose(self):
        self.disable_eur(self.scenario.traveler)
        self.enable_dzd(self.scenario.traveler)

        response = self.propose(self.scenario)

        self.assert_refused_currency(response)

    def test_dzd_paid_parcel_refuses_a_eur_only_traveler_at_propose(self):
        scenario = build_scenario(prefix=f"{self.prefix}-dzd", open_request=False)
        enable_test_chargily()
        pay_posting_in_full(scenario.delivery_request, provider="chargily")

        response = self.propose(scenario)

        self.assert_refused_currency(response)

    def test_dzd_paid_parcel_is_proposed_to_a_dzd_traveler(self):
        scenario = build_scenario(prefix=f"{self.prefix}-dzd-ok", open_request=False)
        enable_test_chargily()
        self.disable_eur(scenario.traveler)
        self.enable_dzd(scenario.traveler)
        pay_posting_in_full(scenario.delivery_request, provider="chargily")

        response = self.propose(scenario)

        assert response.status_code == 201, response.data
        assert Offer.objects.filter(pk=response.data["id"]).exists()

    def test_a_traveler_without_a_payout_currency_is_not_refused_at_propose(self):
        self.disable_eur(self.scenario.traveler)

        response = self.propose(self.scenario)

        assert response.status_code == 201, response.data
        assert Offer.objects.filter(pk=response.data["id"]).exists()

    def test_a_traveler_without_a_payout_currency_cannot_accept(self):
        offer = self.scenario.propose()
        self.disable_eur(self.scenario.traveler)

        response = self.accept(self.scenario.traveler, offer.pk)

        assert response.status_code == 409, response.data
        assert response.data["code"] == PREFERENCE_REQUIRED
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert Match.objects.get(pk=offer.match_id).status == Match.Status.PENDING
        self.scenario.delivery_request.refresh_from_db()
        assert self.scenario.delivery_request.status == ParcelRequest.Status.OPEN
        assert not Deal.objects.exists()
        assert not DealLegAllocation.objects.exists()
        assert not PaymentOrder.objects.filter(
            purpose=PaymentOrder.Purpose.DEAL_BALANCE
        ).exists()

    def test_replaying_an_acceptance_returns_its_deal_after_the_method_is_disabled(self):
        offer = self.scenario.propose()
        accepted = self.accept(self.scenario.traveler, offer.pk)
        assert accepted.status_code == 201, accepted.data
        self.disable_eur(self.scenario.traveler)

        replay = self.accept(self.scenario.traveler, offer.pk)

        assert replay.status_code == 200, replay.data
        assert replay.data["id"] == accepted.data["id"]
        assert Deal.objects.count() == 1
