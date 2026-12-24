"""A trip goes live by itself once the last check it needs is approved.

The last check is whichever comes second of the tickets and the identity. The
traveler's own choice decides, every rule of publishing still holds, and they
are told what happened or what is still missing.
"""

from __future__ import annotations

import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from uuid import uuid4

from django.db import connection, connections
from django.test import TestCase, TransactionTestCase
from django.utils import timezone

from apps.accounts.models import User
from apps.accounts.terms import CURRENT_VERSION
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.services import review_flight_proof, review_kyc_submission
from apps.admin_panel.tests.test_l3b_console import ConsoleWorld
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.test_l10_staff_and_accounts import seed_admin_roles
from apps.finance.models import ScheduledJob
from apps.kyc.models import KycSubmission
from apps.notifications import wording
from apps.notifications.models import Notification, OutboundMessage
from apps.notifications.outbox import _build_document
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof
from apps.trips.services import (
    JourneyDomainError,
    publish_journey,
    set_auto_publish,
)

from .sea_world import DRIVE, FLIGHT, SEA
from .test_journeys import _client

KYC = "kyc.status_changed"
TICKET = "leg_proof.status_changed"


class AutoPublishWorld(ConsoleWorld):
    def build(self, *, verified: bool = True) -> None:
        self.build_console_world()
        self.set_sea_switch(True)
        self.owner = self.person("auto-owner@example.com", verified=verified)
        User.objects.filter(pk=self.owner.pk).update(terms_version=CURRENT_VERSION)
        self.owner.refresh_from_db()

    def trip(self, *legs, auto: bool = True, **fields) -> Journey:
        journey = self.make_journey(
            self.owner,
            list(legs) or [(FLIGHT, self.algiers, self.marseille)],
            status=Journey.Status.DRAFT,
            approve_tickets=False,
            **fields,
        )
        Journey.objects.filter(pk=journey.pk).update(auto_publish=auto)
        journey.refresh_from_db()
        return journey

    def approve_ticket(self, leg, decision="approved") -> JourneyLegProof:
        proof = self.ticket(leg, JourneyLegProof.Status.PENDING)
        return self.decide_ticket(proof, decision)

    def decide_ticket(self, proof, decision="approved") -> JourneyLegProof:
        leg = JourneyLeg.objects.get(pk=proof.leg_id)
        return review_flight_proof(
            actor=self.trust,
            proof_id=proof.pk,
            expected_leg_revision=leg.updated_at,
            decision=decision,
            reason="" if decision == "approved" else "Unreadable",
        )

    def submit_id(self) -> KycSubmission:
        return KycSubmission.objects.create(
            user=self.owner,
            document_type=KycSubmission.DocumentType.PASSPORT,
            idempotency_key=uuid4().hex,
            front_image_key=f"kyc/auto/{uuid4().hex}.jpg",
        )

    def decide_id(self, submission, decision="approved") -> KycSubmission:
        return review_kyc_submission(
            actor=self.trust,
            submission_id=submission.pk,
            decision=decision,
            reason="" if decision == "approved" else "Blurred",
        )

    def told(self, channel) -> list[dict]:
        return [
            row.payload
            for row in Notification.objects.filter(
                recipient=self.owner, channel=channel
            ).order_by("pk")
        ]

    def says(self, channel, payload, language="en"):
        [notice] = wording.write(
            [wording.Event(self.owner.pk, channel, payload, language)], lock_screen=True
        )
        return notice

    def assert_state(self, journey, status) -> None:
        journey.refresh_from_db()
        self.assertEqual(journey.status, status)
        self.assertEqual(journey.published_at is not None, status == Journey.Status.ACTIVE)


