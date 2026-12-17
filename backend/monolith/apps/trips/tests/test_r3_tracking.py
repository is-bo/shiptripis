"""R3: clear tracking after pickup, for the sender and the traveler.

What this suite pins, in the order the rules live in `apps.trips.progress`:

* the relaxed order: a forgotten step never blocks the next one, and a report
  a later live report supersedes can neither be made nor retracted;
* the traveler's own departure/arrival estimate, its refusals, its fan-out to
  every funded parcel of the leg, and the reminder it re-times;
* "ask me later": one question silenced, asked again when the silence ends;
* one current question per journey, the latest due one;
* a schedule change replacing the estimate with the new contractual times;
* the reminder inbox resolving on a later report;
* the deal-level tracking projection both parties read; and
* the reminder push copy, per mode and in every launch language.
"""

from __future__ import annotations

import json
from datetime import datetime, timedelta
from unittest.mock import patch
from uuid import uuid4

import pytest

from django.db import connection
from django.test import TestCase, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from apps.boosts.services import set_boost_intent
from apps.core import channels
from apps.deals.models import DealEvent
from apps.deals.tests.phase4_factories import freeze_at
from apps.deals.tracking import tracking_for_deal
from apps.discovery.tests.support import activate_marketplace
from apps.finance.models import ScheduledJob
from apps.matching.v1_services import accept_offer, create_sender_offer
from apps.notifications.models import Notification, PushDevice
from apps.notifications.push import enqueue_fcm_for_event
from apps.notifications.resolution import resolved_notifications
from apps.notifications.tests.factories import push_device
from apps.notifications.tests.test_push import _RedisRecorder, _user
from apps.trips.models import Journey, JourneyLeg, JourneyLegProgress
from apps.trips.progress import (
    current_question,
    due_at,
    expected_at,
    handle_leg_reminder,
    schedule_leg_reminders,
)

from .sea_world import DRIVE, FLIGHT
from .test_l5a_progress import ProgressWorld, client_for
from .test_l9a_schedule_changes import ScheduleWorld


pytestmark = pytest.mark.usefixtures("simulated_stripe")

DEPARTED = JourneyLegProgress.Kind.DEPARTED
ARRIVED = JourneyLegProgress.Kind.ARRIVED
AT_PORT = JourneyLegProgress.Kind.AT_PORT


def instant(value: str) -> datetime:
    """A response instant, whether DRF rendered it with Z or +00:00."""

    return datetime.fromisoformat(value.replace("Z", "+00:00"))


class TrackingActions:
    """The two R3 endpoints, called the way the app calls them."""

    def estimate(self, leg, *, depart=None, arrive=None, client=None, journey=None):
        body = {}
        if depart is not None:
            body["expected_depart_at"] = depart.isoformat()
        if arrive is not None:
            body["expected_arrive_at"] = arrive.isoformat()
        return (client or self.traveler_client).post(
            reverse(
                "journey-leg-estimate",
                args=((journey or self.journey).pk, leg.pk),
            ),
            body,
            format="json",
        )

    def snooze(self, leg, kind, *, client=None, journey=None):
        return (client or self.traveler_client).post(
            reverse(
                "journey-leg-progress-snooze",
                args=((journey or self.journey).pk, leg.pk),
            ),
            {"kind": kind},
            format="json",
        )

    def pending(self):
        response = self.traveler_client.get(reverse("journeys-progress-pending"))
        assert response.status_code == 200
        return response.json()["results"]

    def read_progress(self, journey=None):
        response = self.traveler_client.get(
            reverse("journeys-progress", args=((journey or self.journey).pk,))
        )
        assert response.status_code == 200
        return response.json()


# ---------------------------------------------------------------------------
# The relaxed order
# ---------------------------------------------------------------------------


class RelaxedOrderTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        activate_marketplace({})
        self.go_back_in_time(80)

    def code(self, response):
        return response.json()["code"]

    def test_landed_can_be_reported_without_boarded(self):
        assert self.report(self.first, ARRIVED).status_code == 201
        # The skipped departure can never be reported afterwards.
        assert self.code(self.report(self.first, DEPARTED)) == "progress_out_of_order"

    def test_the_second_leg_can_depart_without_the_first_arriving(self):
        assert self.report(self.second, DEPARTED).status_code == 201
        assert self.code(self.report(self.first, ARRIVED)) == "progress_out_of_order"
        # The line that was not skipped stays reachable.
        assert self.report(self.second, ARRIVED).status_code == 201

    def test_retraction_is_refused_while_a_later_event_is_live(self):
        departed = self.report(self.first, DEPARTED).json()["id"]
        later = self.report(self.second, DEPARTED).json()["id"]

        response = self.retract(departed)
        assert (response.status_code, response.json()["code"]) == (
            409,
            "progress_has_followup",
        )
        # The later report has nothing after it, so it can be taken back.
        assert self.retract(later).status_code == 200
        assert self.retract(departed).status_code == 200


# ---------------------------------------------------------------------------
# The traveler's estimate
# ---------------------------------------------------------------------------


class EstimateTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        activate_marketplace({})
        self.go_back_in_time(72)

    def code(self, response):
        return response.json()["code"]

    def events(self, kind=DealEvent.Kind.TRAVELER_ESTIMATE):
        return DealEvent.objects.filter(kind=kind)

    def test_at_least_one_time_is_required(self):
        response = self.estimate(self.first)
        assert response.status_code == 400
        assert self.events().count() == 0

    def test_only_the_owner_estimates_and_only_on_this_journey(self):
        stranger = self.estimate(
            self.first,
            depart=self.first.depart_at + timedelta(minutes=30),
            client=client_for(self.sender),
        )
        assert (stranger.status_code, stranger.json()["code"]) == (
            403,
            "journey_not_owned",
        )

        elsewhere = self.make_journey(
            self.traveler, [(DRIVE, self.oran, self.algiers)]
        )
        leg = elsewhere.legs.get()
        foreign = self.estimate(leg, depart=self.now + timedelta(hours=1))
        assert (foreign.status_code, foreign.json()["code"]) == (
            404,
            "progress_not_found",
        )

    def test_a_finished_journey_takes_no_estimate(self):
        Journey.objects.filter(pk=self.journey.pk).update(
            status=Journey.Status.CANCELLED
        )
        response = self.estimate(
            self.first, depart=self.first.depart_at + timedelta(minutes=30)
        )
        assert (response.status_code, response.json()["code"]) == (
            409,
            "journey_not_reportable",
        )

    def test_an_estimate_in_the_past_is_refused(self):
        response = self.estimate(
            self.first, depart=timezone.now() - timedelta(minutes=6)
        )
        assert self.code(response) == "progress_estimate_in_past"

    def test_beyond_two_days_past_the_contract_needs_new_trip_times(self):
        response = self.estimate(
            self.first, depart=self.first.depart_at + timedelta(hours=48, minutes=1)
        )
        assert self.code(response) == "progress_estimate_too_late"
        assert self.events().count() == 0

    def test_the_arrival_must_come_after_the_departure(self):
        depart = self.first.depart_at + timedelta(hours=1)
        response = self.estimate(
            self.first, depart=depart, arrive=depart - timedelta(minutes=30)
        )
        assert self.code(response) == "progress_estimate_order"

        # Only the arrival sent: it is compared with the contractual departure.
        equal = self.estimate(self.first, arrive=self.first.depart_at)
        assert self.code(equal) == "progress_estimate_order"

    def test_a_departure_estimate_closes_once_departure_is_reported(self):
        self.report(self.first, DEPARTED)
        response = self.estimate(
            self.first, depart=self.first.depart_at + timedelta(minutes=30)
        )
        assert (response.status_code, self.code(response)) == (
            409,
            "progress_estimate_closed",
        )
        # The arrival side is still open.
        assert self.estimate(
            self.first, arrive=self.first.arrive_at + timedelta(minutes=10)
        ).status_code == 200

    def test_an_arrival_estimate_closes_once_a_later_event_is_live(self):
        self.report(self.second, DEPARTED)
        response = self.estimate(
            self.first, arrive=self.first.arrive_at + timedelta(minutes=30)
        )
        assert (response.status_code, self.code(response)) == (
            409,
            "progress_estimate_closed",
        )

    def test_saying_the_contractual_time_means_on_schedule(self):
        later = self.first.depart_at + timedelta(minutes=30)
        response = self.estimate(self.first, depart=later)
        assert response.status_code == 200
        self.first.refresh_from_db()
        assert self.first.expected_depart_at == later
        assert self.first.estimate_reported_at is not None
        assert response.json()["legs"][0]["expected_depart_at"]

        response = self.estimate(self.first, depart=self.first.depart_at)
        assert response.status_code == 200
        assert response.json()["legs"][0]["expected_depart_at"] is None
        self.first.refresh_from_db()
        assert self.first.expected_depart_at is None

    def test_the_same_estimate_twice_sends_one_event(self):
        when = self.first.depart_at + timedelta(minutes=30)
        assert self.estimate(self.first, depart=when).status_code == 200
        first_event = self.events().get()
        stamped = JourneyLeg.objects.get(pk=self.first.pk).estimate_reported_at
        assert stamped is not None

        assert self.estimate(self.first, depart=when).status_code == 200
        assert list(self.events().values_list("pk", flat=True)) == [first_event.pk]
        # A no-op leaves the row alone, stamp included.
        leg = JourneyLeg.objects.get(pk=self.first.pk)
        assert (leg.expected_depart_at, leg.estimate_reported_at) == (when, stamped)
        assert JourneyLegProgress.objects.filter(leg=self.first).count() == 0

    def test_it_reaches_every_funded_parcel_on_the_leg_once(self):
        # Both parcels ride the second leg.
        fixed = timezone.now()
        when = self.second.depart_at + timedelta(minutes=30)
        with (
            patch(
                "apps.trips.progress.timezone.now", return_value=fixed
            ),
            patch(
                "apps.core.redis_bus.publish_after_commit"
            ) as publish,
        ):
            response = self.estimate(self.second, depart=when)
        assert response.status_code == 200, response.content

        rows = list(self.events().order_by("deal_id"))
        assert [row.deal_id for row in rows] == [self.deal_a.pk, self.deal_b.pk]
        assert all(row.actor_id == self.traveler.pk for row in rows)
        for row in rows:
            assert row.payload == {
                "source": "traveler_reported",
                "leg_id": self.second.pk,
                "expected_depart_at": when.isoformat(),
                "expected_arrive_at": None,
                "reported_at": fixed.isoformat(),
            }

        assert publish.call_count == 2
        assert {call.args[0] for call in publish.call_args_list} == {
            channels.DEAL_PROGRESS_REPORTED
        }
        assert {
            call.kwargs["idempotency_key"] for call in publish.call_args_list
        } == {
            f"estimate:{self.second.pk}:{int(fixed.timestamp())}:{deal.pk}"
            for deal in (self.deal_a, self.deal_b)
        }
        assert all(
            call.kwargs["targets"] == [row.deal.sender_id]
            and call.args[1]["progress_kind"] == "estimate"
            for call, row in zip(publish.call_args_list, rows)
        )

    def test_the_question_moves_with_the_estimate_and_the_old_job_stops(self):
        schedule_leg_reminders(self.journey)
        old = self.first.depart_at
        when = old + timedelta(minutes=30)
        assert self.estimate(self.first, depart=when).status_code == 200

        jobs = ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.LEG_REMINDER,
            payload__leg_id=self.first.pk,
            payload__kind=DEPARTED,
        )
        job = jobs.get(payload__planned_at=when.isoformat())
        # A drive is asked 30 minutes after the expected departure.
        assert job.run_at == when + timedelta(minutes=30)

        stale = {
            "leg_id": self.first.pk,
            "kind": DEPARTED,
            "planned_at": old.isoformat(),
            "attempt": 0,
        }
        assert handle_leg_reminder(stale) == "schedule_changed"

    def test_the_response_is_the_whole_progress_view(self):
        response = self.estimate(
            self.first, depart=self.first.depart_at + timedelta(minutes=30)
        )
        body = response.json()
        assert body["journey_id"] == self.journey.pk
        assert set(body) == {
            "journey_id",
            "status",
            "current_question",
            "legs",
            "server_time",
        }
        assert body["legs"][0]["estimate_reported_at"]


