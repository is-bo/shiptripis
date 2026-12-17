"""J6.3, fixed price: the request's pricing states the Boost-inclusive total.

What is being defended:

**The request's total is the Deal's total.** A €20.00 fixed reward with a €5.00
Boost owes €31.25, not €25.00. The request pricing publishes `chosen_terms` --
traveler total, Boost fee and the sender's Boost-inclusive total -- built by the
same functions an Offer projection and acceptance use, so request, Offer and
Deal state one set of numbers.

**A Boost never reprices what was paid.** The posting payment (`price`,
`payment`) stays the fixed reward plus fee; the Boost and its fee are the only
thing a sender can still owe after acceptance.

**Committed means frozen.** Once a Deal exists, the request's pricing reports the
Deal's terms, not the request's Boost column (which funding clears) or a later
Admin rate.
"""

from __future__ import annotations

import pytest

from django.test import TestCase
from django.urls import reverse

from apps.boosts.services import set_boost_intent
from apps.boosts.tests.test_j2_boost import set_boost_commission
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.tests.factories import build_scenario, pay_order_with_mock
from apps.matching.tests.test_phase_j61_offer_boost_projection import (
    TERMS_FIELDS,
    accept,
    client_for,
    confirmed,
    deal_balance_order,
    latest_offer,
    propose,
)


pytestmark = pytest.mark.usefixtures("simulated_stripe")

MONEY = (
    "traveler_reward_minor",
    "platform_fee_minor",
    "sender_total_minor",
    "boost_amount_minor",
    "boost_traveler_bonus_minor",
    "boost_platform_fee_minor",
    "traveler_total_minor",
    "sender_total_with_boost_minor",
)


def money(terms: dict) -> dict:
    return {field: terms[field] for field in MONEY}


def pricing(user, request_id: int):
    response = client_for(user).get(reverse("parcels-pricing", args=[request_id]))
    assert response.status_code == 200, response.data
    return response.data


def boost(scenario, amount: int) -> None:
    set_boost_intent(
        delivery_request_id=scenario.delivery_request.pk,
        actor_id=scenario.sender.pk,
        amount_eur_cents=amount,
    )


class SavedRequestTotalsTests(TestCase):
    def setUp(self):
        enable_mock_rail()
        self.scenario = build_scenario(prefix="j63t")

    def _pricing(self) -> dict:
        return pricing(self.scenario.sender, self.scenario.delivery_request.pk)

    def test_without_a_boost_the_total_is_the_paid_price(self):
        data = self._pricing()

        terms = data["chosen_terms"]
        assert terms["terms_status"] == "provisional"
        assert terms["currency"] == "EUR"
        assert terms["boost_economics_version"] == "additive_commission_v2"
        assert money(terms) == {
            "traveler_reward_minor": 2_000,
            "platform_fee_minor": 500,
            "sender_total_minor": 2_500,
            "boost_amount_minor": 0,
            "boost_traveler_bonus_minor": 0,
            "boost_platform_fee_minor": 0,
            "traveler_total_minor": 2_000,
            "sender_total_with_boost_minor": 2_500,
        }
        assert data["price"]["economics"]["sender_total_minor"] == 2_500
        assert data["payment"]["amount_eur_cents"] == 2_500
        assert data["payment"]["outstanding_eur_cents"] == 0

    def test_a_boost_is_in_both_totals_and_never_in_the_paid_price(self):
        boost(self.scenario, 500)
        data = self._pricing()

        assert money(data["chosen_terms"]) == {
            "traveler_reward_minor": 2_000,
            "platform_fee_minor": 500,
            "sender_total_minor": 2_500,
            "boost_amount_minor": 500,
            "boost_traveler_bonus_minor": 500,
            "boost_platform_fee_minor": 125,
            # the whole Boost goes to the Traveler
            "traveler_total_minor": 2_500,
            # 2000 + 500 + 500 + 125: the figure the Deal will freeze
            "sender_total_with_boost_minor": 3_125,
        }
        assert data["boost"]["boost_eur_cents"] == 500
        assert data["boost"]["total_offered_reward_eur_cents"] == 2_500
        # The posting payment is the fixed price alone.
        assert data["price"]["economics"]["sender_total_minor"] == 2_500
        assert data["payment"]["amount_eur_cents"] == 2_500

    def test_a_different_boost_rate_rounds_the_fee_up(self):
        set_boost_commission(1_500)
        boost(self.scenario, 777)

        terms = self._pricing()["chosen_terms"]
        # Base fee unchanged; Boost: ceil(777 x 15%) = ceil(116.55).
        assert terms["platform_fee_minor"] == 500
        assert terms["boost_platform_fee_minor"] == 117
        assert terms["traveler_total_minor"] == 2_000 + 777
        assert terms["sender_total_with_boost_minor"] == 2_000 + 500 + 777 + 117

    def test_changing_the_boost_moves_the_totals(self):
        totals = []
        for amount in (500, 1_000, 0):
            boost(self.scenario, amount)
            terms = self._pricing()["chosen_terms"]
            totals.append(
                (terms["traveler_total_minor"], terms["sender_total_with_boost_minor"])
            )
        assert totals == [(2_500, 3_125), (3_000, 3_750), (2_000, 2_500)]

    def test_an_admin_boost_rate_change_reaches_the_boost_fee_only(self):
        boost(self.scenario, 500)
        before = self._pricing()
        set_boost_commission(1_000)
        after = self._pricing()

        assert before["chosen_terms"]["boost_platform_fee_minor"] == 125
        assert after["chosen_terms"]["boost_platform_fee_minor"] == 50
        assert after["chosen_terms"]["sender_total_with_boost_minor"] == 3_050
        assert after["price"] == before["price"]