class TicketApprovalTests(AutoPublishWorld, TestCase):
    def setUp(self):
        self.build()

    def outcome(self, journey) -> str:
        """Approve the first leg's ticket and return what the traveler is told."""

        self.approve_ticket(journey.legs.order_by("position").first())
        return self.told(TICKET)[-1].get("trip", "")

    def test_the_last_ticket_posts_the_trip_and_tells_the_traveler_once(self):
        journey = self.trip()

        proof = self.approve_ticket(journey.legs.get())

        self.assert_state(journey, Journey.Status.ACTIVE)
        [payload] = self.told(TICKET)
        self.assertEqual((payload["trip"], payload["journey_id"]), ("live", journey.pk))
        notice = self.says(TICKET, payload)
        self.assertEqual(notice.title, "Your trip to Marseille is live")
        self.assertIn("Senders on this route can now ask you", notice.next_step)
        # Everything a trip published by hand sets off is set off here too.
        self.assertTrue(
            ScheduledJob.objects.filter(
                kind=ScheduledJob.Kind.DISCOVERY_ROUTE_ALERTS, payload__journey_id=journey.pk
            ).exists()
        )
        audit = AdminAuditLog.objects.get(action="flight_proof.approved")
        self.assertEqual(audit.target_id, str(proof.pk))
        self.assertEqual(audit.metadata, {"outcome": "approved", "trip": "live"})

    def test_a_trip_left_to_its_traveler_is_not_posted(self):
        journey = self.trip(auto=False)

        self.assertEqual(self.outcome(journey), "ready")

        self.assert_state(journey, Journey.Status.DRAFT)
        self.assertEqual(
            self.says(TICKET, self.told(TICKET)[-1]).next_step,
            "Everything is approved. Publish your trip when you want.",
        )
        publish_journey(journey=journey, actor=self.owner)
        self.assert_state(journey, Journey.Status.ACTIVE)

    def test_a_trip_waits_for_every_ticket(self):
        journey = self.trip((SEA, self.marseille, self.algiers), (FLIGHT, self.algiers, self.setif))
        sea, flight = journey.legs.order_by("position")

        self.assertEqual(self.outcome(journey), "ticket_missing")
        self.assert_state(journey, Journey.Status.DRAFT)

        self.approve_ticket(flight)
        self.assert_state(journey, Journey.Status.ACTIVE)

    def test_the_traveler_hears_when_another_ticket_is_still_being_checked(self):
        journey = self.trip((SEA, self.marseille, self.algiers), (FLIGHT, self.algiers, self.setif))
        self.ticket(journey.legs.get(position=1), JourneyLegProof.Status.PENDING)

        self.assertEqual(self.outcome(journey), "ticket_review")
        self.assert_state(journey, Journey.Status.DRAFT)

    def test_a_trip_that_has_left_is_not_posted(self):
        journey = self.trip(start=timezone.now() - timedelta(hours=1))

        self.assertEqual(self.outcome(journey), "departed")
        self.assert_state(journey, Journey.Status.DRAFT)

    def test_a_trip_without_an_arrival_time_is_not_posted(self):
        journey = self.trip()
        JourneyLeg.objects.filter(journey=journey).update(arrive_at=None)

        self.assertEqual(self.outcome(journey), "arrival_missing")
        self.assert_state(journey, Journey.Status.DRAFT)

    def test_a_cancelled_trip_stays_cancelled(self):
        journey = self.trip()
        Journey.objects.filter(pk=journey.pk).update(status=Journey.Status.CANCELLED)

        self.assertEqual(self.outcome(journey), "")
        journey.refresh_from_db()
        self.assertEqual(journey.status, Journey.Status.CANCELLED)

    def test_a_trip_staff_paused_is_not_posted(self):
        journey = self.trip()
        Journey.objects.filter(pk=journey.pk).update(
            paused_at=timezone.now(), paused_by_staff=True, pause_reason="Under review"
        )

        self.assertEqual(self.outcome(journey), "blocked")
        self.assert_state(journey, Journey.Status.DRAFT)

    def test_an_account_that_is_no_longer_active_posts_nothing(self):
        journey = self.trip()
        User.objects.filter(pk=self.owner.pk).update(is_active=False)

        self.approve_ticket(journey.legs.get())

        self.assert_state(journey, Journey.Status.DRAFT)

    def test_a_member_who_is_leaving_gets_no_trip_posted(self):
        journey = self.trip()
        User.objects.filter(pk=self.owner.pk).update(deletion_confirmed_at=timezone.now())

        proof = self.approve_ticket(journey.legs.get())

        self.assertEqual(proof.status, JourneyLegProof.Status.APPROVED)
        self.assertNotIn("trip", self.told(TICKET)[-1])
        self.assert_state(journey, Journey.Status.DRAFT)

    def test_a_traveler_who_has_not_accepted_the_terms_publishes_it_themselves(self):
        journey = self.trip()
        User.objects.filter(pk=self.owner.pk).update(terms_version="2025-01-01")

        self.assertEqual(self.outcome(journey), "ready")
        self.assert_state(journey, Journey.Status.DRAFT)

    def test_a_refused_ticket_posts_nothing_and_says_nothing_of_the_trip(self):
        journey = self.trip()

        for decision in ("rejected", "resubmission_requested"):
            self.approve_ticket(journey.legs.get(), decision)

        self.assert_state(journey, Journey.Status.DRAFT)
        self.assertTrue(all("trip" not in payload for payload in self.told(TICKET)))

    def test_the_same_approval_sent_twice_posts_once(self):
        journey = self.trip()
        proof = self.approve_ticket(journey.legs.get())
        journey.refresh_from_db()
        published_at = journey.published_at

        self.decide_ticket(proof)

        journey.refresh_from_db()
        self.assertEqual(journey.published_at, published_at)
        self.assertEqual(len(self.told(TICKET)), 1)

    def test_the_email_says_what_became_of_the_trip(self):
        journey = self.trip()
        self.approve_ticket(journey.legs.get())
        message = OutboundMessage.objects.get(kind=OutboundMessage.Kind.LEG_PROOF_STATUS)
        self.assertEqual(message.context["trip"], "live")

        for trip, words in (
            ("live", "Your trip is now live."),
            ("ready", "Open the Wassla app to publish your trip."),
            ("departed", "its departure time has passed"),
            ("id_missing", "Your trip is not live yet."),
            ("", "can be used for matching"),
        ):
            with self.subTest(trip=trip):
                message.context["trip"] = trip
                self.assertIn(words, str(_build_document(message).paragraphs[0]))


