"""What the pages of a dispute show: the rows of the list and the parts of one case."""

from __future__ import annotations

from django.urls import reverse

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import day_label, parcel_icon, when
from apps.disputes.models import Dispute, DisputeEvent
from apps.finance.models import Payout
from apps.parcels import tracking
from apps.parcels.projection import parcel_title

from .console_delivery import _attempt_row, _order_row
from .console_presenters import (
    age_label,
    lead_cell,
    money_cell,
    request_route_nodes,
    state_look,
    status_cell,
    text_cell,
)
from .console_records import audit_entries, item, person_item, record_item
from .people_links import display_name
from .permissions import ROLE_GROUP_NAMES, user_admin_roles


def _day_in_a_sentence(value) -> str:
    """"today", "yesterday" or "20 Dec", to stand in the middle of a sentence."""

    label = day_label(value)
    return label.lower() if label in ("Today", "Yesterday") else label


def money_at_stake(dispute) -> int:
    if dispute.collected_total_eur_cents is not None:
        return dispute.collected_total_eur_cents
    terms = getattr(dispute.deal, "terms", None)
    return int(terms.sender_total_with_boost_minor) if terms else 0


def _frozen(dispute) -> bool:
    payout = getattr(dispute.deal, "payout", None)
    return bool(dispute.is_active and payout and payout.status == Payout.Status.FROZEN)


def _items_words(dispute) -> tuple[str, str]:
    """How many things were added, and by how many of the two."""

    evidence = dispute.evidence.all()
    senders = {entry.submitted_by_id for entry in evidence} & {
        dispute.deal.sender_id, dispute.deal.traveler_id
    }
    count = len(evidence)
    words = f"{count} item{'' if count == 1 else 's'}" if count else "No items"
    return words, {2: "From both sides", 1: "From one side"}.get(len(senders), "")


def list_row(dispute, *, href: str, person_link) -> dict:
    deal = dispute.deal
    parcel = deal.delivery_request
    if dispute.opened_by_role == Dispute.OpenedByRole.TRAVELER:
        first, second, before = deal.traveler, deal.sender, "Traveler, against "
    elif dispute.opened_by_role == Dispute.OpenedByRole.SENDER:
        first, second, before = deal.sender, deal.traveler, "Sender, against "
    else:
        first, second, before = deal.sender, deal.traveler, "Opened by the team. Traveler: "
    if dispute.is_active:
        state = status_cell(
            dispute.status, dispute.get_status_display(),
            "Payout frozen" if _frozen(dispute) else "Review needed",
        )
        since = text_cell(age_label(dispute.opened_at))
    else:
        outcome = dispute.get_resolution_display()
        state = status_cell(
            dispute.status, outcome or dispute.get_status_display(),
            dispute.get_status_display() if outcome else "",
        )
        since = text_cell(day_label(dispute.resolved_at or dispute.closed_at or dispute.updated_at))
    items, sides = _items_words(dispute)
    collected = dispute.collected_total_eur_cents is not None
    return {
        "cells": (
            lead_cell(
                dispute.get_category_display(),
                f"{parcel_title(parcel)}, {tracking.for_deal(deal)}, "
                f"ref {str(dispute.public_reference)[:8]}",
                href=href,
                icon=parcel_icon(parcel),
            ),
            text_cell(
                display_name(first), display_name(second),
                href=person_link(first), secondary_before=before,
                secondary_href=person_link(second),
            ),
            state,
            {**text_cell(items, sides), "css": "x k"},
            money_cell(money_at_stake(dispute), "Collected" if collected else "Agreed total"),
            {**since, "css": "k"},
        )
    }


def head_tag(dispute, preview) -> dict:
    if preview:
        return {"words": "Waiting for your confirmation", "tone": "needs", "icon": "alert"}
    return {"words": dispute.get_status_display(), **state_look(dispute.status)}


def opened_line(dispute) -> str:
    by = {"sender": "the sender", "traveler": "the traveler", "admin": "the team"}[
        dispute.opened_by_role
    ]
    if dispute.is_active:
        return f"Opened {age_label(dispute.opened_at)} ago by {by}"
    return f"Opened {_day_in_a_sentence(dispute.opened_at)} by {by}"


def answered_line(dispute) -> str:
    answered = {entry.submitted_by_id for entry in dispute.evidence.all()}
    if dispute.opened_by_role != Dispute.OpenedByRole.ADMIN:
        answered.add(dispute.opened_by_id)
    sender = dispute.deal.sender_id in answered
    traveler = dispute.deal.traveler_id in answered
    if sender and traveler:
        return "Both have answered"
    if sender:
        return "The traveler has not answered"
    if traveler:
        return "The sender has not answered"
    return "Neither side has answered"


