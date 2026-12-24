"""R3: answering a leg reminder from its push notification.

The reminder push carries a signed capability naming one notification and one
phone. "Yes" reports the step and "Ask me later" snoozes it, without a member
token; the answer row's unique notification id is what makes the capability
single-use. What this suite pins:

* "yes" has the same effects as the app's report (sender events, audit row),
  with no Authorization header and even with a stale one;
* "later" silences the question and keeps its repeat chain alive;
* a replay, from the same token or another phone of the same traveler, answers
  nothing; a retracted report does not reopen it either;
* a tampered, expired or foreign-channel token, a signed-out phone and a
  disabled account are refused with their stable codes;
* a step already answered or superseded is answered as such, changing nothing;
* a progress refusal passes through and burns no token;
* the push is one tagged entry per phone, each with its own token, and the
  inbox payload never holds one; and
* the answer payload is exactly its allowlist.
"""

from __future__ import annotations

import json
import time
from datetime import datetime
from unittest.mock import patch
from uuid import uuid4

import pytest

from django.core import signing
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.core import channels
from apps.deals.models import DealEvent
from apps.discovery.tests.support import activate_marketplace
from apps.finance.models import ScheduledJob
from apps.notifications.models import Notification, PushDevice
from apps.notifications import wording
from apps.notifications.push import enqueue_fcm_for_event
from apps.notifications.tests.factories import push_device
from apps.notifications.tests.test_push import _RedisRecorder, _user
from apps.trips.models import Journey, JourneyLegProgress, JourneyLegReminderAnswer
from apps.trips.progress import expected_at, retract_progress
from apps.trips.reminder_answers import MAX_AGE, SALT, mint_answer_token

from .sea_world import DRIVE
from .test_l5a_progress import ProgressWorld

pytestmark = pytest.mark.usefixtures("simulated_stripe")

DEPARTED = JourneyLegProgress.Kind.DEPARTED
ARRIVED = JourneyLegProgress.Kind.ARRIVED


def instant(value: str):
    """A response instant, whether DRF rendered it with Z or +00:00."""

    return datetime.fromisoformat(value.replace("Z", "+00:00"))


class AnswerWorld(ProgressWorld):
    """The L5A world plus one registered phone and a reminder notification."""

    def build_answer_world(self, *, past_hours: int = 80) -> None:
        self.build_progress_world()
        activate_marketplace({})
        if past_hours:
            self.go_back_in_time(past_hours)
        self.device = push_device(
            user=self.traveler,
            installation_id=uuid4(),
            token=f"fcm-token-answer-{uuid4().hex}",
            platform=PushDevice.Platform.ANDROID,
        )
        self.client = APIClient()

    def reminder(
        self,
        *,
        leg=None,
        kind: str = DEPARTED,
        recipient=None,
        channel: str = channels.JOURNEY_LEG_REMINDER,
        journey=None,
    ) -> Notification:
        return Notification.objects.create(
            recipient=recipient or self.traveler,
            channel=channel,
            event_id=f"r3-answer-{uuid4().hex}",
            payload={
                "journey_id": (journey or self.journey).pk,
                "leg_id": (leg or self.first).pk,
                "progress_kind": kind,
                "mode": DRIVE,
                "attempt": 0,
            },
        )

    def token(self, note: Notification, *, device=None) -> str:
        return mint_answer_token(
            notification_id=note.pk, device_id=(device or self.device).pk
        )

    def answer(self, token: str, answer: str = "yes", *, client=None, header=None):
        client = client or self.client
        if header is not None:
            client.credentials(HTTP_AUTHORIZATION=header)
        return client.post(
            reverse("journey-reminder-answer"),
            {"token": token, "answer": answer},
            format="json",
        )

    def audits(self):
        return JourneyLegReminderAnswer.objects.all()