class IdentityApprovalTests(AutoPublishWorld, TestCase):
    def setUp(self):
        self.build(verified=False)

    def test_an_approved_ticket_waits_for_the_identity_then_the_identity_posts_it(self):
        journey = self.trip()
        self.approve_ticket(journey.legs.get())
        self.assertEqual(self.told(TICKET)[-1]["trip"], "id_missing")
        self.assert_state(journey, Journey.Status.DRAFT)

        submission = self.submit_id()
        self.decide_id(submission)

        self.assert_state(journey, Journey.Status.ACTIVE)
        [payload] = self.told(KYC)
        self.assertEqual((payload["trip"], payload["journey_id"]), ("live", journey.pk))
        self.assertEqual(self.says(KYC, payload).title, "Your trip to Marseille is live")
        audit = AdminAuditLog.objects.get(action="kyc.approved")
        self.assertEqual(
            audit.metadata, {"outcome": "approved", "published_journeys": [journey.pk]}
        )
        message = OutboundMessage.objects.get(kind=OutboundMessage.Kind.KYC_STATUS)
        self.assertIn("Your trip is now live.", str(_build_document(message).paragraphs[0]))

    def test_the_traveler_hears_that_the_identity_is_being_checked(self):
        journey = self.trip()
        self.submit_id()

        self.approve_ticket(journey.legs.get())

        self.assertEqual(self.told(TICKET)[-1]["trip"], "id_review")

    def test_a_trip_that_needs_no_ticket_is_posted_by_the_identity(self):
        journey = self.trip((DRIVE, self.algiers, self.setif))

        self.decide_id(self.submit_id())

        self.assert_state(journey, Journey.Status.ACTIVE)

    def test_each_waiting_trip_is_posted_or_named_with_what_it_lacks(self):
        ready = self.trip((DRIVE, self.algiers, self.setif))
        lacking = self.trip(start=self.now + timedelta(days=6))
        theirs = self.trip((DRIVE, self.algiers, self.setif), auto=False, start=self.now + timedelta(days=9))
        gone = self.trip((DRIVE, self.algiers, self.setif), start=self.now - timedelta(days=2))

        self.decide_id(self.submit_id())

        self.assert_state(ready, Journey.Status.ACTIVE)
        for journey in (lacking, theirs, gone):
            self.assert_state(journey, Journey.Status.DRAFT)
        self.assertEqual(
            [(payload["journey_id"], payload["trip"]) for payload in self.told(KYC)],
            [(ready.pk, "live"), (lacking.pk, "ticket_missing")],
        )

    def test_an_approval_that_touches_no_trip_reads_as_before(self):
        self.trip((DRIVE, self.algiers, self.setif), auto=False)

        self.decide_id(self.submit_id())

        [payload] = self.told(KYC)
        self.assertNotIn("trip", payload)
        self.assertEqual(self.says(KYC, payload).title, "Your ID is verified")

    def test_a_member_who_is_leaving_gets_no_trip_posted(self):
        journey = self.trip((DRIVE, self.algiers, self.setif))
        User.objects.filter(pk=self.owner.pk).update(deletion_confirmed_at=timezone.now())

        self.decide_id(self.submit_id())

        self.assert_state(journey, Journey.Status.DRAFT)
        [payload] = self.told(KYC)
        self.assertNotIn("trip", payload)

    def test_a_refused_identity_posts_nothing(self):
        journey = self.trip((DRIVE, self.algiers, self.setif))

        self.decide_id(self.submit_id(), "rejected")

        self.assert_state(journey, Journey.Status.DRAFT)

    def test_another_travelers_trip_is_untouched(self):
        other = self.make_journey(
            self.person("auto-other@example.com", verified=False),
            [(DRIVE, self.algiers, self.setif)],
            status=Journey.Status.DRAFT,
        )
        Journey.objects.filter(pk=other.pk).update(auto_publish=True)

        self.decide_id(self.submit_id())

        other.refresh_from_db()
        self.assertEqual(other.status, Journey.Status.DRAFT)


