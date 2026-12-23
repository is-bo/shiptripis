"""The parts every record page is built from: linked records, the next step, a history.

Each returns the plain dict its template draws (`console/_rows.html`, `_next.html`,
`_log.html`), so a page never writes a person or a record in its own way.
"""

from __future__ import annotations

from django.urls import reverse

from apps.core.admin_display import humanize_action
from apps.core.templatetags.console import parcel_icon
from apps.parcels.projection import parcel_title

from .console_presenters import build_table, request_route_nodes
from .people_links import display_name, may_open_people, person_href
from .permissions import has_admin_permission


def item(picture: str, label, text="", url: str = "", **more) -> dict:
    """One row: a drawing, what it is, a quiet line, and the record it opens.

    ``more``: ``small`` (a second quiet line), ``end`` (an amount), ``state`` with its
    ``tone`` and ``icon`` (`console_presenters.state_look`).
    """

    return {"picture": picture, "label": label, "text": text, "url": url, **more}


def person_item(request, user, role: str, source: str = "") -> dict:
    """A person, with their letters; a link only for staff who may open people."""

    return {
        "person": user,
        "verified": user.is_kyc_verified,
        "label": display_name(user),
        "text": role,
        "small": user.email,
        "url": person_href(user.pk, source=source) if may_open_people(request.user) else "",
    }


def record_item(request, capability, picture, label, text, route: str, pk, **more) -> dict:
    """A linked record; its line stays, without the link, for a role that may not open it."""

    codes = (capability,) if isinstance(capability, str) else capability
    allowed = any(has_admin_permission(request.user, code) for code in codes)
    url = reverse(f"admin_console:{route}", args=(pk,)) if allowed else ""
    return item(picture, label, text, url, **more)


def case_records(request, deal, source: str) -> list[dict]:
    """The records around a dispute or a problem: the two people, what moves, the trip."""

    parcel = deal.delivery_request
    nodes = request_route_nodes(parcel)
    between = f"{nodes[0]['name']} to {nodes[-1]['name']}"
    return [
        person_item(request, deal.sender, "Sender", source),
        person_item(request, deal.traveler, "Traveler", source),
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


def next_step(icon: str, title: str, text: str, *buttons, waiting: bool = False) -> dict:
    """What staff do next, as ``(label, url)`` buttons. ``waiting``: somebody else moves."""

    return {"icon": icon, "title": title, "text": text, "buttons": buttons, "waiting": waiting}


def queue_sections(
    columns, records, row_for, *, is_waiting, show_waiting, note, waiting_empty,
    empty=("", ""), every_state_url="",
) -> list[dict]:
    """One page of a queue for `console/queue.html`: what waits, then what was decided.
    The pager goes under the last part."""

    waiting = [record for record in records if is_waiting(record)]
    decided = [record for record in records if not is_waiting(record)]
    sections = []
    if waiting or show_waiting:
        sections.append({
            "heading": "Waiting",
            "note": note if waiting else "",
            "link": {"label": "Every state", "url": every_state_url} if every_state_url else None,
            "table": build_table(columns, [row_for(record) for record in waiting]),
            "empty_title": waiting_empty[0],
            "empty_text": waiting_empty[1],
        })
    if decided:
        sections.append({
            "heading": "Decided",
            "table": build_table(columns, [row_for(record) for record in decided]),
        })
    if not sections:
        sections.append({
            "table": build_table(columns, []),
            "empty_title": empty[0],
            "empty_text": empty[1],
        })
    sections[-1]["pager"] = True
    return sections


def queue_place(ids, current) -> tuple[dict | None, int | None]:
    """Where ``current`` stands in the ``ids`` that wait, and the one after it."""

    ids = list(dict.fromkeys(ids))
    if current not in ids:
        return None, ids[0] if ids else None
    index = ids.index(current)
    place = {"position": index + 1, "total": len(ids)}
    return place, ids[(index + 1) % len(ids)] if len(ids) > 1 else None


def audit_entries(entries) -> list[dict]:
    """`AdminAuditLog` rows for `_log.html`."""

    return [
        {
            "at": entry.created_at,
            "title": humanize_action(entry.action),
            "text": display_name(entry.actor),
            "note": entry.reason,
        }
        for entry in entries
    ]
