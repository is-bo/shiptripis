"""Trip console projections using the shared delivery and reservation rules."""

from django.db.models import (
    Case, CharField, Count, Exists, IntegerField, OuterRef, Prefetch, Subquery, Value, When
)
from django.db.models.functions import Coalesce
from django.urls import reverse
from django.utils.html import format_html
from django.utils.text import capfirst

from apps.core.templatetags.console import st, when
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.problems.models import ShipmentProblem
from apps.trips.models import Journey, JourneyScheduleChange
from apps.trips.proofs import STATE_MISSING, STATE_NOT_REQUIRED, STATE_PENDING, STATE_REJECTED

from .console_operations import STAGES, with_delivery_state
from .console_presenters import (
    build_table, lead_cell, state_look, text_cell
)
from .console_records import item, next_step, person_item, record_item

#: The list's tabs after "With an issue". Each trip is in at most one: a draft is
#: in none, it is not published. The first rule of `with_trip_stage` that fits decides.
TRIP_STAGES = {
    "on_the_way": "On the way",
    "open": "Open",
    "paused": "Paused",
    "over": "Finished or cancelled",
}

_MODE_ICONS = {"FLIGHT": "plane", "DRIVE": "car", "SEA": "ship"}
_BY = {"FLIGHT": "By plane", "DRIVE": "By car", "SEA": "By boat"}
_TICKET_WORDS = {
    STATE_NOT_REQUIRED: "Ticket not required",
    STATE_MISSING: "Ticket missing",
    STATE_PENDING: "Ticket to check",
    STATE_REJECTED: "Ticket rejected",
}


def _issue_deals():
    return with_delivery_state(
        Deal.objects.filter(journey_id=OuterRef("pk"))
    ).filter(stage="Issue")


def with_trip_stage(queryset):
    """Journeys with ``trip_stage`` (a key of `TRIP_STAGES`, or ``draft``) and ``has_issue``."""

    S = Journey.Status
    return queryset.annotate(
        has_issue=Exists(_issue_deals()),
        trip_stage=Case(
            When(status__in=(S.COMPLETED, S.CANCELLED, S.EXPIRED), then=Value("over")),
            When(paused_at__isnull=False, then=Value("paused")),
            When(status=S.IN_PROGRESS, then=Value("on_the_way")),
            When(status=S.DRAFT, then=Value("draft")),
            default=Value("open"),
            output_field=CharField(),
        ),
    )


def in_trip_tab(queryset, tab: str):
    if not tab:
        return queryset
    if tab == "issue":
        return queryset.filter(has_issue=True)
    return queryset.filter(trip_stage=tab)


def trip_tabs(queryset) -> list[tuple[str, str, int]]:
    """``(value, label, count)`` for each tab, over journeys from `with_trip_stage`."""

    counts = dict(queryset.order_by().values_list("trip_stage").annotate(n=Count("pk")))
    return [
        ("", "All", sum(counts.values())),
        ("issue", "With an issue", queryset.filter(has_issue=True).count()),
        *((key, label, counts.get(key, 0)) for key, label in TRIP_STAGES.items()),
    ]


def trip_state(journey) -> dict:
    """The words and look of a journey from `with_trip_stage`, and why."""

    S = Journey.Status
    if journey.trip_stage == "over":
        return {
            "primary": "Finished" if journey.status == S.COMPLETED else journey.get_status_display(),
            "tone": "",
            "icon": "check" if journey.status == S.COMPLETED else "off",
            "secondary": "",
        }
    if journey.trip_stage == "paused":
        by = "By staff" if journey.paused_by_staff else "By the traveler"
        return {
            "primary": "Paused", "tone": "needs", "icon": "pause",
            "secondary": f"{by} · {journey.get_status_display()}",
        }
    if journey.trip_stage == "on_the_way":
        return {"primary": "On the way", "tone": "on", "icon": "plane", "secondary": ""}
    if journey.trip_stage == "draft":
        return {"primary": "Draft", "tone": "", "icon": "clock", "secondary": "Not published"}
    if journey.status == S.ACTIVE:
        return {"primary": "Open", "tone": "ok", "icon": "done", "secondary": ""}
    return {"primary": journey.get_status_display(), "tone": "on", "icon": "clock", "secondary": ""}