class ChoiceTests(AutoPublishWorld, TestCase):
    def setUp(self):
        self.build()
        self.api = _client(self.owner)

    def body(self, **extra) -> dict:
        depart = self.now + timedelta(days=3)
        return {
            "start_place_id": self.alg.pk,
            "destination_place_id": self.cdg.pk,
            "legs": [
                {
                    "mode": FLIGHT,
                    "origin_place_id": self.alg.pk,
                    "destination_place_id": self.cdg.pk,
                    "depart_at": depart.isoformat(),
                    "arrive_at": (depart + timedelta(hours=2)).isoformat(),
                    "capacity_kg": "10.00",
                    "flight_number": "AH1000",
                }
            ],
            **extra,
        }

    def choose(self, journey, enabled, api=None):
        return (api or self.api).post(
            f"/api/journeys/{journey.pk}/auto-publish", {"enabled": enabled}, format="json"
        )

    def test_a_new_trip_keeps_the_choice_it_was_saved_with(self):
        for sent, stored in (({"auto_publish": True}, True), ({"auto_publish": False}, False), ({}, False)):
            with self.subTest(sent=sent):
                response = self.api.post("/api/journeys", self.body(**sent), format="json")
                self.assertEqual(response.status_code, 201, response.data)
                self.assertIs(response.data["auto_publish"], stored)
                self.assertEqual(response.data["status"], "draft")

    def test_the_traveler_changes_their_mind(self):
        journey = self.trip()

        response = self.choose(journey, False)
        self.assertEqual((response.status_code, response.data["auto_publish"]), (200, False))
        self.approve_ticket(journey.legs.get())
        self.assert_state(journey, Journey.Status.DRAFT)

        # Everything is approved already: turning it on posts the trip now.
        response = self.choose(journey, True)
        self.assertEqual((response.status_code, response.data["status"]), (200, "active"))
        self.assert_state(journey, Journey.Status.ACTIVE)

    def test_turning_it_on_early_only_records_the_choice(self):
        journey = self.trip(auto=False)

        response = self.choose(journey, True)

        self.assertEqual((response.data["auto_publish"], response.data["status"]), (True, "draft"))

    def test_an_edit_keeps_the_choice_and_the_new_check_respects_it(self):
        for auto, status in ((True, "active"), (False, "draft")):
            with self.subTest(auto=auto):
                journey = self.trip(auto=auto)
                leg = journey.legs.get()
                proof = self.ticket(leg, JourneyLegProof.Status.APPROVED)
                body = self.body()
                body["legs"][0].update(id=leg.pk, flight_number="AH2000")

                response = self.api.patch(f"/api/journeys/{journey.pk}", body, format="json")

                self.assertEqual(response.status_code, 200, response.data)
                self.assertEqual(response.data["route_change"]["proofs_reset_for_review"], 1)
                self.assertIs(response.data["auto_publish"], auto)
                self.assert_state(journey, Journey.Status.DRAFT)
                self.decide_ticket(proof)
                self.assert_state(journey, status)

    def test_the_choice_closes_once_the_trip_is_live(self):
        journey = self.trip((DRIVE, self.algiers, self.setif))
        publish_journey(journey=journey, actor=self.owner)

        response = self.choose(journey, False)

        self.assertEqual((response.status_code, response.data["code"]), (409, "journey_not_editable"))

    def test_only_the_traveler_chooses_and_only_they_see_the_choice(self):
        journey = self.trip((DRIVE, self.algiers, self.setif))
        other = _client(self.person("auto-stranger@example.com"))

        response = self.choose(journey, False, api=other)
        self.assertEqual((response.status_code, response.data["code"]), (403, "journey_not_owned"))
        journey.refresh_from_db()
        self.assertTrue(journey.auto_publish)

        publish_journey(journey=journey, actor=self.owner)
        seen = other.get(f"/api/journeys/{journey.pk}")
        self.assertEqual(seen.status_code, 200)
        self.assertIsNone(seen.data["auto_publish"])

    def test_the_choice_must_be_yes_or_no(self):
        self.assertEqual(self.choose(self.trip(), "perhaps").status_code, 400)