# ---------------------------------------------------------------------------
# Ask me later
# ---------------------------------------------------------------------------


class SnoozeTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        activate_marketplace({})
        self.go_back_in_time(80)

    def code(self, response):
        return response.json()["code"]

    def test_it_silences_home_and_schedules_one_return(self):
        response = self.snooze(self.second, ARRIVED)
        assert response.status_code == 200, response.content

        self.second.refresh_from_db()
        ask_after = self.second.arrive_ask_after
        assert ask_after is not None and ask_after > timezone.now()

        job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.LEG_REMINDER, key__contains=":snooze"
        )
        assert job.run_at == ask_after
        assert job.payload["kind"] == ARRIVED
        assert job.payload["planned_at"] == expected_at(
            self.second, ARRIVED
        ).isoformat()

        body = response.json()
        assert body["current_question"]["leg_id"] == self.second.pk
        assert body["current_question"]["kind"] == ARRIVED
        assert instant(body["current_question"]["snoozed_until"]) == ask_after
        assert self.pending() == []

    def test_an_older_question_job_returns_snoozed(self):
        assert self.snooze(self.second, ARRIVED).status_code == 200
        payload = {
            "leg_id": self.second.pk,
            "kind": ARRIVED,
            "planned_at": expected_at(self.second, ARRIVED).isoformat(),
            "attempt": 0,
        }
        assert handle_leg_reminder(payload) == "snoozed"
        assert not Notification.objects.filter(
            channel=channels.JOURNEY_LEG_REMINDER
        ).exists()

    def test_the_snooze_job_asks_again_when_the_silence_ends(self):
        due = {
            "leg_id": self.second.pk,
            "kind": ARRIVED,
            "planned_at": expected_at(self.second, ARRIVED).isoformat(),
            "attempt": 0,
        }
        assert handle_leg_reminder(due) == "notified"  # the first ask
        assert self.snooze(self.second, ARRIVED).status_code == 200
        self.second.refresh_from_db()
        job = ScheduledJob.objects.get(key__contains=":snooze")

        with freeze_at(self.second.arrive_ask_after + timedelta(seconds=1)):
            assert handle_leg_reminder(job.payload) == "notified"

        notes = Notification.objects.filter(
            channel=channels.JOURNEY_LEG_REMINDER, recipient=self.traveler
        ).order_by("pk")
        # "Ask me later" is a new question, not a silent no-op.
        assert notes.count() == 2
        assert notes.last().payload["progress_kind"] == ARRIVED
        assert notes.last().payload["mode"] == DRIVE
        # ...and it keeps reminding on its own chain, not the silenced one's.
        repeat = ScheduledJob.objects.get(
            key__contains=":snooze", payload__attempt=1
        )
        assert repeat.payload["snooze_at"] == job.payload["snooze_at"]

    def test_an_answered_question_is_not_snoozed(self):
        assert self.report(self.second, ARRIVED).status_code == 201
        response = self.snooze(self.second, ARRIVED)
        assert response.status_code == 200
        self.second.refresh_from_db()
        assert self.second.arrive_ask_after is None
        assert not ScheduledJob.objects.filter(key__contains=":snooze").exists()

    def test_only_a_departure_or_an_arrival_can_be_snoozed(self):
        response = self.snooze(self.second, AT_PORT)
        assert (response.status_code, self.code(response)) == (
            400,
            "progress_kind_not_allowed",
        )

    def test_only_the_owner_snoozes(self):
        stranger = self.snooze(
            self.second, ARRIVED, client=client_for(self.sender)
        )
        assert (stranger.status_code, stranger.json()["code"]) == (
            403,
            "journey_not_owned",
        )


# ---------------------------------------------------------------------------
# One current question
# ---------------------------------------------------------------------------


class CurrentQuestionTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        activate_marketplace({})

    def test_a_flight_departure_is_asked_twenty_minutes_before_it_leaves(self):
        journey = self.make_journey(self.traveler, [(FLIGHT, self.alg, self.cdg)])
        leg = journey.legs.get()
        assert due_at(leg, DEPARTED) == leg.depart_at - timedelta(minutes=20)
        assert due_at(leg, ARRIVED) == leg.arrive_at + timedelta(minutes=60)

        drive = self.make_journey(
            self.traveler, [(DRIVE, self.algiers, self.setif)]
        )
        leg = drive.legs.get()
        assert due_at(leg, DEPARTED) == leg.depart_at + timedelta(minutes=30)

    def test_the_board_moment_is_a_business_setting(self):
        journey = self.make_journey(self.traveler, [(FLIGHT, self.alg, self.cdg)])
        leg = journey.legs.get()
        activate_marketplace({"reminders": {"board_before_minutes": 45}})
        assert due_at(leg, DEPARTED) == leg.depart_at - timedelta(minutes=45)

    def test_the_latest_due_question_wins_and_an_older_chain_stops(self):
        self.go_back_in_time(80)
        question = current_question(self.journey)
        assert (question[0].pk, question[1]) == (self.second.pk, ARRIVED)

        older = {
            "leg_id": self.first.pk,
            "kind": DEPARTED,
            "planned_at": expected_at(self.first, DEPARTED).isoformat(),
            "attempt": 0,
        }
        assert handle_leg_reminder(older) == "not_current"

    def test_a_leg_without_a_funded_parcel_asks_nothing(self):
        quiet = self.make_journey(
            self.traveler,
            [(DRIVE, self.oran, self.algiers)],
            start=self.now - timedelta(hours=72),
        )
        assert current_question(quiet) is None

    def test_an_estimate_moves_the_due_moment(self):
        when = self.first.depart_at + timedelta(hours=1)
        assert self.estimate(self.first, depart=when).status_code == 200
        self.first.refresh_from_db()
        assert due_at(self.first, DEPARTED) == when + timedelta(minutes=30)

    def test_an_early_estimate_does_not_ask_before_the_report_window_opens(self):
        journey = self.make_journey(self.traveler, [(FLIGHT, self.alg, self.cdg)])
        leg = journey.legs.get()
        early = self.now + timedelta(minutes=30)
        JourneyLeg.objects.filter(pk=leg.pk).update(
            expected_depart_at=early,
            expected_arrive_at=early + timedelta(hours=2),
        )
        leg.refresh_from_db()

        assert due_at(leg, DEPARTED) == leg.depart_at - timedelta(hours=3)


# ---------------------------------------------------------------------------
# A schedule change replaces the estimate
# ---------------------------------------------------------------------------


class ScheduleChangeClearsTests(TrackingActions, ScheduleWorld, TestCase):
    def setUp(self):
        self.build_schedule_world()
        activate_marketplace({})

    def test_new_trip_times_clear_the_estimate_and_the_snooze(self):
        assert self.estimate(
            self.second, depart=self.second.depart_at + timedelta(minutes=45)
        ).status_code == 200
        assert self.snooze(self.second, ARRIVED).status_code == 200
        self.second.refresh_from_db()
        assert self.second.expected_depart_at is not None
        assert self.second.arrive_ask_after is not None

        response = self.propose(self.later(60))
        assert response.status_code == 201, response.content

        self.second.refresh_from_db()
        assert self.second.expected_depart_at is None
        assert self.second.expected_arrive_at is None
        assert self.second.estimate_reported_at is None
        assert self.second.depart_ask_after is None
        assert self.second.arrive_ask_after is None

    def test_the_deal_tracking_follows_the_new_times(self):
        assert self.propose(self.later(60)).status_code == 201
        self.second.refresh_from_db()
        tracking = tracking_for_deal(deal=self.deal_a, viewer_id=self.sender.pk)
        leg = next(row for row in tracking if row["position"] == 1)
        departed = next(
            event for event in leg["events"] if event["kind"] == DEPARTED
        )
        assert departed["scheduled_at"] == self.second.depart_at


# ---------------------------------------------------------------------------
# Reads: progress_view and pending_questions
# ---------------------------------------------------------------------------


class ProgressReadTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        activate_marketplace({})
        self.go_back_in_time(80)

    def test_a_leg_names_its_expectations_and_what_can_be_estimated(self):
        # A future trip: every estimate here is sensible, nothing is due yet.
        journey = self.make_journey(
            self.traveler, [(DRIVE, self.oran, self.algiers)]
        )
        leg = journey.legs.get()
        when = leg.depart_at + timedelta(hours=1)
        assert self.estimate(leg, depart=when, journey=journey).status_code == 200

        body = self.read_progress(journey)
        row = body["legs"][0]
        assert set(row) >= {
            "expected_depart_at",
            "expected_arrive_at",
            "estimate_reported_at",
            "can_estimate_departure",
            "can_estimate_arrival",
        }
        assert instant(row["expected_depart_at"]) == when
        assert row["expected_arrive_at"] is None
        assert row["estimate_reported_at"]
        assert row["can_estimate_departure"] is True
        assert row["can_estimate_arrival"] is True
        assert body["current_question"] is None

    def test_the_current_question_is_named_on_the_read(self):
        body = self.read_progress()
        question = body["current_question"]
        assert set(question) == {
            "leg_id",
            "kind",
            "mode",
            "expected_at",
            "snoozed_until",
        }
        assert (question["leg_id"], question["kind"], question["mode"]) == (
            self.second.pk,
            ARRIVED,
            DRIVE,
        )
        assert instant(question["expected_at"]) == self.second.arrive_at
        assert question["snoozed_until"] is None

    def test_each_leg_carries_its_zones_and_the_same_events_the_senders_read(self):
        assert self.report(self.second, DEPARTED).status_code == 201
        body = self.read_progress()
        assert body["server_time"]
        row = body["legs"][1]
        assert row["origin_time_zone"] == self.second.origin_place.time_zone
        assert row["destination_time_zone"] == (
            self.second.destination_place.time_zone
        )
        assert [(e["kind"], e["state"]) for e in row["events"]] == [
            (DEPARTED, "confirmed"),
            (ARRIVED, "pending"),
        ]
        # The first leg's steps were never answered and are behind the report.
        assert {e["state"] for e in body["legs"][0]["events"]} == {"not_reported"}

    def test_a_reported_kind_can_no_longer_be_estimated(self):
        assert self.report(self.second, DEPARTED).status_code == 201
        leg = self.read_progress()["legs"][1]
        assert leg["can_estimate_departure"] is False
        assert leg["can_estimate_arrival"] is True

        assert self.report(self.second, ARRIVED).status_code == 201
        leg = self.read_progress()["legs"][1]
        assert leg["can_estimate_arrival"] is False

    def test_the_pending_question_carries_its_contract_and_its_expectation(self):
        (question,) = self.pending()
        assert set(question) == {
            "journey_id",
            "leg_id",
            "kind",
            "mode",
            "place_name",
            "time_zone",
            "planned_at",
            "expected_at",
        }
        assert question["mode"] == DRIVE
        assert question["time_zone"] == self.second.destination_place.time_zone
        # With no estimate both instants are the contractual time.
        assert instant(question["planned_at"]) == self.second.arrive_at
        assert instant(question["expected_at"]) == self.second.arrive_at


# ---------------------------------------------------------------------------
# The inbox answers itself
# ---------------------------------------------------------------------------


class ReminderResolutionTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        activate_marketplace({})
        self.go_back_in_time(80)

    def notify(self, leg, kind):
        return Notification.objects.create(
            recipient=self.traveler,
            channel=channels.JOURNEY_LEG_REMINDER,
            event_id=f"r3-{uuid4().hex}",
            payload={
                "journey_id": self.journey.pk,
                "leg_id": leg.pk,
                "progress_kind": kind,
            },
        )

    def resolved(self, note):
        return resolved_notifications(self.traveler).get(pk=note.pk).resolved

    def test_its_own_report_answers_it(self):
        note = self.notify(self.second, ARRIVED)
        assert self.resolved(note) is False
        self.report(self.second, ARRIVED)
        assert self.resolved(note) is True

    def test_a_later_kind_on_the_same_leg_answers_it(self):
        note = self.notify(self.first, DEPARTED)
        self.report(self.first, ARRIVED)
        assert self.resolved(note) is True

    def test_a_live_report_on_a_later_leg_answers_it(self):
        note = self.notify(self.first, ARRIVED)
        self.report(self.second, DEPARTED)
        assert self.resolved(note) is True

    def test_an_earlier_report_leaves_it_open(self):
        note = self.notify(self.second, ARRIVED)
        self.report(self.first, DEPARTED)
        assert self.resolved(note) is False


