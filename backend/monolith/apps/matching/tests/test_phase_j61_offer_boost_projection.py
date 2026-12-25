"""J6.1 — an Offer publishes its Boost economics, and acceptance commits them.

What is being defended, in the order a Traveler meets it:

**The figure shown is the figure frozen.** A pending offer publishes what
accepting it right now would commit, built through the same functions acceptance
uses. An accepted offer publishes its Deal's frozen terms and nothing else. Each
party reads its own side only: the Traveler what they are paid, the sender what
they pay, and nobody Wassla's fee (the owner's rule of 2026-12-25).

**A race ends in a refusal, never a silent substitution.** The sender may change
their Boost while an offer is open. The acceptor echoes the totals they read;
if those no longer match what would commit, nothing commits and the acceptor is
told. Traveler sees €35 then the Deal freezes €30 is not a reachable state, and
neither is the reverse.

**The old fields keep their meaning.** `traveler_reward_minor` is still the base
reward, read by the Traveler, and `sender_total_minor` is still what the sender
pays before any Boost, read by the sender.

**Nothing is invented.** An offer that was countered, declined, withdrawn or
expired never had a Boost recorded on it, so it publishes none.

J2 economics are unchanged: acceptance still freezes the same `DealTermsSnapshot`
and still creates the same balance order. `apps/boosts/tests/test_j2_boost.py`
and the H5 regression are the gate for that.
"""

from __future__ import annotations

import pytest

from django.db import connection
from django.test import TestCase
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from rest_framework.test import APIClient

from apps.finance.tests.factories import pay_boost
from apps.boosts.tests.test_j2_boost import set_boost_commission
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.tests.factories import (
    build_scenario,
    pay_posting_in_full,
)
from apps.matching.models import Match, Offer
from apps.matching.offer_economics import OfferEconomicsReader, PROJECTION_FIELDS
from apps.parcels.models import DeliveryRequest, ParcelRequest


pytestmark = pytest.mark.usefixtures("simulated_stripe")

TRAVELER_TERMS_FIELDS = (
    "boost_amount_minor",
    "boost_traveler_bonus_minor",
    "traveler_total_minor",
)


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def set_boost(scenario, amount: int) -> None:
    pay_boost(
        delivery_request_id=scenario.delivery_request.pk,
        actor_id=scenario.sender.pk,
        amount_eur_cents=amount,
    )


def propose(scenario) -> dict:
    response = client_for(scenario.sender).post(
        reverse("matches-propose-v1"),
        {
            "parcel_id": scenario.delivery_request.pk,
            "journey_id": scenario.journey.pk,
            "start_leg_id": scenario.leg.pk,
            "end_leg_id": scenario.leg.pk,
        },
        format="json",
    )
    assert response.status_code == 201, response.data
    return response.data


def latest_offer(user, match_id: int) -> dict:
    response = client_for(user).get(reverse("matches-detail", args=[match_id]))
    assert response.status_code == 200, response.data
    return response.data["latest_offer"]


def accept(user, offer_id: int, **shown):
    return client_for(user).post(
        reverse("offers-accept", args=[offer_id]), shown, format="json"
    )


def projection(offer: dict) -> dict:
    """The projected fields this offer's reader was given."""

    return {field: offer[field] for field in PROJECTION_FIELDS if field in offer}


def confirmed(offer: dict) -> dict:
    """The one total the acceptor was shown, echoed back."""

    fields = {"traveler_total_minor", "sender_total_with_boost_minor"} & set(offer)
    assert len(fields) == 1, fields
    return {field: offer[field] for field in fields}


