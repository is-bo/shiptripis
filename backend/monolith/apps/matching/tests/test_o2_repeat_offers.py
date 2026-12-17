"""O2: one waiting offer per parcel and trip, and a decline closes the pair.

The fixed price replaced raises, counters and "a higher offer after a decline".
What remains from O2:

1. While an offer waits, the sender cannot send a second one to the same trip
   for the same parcel. A lapsed waiting offer is expired and replaced.
2. One traveler decline of a sender's offer closes that parcel and journey
   pair for good. A different trip or parcel starts fresh; withdrawn and
   expired offers leave no restriction.
"""

from __future__ import annotations

from datetime import timedelta

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.matching.models import Match, MatchEvent, Offer
from apps.matching.offer_deadlines import handle_offer_expiry

from .test_phase8dr_offer_locks import REWARD_EUR_CENTS, CanonicalOfferFixture
from .test_v1_matching import _client

OFFER_ALREADY_PENDING = "offer_already_pending"
TRAVELER_DECLINED = "traveler_declined"


class RepeatOfferFixture(CanonicalOfferFixture, TestCase):
    def setUp(self):
        self.build_world()
        self.sender_client = _client(self.sender)
        self.traveler_client = _client(self.traveler)

    def propose(self, *, journey=None, legs=None):
        journey = journey or self.journey
        flight, drive = legs or (self.flight_leg, self.drive_leg)
        return self.sender_client.post(
            reverse("matches-propose-v1"),
            {
                "parcel_id": self.request.pk,
                "journey_id": journey.pk,
                "start_leg_id": flight.pk,
                "end_leg_id": drive.pk,
            },
            format="json",
        )

    def decline(self, offer_id: int, *, actor):
        return _client(actor).post(reverse("offers-decline", args=[offer_id]))

    @staticmethod
    def lapse(offer: Offer) -> None:
        Offer.objects.filter(pk=offer.pk).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        offer.refresh_from_db()


# ---------------------------------------------------------------------------
# One waiting offer per parcel and trip
# ---------------------------------------------------------------------------


class SecondProposalTests(RepeatOfferFixture):
    def test_a_second_propose_while_an_offer_waits_is_refused(self):
        first = self.propose()
        assert first.status_code == 201, first.data

        second = self.propose()

        self.assertEqual(second.status_code, 409, second.data)
        self.assertEqual(second.data["code"], OFFER_ALREADY_PENDING)
        self.assertEqual(second.data["match_id"], first.data["match"])
        self.assertEqual(Match.objects.count(), 1)
        self.assertEqual(Offer.objects.count(), 1)
        self.assertEqual(
            Offer.objects.filter(status=Offer.Status.PENDING).count(), 1
        )
        self.assertEqual(MatchEvent.objects.count(), 1)

    def test_a_lapsed_waiting_offer_is_expired_and_the_new_offer_goes_through(self):
        first = self.propose()
        assert first.status_code == 201, first.data
        old = Offer.objects.get(pk=first.data["id"])
        self.lapse(old)

        again = self.propose()

        self.assertEqual(again.status_code, 201, again.data)
        old.refresh_from_db()
        self.assertEqual(old.status, Offer.Status.EXPIRED)
        self.assertIsNotNone(old.responded_at)
        self.assertEqual(
            Match.objects.get(pk=old.match_id).status, Match.Status.CANCELLED
        )
        self.assertEqual(
            MatchEvent.objects.filter(
                match_id=old.match_id, kind=MatchEvent.Kind.OFFER_EXPIRED
            ).count(),
            1,
        )
        new_match = Match.objects.get(pk=again.data["match"])
        self.assertNotEqual(new_match.pk, old.match_id)
        self.assertEqual(new_match.status, Match.Status.PENDING)
        self.assertEqual(
            handle_offer_expiry(
                {"offer_id": old.pk, "expires_at": old.expires_at.isoformat()}
            ),
            "not_pending",
        )
        self.assertEqual(
            MatchEvent.objects.filter(kind=MatchEvent.Kind.OFFER_EXPIRED).count(), 1
        )


# ---------------------------------------------------------------------------
# Declared actions
# ---------------------------------------------------------------------------


class AllowedActionsTests(RepeatOfferFixture):
    def test_the_sender_sees_withdraw_and_the_traveler_accept_or_decline(self):
        first = self.propose()

        self.assertEqual(first.status_code, 201, first.data)
        self.assertEqual(first.data["allowed_actions"], ["withdraw"])
        traveler_view = self.traveler_client.get(
            reverse("matches-offers", args=[first.data["match"]])
        )
        self.assertEqual(
            traveler_view.data[0]["allowed_actions"],
            ["accept", "decline"],
        )


# ---------------------------------------------------------------------------
# After a traveler decline
# ---------------------------------------------------------------------------


