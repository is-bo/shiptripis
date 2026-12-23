"""The parts every record page is built from: linked records, the next step, a history.

Each returns the plain dict its template draws (`console/_rows.html`, `_next.html`,
`_log.html`), so a page never writes a person or a record in its own way.
"""

from __future__ import annotations

from django.urls import reverse

from apps.core.admin_display import humanize_action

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


def next_step(icon: str, title: str, text: str, *buttons, waiting: bool = False) -> dict:
    """What staff do next, as ``(label, url)`` buttons. ``waiting``: somebody else moves."""

    return {"icon": icon, "title": title, "text": text, "buttons": buttons, "waiting": waiting}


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
