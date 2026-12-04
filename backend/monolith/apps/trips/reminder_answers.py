"""Answering a leg reminder from the push notification itself (R3).

The app's background code has no sign-in, so a push button cannot present a
member token. Each reminder push instead carries a server-signed capability
naming that notification and the phone it went to; it is minted into the push
only, never into the stored inbox payload. `answer_reminder` turns it into the
same report or snooze the member would make in the app, and records the answer
on `JourneyLegReminderAnswer`, whose unique notification id is the single use.

The capability is signed by the server's own `SECRET_KEY` through Django's
signing framework and expires after 48 hours, so no second signing secret is
kept and no long-lived credential exists to leak.
"""

from __future__ import annotations

from django.core import signing
from django.db import transaction

from apps.core import channels
from apps.notifications.models import Notification, PushDevice

from .models import Journey, JourneyLegProgress, JourneyLegReminderAnswer
from .progress import (
    _live,
    _ordered_legs,
    report_progress,
    snooze_question,
    superseded_events,
)

SALT = "wassla.trips.reminder-answer.v1"
MAX_AGE = 60 * 60 * 48

ANSWER_YES = "yes"
ANSWER_LATER = "later"
ANSWERS = (ANSWER_YES, ANSWER_LATER)

INVALID = "reminder_answer_invalid"
EXPIRED = "reminder_answer_expired"
CLOSED = "reminder_answer_closed"

Kind = JourneyLegProgress.Kind


class ReminderAnswerError(RuntimeError):
    def __init__(self, code: str, message: str, *, http_status: int):
        super().__init__(message)
        self.code = code
        self.message = message
        self.http_status = http_status


def _invalid(message: str) -> ReminderAnswerError:
    return ReminderAnswerError(INVALID, message, http_status=400)


def _closed() -> ReminderAnswerError:
    return ReminderAnswerError(
        CLOSED,
        "This answer link is no longer open. Open Wassla to answer.",
        http_status=409,
    )


def mint_answer_token(*, notification_id: int, device_id: int) -> str:
    """The capability a reminder push carries, bound to one notification and phone."""

    return signing.dumps({"n": notification_id, "d": device_id}, salt=SALT)


def _token_body(token: str) -> tuple[int, int]:
    """The notification and device ids a valid, unexpired token names."""

    try:
        body = signing.loads(token, salt=SALT, max_age=MAX_AGE)
    except signing.SignatureExpired:
        raise ReminderAnswerError(
            EXPIRED, "This answer link has expired. Open Wassla to answer.", http_status=410
        ) from None
    except signing.BadSignature:
        raise _invalid("This answer link is not valid.") from None
    if not isinstance(body, dict):
        raise _invalid("This answer link is not valid.")
    notification_id = body.get("n")
    device_id = body.get("d")
    if (
        not isinstance(notification_id, int)
        or isinstance(notification_id, bool)
        or not isinstance(device_id, int)
        or isinstance(device_id, bool)
    ):
        raise _invalid("This answer link is not valid.")
    return notification_id, device_id


def _reminder(notification_id: int) -> tuple[Notification, int, int, str]:
    """The reminder a token answers: its journey, leg and step kind."""

    notification = Notification.objects.filter(
        pk=notification_id, channel=channels.JOURNEY_LEG_REMINDER
    ).first()
    if notification is None:
        raise _invalid("This answer link is not valid.")
    payload = notification.payload
    if not isinstance(payload, dict):
        raise _invalid("This answer link is not valid.")
    journey_id = payload.get("journey_id")
    leg_id = payload.get("leg_id")
    kind = payload.get("progress_kind")
    if (
        not isinstance(journey_id, int)
        or isinstance(journey_id, bool)
        or not isinstance(leg_id, int)
        or isinstance(leg_id, bool)
        or kind not in (Kind.DEPARTED, Kind.ARRIVED)
    ):
        raise _invalid("This answer link is not valid.")
    return notification, journey_id, leg_id, kind


def _answering_device(notification: Notification, device_id: int) -> PushDevice:
    """The phone the token names, while it is still this member's open sign-in."""

    device = (
        PushDevice.objects.select_related("user", "session")
        .filter(pk=device_id, user_id=notification.recipient_id, active=True)
        .first()
    )
    if device is None or device.session.ended_at is not None or not device.user.is_active:
        raise _closed()
    return device


def _result(*, result: str, journey_id: int, leg_id: int, kind: str) -> dict:
    return {"result": result, "journey_id": journey_id, "leg_id": leg_id, "kind": kind}


@transaction.atomic
def answer_reminder(*, token: str, answer: str) -> dict:
    """`POST /api/journeys/reminder-answer`: yes reports, later snoozes.

    A `ProgressError` propagates unchanged and rolls the whole transaction
    back, so a refused answer does not burn the token: the same link works
    once the step is allowed.
    """

    notification_id, device_id = _token_body(token)
    if answer not in ANSWERS:
        raise _invalid("Answer 'yes' or 'later'.")
    notification, journey_id, leg_id, kind = _reminder(notification_id)
    device = _answering_device(notification, device_id)
    user = device.user

    journey = (
        Journey.objects.select_for_update(no_key=True).filter(pk=journey_id).first()
    )
    if journey is None:
        raise _closed()
    if JourneyLegReminderAnswer.objects.filter(
        notification_id=notification.pk
    ).exists():
        return _result(
            result=JourneyLegReminderAnswer.Result.ALREADY_ANSWERED,
            journey_id=journey_id,
            leg_id=leg_id,
            kind=kind,
        )

    legs = _ordered_legs(journey_id)
    leg = next((row for row in legs if row.pk == leg_id), None)
    live = _live(legs)
    superseded = superseded_events(legs, live)
    if leg is not None and ((leg.pk, kind) in live or (leg.pk, kind) in superseded):
        result = JourneyLegReminderAnswer.Result.ALREADY_ANSWERED
        snoozed_until = None
    elif answer == ANSWER_YES:
        reported = report_progress(
            journey_id=journey_id, leg_id=leg_id, actor=user, kind=kind
        )
        result = (
            JourneyLegReminderAnswer.Result.REPORTED
            if reported.created
            else JourneyLegReminderAnswer.Result.ALREADY_ANSWERED
        )
        snoozed_until = None
    else:
        snooze_question(journey_id=journey_id, leg_id=leg_id, actor=user, kind=kind)
        leg.refresh_from_db()
        result = JourneyLegReminderAnswer.Result.SNOOZED
        snoozed_until = (
            leg.depart_ask_after if kind == Kind.DEPARTED else leg.arrive_ask_after
        )

    JourneyLegReminderAnswer.objects.create(
        notification_id=notification.pk,
        user=user,
        device=device,
        leg=leg,
        kind=kind,
        answer=answer,
        result=result,
    )
    payload = _result(result=result, journey_id=journey_id, leg_id=leg_id, kind=kind)
    if result == JourneyLegReminderAnswer.Result.SNOOZED and snoozed_until is not None:
        payload["snoozed_until"] = snoozed_until.isoformat()
    return payload