class AnswerYesTests(AnswerWorld, TestCase):
    def setUp(self):
        self.build_answer_world()

    def test_yes_reports_the_step_and_audits_the_phone(self):
        note = self.reminder()
        response = self.answer(self.token(note))

        assert response.status_code == 200, response.content
        body = response.json()
        assert body["result"] == "reported"
        assert (body["journey_id"], body["leg_id"], body["kind"]) == (
            self.journey.pk,
            self.first.pk,
            DEPARTED,
        )
        live = JourneyLegProgress.objects.get(
            leg=self.first, kind=DEPARTED, retracted_at__isnull=True
        )
        assert live.reported_by_id == self.traveler.pk
        # The same effect as the app's report: senders on the leg are told.
        event = DealEvent.objects.get(
            deal=self.deal_a, kind=DealEvent.Kind.TRAVELER_PROGRESS
        )
        assert event.payload["progress_kind"] == DEPARTED
        assert event.actor_id == self.traveler.pk

        row = self.audits().get(notification_id=note.pk)
        assert (row.user_id, row.device_id, row.leg_id) == (
            self.traveler.pk,
            self.device.pk,
            self.first.pk,
        )
        assert (row.kind, row.answer, row.result) == (
            DEPARTED,
            JourneyLegReminderAnswer.Answer.YES,
            JourneyLegReminderAnswer.Result.REPORTED,
        )
        assert row.created_at is not None

    def test_no_bearer_header_is_needed_and_a_garbage_one_changes_nothing(self):
        first = self.reminder(leg=self.first, kind=DEPARTED)
        assert self.answer(self.token(first)).status_code == 200

        second = self.reminder(leg=self.first, kind=ARRIVED)
        garbage = APIClient()
        garbage.credentials(HTTP_AUTHORIZATION="Bearer not-a-real-token")
        response = self.answer(self.token(second), client=garbage)
        assert response.status_code == 200, response.content
        assert response.json()["result"] == "reported"

    def test_later_snoozes_and_keeps_the_repeat_chain(self):
        note = self.reminder()
        response = self.answer(self.token(note), answer="later")

        assert response.status_code == 200, response.content
        body = response.json()
        assert body["result"] == "snoozed"
        self.first.refresh_from_db()
        assert instant(body["snoozed_until"]) == self.first.depart_ask_after
        assert not JourneyLegProgress.objects.filter(leg=self.first).exists()

        job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.LEG_REMINDER, key__contains=":snooze"
        )
        assert job.run_at == self.first.depart_ask_after
        assert job.payload["kind"] == DEPARTED
        assert job.payload["planned_at"] == expected_at(self.first, DEPARTED).isoformat()

        row = self.audits().get(notification_id=note.pk)
        assert (row.answer, row.result) == (
            JourneyLegReminderAnswer.Answer.LATER,
            JourneyLegReminderAnswer.Result.SNOOZED,
        )

    def test_the_same_token_twice_reports_once_and_answers_nothing_again(self):
        note = self.reminder()
        token = self.token(note)
        assert self.answer(token).status_code == 200

        replay = self.answer(token)
        assert replay.status_code == 200
        assert replay.json()["result"] == "already_answered"
        assert JourneyLegProgress.objects.filter(leg=self.first).count() == 1
        assert (
            DealEvent.objects.filter(
                deal=self.deal_a, kind=DealEvent.Kind.TRAVELER_PROGRESS
            ).count()
            == 1
        )

        # Even after the report is taken back, the answered link stays spent.
        row = JourneyLegProgress.objects.get(leg=self.first, kind=DEPARTED)
        retract_progress(
            journey_id=self.journey.pk, progress_id=row.pk, actor=self.traveler
        )
        again = self.answer(token)
        assert again.json()["result"] == "already_answered"
        assert (
            JourneyLegProgress.objects.filter(
                leg=self.first, retracted_at__isnull=True
            ).count()
            == 0
        )
        assert self.audits().filter(notification_id=note.pk).count() == 1

    def test_two_phones_each_have_a_token_and_the_answer_is_single_use(self):
        second_phone = push_device(
            user=self.traveler,
            installation_id=uuid4(),
            token=f"fcm-token-answer-{uuid4().hex}",
            platform=PushDevice.Platform.ANDROID,
        )
        note = self.reminder()
        phone_token = self.token(note)
        tablet_token = self.token(note, device=second_phone)
        assert phone_token != tablet_token
        assert signing.loads(phone_token, salt=SALT)["d"] == self.device.pk
        assert signing.loads(tablet_token, salt=SALT)["d"] == second_phone.pk

        assert self.answer(phone_token).json()["result"] == "reported"
        second = self.answer(tablet_token)
        assert second.status_code == 200
        assert second.json()["result"] == "already_answered"
        assert JourneyLegProgress.objects.filter(leg=self.first).count() == 1
        assert self.audits().filter(notification_id=note.pk).count() == 1


