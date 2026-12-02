"""O2: a sender cannot approach the same traveler again and again (N-07).

Owner decisions of 2026-12-02:

1. While an offer waits, the sender cannot send a second one to the same trip
   for the same parcel; they may raise the waiting offer, strictly higher.
2. After a traveler decline, the next offer must be strictly higher than the
   declined amount, and at most two declines are allowed per parcel and trip.
3. A traveler declining the sender's offer may tick "no more offers".
4. A different trip or parcel starts fresh; withdrawn and expired offers leave
   no restriction, and a sender declining the traveler's counter does not count.
"""

from __future__ import annotations

from datetime import timedelta
from unittest.mock import patch

from django.test import SimpleTestCase, TestCase
from django.urls import reverse
from django.utils import timezone

from apps.core import channels
from apps.finance.models import ScheduledJob
from apps.matching.models import Match, MatchEvent, Offer
from apps.matching.offer_deadlines import handle_offer_expiry
from apps.matching.v1_services import MAX_TRAVELER_DECLINES
from apps.notifications.push import _STATUS_PUSH_COPY

from .test_phase8dr_offer_locks import REWARD_EUR_CENTS, CanonicalOfferFixture
from .test_v1_matching import _client

OFFER_ALREADY_PENDING = "offer_already_pending"
OFFER_NOT_HIGHER = "offer_not_higher"
TRAVELER_DECLINED = "traveler_declined"


class RepeatOfferFixture(CanonicalOfferFixture, TestCase):
    def setUp(self):
        self.build_world()
        self.sender_client = _client(self.sender)
        self.traveler_client = _client(self.traveler)

    def propose(
        self,
        *,
        reward_eur_cents: int = REWARD_EUR_CENTS,
        journey=None,
        legs=None,
    ):
        journey = journey or self.journey
        flight, drive = legs or (self.flight_leg, self.drive_leg)
        return self.sender_client.post(
            reverse("matches-propose-v1"),
            {
                "parcel_id": self.request.pk,
                "journey_id": journey.pk,
                "start_leg_id": flight.pk,
                "end_leg_id": drive.pk,
                "traveler_reward_eur_cents": reward_eur_cents,
            },
            format="json",
        )

    def raise_offer(self, offer_id: int, *, reward_eur_cents: int):
        return self.sender_client.post(
            reverse("offers-raise-v1", args=[offer_id]),
            {"traveler_reward_eur_cents": reward_eur_cents},
            format="json",
        )

    def counter(self, offer_id: int, *, actor, reward_eur_cents: int):
        return _client(actor).post(
            reverse("offers-counter-v1", args=[offer_id]),
            {"traveler_reward_eur_cents": reward_eur_cents},
            format="json",
        )

    def decline(self, offer_id: int, *, actor, body=None):
        client = _client(actor)
        if body is None:
            return client.post(reverse("offers-decline", args=[offer_id]))
        return client.post(
            reverse("offers-decline", args=[offer_id]), body, format="json"
        )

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

        second = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 500)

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
        # The old expiry job, when it finally runs, finds nothing left to do.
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
# Raising a waiting offer
# ---------------------------------------------------------------------------


