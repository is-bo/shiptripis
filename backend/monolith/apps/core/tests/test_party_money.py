"""The sender reads only what they pay, the traveler only what they are paid.

The owner's rule of 2026-12-25. Nobody but staff reads Wassla's fee, nor a figure
of the other side's it could be worked out from. The sweep calls every member
read the URLconf has, at each stage of a delivery, and looks for the forbidden
amounts themselves, so a new endpoint or a new key cannot leak one unseen.
"""

from __future__ import annotations

import re
from datetime import timedelta

import pytest
from django.db import connection
from django.test import SimpleTestCase, TestCase
from django.urls import get_resolver, reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.core.party_money import SENDER, TRAVELER, seen_by, side_of
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import (
    Phase4Scenario,
    confirm_pickup,
    enable_mock_rail,
    record_recipient,
)
from apps.disputes.models import Dispute
from apps.disputes.services import open_dispute, resolve_dispute
from apps.finance.models import PaymentOrder, Payout
from apps.finance.tests.factories import build_scenario, pay_boost
from apps.matching.models import Offer
from apps.problems.models import ShipmentProblem
from apps.problems.services import report_problem

# One delivery whose every figure is recognisable: a €72.17 reward with a €7.33
# Boost, at 25%. Late compensation is 25% too, capped at €15.00, so a smaller
# reward would make it equal Wassla's fee.
REWARD, REWARD_FEE = 7_217, 1_805
BOOST, BOOST_FEE = 733, 184
WASSLA = {REWARD_FEE, BOOST_FEE, REWARD_FEE + BOOST_FEE}
PAID_TO_TRAVELER = {REWARD, BOOST, REWARD + BOOST}
PAID_BY_SENDER = {
    REWARD + REWARD_FEE,
    BOOST + BOOST_FEE,
    REWARD + REWARD_FEE + BOOST + BOOST_FEE,
}
HIDDEN_FROM = {
    SENDER: WASSLA | PAID_TO_TRAVELER,
    TRAVELER: WASSLA | PAID_BY_SENDER,
}


def money_leaks(payload, forbidden: set[int], path: str = "") -> list[str]:
    """Where `payload` holds a forbidden amount, or names Wassla's part at all."""

    if isinstance(payload, dict):
        found = [
            f"{path}.{key}"
            for key in payload
            if any(word in str(key) for word in ("platform_fee", "commission", "platform_total"))
        ]
        for key, value in payload.items():
            # A record's number is no amount: place 733 is not a €7.33 Boost.
            if not re.search(r"(^|_)ids?$", str(key)):
                found += money_leaks(value, forbidden, f"{path}.{key}")
        return found
    if isinstance(payload, (list, tuple)):
        return [
            leak
            for index, value in enumerate(payload)
            for leak in money_leaks(value, forbidden, f"{path}[{index}]")
        ]
    if isinstance(payload, bool) or payload is None:
        return []
    if isinstance(payload, int):
        return [f"{path}={payload}"] if payload in forbidden else []
    text = str(payload)
    return [
        f"{path}={text}"
        for amount in forbidden
        if re.search(rf"(?<!\d){amount // 100}[.,]{amount % 100:02d}(?!\d)", text)
    ]


def member_reads():
    """Every GET route under api/ that is not staff's."""

    def walk(patterns, prefix=""):
        for pattern in patterns:
            route = prefix + str(pattern.pattern)
            if hasattr(pattern, "url_patterns"):
                yield from walk(pattern.url_patterns, route)
            elif hasattr(getattr(pattern.callback, "view_class", None), "get"):
                yield route

    return sorted(
        {
            route
            for route in walk(get_resolver().url_patterns)
            if route.startswith("api/") and not route.startswith("api/admin")
        }
    )