def journey_metrics(queryset):
    deals = (
        Deal.objects.filter(journey_id=OuterRef("pk")).order_by().values("journey_id")
    )
    issues = _issue_deals().order_by().values("journey_id")
    return queryset.annotate(
        delivery_count=Coalesce(
            Subquery(
                deals.annotate(n=Count("pk")).values("n")[:1],
                output_field=IntegerField(),
            ),
            Value(0),
        ),
        issue_count=Coalesce(
            Subquery(
                issues.annotate(n=Count("pk")).values("n")[:1],
                output_field=IntegerField(),
            ),
            Value(0),
        ),
    )


def journey_deliveries(journey, leg=None, *, may_view_cases=False):
    queryset = with_delivery_state(
        Deal.objects.filter(journey=journey).select_related(
            "sender",
            "delivery_request__pickup_place__parent",
            "delivery_request__pickup_place__country",
            "delivery_request__delivery_place__parent",
            "delivery_request__delivery_place__country",
            "delivery_request__pickup_location",
            "delivery_request__delivery_location",
        )
    ).order_by("-updated_at", "-pk")
    if leg is not None:
        queryset = queryset.filter(leg_allocations__journey_leg_id=leg.pk).distinct()
    if may_view_cases:
        queryset = queryset.prefetch_related(
            Prefetch(
                "problems",
                queryset=ShipmentProblem.objects.filter(
                    status__in=ShipmentProblem.LIVE_STATUSES
                ),
                to_attr="console_live_problems",
            ),
            Prefetch(
                "disputes",
                queryset=Dispute.objects.filter(status__in=Dispute.ACTIVE_STATUSES),
                to_attr="console_live_disputes",
            ),
        )
    groups = {stage: [] for stage in STAGES}
    for deal in queryset:
        groups[deal.stage].append(deal)
    return [(stage, rows) for stage, rows in groups.items() if rows]


def schedule_changes(journey) -> list:
    """Each change with the legs it moved, before and after (spec 13 visibility)."""

    from django.utils.dateparse import parse_datetime

    changes = list(
        JourneyScheduleChange.objects.filter(journey=journey).order_by("-created_at", "-pk")
    )
    for change in changes:
        before = {row["leg_id"]: row for row in change.original}
        change.console_legs = [
            {
                "leg_id": row["leg_id"],
                "position": row["position"],
                "before_depart": parse_datetime(before[row["leg_id"]]["depart_at"]),
                "before_arrive": parse_datetime(before[row["leg_id"]]["arrive_at"] or ""),
                "after_depart": parse_datetime(row["depart_at"]),
                "after_arrive": parse_datetime(row["arrive_at"] or ""),
            }
            for row in change.proposed
            if row["leg_id"] in before
            and (row["depart_at"], row["arrive_at"])
            != (before[row["leg_id"]]["depart_at"], before[row["leg_id"]]["arrive_at"])
        ]
    return changes


def first_name(user, role: str = "the traveler") -> str:
    """How a heading names a person: their first name, or what they are."""

    words = (user.full_name or "").split()
    return words[0] if words else role


def said(value) -> str:
    """`when` inside a sentence: "today, 08:57", "20 Dec, 09:30"."""

    words = when(value)
    return words[0].lower() + words[1:] if words.startswith(("Today", "Yesterday")) else words


def route_label(nodes) -> str:
    return f"{nodes[0]['name']} to {nodes[1]['name']}"


def _amount(value) -> str:
    """A weight or a volume without its trailing zeros: 3, 1.7."""

    return f"{value:.2f}".rstrip("0").rstrip(".")


def _leg_title(leg) -> str:
    return f"Leg {leg.position + 1}, {leg.flight_number or _BY[leg.mode].lower()}"


def _leg_times(depart, arrive) -> str:
    return f"{said(depart)} to {said(arrive)}" if arrive else said(depart)


