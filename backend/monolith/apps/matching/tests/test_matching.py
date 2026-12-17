"""Tests for apps.matching — the routed Match reads, cancel and chat gate.

Covers:
- either party cancels a pending match; nobody else can
- list and detail visibility, including full names
- the chat-eligibility endpoint

V1 negotiation (propose, counter, accept, decline, withdraw) is covered in
`test_v1_matching.py`.
"""

from __future__ import annotations

import pytest

from django.db import IntegrityError, transaction
from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient, APITestCase

from apps.accounts.models import User
from apps.boosts.services import set_boost_intent
from apps.chat.tests.test_chat import _fund
from apps.deals.models import Deal
from apps.finance.tests.factories import build_scenario
from apps.matching.models import Match
from apps.trips.models import Journey, JourneyLeg


pytestmark = pytest.mark.usefixtures("simulated_stripe")


def _user(email: str, suffix: str = "1") -> User:
    return User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name=f"User {suffix}",
        phone=f"+21355500022{suffix}",
        wilaya="16",
    )


def _client(user: User) -> APIClient:
    c = APIClient()
    c.force_authenticate(user=user)
    return c


class MatchCancelTests(APITestCase):
    def setUp(self):
        scenario = build_scenario(prefix="match-cancel")
        self.sender = scenario.sender
        self.traveler = scenario.traveler
        self.offer = scenario.propose()
        self.match = self.offer.match

    def test_either_party_can_cancel_pending(self):
        c = _client(self.sender)
        r = c.post(reverse("matches-cancel", args=[self.match.id]), format="json")
        assert r.status_code == 200
        self.match.refresh_from_db()
        self.offer.refresh_from_db()
        assert self.match.status == "cancelled"
        assert self.offer.status == "withdrawn"

    def test_non_party_cannot_cancel(self):
        intruder = _user("intruder2@example.com", "8")
        c = _client(intruder)
        r = c.post(reverse("matches-cancel", args=[self.match.id]), format="json")
        assert r.status_code == 403

    def test_cannot_cancel_accepted_match(self):
        self.match.status = Match.Status.ACCEPTED
        self.match.save()
        c = _client(self.sender)
        r = c.post(reverse("matches-cancel", args=[self.match.id]), format="json")
        assert r.status_code == 409


class MatchListAndDetailTests(APITestCase):
    def setUp(self):
        scenario = build_scenario(prefix="match-list")
        self.sender = scenario.sender
        self.traveler = scenario.traveler
        self.offer = scenario.propose()
        self.match = self.offer.match

    def test_sender_sees_match_in_list(self):
        c = _client(self.sender)
        r = c.get(reverse("matches-list"))
        assert r.status_code == 200
        ids = [m["id"] for m in r.data]
        assert self.match.id in ids

    def test_traveler_sees_match_in_list(self):
        c = _client(self.traveler)
        r = c.get(reverse("matches-list") + "?role=traveler")
        assert r.status_code == 200
        ids = [m["id"] for m in r.data]
        assert self.match.id in ids

    def test_non_party_cannot_see_detail(self):
        intruder = _user("intruder3@example.com", "11")
        c = _client(intruder)
        r = c.get(reverse("matches-detail", args=[self.match.id]))
        assert r.status_code == 403

    def test_party_sees_latest_offer_in_detail(self):
        c = _client(self.sender)
        r = c.get(reverse("matches-detail", args=[self.match.id]))
        assert r.status_code == 200
        assert r.data["latest_offer"]["id"] == self.offer.id
        assert r.data["latest_offer"]["sender_total_minor"] == self.offer.sender_total_minor
        assert r.data["accepted_offer"] is None

    def test_match_detail_names_the_viewer_whole_and_the_other_party_by_first_name(self):
        self.sender.full_name = "Amine Khelifi"
        self.sender.save(update_fields=["full_name"])
        self.traveler.full_name = "Yacine Bensalah"
        self.traveler.save(update_fields=["full_name"])
        c = _client(self.sender)
        r = c.get(reverse("matches-detail", args=[self.match.id]))
        assert r.status_code == 200
        assert r.data["sender_name"] == "Amine Khelifi"
        assert r.data["traveler_name"] == "Yacine"

    def test_match_list_names_the_viewer_whole_and_the_other_party_by_first_name(self):
        self.sender.full_name = "Amine Khelifi"
        self.sender.save(update_fields=["full_name"])
        self.traveler.full_name = "Yacine Bensalah"
        self.traveler.save(update_fields=["full_name"])
        c = _client(self.sender)
        r = c.get(reverse("matches-list"))
        assert r.status_code == 200
        row = next(m for m in r.data if m["id"] == self.match.id)
        assert row["sender_name"] == "Amine Khelifi"
        assert row["traveler_name"] == "Yacine"