class AnswerTokenTests(AnswerWorld, TestCase):
    def setUp(self):
        self.build_answer_world()

    def test_a_tampered_token_is_invalid(self):
        note = self.reminder()
        response = self.answer(self.token(note) + "x")
        assert (response.status_code, response.json()["code"]) == (
            400,
            "reminder_answer_invalid",
        )
        assert not self.audits().exists()

        garbage = self.answer("not-a-token")
        assert (garbage.status_code, garbage.json()["code"]) == (
            400,
            "reminder_answer_invalid",
        )

    def test_a_token_older_than_two_days_is_expired(self):
        note = self.reminder()
        with patch(
            "django.core.signing.time.time",
            return_value=time.time() - MAX_AGE - 60,
        ):
            token = self.token(note)

        response = self.answer(token)
        assert (response.status_code, response.json()["code"]) == (
            410,
            "reminder_answer_expired",
        )
        assert not self.audits().exists()

    def test_a_token_for_another_channels_notification_is_invalid(self):
        note = self.reminder(channel="offer.created")
        response = self.answer(self.token(note))
        assert (response.status_code, response.json()["code"]) == (
            400,
            "reminder_answer_invalid",
        )
        assert not self.audits().exists()

    def test_a_signed_out_phone_is_closed(self):
        note = self.reminder()
        PushDevice.objects.filter(pk=self.device.pk).update(active=False)

        response = self.answer(self.token(note))
        assert (response.status_code, response.json()["code"]) == (
            409,
            "reminder_answer_closed",
        )
        assert not self.audits().exists()

    def test_an_ended_sign_in_closes_the_phones_answers(self):
        note = self.reminder()
        self.device.session.ended_at = timezone.now()
        self.device.session.save(update_fields=["ended_at"])

        response = self.answer(self.token(note))
        assert (response.status_code, response.json()["code"]) == (
            409,
            "reminder_answer_closed",
        )
        assert not self.audits().exists()

    def test_a_token_naming_another_members_phone_is_closed(self):
        note = self.reminder()
        stranger_phone = push_device(
            user=self.sender,
            installation_id=uuid4(),
            token=f"fcm-token-stranger-{uuid4().hex}",
            platform=PushDevice.Platform.ANDROID,
        )

        response = self.answer(self.token(note, device=stranger_phone))
        assert (response.status_code, response.json()["code"]) == (
            409,
            "reminder_answer_closed",
        )
        assert not self.audits().exists()

    def test_a_disabled_account_is_closed(self):
        note = self.reminder()
        self.traveler.is_active = False
        self.traveler.save(update_fields=["is_active"])

        response = self.answer(self.token(note))
        assert (response.status_code, response.json()["code"]) == (
            409,
            "reminder_answer_closed",
        )
        assert not self.audits().exists()


class AnswerAlreadyTests(AnswerWorld, TestCase):
    def setUp(self):
        self.build_answer_world()

    def test_a_step_reported_in_the_app_answers_as_already_done(self):
        assert self.report(self.first, DEPARTED).status_code == 201
        events = DealEvent.objects.filter(
            deal=self.deal_a, kind=DealEvent.Kind.TRAVELER_PROGRESS
        ).count()
        note = self.reminder()

        response = self.answer(self.token(note))
        assert response.status_code == 200
        assert response.json()["result"] == "already_answered"
        assert JourneyLegProgress.objects.filter(leg=self.first).count() == 1
        assert (
            DealEvent.objects.filter(
                deal=self.deal_a, kind=DealEvent.Kind.TRAVELER_PROGRESS
            ).count()
            == events
        )
        row = self.audits().get(notification_id=note.pk)
        assert row.result == JourneyLegReminderAnswer.Result.ALREADY_ANSWERED

    def test_a_step_superseded_by_a_later_report_answers_as_already_done(self):
        assert self.report(self.second, DEPARTED).status_code == 201
        note = self.reminder(leg=self.first, kind=DEPARTED)

        response = self.answer(self.token(note))
        assert response.status_code == 200
        assert response.json()["result"] == "already_answered"
        # Nothing was reported on the first leg, and the later report stands.
        assert not JourneyLegProgress.objects.filter(leg=self.first).exists()
        assert JourneyLegProgress.objects.filter(
            leg=self.second, kind=DEPARTED, retracted_at__isnull=True
        ).exists()