def leg_cards(journey, legs, changes) -> list[dict]:
    """The legs as they stand, above the tabs: times, ticket, room used, last report."""

    cards = []
    for leg in legs:
        reports = {report.kind: report for report in leg.console_live_reports}
        if "arrived" in reports:
            state = (f"Arrived {said(reports['arrived'].reported_at)}", "ok", "done")
        elif "departed" in reports:
            state = (f"Left {said(reports['departed'].reported_at)}", "on", _MODE_ICONS[leg.mode])
        elif "at_port" in reports:
            state = (f"At the port {said(reports['at_port'].reported_at)}", "on", "clock")
        else:
            state = (f"Leaves {said(leg.depart_at)}", "", "clock")
        moved = next(
            (
                row for change in changes if change.status == change.Status.APPLIED
                for row in change.console_legs if row["leg_id"] == leg.pk
            ),
            None,
        )
        ticket = _TICKET_WORDS.get(leg.console_proof_state, "Ticket approved")
        cards.append({
            "icon": _MODE_ICONS[leg.mode],
            "nodes": leg.console_route_nodes,
            "line": f"{leg.flight_number or _BY[leg.mode]}, "
                    f"{_leg_times(leg.depart_at, leg.arrive_at)}. {ticket}",
            "ticket_wrong": leg.console_proof_state in (STATE_MISSING, STATE_REJECTED),
            "changed": f"New times from {first_name(journey.traveler)}: "
                       f"{_leg_times(moved['after_depart'], moved['after_arrive'])}"
            if moved else "",
            "used_percent": min(
                100, round(100 * leg.console_reserved.weight_kg / leg.capacity_kg)
            ) if leg.capacity_kg else 0,
            "used": f"{_amount(leg.console_reserved.weight_kg)} of "
                    f"{_amount(leg.capacity_kg)} kg used",
            "state": state,
        })
    return cards


def _room(weight, volume, parcels) -> dict:
    more = [
        f"{_amount(volume)} L" if volume is not None else "",
        f"{parcels} parcel{'' if parcels == 1 else 's'}" if parcels is not None else "",
    ]
    return text_cell(f"{_amount(weight)} kg", ", ".join(filter(None, more)))


def room_table(legs) -> dict:
    rows = []
    for leg in legs:
        reserved = leg.console_reserved
        reports = sorted(leg.console_live_reports, key=lambda r: r.reported_at, reverse=True)
        lines = [
            f"{report.get_kind_display()} {when(report.reported_at)}"
            + (" (recorded by staff)" if report.source == report.Source.STAFF else "")
            for report in reports
        ]
        volume = leg.capacity_volume_l
        rows.append({"cells": (
            lead_cell(
                _leg_title(leg), capfirst(_leg_times(leg.depart_at, leg.arrive_at)),
                href="", icon=_MODE_ICONS[leg.mode],
            ),
            _room(leg.capacity_kg, volume, leg.capacity_parcels),
            _room(
                reserved.weight_kg,
                reserved.volume_l if volume is not None else None,
                reserved.parcels,
            ),
            _room(leg.console_available_weight, leg.console_available_volume,
                  leg.console_available_parcels),
            text_cell(lines[0], ", ".join(lines[1:])) if lines
            else {**text_cell("Nothing yet"), "css": "x"},
        )})
    return build_table(
        ("Leg", "Can take", "Reserved", "Still free", "Traveler reported"), rows, labelled=True
    )


def _yes(value: bool) -> dict:
    if not value:
        return text_cell("No")
    return {**text_cell("Yes"), "kind": "status", "tone": "ok", "icon": "done", "css": ""}


def stops_table(stops) -> dict:
    rows = []
    for stop in stops:
        note = format_html('<span dir="auto">“{}”</span>', stop["note"]) if stop["note"] else ""
        rows.append({"cells": (
            lead_cell(stop["label"], f"Stop {stop['position']}", href="", icon="place"),
            _yes(stop["pickup"]),
            _yes(stop["dropoff"]),
            text_cell(stop["window"] or note, note if stop["window"] else "")
            if stop["window"] or note else text_cell("No time or note"),
        )})
    return build_table(("Stop", "Pickup", "Drop-off", "When and where"), rows, labelled=True)


def change_blocks(changes) -> list[dict]:
    blocks = []
    for change in changes:
        affected = len(change.affected)
        blocks.append({
            "when": when(change.created_at),
            "status": change.get_status_display(),
            "look": state_look(change.status),
            "affected": f"{affected} parcel{'' if affected == 1 else 's'} affected",
            "reason": change.reason,
            "table": build_table(("Leg", "Before", "After"), [
                {"cells": (
                    lead_cell(f"Leg {leg['position'] + 1}", href="", icon="history"),
                    text_cell(capfirst(_leg_times(leg["before_depart"], leg["before_arrive"]))),
                    text_cell(capfirst(_leg_times(leg["after_depart"], leg["after_arrive"]))),
                )}
                for leg in change.console_legs
            ], labelled=True),
        })
    return blocks