class RaiseOfferTests(RepeatOfferFixture):
    @patch("apps.core.redis_bus.publish_after_commit")
    def test_a_higher_raise_supersedes_and_replaces_in_one_negotiation(self, publish):
        first = self.propose()
        assert first.status_code == 201, first.data
        publish.reset_mock()
        old = Offer.objects.get(pk=first.data["id"])

        response = self.raise_offer(
            old.pk, reward_eur_cents=REWARD_EUR_CENTS + 500
        )

        self.assertEqual(response.status_code, 201, response.data)
        new = Offer.objects.get(pk=response.data["id"])
        old.refresh_from_db()
        self.assertEqual(old.status, Offer.Status.SUPERSEDED)
        self.assertIsNotNone(old.responded_at)
        self.assertEqual(new.status, Offer.Status.PENDING)
        self.assertEqual(new.match_id, old.match_id)
        self.assertIsNone(new.parent_offer_id)
        self.assertEqual(new.proposed_by, Offer.ProposedBy.SENDER)
        self.assertEqual(new.proposer_id, self.sender.pk)
        self.assertEqual(new.traveler_reward_minor, REWARD_EUR_CENTS + 500)
        self.assertEqual(Match.objects.count(), 1)

        event = MatchEvent.objects.get(
            match_id=old.match_id, kind=MatchEvent.Kind.OFFER_RAISED
        )
        self.assertEqual(event.offer_id, new.pk)
        self.assertEqual(event.actor_id, self.sender.pk)
        self.assertEqual(
            event.payload,
            {
                "superseded_offer_id": old.pk,
                "previous_reward_eur_cents": REWARD_EUR_CENTS,
                "economics_version": Offer.EconomicsVersion.V1_EUR,
                "currency": Offer.Currency.EUR,
            },
        )
        # A fresh deadline and its durable jobs belong to the new offer.
        self.assertIsNotNone(new.expires_at)
        self.assertGreater(new.expires_at, old.expires_at)
        self.assertTrue(
            ScheduledJob.objects.filter(
                kind=ScheduledJob.Kind.OFFER_EXPIRY, payload__offer_id=new.pk
            ).exists()
        )
        # One push, to the traveler only.
        publish.assert_called_once()
        channel, payload = publish.call_args.args
        self.assertEqual(channel, channels.OFFER_UPDATED)
        self.assertEqual(payload["status"], "raised")
        self.assertEqual(payload["offer_id"], new.pk)
        self.assertEqual(payload["recipient_id"], self.traveler.pk)
        self.assertEqual(publish.call_args.kwargs["targets"], [self.traveler.pk])

    def test_an_equal_or_lower_raise_is_refused_and_changes_nothing(self):
        first = self.propose()
        offer_id = first.data["id"]

        for reward in (REWARD_EUR_CENTS, REWARD_EUR_CENTS - 100):
            with self.subTest(reward=reward):
                response = self.raise_offer(offer_id, reward_eur_cents=reward)
                self.assertEqual(response.status_code, 409, response.data)
                self.assertEqual(response.data["code"], OFFER_NOT_HIGHER)
                self.assertEqual(
                    response.data["previous_reward_eur_cents"], REWARD_EUR_CENTS
                )
                offer = Offer.objects.get(pk=offer_id)
                self.assertEqual(offer.status, Offer.Status.PENDING)
                self.assertIsNone(offer.responded_at)
                self.assertEqual(Offer.objects.count(), 1)
                self.assertEqual(MatchEvent.objects.count(), 1)

    def test_only_the_sender_may_raise_their_own_waiting_offer(self):
        first = self.propose()
        offer_id = first.data["id"]

        for actor in (self.traveler, self.other):
            with self.subTest(actor=actor.pk):
                response = _client(actor).post(
                    reverse("offers-raise-v1", args=[offer_id]),
                    {"traveler_reward_eur_cents": REWARD_EUR_CENTS + 500},
                    format="json",
                )
                self.assertEqual(response.status_code, 403, response.data)
                self.assertEqual(response.data["code"], "not_authorized")
        self.assertEqual(
            Offer.objects.get(pk=offer_id).status, Offer.Status.PENDING
        )

    def test_nobody_raises_a_counter_through_the_raise_route(self):
        first = self.propose()
        countered = self.counter(
            first.data["id"], actor=self.traveler, reward_eur_cents=REWARD_EUR_CENTS + 400
        )
        assert countered.status_code == 201, countered.data

        for actor in (self.traveler, self.sender):
            with self.subTest(actor=actor.pk):
                response = _client(actor).post(
                    reverse("offers-raise-v1", args=[countered.data["id"]]),
                    {"traveler_reward_eur_cents": REWARD_EUR_CENTS + 500},
                    format="json",
                )
                self.assertEqual(response.status_code, 403, response.data)
                self.assertEqual(response.data["code"], "not_authorized")
        offer = Offer.objects.get(pk=countered.data["id"])
        self.assertEqual(offer.status, Offer.Status.PENDING)

    def test_a_raise_after_the_deadline_is_expired(self):
        first = self.propose()
        offer = Offer.objects.get(pk=first.data["id"])
        self.lapse(offer)

        response = self.raise_offer(
            offer.pk, reward_eur_cents=REWARD_EUR_CENTS + 500
        )

        self.assertEqual(response.status_code, 409, response.data)
        self.assertEqual(response.data["code"], "offer_expired")
        self.assertIn("expires_at", response.data)
        offer.refresh_from_db()
        self.assertEqual(offer.status, Offer.Status.PENDING)
        self.assertEqual(Offer.objects.count(), 1)


