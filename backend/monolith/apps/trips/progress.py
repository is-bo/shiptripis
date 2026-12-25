"""Progress updates and leg reminders (spec 11, plan L5A).

The traveler tells Wassla "at the port", "departed" and "arrived" for each leg.
A report is the traveler's statement: it is copied onto the timeline of every
funded parcel on the leg, labelled as reported by the traveler, and tells each
sender. It writes no `Deal` column, calls no lifecycle transition and moves no
money (plan 1.5 rule 3).

Reminders are a durable obligation, not an after-commit callback. Publishing a
journey records one `ScheduledJob` per leg and kind (`schedule_leg_reminders`);
`handle_leg_reminder` re-reads every gate when it runs and does nothing if the
question is no longer worth asking.

R3: the traveler may also state a new expected departure or arrival, and may
silence one question for a while ("ask me later"). A stated estimate moves the
moment a question becomes due; the contractual time (`planned_at`) never moves
here -- only an accepted schedule change re-times the trip.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta

from django.db import transaction
from django.utils import timezone

from apps.core import channels, redis_bus
from apps.core.event_resources import deal_resources
from apps.core.marketplace_policy import marketplace_policy

from .models import Journey, JourneyLeg, JourneyLegProgress

Kind = JourneyLegProgress.Kind

#: A report can be taken back for this long (plan L5A).
RETRACT_WINDOW = timedelta(minutes=10)
#: "Departed" / "I boarded" opens this long before the leg's planned departure.
DEPART_EARLY_LIMIT = timedelta(hours=3)
#: A sea leg's "at the port" opens this long before its planned departure.
AT_PORT_EARLY_LIMIT = timedelta(hours=24)
#: The server-authored label the sender reads on every projected report.
SOURCE_TRAVELER_REPORTED = "traveler_reported"
#: How stale a stated estimate may be before it is refused (R3).
ESTIMATE_PAST_GRACE = timedelta(minutes=5)
#: Beyond this past the contractual time, new trip times are the way to say it.
ESTIMATE_MAX_AHEAD = timedelta(hours=48)

REPORTABLE_STATUSES = (Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS)

# Stable machine codes.
NOT_OWNED = "journey_not_owned"
NOT_REPORTABLE = "journey_not_reportable"
KIND_NOT_ALLOWED = "progress_kind_not_allowed"
OUT_OF_ORDER = "progress_out_of_order"
TOO_EARLY = "progress_too_early"
NOT_FOUND = "progress_not_found"
RETRACT_CLOSED = "progress_retract_window_closed"
HAS_FOLLOWUP = "progress_has_followup"
ESTIMATE_CLOSED = "progress_estimate_closed"
ESTIMATE_IN_PAST = "progress_estimate_in_past"
ESTIMATE_TOO_LATE = "progress_estimate_too_late"
ESTIMATE_ORDER = "progress_estimate_order"


class ProgressError(RuntimeError):
    def __init__(self, code: str, message: str, *, http_status: int, extra: dict | None = None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.http_status = http_status
        self.extra = extra or {}

    def as_payload(self) -> dict:
        return {"code": self.code, "detail": self.message, **self.extra}


def _refuse(code: str, message: str, http_status: int = 409, **extra) -> ProgressError:
    return ProgressError(code, message, http_status=http_status, extra=extra)


# --- the rules ---------------------------------------------------------------


def planned_at(leg: JourneyLeg, kind: str) -> datetime:
    """The contractual instant a report of ``kind`` is about."""

    if kind == Kind.ARRIVED:
        return leg.arrive_at or leg.depart_at
    return leg.depart_at


def expected_at(leg: JourneyLeg, kind: str) -> datetime:
    """When the traveler now expects ``kind``: their estimate, else the contract."""

    if kind == Kind.ARRIVED:
        return leg.expected_arrive_at or planned_at(leg, Kind.ARRIVED)
    return leg.expected_depart_at or planned_at(leg, Kind.DEPARTED)


def due_at(leg: JourneyLeg, kind: str, *, policy=None) -> datetime | None:
    """When a departure or arrival question becomes due. at_port is never asked.

    A flight's departure question comes before the flight leaves: that is the
    "have you boarded?" moment. Every other mode asks after the expected time.
    A question never becomes due before its report window opens.
    """

    policy = policy or marketplace_policy().reminders
    if kind == Kind.DEPARTED:
        if leg.mode == JourneyLeg.Mode.FLIGHT:
            due = expected_at(leg, kind) - timedelta(
                minutes=policy.board_before_minutes
            )
        else:
            due = expected_at(leg, kind) + timedelta(
                minutes=policy.depart_after_minutes
            )
    elif kind == Kind.ARRIVED:
        due = expected_at(leg, kind) + timedelta(minutes=policy.arrive_after_minutes)
    else:
        return None
    return max(due, report_window_opens_at(leg, kind))


def report_window_opens_at(leg: JourneyLeg, kind: str) -> datetime:
    """When ``kind`` becomes reportable on ``leg``.

    "Departed" opens three hours before the planned departure. "Arrived" opens
    only after the planned departure. A sea leg's "at the port" keeps its
    24-hour window before departure.
    """

    if kind == Kind.ARRIVED:
        return leg.depart_at
    if kind == Kind.DEPARTED:
        return leg.depart_at - DEPART_EARLY_LIMIT
    return leg.depart_at - AT_PORT_EARLY_LIMIT


def _live(legs: list[JourneyLeg]) -> dict[tuple[int, str], JourneyLegProgress]:
    return {
        (row.leg_id, row.kind): row
        for row in JourneyLegProgress.objects.filter(
            leg__in=legs, retracted_at__isnull=True
        )
    }


def leg_kinds(leg: JourneyLeg) -> tuple[str, ...]:
    """The steps of one leg, in order: a sea leg starts at the port."""

    if leg.mode == JourneyLeg.Mode.SEA:
        return (Kind.AT_PORT, Kind.DEPARTED, Kind.ARRIVED)
    return (Kind.DEPARTED, Kind.ARRIVED)


def event_sequence(legs: list[JourneyLeg]) -> list[tuple[JourneyLeg, str]]:
    """The journey's events in order: legs by position, each leg's kinds in turn."""

    return [(leg, kind) for leg in legs for kind in leg_kinds(leg)]


def leg_events(
    leg: JourneyLeg,
    *,
    live: dict[tuple[int, str], JourneyLegProgress],
    superseded: set[tuple[int, str]],
) -> list[dict]:
    """Each step of one leg as the traveler and every sender read it (R3).

    `expected_at` is the traveler's own estimate only, never the contractual
    time; `state` is confirmed (a live report), not_reported (a later step was
    confirmed first) or pending.
    """

    estimates = {Kind.DEPARTED: leg.expected_depart_at, Kind.ARRIVED: leg.expected_arrive_at}
    events = []
    for kind in leg_kinds(leg):
        report = live.get((leg.pk, kind))
        if report is not None:
            state = "confirmed"
        elif (leg.pk, kind) in superseded:
            state = "not_reported"
        else:
            state = "pending"
        events.append(
            {
                "kind": kind,
                "scheduled_at": planned_at(leg, kind),
                "expected_at": estimates.get(kind),
                "confirmed_at": report.reported_at if report is not None else None,
                "state": state,
            }
        )
    return events


def superseded_events(
    legs: list[JourneyLeg],
    live: dict[tuple[int, str], JourneyLegProgress],
) -> set[tuple[int, str]]:
    """Events a later live report makes unreachable: they can no longer be reported."""

    superseded: set[tuple[int, str]] = set()
    later_live = False
    for leg, kind in reversed(event_sequence(legs)):
        if later_live:
            superseded.add((leg.pk, kind))
        later_live = later_live or (leg.pk, kind) in live
    return superseded


def last_confirmed_progress(
    legs: list[JourneyLeg],
    live: dict[tuple[int, str], JourneyLegProgress],
) -> dict | None:
    """The latest live (unretracted) progress step along the route, or None."""

    for leg, kind in reversed(event_sequence(legs)):
        report = live.get((leg.pk, kind))
        if report is not None:
            return {
                "leg_id": leg.pk,
                "position": leg.position,
                "kind": kind,
                "confirmed_at": report.reported_at,
            }
    return None


def kind_blocker(
    leg: JourneyLeg,
    kind: str,
    *,
    live: dict[tuple[int, str], JourneyLegProgress],
    superseded: set[tuple[int, str]],
) -> str | None:
    """Why ``kind`` cannot be reported on ``leg`` yet, ignoring time. None if it can.

    The order is relaxed (R3): a forgotten step never blocks the next one. Any
    event can be reported unless a later event is already live, which would
    make this one out of order.
    """

    if kind not in (Kind.AT_PORT, Kind.DEPARTED, Kind.ARRIVED):
        return KIND_NOT_ALLOWED
    if kind == Kind.AT_PORT and leg.mode != JourneyLeg.Mode.SEA:
        return KIND_NOT_ALLOWED
    if (leg.pk, kind) in superseded:
        return OUT_OF_ORDER
    return None


def _ordered_legs(journey_id: int) -> list[JourneyLeg]:
    return list(
        JourneyLeg.objects.filter(journey_id=journey_id)
        .select_related("origin_place", "destination_place")
        .order_by("position", "pk")
    )


def current_question(
    journey: Journey,
    *,
    now: datetime | None = None,
    legs: list[JourneyLeg] | None = None,
    live: dict[tuple[int, str], JourneyLegProgress] | None = None,
    policy=None,
) -> tuple[JourneyLeg, str] | None:
    """The latest due, unreported, not-superseded question on a carrying leg.

    One journey has at most one question at a time: the last one in the
    sequence that is due. Snooze does not change it; it only silences Home.
    """

    now = now or timezone.now()
    policy = policy or marketplace_policy().reminders
    legs = legs if legs is not None else _ordered_legs(journey.pk)
    live = live if live is not None else _live(legs)
    superseded = superseded_events(legs, live)
    carried: dict[int, bool] = {}
    question = None
    for leg, kind in event_sequence(legs):
        if kind == Kind.AT_PORT or (leg.pk, kind) in live or (leg.pk, kind) in superseded:
            continue
        if leg.pk not in carried:
            carried[leg.pk] = carries_funded_parcel(leg)
        if not carried[leg.pk]:
            continue
        due = due_at(leg, kind, policy=policy)
        if due is not None and due <= now:
            question = (leg, kind)
    return question


# --- reporting ---------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class ReportResult:
    progress: JourneyLegProgress
    created: bool


@transaction.atomic
def report_progress(*, journey_id: int, leg_id: int, actor, kind: str) -> ReportResult:
    """`POST /api/journeys/<id>/legs/<leg_id>/progress`. Idempotent per leg and kind."""

    journey = Journey.objects.select_for_update(no_key=True).get(pk=journey_id)
    if journey.traveler_id != getattr(actor, "pk", None):
        raise _refuse(NOT_OWNED, "Only the journey owner can report progress.", 403)
    if journey.status not in REPORTABLE_STATUSES:
        raise _refuse(
            NOT_REPORTABLE,
            f"A journey in status '{journey.status}' takes no progress reports.",
            status=journey.status,
        )
    legs = _ordered_legs(journey.pk)
    leg = next((row for row in legs if row.pk == leg_id), None)
    if leg is None:
        raise _refuse(NOT_FOUND, "This leg is not part of the journey.", 404)

    live = _live(legs)
    existing = live.get((leg.pk, kind))
    if existing is not None:
        return ReportResult(existing, created=False)
    blocker = kind_blocker(
        leg, kind, live=live, superseded=superseded_events(legs, live)
    )
    if blocker:
        raise _refuse(blocker, "This report does not fit the order of the trip.", kind=kind)
    at = timezone.now()
    earliest = report_window_opens_at(leg, kind)
    if at < earliest:
        raise _refuse(
            TOO_EARLY,
            "It is too early to report this.",
            kind=kind,
            available_at=earliest.isoformat(),
        )

    progress = JourneyLegProgress.objects.create(
        leg=leg, kind=kind, reported_by=actor, reported_at=at
    )
    _fan_out(progress, leg=leg, actor=actor)
    return ReportResult(progress, created=True)


def _funded_deals(leg: JourneyLeg):
    """Deals with a funded or in-transit allocation on ``leg``."""

    from apps.deals.models import Deal, DealLegAllocation

    return (
        Deal.objects.filter(
            pk__in=DealLegAllocation.objects.filter(
                journey_leg=leg,
                status__in=(
                    DealLegAllocation.Status.FUNDED,
                    DealLegAllocation.Status.IN_TRANSIT,
                ),
            ).values("deal_id")
        )
        .order_by("pk")
    )


def _fan_out(progress: JourneyLegProgress, *, leg: JourneyLeg, actor) -> None:
    from apps.deals.lifecycle import record_event
    from apps.deals.models import DealEvent

    for deal in _funded_deals(leg):
        record_event(
            deal,
            DealEvent.Kind.TRAVELER_PROGRESS,
            {
                "source": SOURCE_TRAVELER_REPORTED,
                "progress_id": progress.pk,
                "progress_kind": progress.kind,
                "leg_id": leg.pk,
                "reported_at": progress.reported_at.isoformat(),
            },
            actor_id=actor.pk,
        )
        redis_bus.publish_after_commit(
            channels.DEAL_PROGRESS_REPORTED,
            {
                **deal_resources(deal),
                "progress_kind": progress.kind,
                "leg_id": leg.pk,
                "mode": leg.mode,
            },
            targets=[deal.sender_id],
            actor_id=actor.pk,
            idempotency_key=f"progress:{progress.pk}:{deal.pk}",
        )


# --- the traveler's own time (R3) --------------------------------------------


def _stated_time(
    leg: JourneyLeg, kind: str, value: datetime | None, *, now: datetime
) -> datetime | None:
    """Refuse an estimate too stale or too far past the contract; pass it through."""

    if value is None:
        return None
    if value < now - ESTIMATE_PAST_GRACE:
        raise _refuse(ESTIMATE_IN_PAST, "An estimate cannot be in the past.", kind=kind)
    if value > planned_at(leg, kind) + ESTIMATE_MAX_AHEAD:
        raise _refuse(
            ESTIMATE_TOO_LATE,
            "Something this late needs new trip times, not an estimate.",
            kind=kind,
        )
    return value


@transaction.atomic
def report_estimate(
    *,
    journey_id: int,
    leg_id: int,
    actor,
    expected_depart_at: datetime | None = None,
    expected_arrive_at: datetime | None = None,
) -> Journey:
    """`POST /api/journeys/<id>/legs/<leg_id>/estimate` (R3).

    The traveler's own new departure or arrival time, or both. It reaches
    every funded parcel on the leg and re-times that question.
    """

    journey = Journey.objects.select_for_update(no_key=True).get(pk=journey_id)
    if journey.traveler_id != getattr(actor, "pk", None):
        raise _refuse(NOT_OWNED, "Only the journey owner can report an estimate.", 403)
    if journey.status not in REPORTABLE_STATUSES:
        raise _refuse(
            NOT_REPORTABLE,
            f"A journey in status '{journey.status}' takes no progress reports.",
            status=journey.status,
        )
    legs = _ordered_legs(journey.pk)
    leg = next((row for row in legs if row.pk == leg_id), None)
    if leg is None:
        raise _refuse(NOT_FOUND, "This leg is not part of the journey.", 404)

    now = timezone.now()
    live = _live(legs)
    superseded = superseded_events(legs, live)
    for kind, value in (
        (Kind.DEPARTED, expected_depart_at),
        (Kind.ARRIVED, expected_arrive_at),
    ):
        if value is not None and ((leg.pk, kind) in live or (leg.pk, kind) in superseded):
            raise _refuse(
                ESTIMATE_CLOSED,
                "That moment already happened; its time can no longer be estimated.",
                kind=kind,
            )

    departure = _stated_time(leg, Kind.DEPARTED, expected_depart_at, now=now)
    arrival = _stated_time(leg, Kind.ARRIVED, expected_arrive_at, now=now)
    reported_departure = live.get((leg.pk, Kind.DEPARTED))
    departure_basis = (
        departure
        or (reported_departure.reported_at if reported_departure is not None else None)
        or expected_at(leg, Kind.DEPARTED)
    )
    arrival_basis = arrival or expected_at(leg, Kind.ARRIVED)
    if arrival_basis <= departure_basis:
        raise _refuse(ESTIMATE_ORDER, "The arrival must be after the departure.")
    # Saying the contractual time means "on schedule": NULL, not a copy.
    stored_departure = None if departure == planned_at(leg, Kind.DEPARTED) else departure
    stored_arrival = None if arrival == planned_at(leg, Kind.ARRIVED) else arrival
    changed = [
        kind
        for kind, sent, stored, current in (
            (Kind.DEPARTED, expected_depart_at, stored_departure, leg.expected_depart_at),
            (Kind.ARRIVED, expected_arrive_at, stored_arrival, leg.expected_arrive_at),
        )
        if sent is not None and stored != current
    ]
    if not changed:
        return journey

    update_fields = ["estimate_reported_at", "updated_at"]
    leg.estimate_reported_at = now
    if Kind.DEPARTED in changed:
        leg.expected_depart_at = stored_departure
        leg.depart_ask_after = None
        update_fields += ["expected_depart_at", "depart_ask_after"]
    if Kind.ARRIVED in changed:
        leg.expected_arrive_at = stored_arrival
        leg.arrive_ask_after = None
        update_fields += ["expected_arrive_at", "arrive_ask_after"]
    leg.save(update_fields=update_fields)

    _fan_out_estimate(leg, actor=actor, now=now)
    for kind in changed:
        _schedule_one(leg, kind, attempt=0)
    return journey


def _fan_out_estimate(leg: JourneyLeg, *, actor, now: datetime) -> None:
    from apps.deals.lifecycle import record_event
    from apps.deals.models import DealEvent

    payload = {
        "source": SOURCE_TRAVELER_REPORTED,
        "leg_id": leg.pk,
        "expected_depart_at": (
            leg.expected_depart_at.isoformat() if leg.expected_depart_at else None
        ),
        "expected_arrive_at": (
            leg.expected_arrive_at.isoformat() if leg.expected_arrive_at else None
        ),
        "reported_at": now.isoformat(),
    }
    for deal in _funded_deals(leg):
        record_event(deal, DealEvent.Kind.TRAVELER_ESTIMATE, payload, actor_id=actor.pk)
        redis_bus.publish_after_commit(
            channels.DEAL_PROGRESS_REPORTED,
            {**deal_resources(deal), "progress_kind": "estimate"},
            targets=[deal.sender_id],
            actor_id=actor.pk,
            idempotency_key=f"estimate:{leg.pk}:{int(now.timestamp())}:{deal.pk}",
        )


@transaction.atomic
def snooze_question(*, journey_id: int, leg_id: int, actor, kind: str) -> Journey:
    """`POST .../progress/snooze`: ask one question again in a while (R3)."""

    journey = Journey.objects.select_for_update(no_key=True).get(pk=journey_id)
    if journey.traveler_id != getattr(actor, "pk", None):
        raise _refuse(NOT_OWNED, "Only the journey owner can silence a question.", 403)
    if journey.status not in REPORTABLE_STATUSES:
        raise _refuse(
            NOT_REPORTABLE,
            f"A journey in status '{journey.status}' takes no progress reports.",
            status=journey.status,
        )
    legs = _ordered_legs(journey.pk)
    leg = next((row for row in legs if row.pk == leg_id), None)
    if leg is None:
        raise _refuse(NOT_FOUND, "This leg is not part of the journey.", 404)
    if kind not in (Kind.DEPARTED, Kind.ARRIVED):
        raise _refuse(
            KIND_NOT_ALLOWED,
            "Only a departure or an arrival can be asked again later.",
            400,
            kind=kind,
        )
    live = _live(legs)
    if (leg.pk, kind) in live or (leg.pk, kind) in superseded_events(legs, live):
        return journey
    ask_after = timezone.now() + timedelta(
        minutes=marketplace_policy().reminders.snooze_minutes
    )
    if kind == Kind.DEPARTED:
        leg.depart_ask_after = ask_after
        leg.save(update_fields=["depart_ask_after", "updated_at"])
    else:
        leg.arrive_ask_after = ask_after
        leg.save(update_fields=["arrive_ask_after", "updated_at"])
    _schedule_one(leg, kind, attempt=0, run_at=ask_after, snooze=ask_after)
    return journey


# --- retracting --------------------------------------------------------------


@transaction.atomic
def retract_progress(*, journey_id: int, progress_id: int, actor) -> JourneyLegProgress:
    """`POST .../progress/<id>/retract`: take a report back within ten minutes."""

    journey = Journey.objects.select_for_update(no_key=True).get(pk=journey_id)
    if journey.traveler_id != getattr(actor, "pk", None):
        raise _refuse(NOT_OWNED, "Only the journey owner can retract a report.", 403)
    progress = (
        JourneyLegProgress.objects.select_for_update()
        .select_related("leg")
        .filter(pk=progress_id, leg__journey_id=journey.pk)
        .first()
    )
    if progress is None:
        raise _refuse(NOT_FOUND, "No such report on this journey.", 404)
    if progress.retracted_at is not None:
        return progress
    at = timezone.now()
    if at > progress.reported_at + RETRACT_WINDOW:
        raise _refuse(RETRACT_CLOSED, "A report can be retracted for ten minutes only.")
    legs = _ordered_legs(journey.pk)
    live = _live(legs)
    if _has_followup(progress, legs, live):
        raise _refuse(HAS_FOLLOWUP, "A later report depends on this one.")

    progress.retracted_at = at
    progress.save(update_fields=["retracted_at"])
    _record_retraction(progress, actor=actor, at=at)
    return progress


def _has_followup(
    progress: JourneyLegProgress,
    legs: list[JourneyLeg],
    live: dict[tuple[int, str], JourneyLegProgress],
) -> bool:
    """Whether any later event of the journey is live; that report depends on this one."""

    sequence = event_sequence(legs)
    index = next(
        i
        for i, (leg, kind) in enumerate(sequence)
        if leg.pk == progress.leg_id and kind == progress.kind
    )
    return any((leg.pk, kind) in live for leg, kind in sequence[index + 1 :])


def _record_retraction(progress: JourneyLegProgress, *, actor, at: datetime) -> None:
    from apps.deals.lifecycle import record_event
    from apps.deals.models import Deal, DealEvent

    deals = Deal.objects.filter(
        pk__in=DealEvent.objects.filter(
            kind=DealEvent.Kind.TRAVELER_PROGRESS,
            payload__progress_id=progress.pk,
        ).values("deal_id")
    ).order_by("pk")
    for deal in deals:
        record_event(
            deal,
            DealEvent.Kind.TRAVELER_PROGRESS_RETRACTED,
            {
                "source": SOURCE_TRAVELER_REPORTED,
                "progress_id": progress.pk,
                "progress_kind": progress.kind,
                "leg_id": progress.leg_id,
                "decided_at": at.isoformat(),
            },
            actor_id=actor.pk,
        )
        # A neutral refresh so an open timeline drops the line; no push.
        redis_bus.publish_after_commit(
            channels.DEAL_UPDATED,
            deal_resources(deal),
            targets=[deal.sender_id],
            actor_id=actor.pk,
            idempotency_key=f"progress_retracted:{progress.pk}:{deal.pk}",
        )


# --- reading -----------------------------------------------------------------


def progress_view(journey: Journey, *, now: datetime | None = None) -> dict:
    """`GET /api/journeys/<id>/progress`: reports and server-authored next actions."""

    now = now or timezone.now()
    legs = _ordered_legs(journey.pk)
    reports: dict[int, list[JourneyLegProgress]] = {}
    for row in JourneyLegProgress.objects.filter(leg__in=legs).order_by("reported_at", "pk"):
        reports.setdefault(row.leg_id, []).append(row)
    live = _live(legs)
    superseded = superseded_events(legs, live)
    reportable = journey.status in REPORTABLE_STATUSES
    policy = marketplace_policy().reminders
    out = []
    for leg in legs:
        actions = []
        for kind in (Kind.AT_PORT, Kind.DEPARTED, Kind.ARRIVED):
            if (leg.pk, kind) in live or kind_blocker(
                leg, kind, live=live, superseded=superseded
            ):
                continue
            available_at = report_window_opens_at(leg, kind)
            actions.append(
                {
                    "kind": kind,
                    "available_at": available_at,
                    "can_report_now": reportable and now >= available_at,
                }
            )
        out.append(
            {
                "leg_id": leg.pk,
                "position": leg.position,
                "mode": leg.mode,
                "origin_name": leg.origin_place.display_name if leg.origin_place else "",
                "destination_name": (
                    leg.destination_place.display_name if leg.destination_place else ""
                ),
                "origin_time_zone": (
                    leg.origin_place.time_zone if leg.origin_place else None
                ),
                "destination_time_zone": (
                    leg.destination_place.time_zone if leg.destination_place else None
                ),
                "depart_at": leg.depart_at,
                "arrive_at": leg.arrive_at,
                "expected_depart_at": leg.expected_depart_at,
                "expected_arrive_at": leg.expected_arrive_at,
                "estimate_reported_at": leg.estimate_reported_at,
                "can_estimate_departure": reportable
                and (leg.pk, Kind.DEPARTED) not in live
                and (leg.pk, Kind.DEPARTED) not in superseded,
                "can_estimate_arrival": reportable
                and (leg.pk, Kind.ARRIVED) not in live
                and (leg.pk, Kind.ARRIVED) not in superseded,
                "reports": [
                    {
                        "id": row.pk,
                        "kind": row.kind,
                        "source": row.source,
                        "reported_at": row.reported_at,
                        "retracted_at": row.retracted_at,
                        "can_retract": reportable
                        and row.retracted_at is None
                        and now <= row.reported_at + RETRACT_WINDOW
                        and not _has_followup(row, legs, live),
                        "retractable_until": row.reported_at + RETRACT_WINDOW,
                    }
                    for row in reports.get(leg.pk, [])
                ],
                "next_actions": actions,
                "events": leg_events(leg, live=live, superseded=superseded),
            }
        )
    question = current_question(
        journey, now=now, legs=legs, live=live, policy=policy
    )
    return {
        "journey_id": journey.pk,
        "status": journey.status,
        "current_question": _question_view(*question, now=now) if question else None,
        "legs": out,
        "server_time": now,
    }


def _question_view(leg: JourneyLeg, kind: str, *, now: datetime) -> dict:
    ask_after = leg.depart_ask_after if kind == Kind.DEPARTED else leg.arrive_ask_after
    return {
        "leg_id": leg.pk,
        "kind": kind,
        "mode": leg.mode,
        "expected_at": expected_at(leg, kind),
        "snoozed_until": ask_after if ask_after is not None and ask_after > now else None,
    }


def carries_funded_parcel(leg: JourneyLeg) -> bool:
    return _funded_deals(leg).exists()


def pending_questions(user, *, now: datetime | None = None) -> list[dict]:
    """The one question due for ``user`` on each journey right now (Home).

    One journey asks one question at a time: the latest due one. A snoozed
    question is skipped until its snooze ends.
    """

    policy = marketplace_policy().reminders
    if not policy.enabled:
        return []
    now = now or timezone.now()
    journeys = Journey.objects.filter(traveler=user, status__in=REPORTABLE_STATUSES)
    questions = []
    for journey in journeys.order_by("pk"):
        legs = _ordered_legs(journey.pk)
        live = _live(legs)
        question = current_question(
            journey, now=now, legs=legs, live=live, policy=policy
        )
        if question is None:
            continue
        leg, kind = question
        snoozed_until = leg.depart_ask_after if kind == Kind.DEPARTED else leg.arrive_ask_after
        if snoozed_until is not None and snoozed_until > now:
            continue
        place = leg.origin_place if kind == Kind.DEPARTED else leg.destination_place
        questions.append(
            {
                "journey_id": journey.pk,
                "leg_id": leg.pk,
                "kind": kind,
                "mode": leg.mode,
                "place_name": place.display_name if place else "",
                "time_zone": place.time_zone if place else None,
                "planned_at": planned_at(leg, kind),
                "expected_at": expected_at(leg, kind),
            }
        )
    return questions


# --- reminders ---------------------------------------------------------------


def _schedule_one(
    leg: JourneyLeg,
    kind: str,
    *,
    attempt: int,
    run_at: datetime | None = None,
    snooze: datetime | None = None,
    job_tag: str = "",
) -> None:
    from apps.finance.models import ScheduledJob
    from apps.finance.services import schedule_job

    policy = marketplace_policy().reminders
    expected = expected_at(leg, kind)
    if run_at is None:
        run_at = max(due_at(leg, kind, policy=policy), timezone.now())
    key = f"leg_reminder:{leg.pk}:{kind}:{int(expected.timestamp())}:{attempt}"
    if snooze is not None:
        key += f":snooze{int(snooze.timestamp())}"
    if job_tag:
        key += f":{job_tag}"
    schedule_job(
        kind=ScheduledJob.Kind.LEG_REMINDER,
        key=key,
        run_at=run_at,
        payload={
            "leg_id": leg.pk,
            "kind": kind,
            "planned_at": expected.isoformat(),
            "attempt": attempt,
            # The snooze job asks again: its own event identity, not the first ask's.
            **({"snooze_at": snooze.isoformat()} if snooze is not None else {}),
        },
    )


def schedule_leg_reminders(journey: Journey) -> None:
    """Record the first "departed" and "arrived" question of every leg.

    Call inside the transaction that publishes or re-times the journey.
    Idempotent: the job key names the leg, kind and expected time, so calling it
    again with unchanged times adds nothing, and a changed time adds a new job
    while the old one finds the time moved and does nothing.
    """

    for leg in JourneyLeg.objects.filter(journey=journey):
        _schedule_one(leg, Kind.DEPARTED, attempt=0)
        _schedule_one(leg, Kind.ARRIVED, attempt=0)


def schedule_funded_leg_reminders(leg_ids) -> None:
    """Re-arm each leg's questions now that a parcel on it is funded.

    The publish-time job may already have run and stopped at
    "no_funded_parcel". The payload stays the publish-time one, so the shared
    event identity means a question already asked is never asked twice.
    """

    for leg in JourneyLeg.objects.filter(pk__in=leg_ids):
        _schedule_one(leg, Kind.DEPARTED, attempt=0, job_tag="funded")
        _schedule_one(leg, Kind.ARRIVED, attempt=0, job_tag="funded")


def handle_leg_reminder(payload: dict) -> str:
    """`ScheduledJob` handler. Idempotent; re-reads every gate it depends on."""

    from apps.finance.jobs import PermanentJobError

    leg_id, kind, planned, attempt = (
        payload.get("leg_id"),
        payload.get("kind"),
        payload.get("planned_at"),
        payload.get("attempt"),
    )
    try:
        planned_instant = datetime.fromisoformat(planned)
    except (TypeError, ValueError):
        planned_instant = None
    if (
        not isinstance(leg_id, int)
        or isinstance(leg_id, bool)
        or kind not in (Kind.DEPARTED, Kind.ARRIVED)
        or planned_instant is None
        or not isinstance(attempt, int)
        or isinstance(attempt, bool)
        or attempt < 0
    ):
        raise PermanentJobError(
            "leg_reminder needs leg_id, kind, planned_at and attempt.",
            code="invalid_payload",
        )
    snooze_at = payload.get("snooze_at")
    snooze_instant = None
    if snooze_at is not None:
        try:
            snooze_instant = datetime.fromisoformat(snooze_at)
        except (TypeError, ValueError):
            raise PermanentJobError(
                "leg_reminder snooze_at must be an instant.", code="invalid_payload"
            ) from None
    policy = marketplace_policy().reminders
    if not policy.enabled:
        return "reminders_disabled"
    now = timezone.now()
    with transaction.atomic():
        leg = (
            JourneyLeg.objects.select_related("journey")
            .filter(pk=leg_id)
            .first()
        )
        if leg is None:
            return "leg_gone"
        journey = leg.journey
        if journey.status not in REPORTABLE_STATUSES:
            return "journey_not_live"
        if expected_at(leg, kind) != planned_instant:
            return "schedule_changed"
        if not carries_funded_parcel(leg):
            return "no_funded_parcel"
        legs = _ordered_legs(journey.pk)
        live = _live(legs)
        if (leg.pk, kind) in live or (leg.pk, kind) in superseded_events(legs, live):
            return "already_reported"
        question = current_question(
            journey, now=now, legs=legs, live=live, policy=policy
        )
        if question is None or question[0].pk != leg.pk or question[1] != kind:
            # A newer question replaced this one: stop the chain.
            return "not_current"
        ask_after = (
            leg.depart_ask_after if kind == Kind.DEPARTED else leg.arrive_ask_after
        )
        if ask_after is not None and ask_after > now:
            # "Ask me later": the snooze job asks when the silence ends.
            return "snoozed"
        redis_bus.publish_after_commit(
            channels.JOURNEY_LEG_REMINDER,
            {
                "journey_id": journey.pk,
                "leg_id": leg.pk,
                "progress_kind": kind,
                "attempt": attempt,
                "mode": leg.mode,
            },
            targets=[journey.traveler_id],
            idempotency_key=(
                f"leg_reminder:{leg.pk}:{kind}:{int(planned_instant.timestamp())}:{attempt}"
                + (
                    f":snooze{int(snooze_instant.timestamp())}"
                    if snooze_instant is not None
                    else ""
                )
            ),
        )
        if attempt < policy.max_repeats:
            _schedule_one(
                leg,
                kind,
                attempt=attempt + 1,
                run_at=now + timedelta(minutes=policy.repeat_after_minutes),
                # A snoozed question repeats as its own chain, not the silenced one.
                snooze=snooze_instant,
            )
    return "notified"