class SeenByTests(SimpleTestCase):
    def test_each_side_keeps_its_own_figures_at_any_depth(self):
        payload = {
            "currency": "EUR",
            "terms": [
                {
                    "sender_total_minor": 5,
                    "traveler_total_minor": 4,
                    "platform_fee_minor": 1,
                    "snapshot": {"commission_rate_bps": 2_500, "kept": None},
                }
            ],
        }
        assert seen_by(SENDER, payload)["terms"] == [
            {"sender_total_minor": 5, "snapshot": {"kept": None}}
        ]
        assert seen_by(TRAVELER, payload)["terms"] == [
            {"traveler_total_minor": 4, "snapshot": {"kept": None}}
        ]
        assert seen_by(None, payload) == {
            "currency": "EUR", "terms": [{"snapshot": {"kept": None}}]
        }
        assert payload["terms"][0]["platform_fee_minor"] == 1

    def test_the_sweep_tells_an_amount_from_a_record_number(self):
        assert money_leaks({"id": 733, "place_id": 733, "leg_ids": [733]}, {733}) == []
        assert money_leaks({"paid": [{"cents": 733}], "text": "€7.33"}, {733}) == [
            ".paid[0].cents=733", ".text=€7.33"
        ]

    def test_only_the_two_parties_have_a_side(self):
        assert side_of(1, sender_id=1, traveler_id=2) == SENDER
        assert side_of(2, sender_id=1, traveler_id=2) == TRAVELER
        assert side_of(3, sender_id=1, traveler_id=2) is None
        assert side_of(None, sender_id=1, traveler_id=2) is None