class ChatEligibilityTests(APITestCase):
    """GET /api/matches/<id>/chat-eligibility — payment-gated chat.

    The answer for every Deal state is in `test_chat_eligibility.py`; these
    cover the endpoint itself.
    """

    def setUp(self):
        self.scenario = build_scenario(prefix="chat-gate")
        self.sender = self.scenario.sender
        self.traveler = self.scenario.traveler
        self.outsider = self.scenario.outsider
        self.match = self.scenario.propose().match

    def _fund(self):
        _fund(self.client, self.scenario.accept())

    def test_unauth_rejected(self):
        c = APIClient()
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.status_code == 401

    def test_outsider_gets_not_a_party(self):
        c = _client(self.outsider)
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.status_code == 200
        assert r.data == {
            "eligible": False,
            "reason": "not_a_party",
            "match_id": self.match.id,
            "blocked_by_me": False,
        }

    def test_party_with_no_accepted_offer_blocked(self):
        c = _client(self.sender)
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.status_code == 200
        assert r.data["eligible"] is False
        assert r.data["reason"] == "no_accepted_offer"

    def test_accepted_offer_without_payment_blocked(self):
        # A Boost leaves a balance outstanding after acceptance.
        set_boost_intent(
            delivery_request_id=self.scenario.delivery_request.pk,
            actor_id=self.sender.pk,
            amount_eur_cents=500,
        )
        self.scenario.accept()
        c = _client(self.sender)
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.status_code == 200
        assert r.data["eligible"] is False
        assert r.data["reason"] == "payment_pending"

    def test_funded_deal_unlocks_chat_for_sender(self):
        self._fund()
        c = _client(self.sender)
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.status_code == 200
        assert r.data == {
            "eligible": True,
            "reason": "ok",
            "match_id": self.match.id,
            "blocked_by_me": False,
        }

    def test_funded_deal_unlocks_chat_for_traveler(self):
        self._fund()
        c = _client(self.traveler)
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.data["eligible"] is True

    def test_cancelled_deal_blocks_chat_even_after_payment(self):
        self._fund()
        Deal.objects.filter(match=self.match).update(status=Deal.Status.CANCELLED)
        c = _client(self.sender)
        r = c.get(reverse("matches-chat-eligibility", args=[self.match.id]))
        assert r.data["eligible"] is False
        assert r.data["reason"] == "match_closed"

    def test_404_for_unknown_match(self):
        c = _client(self.sender)
        r = c.get(reverse("matches-chat-eligibility", args=[999999]))
        assert r.status_code == 404


class RemovedShapeRefusalTests(TestCase):
    """L2: the database refuses a route without its places and a trip-only match."""

    def setUp(self):
        self.scenario = build_scenario(prefix="removed-shapes")
        self.match = self.scenario.propose().match

    def test_a_journey_and_each_leg_need_both_places(self):
        for model, pk, fields in (
            (Journey, self.scenario.journey.pk, ("start_place", "destination_place")),
            (JourneyLeg, self.scenario.leg.pk, ("origin_place", "destination_place")),
        ):
            for field in fields:
                with self.subTest(model=model.__name__, field=field):
                    with self.assertRaises(IntegrityError), transaction.atomic():
                        model.objects.filter(pk=pk).update(**{field: None})

    def test_a_match_needs_its_journey_and_both_legs(self):
        for field in ("journey", "start_leg", "end_leg"):
            with self.subTest(field=field):
                with self.assertRaises(IntegrityError), transaction.atomic():
                    Match.objects.filter(pk=self.match.pk).update(**{field: None})