class AnswerRefusalTests(AnswerWorld, TestCase):
    def test_a_too_early_refusal_burns_no_token(self):
        self.build_answer_world(past_hours=0)  # the trip is three days away
        note = self.reminder()
        token = self.token(note)

        refused = self.answer(token)
        assert (refused.status_code, refused.json()["code"]) == (
            409,
            "progress_too_early",
        )
        assert refused.json()["available_at"]
        assert not self.audits().exists()
        assert not JourneyLegProgress.objects.exists()

        # The same link works once the step is allowed.
        self.go_back_in_time(80)
        allowed = self.answer(token)
        assert allowed.status_code == 200
        assert allowed.json()["result"] == "reported"
        assert self.audits().get(notification_id=note.pk).result == (
            JourneyLegReminderAnswer.Result.REPORTED
        )

    def test_a_cancelled_journey_refusal_burns_no_token(self):
        self.build_answer_world()
        Journey.objects.filter(pk=self.journey.pk).update(
            status=Journey.Status.CANCELLED
        )
        note = self.reminder()

        response = self.answer(self.token(note))
        assert (response.status_code, response.json()["code"]) == (
            409,
            "journey_not_reportable",
        )
        assert not self.audits().exists()


class AnswerPayloadTests(AnswerWorld, TestCase):
    def setUp(self):
        self.build_answer_world()

    def test_a_yes_answers_exactly_the_allowlist(self):
        note = self.reminder()
        body = self.answer(self.token(note)).json()
        assert set(body) == {"result", "journey_id", "leg_id", "kind"}

    def test_a_snooze_adds_only_its_until(self):
        note = self.reminder()
        body = self.answer(self.token(note), answer="later").json()
        assert set(body) == {"result", "journey_id", "leg_id", "kind", "snoozed_until"}