# ---------------------------------------------------------------------------
# Declared actions
# ---------------------------------------------------------------------------


class AllowedActionsTests(RepeatOfferFixture):
    def test_the_sender_sees_raise_and_withdraw_on_their_waiting_offer(self):
        first = self.propose()

        self.assertEqual(first.status_code, 201, first.data)
        self.assertEqual(first.data["allowed_actions"], ["raise", "withdraw"])
        traveler_view = self.traveler_client.get(
            reverse("matches-offers", args=[first.data["match"]])
        )
        self.assertEqual(
            traveler_view.data[0]["allowed_actions"],
            ["accept", "counter", "decline"],
        )

    def test_a_travelers_own_counter_only_offers_withdraw(self):
        first = self.propose()
        countered = self.counter(
            first.data["id"], actor=self.traveler, reward_eur_cents=REWARD_EUR_CENTS + 400
        )
        assert countered.status_code == 201, countered.data

        self.assertEqual(countered.data["allowed_actions"], ["withdraw"])


# ---------------------------------------------------------------------------
# After a traveler decline
# ---------------------------------------------------------------------------


class DeclineHistoryTests(RepeatOfferFixture):
    def test_after_a_decline_the_next_offer_must_be_higher(self):
        first = self.propose()
        declined = self.decline(first.data["id"], actor=self.traveler)
        self.assertEqual(declined.status_code, 200, declined.data)

        for reward in (REWARD_EUR_CENTS, REWARD_EUR_CENTS - 100):
            with self.subTest(reward=reward):
                response = self.propose(reward_eur_cents=reward)
                self.assertEqual(response.status_code, 409, response.data)
                self.assertEqual(response.data["code"], OFFER_NOT_HIGHER)
                self.assertEqual(
                    response.data["previous_reward_eur_cents"], REWARD_EUR_CENTS
                )
        self.assertEqual(Match.objects.count(), 1)
        self.assertEqual(Offer.objects.count(), 1)

        higher = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 100)
        self.assertEqual(higher.status_code, 201, higher.data)
        self.assertNotEqual(higher.data["match"], first.data["match"])
        self.assertEqual(Match.objects.count(), 2)

    def test_two_declines_close_the_trip_for_this_parcel(self):
        first = self.propose()
        self.decline(first.data["id"], actor=self.traveler)
        second = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 100)
        self.assertEqual(second.status_code, 201, second.data)
        self.decline(second.data["id"], actor=self.traveler)
        matches_before = Match.objects.count()

        blocked = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 500)

        self.assertEqual(blocked.status_code, 409, blocked.data)
        self.assertEqual(blocked.data["code"], TRAVELER_DECLINED)
        self.assertEqual(Match.objects.count(), matches_before)
        self.assertEqual(
            Offer.objects.filter(status=Offer.Status.PENDING).count(), 0
        )
        self.assertEqual(MAX_TRAVELER_DECLINES, 2)

    def test_no_more_offers_blocks_after_a_single_decline(self):
        first = self.propose()
        declined = self.decline(
            first.data["id"], actor=self.traveler, body={"no_more_offers": True}
        )
        self.assertEqual(declined.status_code, 200, declined.data)
        event = MatchEvent.objects.get(
            offer_id=first.data["id"], kind=MatchEvent.Kind.OFFER_DECLINED
        )
        self.assertEqual(event.payload, {"no_more_offers": True})

        blocked = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 1_000)

        self.assertEqual(blocked.status_code, 409, blocked.data)
        self.assertEqual(blocked.data["code"], TRAVELER_DECLINED)

    def test_the_flag_from_the_sender_declining_a_counter_is_ignored(self):
        first = self.propose()
        countered = self.counter(
            first.data["id"], actor=self.traveler, reward_eur_cents=REWARD_EUR_CENTS + 400
        )
        assert countered.status_code == 201, countered.data

        declined = self.decline(
            countered.data["id"], actor=self.sender, body={"no_more_offers": True}
        )
        self.assertEqual(declined.status_code, 200, declined.data)
        event = MatchEvent.objects.get(
            offer_id=countered.data["id"], kind=MatchEvent.Kind.OFFER_DECLINED
        )
        self.assertEqual(event.payload, {})

        again = self.propose()
        self.assertEqual(again.status_code, 201, again.data)

    def test_a_sender_declining_a_counter_does_not_count(self):
        first = self.propose()
        countered = self.counter(
            first.data["id"], actor=self.traveler, reward_eur_cents=REWARD_EUR_CENTS + 400
        )
        assert countered.status_code == 201, countered.data
        self.decline(countered.data["id"], actor=self.sender)

        again = self.propose()

        # The declined counter was the traveler's, so even a lower amount than
        # the counter's is a fresh start.
        self.assertEqual(again.status_code, 201, again.data)
        self.assertEqual(again.data["traveler_reward_minor"], REWARD_EUR_CENTS)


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

    def test_a_different_journey_is_unaffected_by_declines_on_the_first(self):
        first = self.propose()
        self.decline(first.data["id"], actor=self.traveler)
        second = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 100)
        self.decline(second.data["id"], actor=self.traveler)
        blocked = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 500)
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

    def test_a_received_counter_reads_counter_received_and_can_be_viewed(self):
        first = self.propose()
        countered = self.counter(
            first.data["id"], actor=self.traveler, reward_eur_cents=REWARD_EUR_CENTS + 400
        )
        assert countered.status_code == 201, countered.data

        row = self.find_row()

        self.assertEqual(
            row["negotiation"],
            {
                "match_id": first.data["match"],
                "state": "counter_received",
                "amount_eur_cents": REWARD_EUR_CENTS + 400,
                "can_offer_again": False,
            },
        )
        self.assertEqual(
            self.action(row, "propose_offer"),
            {"code": "propose_offer", "available": False, "reason": "offer_pending"},
        )
        self.assertTrue(self.action(row, "view_offer")["available"])

    def test_a_decline_reads_the_amount_and_allows_a_higher_offer(self):
        first = self.propose()
        self.decline(first.data["id"], actor=self.traveler)

        row = self.find_row()

        self.assertEqual(
            row["negotiation"],
            {
                "match_id": None,
                "state": "declined",
                "amount_eur_cents": REWARD_EUR_CENTS,
                "can_offer_again": True,
            },
        )
        self.assertEqual(
            self.action(row, "propose_offer"),
            {"code": "propose_offer", "available": True, "reason": None},
        )
        self.assertEqual(self.action(row, "view_offer")["available"], False)

    def test_a_closed_trip_refuses_the_proposal_and_has_no_offer_to_view(self):
        first = self.propose()
        self.decline(first.data["id"], actor=self.traveler)
        second = self.propose(reward_eur_cents=REWARD_EUR_CENTS + 100)
        self.decline(second.data["id"], actor=self.traveler)

        row = self.find_row()

        self.assertEqual(
            row["negotiation"],
            {
                "match_id": None,
                "state": "declined",
                "amount_eur_cents": REWARD_EUR_CENTS + 100,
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


# ---------------------------------------------------------------------------
# Push copy
# ---------------------------------------------------------------------------


class PushCopyTests(SimpleTestCase):
    def test_the_raised_copy_exists_in_three_languages(self):
        copy = _STATUS_PUSH_COPY[(channels.OFFER_UPDATED, "raised")]

        self.assertEqual(set(copy), {"en", "fr", "ar"})
        self.assertEqual(copy["en"][0], "Offer raised")
        self.assertEqual(copy["fr"][0], "Offre augmentée")
        self.assertEqual(copy["ar"][0], "تمت زيادة العرض")