# ---------------------------------------------------------------------------
# The deal-level tracking projection
# ---------------------------------------------------------------------------


class DealTrackingTests(TrackingActions, ProgressWorld, TestCase):
    def setUp(self):
        self.build_progress_world()
        # A parcel riding only the first leg, funded before the clock moves.
        self.first_only = self.funded_deal(self.sender, 0, 0)
        activate_marketplace({})
        self.go_back_in_time(72)

    def tracking(self, deal=None, viewer=None):
        return tracking_for_deal(
            deal=deal or self.deal_a,
            viewer_id=(viewer or self.sender).pk,
        )

    def states(self, deal=None):
        return {
            (leg["position"], event["kind"]): event["state"]
            for leg in self.tracking(deal)
            for event in leg["events"]
        }

    def test_the_shape_is_the_frozen_route_and_the_events(self):
        tracking = self.tracking()
        assert [leg["position"] for leg in tracking] == [0, 1]
        assert all(leg["mode"] == DRIVE for leg in tracking)
        for leg in tracking:
            assert set(leg) == {"leg_id", "position", "mode", "events"}
            for event in leg["events"]:
                assert set(event) == {
                    "kind",
                    "scheduled_at",
                    "expected_at",
                    "confirmed_at",
                    "state",
                }
        # Both parties read the same document.
        assert self.tracking(viewer=self.traveler) == tracking

    def test_each_leg_starts_pending(self):
        assert self.states() == {
            (0, DEPARTED): "pending",
            (0, ARRIVED): "pending",
            (1, DEPARTED): "pending",
            (1, ARRIVED): "pending",
        }

    def test_a_report_confirms_and_a_later_one_supersedes_the_rest(self):
        with freeze_at(self.second.depart_at + timedelta(seconds=1)):
            self.report(self.second, ARRIVED)
        assert self.states() == {
            (0, DEPARTED): "not_reported",
            (0, ARRIVED): "not_reported",
            (1, DEPARTED): "not_reported",
            (1, ARRIVED): "confirmed",
        }
        tracking = self.tracking()
        confirmed = next(
            event
            for leg in tracking
            for event in leg["events"]
            if event["state"] == "confirmed"
        )
        assert confirmed["confirmed_at"] is not None

    def test_an_estimate_is_shown_but_never_the_scheduled_time(self):
        when = self.first.depart_at + timedelta(minutes=30)
        assert self.estimate(self.first, depart=when).status_code == 200
        leg = self.tracking()[0]
        departed = next(event for event in leg["events"] if event["kind"] == DEPARTED)
        arrived = next(event for event in leg["events"] if event["kind"] == ARRIVED)
        assert departed["expected_at"] == when
        assert arrived["expected_at"] is None
        assert departed["scheduled_at"] == self.first.depart_at

    def test_a_deal_sees_only_its_own_legs(self):
        # deal_b rides the second leg only.
        tracking = self.tracking(self.deal_b, viewer=self.other_sender)
        assert [leg["position"] for leg in tracking] == [1]

    def test_supersession_is_read_over_the_whole_journey(self):
        # A parcel riding only the first leg; a report on the second leg is
        # outside its route yet it answers the first leg's questions.
        self.report(self.second, DEPARTED)
        assert self.states(self.first_only) == {
            (0, DEPARTED): "not_reported",
            (0, ARRIVED): "not_reported",
        }

    def test_an_outsider_and_an_unfunded_deal_get_nothing(self):
        assert self.tracking(viewer=self.other_sender) is None
        client = client_for(self.other_sender)
        response = client.get(reverse("deals-detail", args=[self.deal_a.pk]))
        assert response.status_code == 404

        parcel = self.request_over(self.sender, self.journey, 1, 1, weight="1.20")
        legs = list(self.journey.legs.order_by("position"))
        offer = create_sender_offer(
            sender=self.sender,
            delivery_request=parcel,
            journey=self.journey,
            start_leg_id=legs[1].pk,
            end_leg_id=legs[1].pk,
        )
        # A Boost leaves the deal unfunded after acceptance (FP).
        set_boost_intent(
            delivery_request_id=parcel.pk,
            actor_id=self.sender.pk,
            amount_eur_cents=500,
        )
        unfunded = accept_offer(pending_offer=offer, actor=self.traveler).deal
        assert unfunded.funded_at is None
        assert tracking_for_deal(deal=unfunded, viewer_id=self.sender.pk) is None

    def test_the_detail_endpoint_carries_it(self):
        body = client_for(self.sender).get(
            reverse("deals-detail", args=[self.deal_a.pk])
        ).json()
        assert [leg["position"] for leg in body["tracking"]] == [0, 1]

    def test_the_detail_stays_within_its_query_budget(self):
        client = client_for(self.sender)
        path = reverse("deals-detail", args=[self.deal_a.pk])
        client.get(path)  # warm any first-request caches

        with CaptureQueriesContext(connection) as captured:
            response = client.get(path)
        assert response.status_code == 200
        assert len(captured.captured_queries) <= 16