@pytest.mark.usefixtures("simulated_stripe")
class MemberMoneySweepTests(TestCase):
    def setUp(self):
        # Record ids sit beside the amounts: start them where none can equal one.
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT setval(format('%I.%I', schemaname, sequencename)::regclass, 1000000)"
                " FROM pg_sequences WHERE schemaname = 'public' AND coalesce(last_value, 0) < 1000000"
            )
        enable_mock_rail()
        self.scenario = build_scenario(prefix="party-money", reward_eur_cents=REWARD)
        self.request = self.scenario.delivery_request

    def client_of(self, user) -> APIClient:
        client = APIClient()
        client.force_authenticate(user=user)
        return client

    def assert_no_leak(self, side: str, response, where: str):
        leaks = money_leaks(getattr(response, "data", None), HIDDEN_FROM[side])
        assert not leaks, f"{side} at {where}: {leaks}"

    def ids(self) -> dict:
        """The row each route's first parameter names, by the route's first word."""

        offer = Offer.objects.filter(match__parcel_id=self.request.pk).last()
        order = PaymentOrder.objects.filter(delivery_request=self.request).first()
        return {
            "journeys": self.scenario.journey.pk,
            "parcels": self.request.pk,
            "matches": offer and offer.match_id,
            "deals": getattr(Deal.objects.last(), "pk", None),
            "disputes": getattr(Dispute.objects.last(), "pk", None),
            "payments": order.public_reference,
            "payouts": getattr(Payout.objects.last(), "public_reference", None),
        }

    def sweep(self) -> dict[str, set[str]]:
        """Read everything as each party; the routes each was answered on."""

        ids = self.ids()
        params = {"parcel_id": self.request.pk, "journey_id": self.scenario.journey.pk}
        answered = {}
        for side, user in (
            (SENDER, self.scenario.sender),
            (TRAVELER, self.scenario.traveler),
        ):
            client = self.client_of(user)
            answered[side] = set()
            for route in member_reads():
                url = route
                for slot in ("<int:pk>", "<uuid:reference>"):
                    if slot in url:
                        url = url.replace(slot, str(ids.get(url.split("/")[1]) or ""))
                if "<" in url or "//" in url:
                    continue
                response = client.get(f"/{url}", params)
                self.assert_no_leak(side, response, url)
                if response.status_code == 200:
                    answered[side].add(route)
        return answered

    def test_no_read_leaks_at_any_stage_up_to_a_decided_dispute(self):
        scenario = self.scenario
        pay_boost(self.request.pk, scenario.sender.pk, BOOST)
        answered = self.sweep()
        assert {
            "api/parcels/<int:pk>", "api/parcels/<int:pk>/pricing",
            "api/parcels/<int:pk>/boost", "api/parcels/<int:pk>/posting-deposit",
            "api/matches/find-travelers", "api/payments/orders",
        } <= answered[SENDER]
        assert {"api/parcels/<int:pk>", "api/matches/compatible-requests"} <= answered[TRAVELER]

        scenario.propose()
        answered = self.sweep()
        for side in (SENDER, TRAVELER):
            assert {
                "api/matches", "api/matches/<int:pk>", "api/matches/<int:pk>/offers",
            } <= answered[side]

        scenario.accept()
        party = Phase4Scenario(base=scenario)
        record_recipient(party)
        answered = self.sweep()
        for side in (SENDER, TRAVELER):
            assert {
                "api/deals", "api/deals/<int:pk>", "api/deals/<int:pk>/payment",
                "api/deals/<int:pk>/cancellation", "api/notifications",
            } <= answered[side]
        assert "api/payouts/<uuid:reference>" in answered[TRAVELER]

        confirm_pickup(party)
        dispute = open_dispute(
            deal_id=party.deal.pk,
            actor_id=scenario.sender.pk,
            category=Dispute.Category.NOT_DELIVERED,
            reason_text="The traveler has stopped responding.",
        )
        resolve_dispute(
            dispute_id=dispute.pk,
            admin_actor_id=scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
            note="It was delivered.",
        )
        answered = self.sweep()
        for side in (SENDER, TRAVELER):
            assert {"api/disputes/<int:pk>", "api/deals/<int:pk>/disputes"} <= answered[side]

    def test_no_read_leaks_around_a_refused_parcel_and_a_late_cancellation(self):
        scenario = self.scenario
        pay_boost(self.request.pk, scenario.sender.pk, BOOST)
        party = Phase4Scenario(base=scenario)
        scenario.accept()
        record_recipient(party)
        Deal.objects.filter(pk=party.deal.pk).update(
            agreed_pickup_at=timezone.now() + timedelta(hours=2)
        )
        problem = report_problem(
            deal_id=party.deal.pk, actor=scenario.traveler,
            kind=ShipmentProblem.Kind.PICKUP_REFUSED,
            refusal_reason=ShipmentProblem.RefusalReason.ANOTHER_ITEM,
        ).problem
        problem.photo_key, problem.photo_bucket = "problems/private.jpg", "private"
        problem.photo_sha256, problem.photo_attached_at = "a" * 64, timezone.now()
        problem.save()
        self.sweep()
        for user in (scenario.sender, scenario.traveler):
            shown = self.client_of(user).get(reverse("deal-problems", args=[party.deal.pk]))
            assert shown.data["refusal_settlement"], shown.data

        cancelled = self.client_of(scenario.sender).post(
            reverse("deals-cancel", args=[party.deal.pk]), {}, format="json"
        )
        assert cancelled.status_code == 200, cancelled.data
        self.assert_no_leak(SENDER, cancelled, "cancel")
        self.sweep()

    def test_no_answer_to_an_action_leaks(self):
        scenario = self.scenario
        sender, traveler = (
            self.client_of(scenario.sender), self.client_of(scenario.traveler)
        )
        quoted = sender.put(
            reverse("boosts-intent", args=[self.request.pk]),
            {"boost_sender_cost_eur_cents": BOOST + BOOST_FEE},
            format="json",
        )
        assert quoted.status_code == 200, quoted.data
        self.assert_no_leak(SENDER, quoted, "boost")
        pay_boost(self.request.pk, scenario.sender.pk, BOOST)

        pair = {"parcel_id": self.request.pk, "journey_id": scenario.journey.pk}
        price = sender.post(reverse("matches-quote-v1"), pair, format="json")
        assert price.status_code == 200, price.data
        self.assert_no_leak(SENDER, price, "quote")
        offer = sender.post(
            reverse("matches-propose-v1"),
            {**pair, "start_leg_id": scenario.leg.pk, "end_leg_id": scenario.leg.pk},
            format="json",
        )
        assert offer.status_code == 201, offer.data
        self.assert_no_leak(SENDER, offer, "propose")

        accept = reverse("offers-accept", args=[offer.data["id"]])
        for body, status in (
            ({}, 409),
            ({"traveler_total_minor": 1}, 409),
            ({"traveler_total_minor": REWARD + BOOST}, 201),
        ):
            answer = traveler.post(accept, body, format="json")
            assert answer.status_code == status, answer.data
            self.assert_no_leak(TRAVELER, answer, f"accept {body}")
