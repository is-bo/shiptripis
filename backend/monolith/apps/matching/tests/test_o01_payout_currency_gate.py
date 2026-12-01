"""O-01: a price is agreed only for a traveler who can be paid.

When payout profiles are on, a traveler with no enabled payout method may not
counter and no offer may be accepted for them: the server refuses with the code
the finance preflight already uses, so the client maps one code and the sender
never sees an Accept that fails later for something only the traveler can fix.
The sender's own proposals and counters are never refused by this rule, and
nothing changes while the profiles switch is off.
"""

from __future__ import annotations

import pytest

from django.test import TestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

from apps.deals.models import Deal, DealLegAllocation
from apps.finance.models import PaymentOrder, TravelerPayoutMethod
from apps.finance.payout_profiles import set_preference
from apps.finance.tests.factories import build_scenario
from apps.matching.models import Match, MatchEvent, Offer
from apps.parcels.models import ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PREFERENCE_REQUIRED = "payout_preference_required"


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

    def counter(self, actor, offer_id: int, reward_eur_cents: int = 2_400):
        return self.client_for(actor).post(
            reverse("offers-counter-v1", args=[offer_id]),
            {"traveler_reward_eur_cents": reward_eur_cents},
            format="json",
        )

    def accept(self, actor, offer_id: int):
        return self.client_for(actor).post(
            reverse("offers-accept", args=[offer_id]), {}, format="json"
        )

    def test_a_traveler_without_a_payout_currency_cannot_counter(self):
        offer = self.scenario.propose()
        self.disable_eur(self.scenario.traveler)
        offers_before = Offer.objects.count()
        events_before = MatchEvent.objects.count()

        response = self.counter(self.scenario.traveler, offer.pk)

        assert response.status_code == 409, response.data
        assert response.data["code"] == PREFERENCE_REQUIRED
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert Offer.objects.count() == offers_before
        assert MatchEvent.objects.count() == events_before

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

    def test_the_sender_cannot_accept_a_counter_after_the_traveler_disables_the_method(
        self,
    ):
        offer = self.scenario.propose()
        countered = self.counter(self.scenario.traveler, offer.pk)
        assert countered.status_code == 201, countered.data
        self.disable_eur(self.scenario.traveler)

        response = self.accept(self.scenario.sender, countered.data["id"])

        assert response.status_code == 409, response.data
        assert response.data["code"] == PREFERENCE_REQUIRED
        assert Offer.objects.get(pk=countered.data["id"]).status == Offer.Status.PENDING
        assert not Deal.objects.exists()

    def test_the_sender_may_still_counter_without_a_payout_currency(self):
        offer = self.scenario.propose()
        countered = self.counter(self.scenario.traveler, offer.pk)
        assert countered.status_code == 201, countered.data
        self.disable_eur(self.scenario.traveler)

        response = self.counter(
            self.scenario.sender, countered.data["id"], reward_eur_cents=2_600
        )

        assert response.status_code == 201, response.data
        assert Offer.objects.get(pk=response.data["id"]).proposed_by == (
            Offer.ProposedBy.SENDER
        )

    def test_profiles_off_leave_the_rule_off(self):
        with override_settings(PAYOUT_PROFILES_ENABLED=False):
            scenario = build_scenario(prefix=f"{self.prefix}-off")
            assert not TravelerPayoutMethod.objects.filter(traveler=scenario.traveler).exists()
            offer = scenario.propose()
            countered = self.counter(scenario.traveler, offer.pk)
            assert countered.status_code == 201, countered.data
            accepted = self.accept(scenario.sender, countered.data["id"])

        assert accepted.status_code == 201, accepted.data
        assert Deal.objects.filter(pk=accepted.data["id"]).exists()

    def test_replaying_an_acceptance_returns_its_deal_after_the_method_is_disabled(self):
        offer = self.scenario.propose()
        accepted = self.accept(self.scenario.traveler, offer.pk)
        assert accepted.status_code == 201, accepted.data
        self.disable_eur(self.scenario.traveler)

        replay = self.accept(self.scenario.traveler, offer.pk)

        assert replay.status_code == 200, replay.data
        assert replay.data["id"] == accepted.data["id"]
        assert Deal.objects.count() == 1

    def test_a_traveler_with_a_payout_currency_can_counter_and_be_accepted(self):
        offer = self.scenario.propose()
        countered = self.counter(self.scenario.traveler, offer.pk)
        assert countered.status_code == 201, countered.data

        accepted = self.accept(self.scenario.sender, countered.data["id"])

        assert accepted.status_code == 201, accepted.data
        assert Deal.objects.filter(pk=accepted.data["id"]).exists()