# ---------------------------------------------------------------------------
# Push copy
# ---------------------------------------------------------------------------


@override_settings(FCM_ENABLED=True, FCM_STREAM="notif:fcm")
class ReminderPushCopyTests(TestCase):
    def push(self, payload: dict) -> list[dict]:
        recorder = _RedisRecorder()
        users = [
            _user(f"r3-{language}-{uuid4().hex[:6]}@example.com", language)
            for language in ("en", "fr", "ar")
        ]
        event_id = f"event-{uuid4().hex}"
        for user in users:
            push_device(
                user=user,
                installation_id=uuid4(),
                token=f"fcm-token-{uuid4().hex}",
                platform=PushDevice.Platform.ANDROID,
            )
            Notification.objects.create(
                recipient=user,
                channel=channels.JOURNEY_LEG_REMINDER,
                event_id=event_id,
                payload={},
            )
        with patch("apps.core.redis_bus.get_client", return_value=recorder):
            enqueue_fcm_for_event(
                channel=channels.JOURNEY_LEG_REMINDER,
                event_id=event_id,
                payload=payload,
                targets=[user.pk for user in users],
            )
        return [json.loads(entry[1]["payload"]) for entry in recorder.entries]

    def titles(self, payload: dict) -> set[str]:
        return {row["title"] for row in self.push(payload)}

    def test_a_flight_departure_is_worded_for_a_flight_in_every_language(self):
        rows = self.push(
            {
                "progress_kind": DEPARTED,
                "mode": "FLIGHT",
                "journey_id": 1,
                "leg_id": 2,
            }
        )
        assert {row["title"] for row in rows} == {
            "Have you boarded your flight?",
            "Avez-vous embarqué dans votre avion ?",
            "هل صعدت إلى طائرتك؟",
        }
        english = next(row for row in rows if row["title"].startswith("Have"))
        assert english["body"] == (
            "Open Wassla to confirm it so senders can follow their parcel. "
            "Running late? Tell them the new time."
        )
        # The app needs the mode; it is not sensitive.
        assert all(row["data"].get("mode") == "FLIGHT" for row in rows)

    def test_every_mode_and_moment_has_its_own_words(self):
        assert "Have you landed?" in self.titles(
            {"progress_kind": ARRIVED, "mode": "FLIGHT"}
        )
        assert "Have you set off?" in self.titles(
            {"progress_kind": DEPARTED, "mode": "DRIVE"}
        )
        assert "Have you arrived?" in self.titles(
            {"progress_kind": ARRIVED, "mode": "DRIVE"}
        )
        assert "Has your ferry left?" in self.titles(
            {"progress_kind": DEPARTED, "mode": "SEA"}
        )
        assert "Has your ferry arrived?" in self.titles(
            {"progress_kind": ARRIVED, "mode": "SEA"}
        )

    def test_a_missing_mode_keeps_the_generic_copy(self):
        assert self.titles({"progress_kind": DEPARTED}) == {
            "How is your trip going?",
            "Où en est votre trajet ?",
            "كيف تسير رحلتك؟",
        }