@override_settings(FCM_ENABLED=True, FCM_STREAM="notif:fcm")
class ReminderPushTests(TestCase):
    def setUp(self):
        self.traveler = _user(f"r3-push-{uuid4().hex[:6]}@example.com")
        self.phone = push_device(
            user=self.traveler,
            installation_id=uuid4(),
            token=f"fcm-token-push-{uuid4().hex}",
            platform=PushDevice.Platform.ANDROID,
        )
        self.tablet = push_device(
            user=self.traveler,
            installation_id=uuid4(),
            token=f"fcm-token-push-{uuid4().hex}",
            platform=PushDevice.Platform.ANDROID,
        )
        self.journey_id, self.leg_id = 41, 42

    def reminder(self, event_id: str) -> Notification:
        return Notification.objects.create(
            recipient=self.traveler,
            channel=channels.JOURNEY_LEG_REMINDER,
            event_id=event_id,
            payload={
                "journey_id": self.journey_id,
                "leg_id": self.leg_id,
                "progress_kind": DEPARTED,
                "mode": DRIVE,
                "attempt": 0,
            },
        )

    def enqueue(self, note: Notification, *, channel=None, payload=None):
        recorder = _RedisRecorder()
        with patch("apps.core.redis_bus.get_client", return_value=recorder):
            count = enqueue_fcm_for_event(
                channel=channel or note.channel,
                event_id=note.event_id,
                payload=note.payload if payload is None else payload,
                targets=[self.traveler.pk],
            )
        return count, recorder

    def test_each_phone_gets_its_own_tagged_entry_and_token(self):
        note = self.reminder("evt-reminder")
        count, recorder = self.enqueue(note)

        assert count == 2
        entries = [json.loads(entry[1]["payload"]) for entry in recorder.entries]
        assert len(entries) == 2
        by_device = {entry["device_ids"][0]: entry for entry in entries}
        assert set(by_device) == {self.phone.pk, self.tablet.pk}
        android_tag = f"wassla.reminder.{note.pk}"
        for device_id, entry in by_device.items():
            # The app redraws the system notification under this tag.
            assert entry["android_tag"] == android_tag
            assert entry["data"]["notification_tag"] == android_tag
            # The iPhone registers its three buttons under this category id.
            assert entry["apns_category"] == "wassla.reminder.DRIVE.departed"
            assert len(entry["tokens"]) == 1
            assert entry["tokens"] == [
                self.phone.token if device_id == self.phone.pk else self.tablet.token
            ]
            assert signing.loads(entry["data"]["answer_token"], salt=SALT) == {
                "n": note.pk,
                "d": device_id,
            }
            assert entry["data"]["leg_id"] == str(self.leg_id)
            assert entry["data"]["progress_kind"] == DEPARTED
            assert entry["data"]["language"] == "en"
            assert entry["data"]["title"] == "Have you set off?"
            assert entry["data"]["body"].endswith(wording._CONFIRM_STEP["en"])
            assert entry["title"] == "Have you set off?"

        # The inbox row itself never carries the capability.
        note.refresh_from_db()
        assert "answer_token" not in json.dumps(note.payload)

    def test_another_channel_is_still_one_batched_entry_without_a_token(self):
        note = Notification.objects.create(
            recipient=self.traveler,
            channel="offer.created",
            event_id="evt-offer",
            payload={},
        )
        count, recorder = self.enqueue(note, payload={"offer_id": 7})

        assert count == 1
        entry = json.loads(recorder.entries[0][1]["payload"])
        assert entry["device_ids"] == [self.phone.pk, self.tablet.pk]
        assert "android_tag" not in entry
        assert "apns_category" not in entry
        assert "answer_token" not in entry["data"]
        assert "notification_tag" not in entry["data"]
        assert "title" not in entry["data"]

    def test_an_unknown_mode_or_step_stays_an_ordinary_push(self):
        # Android draws only the steps it has buttons for: anything else keeps
        # the visible, batched shape, with no token and no category.
        for payload in (
            {
                "journey_id": self.journey_id,
                "leg_id": self.leg_id,
                "progress_kind": DEPARTED,
                "mode": "HOVER",
            },
            {
                "journey_id": self.journey_id,
                "leg_id": self.leg_id,
                "progress_kind": "at_port",
                "mode": DRIVE,
            },
        ):
            note = self.reminder(f"evt-unknown-{uuid4().hex}")
            count, recorder = self.enqueue(note, payload=payload)
            assert count == 1
            entry = json.loads(recorder.entries[0][1]["payload"])
            assert entry["device_ids"] == [self.phone.pk, self.tablet.pk]
            assert "android_tag" not in entry
            assert "apns_category" not in entry
            assert "answer_token" not in entry["data"]
            assert "notification_tag" not in entry["data"]

    def test_a_reminder_without_an_inbox_row_stays_batched(self):
        # The notification row was purged: no id to bind a token to, so the
        # reminder falls back to the ordinary batched shape.
        note = self.reminder("evt-purged")
        note.delete()

        recorder = _RedisRecorder()
        with patch("apps.core.redis_bus.get_client", return_value=recorder):
            count = enqueue_fcm_for_event(
                channel=channels.JOURNEY_LEG_REMINDER,
                event_id="evt-purged",
                payload={
                    "journey_id": self.journey_id,
                    "leg_id": self.leg_id,
                    "progress_kind": DEPARTED,
                    "mode": DRIVE,
                },
                targets=[self.traveler.pk],
            )

        assert count == 1
        entry = json.loads(recorder.entries[0][1]["payload"])
        assert entry["device_ids"] == [self.phone.pk, self.tablet.pk]
        assert "android_tag" not in entry
        assert "apns_category" not in entry
        assert "answer_token" not in entry["data"]
        assert "notification_tag" not in entry["data"]