class OfferProjectionContractTests(TestCase):
    def test_zero_boost_total_is_the_base_and_old_fields_keep_their_meaning(self):
        scenario = build_scenario(prefix="j61z")
        offer = propose(scenario)

        assert offer["sender_total_minor"] == 2_500
        assert projection(offer) == {
            "boost_terms_status": "provisional",
            "boost_economics_version": "additive_commission_v2",
            "sender_total_with_boost_minor": 2_500,
        }
        shown = latest_offer(scenario.traveler, offer["match"])
        assert shown["traveler_reward_minor"] == 2_000
        assert projection(shown) == {
            "boost_terms_status": "provisional",
            "boost_economics_version": "additive_commission_v2",
            "boost_amount_minor": 0,
            "boost_traveler_bonus_minor": 0,
            "traveler_total_minor": 2_000,
        }

    def test_each_party_reads_its_own_side_of_a_boost_and_no_one_else_reads_any(self):
        scenario = build_scenario(prefix="j61p")
        set_boost(scenario, 800)

        proposed = propose(scenario)
        match_id = proposed["match"]

        common = {
            "boost_terms_status": "provisional",
            "boost_economics_version": "additive_commission_v2",
        }
        by_party = (
            # base 2000 + base fee 500 + Boost 800 + Boost fee 200
            (scenario.sender, {**common, "sender_total_with_boost_minor": 3_500}),
            (
                scenario.traveler,
                {
                    **common,
                    "boost_amount_minor": 800,
                    "boost_traveler_bonus_minor": 800,
                    # base 2000 + the whole Boost
                    "traveler_total_minor": 2_800,
                },
            ),
        )
        assert projection(proposed) == by_party[0][1]
        # The base fields are untouched by the Boost.
        assert proposed["sender_total_minor"] == 2_500
        assert latest_offer(scenario.traveler, match_id)["traveler_reward_minor"] == 2_000

        for party, expected in by_party:
            assert projection(latest_offer(party, match_id)) == expected
            listed = client_for(party).get(reverse("matches-offers", args=[match_id]))
            assert listed.status_code == 200
            assert projection(listed.data[0]) == expected
            matches = client_for(party).get(reverse("matches-list"))
            assert projection(matches.data[0]["latest_offer"]) == expected

        outsider = client_for(scenario.outsider)
        assert (
            outsider.get(reverse("matches-detail", args=[match_id])).status_code
            == 403
        )
        assert (
            outsider.get(reverse("matches-offers", args=[match_id])).status_code
            == 403
        )
        assert outsider.get(reverse("matches-list")).data == []
        assert accept(scenario.outsider, proposed["id"]).status_code == 403
        assert not Deal.objects.exists()