class DeclineHistoryTests(RepeatOfferFixture):
    def test_a_decline_closes_the_trip_for_this_parcel(self):
        first = self.propose()
        declined = self.decline(first.data["id"], actor=self.traveler)
        self.assertEqual(declined.status_code, 200, declined.data)

        blocked = self.propose()

        self.assertEqual(blocked.status_code, 409, blocked.data)
        self.assertEqual(blocked.data["code"], TRAVELER_DECLINED)
        self.assertEqual(Match.objects.count(), 1)
        self.assertEqual(Offer.objects.count(), 1)
        self.assertEqual(
            Offer.objects.filter(status=Offer.Status.PENDING).count(), 0
        )
        event = MatchEvent.objects.get(
            offer_id=first.data["id"], kind=MatchEvent.Kind.OFFER_DECLINED
        )
        self.assertEqual(event.payload, {})

    def test_the_sender_cannot_decline_their_own_offer(self):
        first = self.propose()
        own = self.decline(first.data["id"], actor=self.sender)
        self.assertEqual(own.status_code, 403, own.data)
        self.assertEqual(Offer.objects.get(pk=first.data["id"]).status, Offer.Status.PENDING)


# ---------------------------------------------------------------------------
# Fresh starts
# ---------------------------------------------------------------------------


class FreshStartTests(RepeatOfferFixture):
    def test_a_withdrawn_offer_leaves_no_restriction(self):
        first = self.propose()
        withdrawn = self.sender_client.post(
            reverse("offers-withdraw", args=[first.data["id"]])
        )
        self.assertEqual(withdrawn.status_code, 200, withdrawn.data)

        again = self.propose()

        self.assertEqual(again.status_code, 201, again.data)

    def test_an_expired_offer_leaves_no_restriction(self):
        first = self.propose()
        offer = Offer.objects.get(pk=first.data["id"])
        self.lapse(offer)
        self.assertEqual(
            handle_offer_expiry(
                {"offer_id": offer.pk, "expires_at": offer.expires_at.isoformat()}
            ),
            "expired",
        )

        again = self.propose()

        self.assertEqual(again.status_code, 201, again.data)

    def test_a_different_journey_is_unaffected_by_a_decline_on_the_first(self):
        first = self.propose()
        self.decline(first.data["id"], actor=self.traveler)
        blocked = self.propose()
        self.assertEqual(blocked.data["code"], TRAVELER_DECLINED)

        other_journey, other_flight, other_drive = self._journey(self.traveler)
        fresh = self.propose(
            journey=other_journey, legs=(other_flight, other_drive)
        )

        self.assertEqual(fresh.status_code, 201, fresh.data)
        self.assertEqual(fresh.data["traveler_reward_minor"], REWARD_EUR_CENTS)


# ---------------------------------------------------------------------------
# Find Travelers: what the sender already did with each trip
# ---------------------------------------------------------------------------


class FindTravelersNegotiationTests(RepeatOfferFixture):
    def find_row(self) -> dict:
        response = self.sender_client.get(
            reverse("matches-find-travelers-v1"), {"parcel_id": self.request.pk}
        )
        self.assertEqual(response.status_code, 200, response.data)
        rows = [
            row
            for row in response.data["results"]
            if row["journey_id"] == self.journey.pk
        ]
        self.assertEqual(len(rows), 1, response.data)
        return rows[0]

    @staticmethod
    def action(row: dict, code: str) -> dict:
        return next(item for item in row["actions"] if item["code"] == code)

    def test_a_fresh_trip_offers_the_proposal(self):
        row = self.find_row()

        self.assertIsNone(row["negotiation"])
        self.assertEqual(
            self.action(row, "propose_offer"),
            {"code": "propose_offer", "available": True, "reason": None},
        )
        self.assertEqual(
            self.action(row, "view_offer"),
            {"code": "view_offer", "available": False, "reason": "no_offer"},
        )

    def test_a_waiting_offer_reads_offer_sent_and_can_be_viewed(self):
        first = self.propose()

        row = self.find_row()

        self.assertEqual(
            row["negotiation"],
            {
                "match_id": first.data["match"],
                "state": "offer_sent",
                "amount_eur_cents": REWARD_EUR_CENTS,
                "can_offer_again": False,
            },
        )
        self.assertEqual(
            self.action(row, "propose_offer"),
            {"code": "propose_offer", "available": False, "reason": "offer_pending"},
        )
        self.assertEqual(
            self.action(row, "view_offer"),
            {"code": "view_offer", "available": True, "reason": None},
        )

    def test_a_declined_trip_is_closed_and_has_no_offer_to_view(self):
        first = self.propose()
        self.decline(first.data["id"], actor=self.traveler)

        row = self.find_row()

        self.assertEqual(
            row["negotiation"],
            {
                "match_id": None,
                "state": "declined",
                "amount_eur_cents": REWARD_EUR_CENTS,
                "can_offer_again": False,
            },
        )
        self.assertEqual(
            self.action(row, "propose_offer"),
            {
                "code": "propose_offer",
                "available": False,
                "reason": "traveler_declined",
            },
        )
        self.assertEqual(
            self.action(row, "view_offer"),
            {"code": "view_offer", "available": False, "reason": "no_offer"},
        )