def sides(dispute, *, media_expired: bool) -> list[dict]:
    """What each person said and added, the one who opened the case first.

    Only for staff who may read evidence; the caller decides that.
    """

    deal = dispute.deal
    people: dict[int, dict] = {}

    def entry(user, role: str) -> dict:
        return people.setdefault(user.pk, {
            "person": user, "name": display_name(user), "role": role,
            "verified": user.is_kyc_verified, "at": None, "statements": [], "files": [],
        })

    opener = entry(dispute.opened_by, dispute.get_opened_by_role_display())
    opener["at"] = dispute.opened_at
    opener["statements"].append(dispute.reason_text)
    for user, role in ((deal.sender, "Sender"), (deal.traveler, "Traveler")):
        entry(user, role)
    for evidence in dispute.evidence.all():
        side = entry(evidence.submitted_by, "Staff")
        side["at"] = side["at"] or evidence.created_at
        if evidence.text:
            side["statements"].append(evidence.text)
        if evidence.storage_key:
            gone = (
                "File deleted after retention" if evidence.media_deleted_at
                else "File unavailable after retention" if media_expired else ""
            )
            side["files"].append({
                "kind": evidence.get_kind_display(),
                "icon": "photo" if evidence.kind == "photo" else "camera",
                "at": evidence.created_at,
                "gone": gone,
                "url": "" if gone else reverse(
                    "admin_console:dispute-evidence", args=(dispute.pk, evidence.pk)
                ),
            })
    return list(people.values())


def decided_block(dispute) -> dict:
    """The top line of a finished case, from the recorded amounts only."""

    deal = dispute.deal
    ended = _day_in_a_sentence(dispute.resolved_at or dispute.closed_at or dispute.updated_at)
    if ended[0].isdigit():
        ended = f"on {ended}"
    if dispute.status != Dispute.Status.RESOLVED:
        return {"icon": "off", "title": f"Closed {ended}",
                "text": "No decision about the money is recorded on this case.", "waiting": True}
    refund = dispute.sender_refund_eur_cents or 0
    payout = dispute.traveler_payout_eur_cents or 0
    sender, traveler = display_name(deal.sender), display_name(deal.traveler)
    title = {
        Dispute.Resolution.FULL_SENDER_REFUND: "The sender was given a full refund",
        Dispute.Resolution.FULL_TRAVELER_PAYOUT: "The decision is for the traveler",
        Dispute.Resolution.PARTIAL_SPLIT: "The money was split",
    }[dispute.resolution]
    return {
        "icon": "done",
        "title": f"{title} {ended}",
        "text": (
            f"{sender} gets {format_eur(refund)} back and {traveler} is due "
            f"{format_eur(payout)}. The result was sent to both. This is final."
        ),
        "waiting": True,
    }


def resolver(dispute) -> dict | None:
    user = dispute.resolved_by
    if user is None:
        return None
    roles = ", ".join(ROLE_GROUP_NAMES[role] for role in user_admin_roles(user))
    return {"name": display_name(user), "role": roles}


def money_rows(refunds, orders, payout) -> list[dict]:
    """Payments, refunds and the payout, each already narrowed to what this role reads."""

    rows = []
    for order in orders:
        attempts = list(order.attempts.all())
        rows.append(_order_row(order, only=attempts[0] if len(attempts) == 1 else None))
        if len(attempts) > 1:
            rows.extend(_attempt_row(attempt) for attempt in attempts)
    rows.extend(
        item(
            "refund", "Refund", when(refund.created_at),
            reverse("admin_console:refund-detail", args=(refund.pk,)),
            end=format_eur(refund.amount_eur_cents),
            state=refund.get_status_display(), **state_look(refund.status),
        )
        for refund in refunds
    )
    if payout:
        rows.append(item(
            "wallet", "Payout to the traveler", payout.get_method_display(),
            reverse("admin_console:payout-detail", args=(payout.pk,)),
            end=format_eur(payout.amount_eur_cents),
            state=payout.get_status_display(), **state_look(payout.status),
        ))
    return rows


def _event_title(event) -> str:
    status = event.payload.get("status")
    if event.kind == DisputeEvent.Kind.STATUS_CHANGED and status in Dispute.Status.values:
        return f"Moved to {Dispute.Status(status).label}"
    return event.get_kind_display()


def history(dispute, audits) -> list[dict]:
    """The case's own events and what staff did, newest first."""

    events = [
        {"at": event.created_at, "title": _event_title(event),
         "text": display_name(event.actor), "note": ""}
        for event in dispute.events.all()
    ]
    return sorted(events + audit_entries(audits), key=lambda row: row["at"], reverse=True)


def linked(request, deal) -> list[dict]:
    parcel = deal.delivery_request
    nodes = request_route_nodes(parcel)
    between = f"{nodes[0]['name']} to {nodes[-1]['name']}"
    return [
        person_item(request, deal.sender, "Sender", "disputes"),
        person_item(request, deal.traveler, "Traveler", "disputes"),
        record_item(
            request, "view_requests", parcel_icon(parcel), "Parcel", parcel_title(parcel),
            "request-detail", parcel.pk,
        ),
        record_item(
            request, "view_deals", "box", "Delivery",
            f"{between}, {deal.get_status_display().lower()}", "deal-detail", deal.pk,
        ),
        record_item(
            request, "view_journeys", "trip", f"Trip {deal.journey_id}", "",
            "journey-detail", deal.journey_id,
        ),
    ]