@unittest.skipUnless(connection.vendor == "postgresql", "needs row locks")
class AutoPublishRaceTests(AutoPublishWorld, TransactionTestCase):
    """Two approvals, or an approval and a tap, never lose the trip or deadlock."""

    def setUp(self):
        # A transaction test empties the tables, seeded rows included.
        seed_business_settings()
        seed_admin_roles()

    def together(self, *calls) -> list:
        gate = Barrier(len(calls))

        def run(call):
            try:
                gate.wait(timeout=10)
                return call()
            except JourneyDomainError as exc:
                return exc.code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(len(calls)) as pool:
            return [future.result(timeout=30) for future in [pool.submit(run, c) for c in calls]]

    def test_ticket_and_identity_approved_at_once_post_the_trip_once(self):
        self.build(verified=False)
        journey = self.trip()
        proof = self.ticket(journey.legs.get(), JourneyLegProof.Status.PENDING)
        submission = self.submit_id()

        self.together(lambda: self.decide_ticket(proof), lambda: self.decide_id(submission))

        self.assert_state(journey, Journey.Status.ACTIVE)
        told = [payload.get("trip") for payload in self.told(TICKET) + self.told(KYC)]
        self.assertEqual(told.count("live"), 1)

    def test_turning_it_on_during_the_approval_posts_the_trip(self):
        self.build(verified=False)
        journey = self.trip((DRIVE, self.algiers, self.setif), auto=False)
        submission = self.submit_id()

        self.together(
            lambda: self.decide_id(submission),
            lambda: set_auto_publish(journey=journey, actor=self.owner, enabled=True),
        )

        self.assert_state(journey, Journey.Status.ACTIVE)

    def test_publishing_by_hand_during_the_approval_posts_the_trip_once(self):
        self.build(verified=False)
        journey = self.trip((DRIVE, self.algiers, self.setif))
        submission = self.submit_id()

        self.together(
            lambda: self.decide_id(submission),
            lambda: publish_journey(journey=journey, actor=self.owner),
        )

        self.assert_state(journey, Journey.Status.ACTIVE)