class RequestOfferDealConsistencyTests(TestCase):
    def test_request_offer_and_deal_state_one_set_of_numbers(self):
        enable_mock_rail()
        set_boost_commission(2_500)
        scenario = build_scenario(prefix="j63c")
        boost(scenario, 500)

        quoted = pricing(scenario.sender, scenario.delivery_request.pk)
        request_terms = quoted["chosen_terms"]
        assert request_terms["terms_status"] == "provisional"
        assert request_terms["traveler_total_minor"] == 2_500
        assert request_terms["sender_total_with_boost_minor"] == 3_125

        # Request -> proposed Offer: the fixed price, no reward chosen.
        offer = propose(scenario)
        for field in TERMS_FIELDS:
            assert offer[field] == request_terms[field], field
        assert offer["sender_total_minor"] == request_terms["sender_total_minor"]
        assert offer["platform_fee_minor"] == request_terms["platform_fee_minor"]

        # Offer -> Deal, funded from the posting payment except the Boost.
        shown = latest_offer(scenario.traveler, offer["match"])
        response = accept(scenario.traveler, shown["id"], **confirmed(shown))
        assert response.status_code == 201, response.data
        deal = Deal.objects.get(pk=response.data["id"])
        for field in TERMS_FIELDS:
            assert getattr(deal.terms, field) == request_terms[field], field
        balance = deal_balance_order(deal)
        assert (
            int(balance.amount_eur_cents)
            == request_terms["sender_total_with_boost_minor"]
        )
        assert int(balance.credited_eur_cents) == request_terms["sender_total_minor"]
        assert balance.outstanding_eur_cents == 625

        # Committed: the request pricing reports the frozen Deal, and a later
        # Admin rate change does not reach it.
        set_boost_commission(1_000)
        frozen = pricing(scenario.sender, scenario.delivery_request.pk)
        assert frozen["chosen_terms"]["terms_status"] == "frozen"
        assert money(frozen["chosen_terms"]) == money(request_terms)

        # Funding clears the request's Boost column; the frozen total stands.
        pay_order_with_mock(self.client, balance)
        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.boost_eur_cents == 0
        funded = pricing(scenario.sender, scenario.delivery_request.pk)
        assert funded["chosen_terms"]["terms_status"] == "frozen"
        assert money(funded["chosen_terms"]) == money(request_terms)

    def test_a_rate_change_before_commitment_moves_request_offer_and_deal_together(
        self,
    ):
        enable_mock_rail()
        scenario = build_scenario(prefix="j63r")
        boost(scenario, 800)
        match_id = propose(scenario)["match"]
        set_boost_commission(1_000)

        request_terms = pricing(scenario.sender, scenario.delivery_request.pk)[
            "chosen_terms"
        ]
        shown = latest_offer(scenario.traveler, match_id)
        assert request_terms["boost_platform_fee_minor"] == 80
        for field in TERMS_FIELDS:
            assert shown[field] == request_terms[field], field

        response = accept(scenario.traveler, shown["id"], **confirmed(shown))
        assert response.status_code == 201, response.data
        terms = Deal.objects.get().terms
        assert (
            terms.sender_total_with_boost_minor
            == request_terms["sender_total_with_boost_minor"]
        )

    def test_pricing_is_the_senders_alone(self):
        scenario = build_scenario(prefix="j63a")
        for user in (scenario.traveler, scenario.outsider):
            response = client_for(user).get(
                reverse("parcels-pricing", args=[scenario.delivery_request.pk])
            )
            assert response.status_code == 403