def handover_cell(deal) -> dict:
    """Both handovers; a delivery that is over or not yet paid awaits neither."""

    idle = deal.stage in ("Closed", "Delivered", "Awaiting confirmation")
    pickup = (
        f"Collected {when(deal.pickup_confirmed_at)}" if deal.pickup_confirmed_at
        else "Collection not confirmed" if idle else "Awaiting collection"
    )
    delivery = (
        f"Delivered {when(deal.delivery_confirmed_at)}" if deal.delivery_confirmed_at
        else "Delivery not confirmed" if idle else "Awaiting delivery"
    )
    return text_cell(pickup, delivery)


def case_words(deal) -> str:
    """What is wrong with a delivery, for a role that may read cases."""

    return ", ".join(
        [
            f"Problem: {problem.get_kind_display()} ({problem.get_status_display().lower()})"
            for problem in getattr(deal, "console_live_problems", ())
        ]
        + [
            f"Dispute: {dispute.get_category_display()} ({dispute.get_status_display().lower()})"
            for dispute in getattr(deal, "console_live_disputes", ())
        ]
    )


def issue_step(journey, *, may_view_deals: bool, may_view_cases: bool) -> dict | None:
    """The navy block of a trip that carries a delivery with an open case."""

    if not journey.has_issue:
        return None
    deals = list(
        with_delivery_state(Deal.objects.filter(journey=journey))
        .filter(stage="Issue")
        .select_related("delivery_request")
        .order_by("-updated_at", "-pk")
    )
    deal, many = deals[0], len(deals) > 1
    title = (
        f"{len(deals)} deliveries on this trip have an issue" if many
        else "A delivery on this trip has an issue"
    )
    text = "A problem or a dispute is open on it. Your role cannot read its details."
    button = (
        ("Open the delivery", reverse("admin_console:deal-detail", args=(deal.pk,)))
        if may_view_deals else None
    )
    if may_view_cases:
        dispute = deal.disputes.filter(status__in=Dispute.ACTIVE_STATUSES).order_by("-pk").first()
        problem = deal.problems.filter(
            status__in=ShipmentProblem.LIVE_STATUSES
        ).order_by("-pk").first()
        name = deal.delivery_request.title or deal.delivery_request.get_category_display()
        if dispute:
            text = f"{name}: {dispute.get_category_display().lower()}. A dispute is open."
            button = ("Open the dispute",
                      reverse("admin_console:dispute-detail", args=(dispute.pk,)))
        elif problem:
            text = f"{name}: {problem.get_kind_display().lower()}. A problem is reported."
            button = ("Open the problem",
                      reverse("admin_console:problem-detail", args=(problem.pk,)))
        else:
            text = f"{name} is marked as disputed."
    return next_step("warn", title, text, *([button] if button else []))


def trip_links(request, journey, legs, *, identity_check) -> list[dict]:
    """The traveler, their ID check and the approved tickets, as far as this role may go."""

    rows = [person_item(request, journey.traveler, "Traveler", "journeys")]
    if identity_check:
        rows.append(record_item(
            request, "view_kyc", "id", "ID check",
            f"{identity_check.get_status_display()}, sent {said(identity_check.created_at)}",
            "kyc-detail", identity_check.pk,
        ))
    for leg in legs:
        approved = next(
            (proof for proof in leg.proofs.all() if proof.status == proof.Status.APPROVED), None
        )
        if approved:
            rows.append(record_item(
                request, "view_flight_proofs", "ticket", f"Ticket, leg {leg.position + 1}",
                f"Approved {said(approved.reviewed_at)}", "proof-detail", approved.pk,
            ))
    return rows


def ticket_rows(request, legs) -> list[dict]:
    """Every ticket upload of every leg, newest first, and each leg that has none."""

    rows = []
    for leg in legs:
        label = f"{_leg_title(leg)}: {route_label(leg.console_route_nodes)}"
        proofs = list(leg.proofs.all())
        for proof in proofs:
            rows.append(record_item(
                request, "view_flight_proofs", "ticket", label, f"Sent {said(proof.created_at)}",
                "proof-detail", proof.pk, state=proof.get_status_display(),
                **state_look(proof.status),
            ))
        if not proofs:
            needed = leg.console_proof_state != STATE_NOT_REQUIRED
            rows.append(item(
                "ticket", label, state="Ticket missing" if needed else "Ticket not required",
                tone="bad" if needed else "", icon="" if needed else "off",
            ))
    return rows


def issue_mark(count: int):
    """"2 with an issue", in the colour of a problem."""

    return st(f"{count} with an issue", "bad")