class OfferProjectionLifecycleTests(TestCase):
    def test_the_total_follows_a_boost_edit_until_acceptance_freezes_it(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j61l")
        set_boost(scenario, 800)
        match_id = propose(scenario)["match"]
        assert latest_offer(scenario.traveler, match_id)["traveler_total_minor"] == 2_800

        # Provisional means exactly this: the sender's Boost is still theirs.
        set_boost(scenario, 1_000)
        shown = latest_offer(scenario.traveler, match_id)
        assert shown["boost_terms_status"] == "provisional"
        assert shown["traveler_total_minor"] == 3_000
        paying = latest_offer(scenario.sender, match_id)
        assert paying["sender_total_with_boost_minor"] == 3_750

        response = accept(scenario.traveler, shown["id"], **confirmed(shown))
        assert response.status_code == 201, response.data
        deal = Deal.objects.get(pk=response.data["id"])
        terms = deal.terms
        assert terms.boost_amount_minor == 1_000
        assert terms.traveler_total_minor == 3_000
        assert terms.sender_total_with_boost_minor == 3_750
        assert scenario_balance(deal) == 3_750

        frozen = latest_offer(scenario.traveler, match_id)
        assert frozen["boost_terms_status"] == "frozen"
        # The accepted offer and the Deal it became state one set of numbers.
        for field in TRAVELER_TERMS_FIELDS:
            assert frozen[field] == response.data["terms"][field], field
        assert (
            latest_offer(scenario.sender, match_id)["sender_total_with_boost_minor"]
            == terms.sender_total_with_boost_minor
        )

        # Funding clears the request's Boost column. The accepted offer still
        # reads its Deal, never the request.
        assert deal_balance_order(deal).outstanding_eur_cents == 0
        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.boost_eur_cents == 0
        after_funding = latest_offer(scenario.traveler, match_id)
        assert after_funding["boost_amount_minor"] == 1_000
        assert after_funding["traveler_total_minor"] == 3_000

    def test_a_paid_increase_after_the_read_refuses_and_commits_nothing(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j61r")
        set_boost(scenario, 800)
        match_id = propose(scenario)["match"]
        shown = latest_offer(scenario.traveler, match_id)
        assert shown["traveler_total_minor"] == 2_800

        set_boost(scenario, 1_000)
        refused = accept(scenario.traveler, shown["id"], **confirmed(shown))
        assert refused.status_code == 409, refused.data
        assert refused.data["code"] == "offer_economics_changed"
        assert refused.data["current_economics"] == {"traveler_total_minor": 3_000}

        # Nothing committed: no Deal, request still open, Boost still editable.
        assert not Deal.objects.exists()
        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.status == ParcelRequest.Status.OPEN
        assert Offer.objects.get(pk=shown["id"]).status == Offer.Status.PENDING
        set_boost(scenario, 1_100)

        reread = latest_offer(scenario.traveler, match_id)
        assert reread["traveler_total_minor"] == 3_100
        response = accept(scenario.traveler, reread["id"], **confirmed(reread))
        assert response.status_code == 201, response.data
        assert Deal.objects.get().terms.traveler_total_minor == 3_100

    def test_a_boost_added_after_the_read_refuses_the_other_way_too(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j61a")
        match_id = propose(scenario)["match"]
        shown = latest_offer(scenario.traveler, match_id)
        assert shown["traveler_total_minor"] == 2_000

        set_boost(scenario, 500)
        refused = accept(scenario.traveler, shown["id"], **confirmed(shown))
        assert refused.status_code == 409, refused.data
        assert refused.data["code"] == "offer_economics_changed"
        assert not Deal.objects.exists()

    def test_a_rate_change_never_reprices_a_paid_sender_total(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j61c")
        set_boost(scenario, 800)
        match_id = propose(scenario)["match"]
        shown = latest_offer(scenario.traveler, match_id)
        paid = latest_offer(scenario.sender, match_id)
        assert paid["sender_total_with_boost_minor"] == 3_500

        set_boost_commission(1_000)
        assert latest_offer(scenario.sender, match_id) == paid
        response = accept(scenario.traveler, shown["id"], **confirmed(shown))
        assert response.status_code == 201, response.data
        assert Deal.objects.get().terms.sender_total_with_boost_minor == 3_500

    def test_the_other_sides_total_cannot_be_found_by_guessing(self):
        """A refusal that depended on the sender's total would confirm a guess."""

        enable_mock_rail()
        scenario = build_scenario(prefix="j61x")
        set_boost(scenario, 800)
        match_id = propose(scenario)["match"]
        shown = latest_offer(scenario.traveler, match_id)

        answers = []
        for guess in (1, 3_500):
            refused = accept(
                scenario.traveler, shown["id"],
                traveler_total_minor=1, sender_total_with_boost_minor=guess,
            )
            assert refused.status_code == 409
            assert refused.data["current_economics"] == {"traveler_total_minor": 2_800}
            answers.append(refused.data)
        assert answers[0] == answers[1]
        response = accept(
            scenario.traveler, shown["id"],
            **confirmed(shown), sender_total_with_boost_minor=1,
        )
        assert response.status_code == 201, response.data

    def test_an_unconfirmed_accept_works_without_a_boost_but_not_with_one(self):
        enable_mock_rail()
        plain = build_scenario(prefix="j61n")
        plain_match = propose(plain)["match"]
        plain_offer = latest_offer(plain.traveler, plain_match)
        # A client that predates J6.1 rendered the base reward, which is the
        # whole reward when there is no Boost. It keeps working.
        first = accept(plain.traveler, plain_offer["id"])
        assert first.status_code == 201, first.data
        # An idempotent replay returns the same Deal, whatever it echoes.
        replay = accept(plain.traveler, plain_offer["id"], traveler_total_minor=1)
        assert replay.status_code == 200
        assert replay.data["id"] == first.data["id"]

        boosted = build_scenario(prefix="j61b")
        set_boost(boosted, 800)
        boosted_match = propose(boosted)["match"]
        boosted_offer = latest_offer(boosted.traveler, boosted_match)
        # The same client would have shown €20.00 for an offer that pays €28.00.
        refused = accept(boosted.traveler, boosted_offer["id"])
        assert refused.status_code == 409, refused.data
        assert refused.data["code"] == "offer_economics_confirmation_required"
        assert refused.data["current_economics"] == {"traveler_total_minor": 2_800}
        assert not Deal.objects.filter(delivery_request=boosted.delivery_request)

        invalid = accept(boosted.traveler, boosted_offer["id"], traveler_total_minor=-1)
        assert invalid.status_code == 400


class HistoricalOfferProjectionTests(TestCase):
    def test_closed_offers_publish_no_invented_boost(self):
        scenario = build_scenario(prefix="j61h")
        set_boost(scenario, 800)
        proposed = propose(scenario)

        declined = client_for(scenario.traveler).post(
            reverse("offers-decline", args=[proposed["id"]]), format="json"
        )
        assert declined.status_code == 200, declined.data
        assert declined.data["status"] == "declined"
        assert declined.data["boost_terms_status"] == "unavailable"
        assert all(
            value is None
            for field, value in projection(declined.data).items()
            if field != "boost_terms_status"
        )
        # The base economics that were frozen on the row are still there.
        assert declined.data["traveler_reward_minor"] == 2_000
        closed = latest_offer(scenario.sender, proposed["match"])
        assert closed["boost_terms_status"] == "unavailable"
        assert closed["sender_total_with_boost_minor"] is None
        assert closed["sender_total_minor"] == 2_500

    def test_a_legacy_dzd_offer_publishes_no_boost(self):
        scenario = build_scenario(prefix="j61d")
        offer = Offer(
            economics_version=Offer.EconomicsVersion.LEGACY_DZD,
            currency=Offer.Currency.DZD,
            status=Offer.Status.PENDING,
            base_amount_dzd=150_000,
        )
        match = Match(
            parcel=scenario.delivery_request.parcelrequest_ptr,
            status=Match.Status.PENDING,
        )
        result = OfferEconomicsReader().project(offer, match)
        assert result["boost_terms_status"] == "unavailable"
        assert result["traveler_total_minor"] is None


class OfferProjectionQueryCostTests(TestCase):
    def test_the_match_list_projects_many_negotiations_at_constant_cost(self):
        scenario = build_scenario(prefix="j61q")
        set_boost(scenario, 800)
        propose(scenario)
        client = client_for(scenario.sender)
        client.get(reverse("matches-list"))
        with CaptureQueriesContext(connection) as one:
            assert len(client.get(reverse("matches-list")).data) == 1

        for index in range(3):
            request = copy_request(scenario.delivery_request)
            pay_boost(
                delivery_request_id=request.pk,
                actor_id=scenario.sender.pk,
                amount_eur_cents=500 + index,
            )
            scenario.delivery_request = request
            propose(scenario)
        with CaptureQueriesContext(connection) as four:
            listed = client.get(reverse("matches-list")).data
        assert len(listed) == 4
        # 2500 for the delivery, plus each Boost and its 25%, rounded up.
        assert {
            row["latest_offer"]["sender_total_with_boost_minor"] for row in listed
        } == {3_500, 3_125, 3_127, 3_128}
        assert len(four) == len(one), [q["sql"] for q in four.captured_queries]


def deal_balance_order(deal):
    from apps.finance.models import PaymentOrder

    return PaymentOrder.objects.get(
        deal=deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
    )


def scenario_balance(deal) -> int:
    return int(deal_balance_order(deal).amount_eur_cents)


def copy_request(source: DeliveryRequest) -> DeliveryRequest:
    """A second open request on the same corridor, for list-cost measurements."""

    values = {}
    for field in DeliveryRequest._meta.concrete_fields:
        if (
            field.primary_key
            or field.name == "parcelrequest_ptr"
            or getattr(field, "auto_now", False)
            or getattr(field, "auto_now_add", False)
        ):
            continue
        values[field.attname] = getattr(source, field.attname)
    values["boost_eur_cents"] = 0
    values["ranking_boost_weight"] = 0
    values["ranking_boost_expires_at"] = None
    values["status"] = ParcelRequest.Status.AWAITING_DEPOSIT
    request = DeliveryRequest.objects.create(**values)
    pay_posting_in_full(request)
    request.refresh_from_db()
    return request
