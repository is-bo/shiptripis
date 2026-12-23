"""Safe, read-only presentation helpers for the operations console."""

from __future__ import annotations

from decimal import Decimal

from django.utils import timezone

from apps.core.admin_display import STATUS_TONES, TONE_MUTE, format_eur, tone_for
from apps.core.templatetags.console import day_label
from apps.locations.models import Place


def place_label(place: Place | None, fallback: str = "") -> str:
    """A canonical, human-readable label with airport and country context."""

    if place is None:
        return fallback or "Location not catalogued"
    parts = [place.name]
    if place.iata_code:
        parts[0] = f"{place.name} ({place.iata_code})"
    if place.parent_id and place.parent and place.parent.name != place.name:
        parts.append(place.parent.name)
    if place.country_id:
        parts.append(place.country.name)
    return " · ".join(parts)


def request_route(delivery_request) -> str:
    return " → ".join(
        (
            place_label(
                getattr(delivery_request, "pickup_place", None),
                getattr(
                    getattr(delivery_request, "pickup_location", None),
                    "public_label",
                    "",
                ),
            ),
            place_label(
                getattr(delivery_request, "delivery_place", None),
                getattr(
                    getattr(delivery_request, "delivery_location", None),
                    "public_label",
                    "",
                ),
            ),
        )
    )


def journey_route(journey) -> str:
    legs = list(journey.legs.all())
    if not legs:
        return " → ".join(
            (
                place_label(
                    getattr(journey, "start_place", None),
                    getattr(
                        getattr(journey, "start_location", None), "public_label", ""
                    ),
                ),
                place_label(
                    getattr(journey, "destination_place", None),
                    getattr(
                        getattr(journey, "destination_location", None),
                        "public_label",
                        "",
                    ),
                ),
            )
        )
    nodes = [
        place_label(
            getattr(legs[0], "origin_place", None),
            getattr(getattr(legs[0], "origin", None), "public_label", ""),
        )
    ]
    nodes.extend(
        place_label(
            getattr(leg, "destination_place", None),
            getattr(getattr(leg, "destination", None), "public_label", ""),
        )
        for leg in legs
    )
    return " → ".join(nodes)


def place_node(place: Place | None, fallback: str = "") -> dict:
    """One stop on a route, split into the parts an operator reads separately.

    The name is what is scanned, the airport code is what is quoted, and the
    administrative context is the line that resolves an ambiguous name. Joining
    all three with separators — which is what the console used to print — makes
    a two-leg journey unreadable at a glance.
    """

    if place is None:
        return {
            "name": fallback or "Location not catalogued",
            "code": "",
            "context": "",
            "country": "",
        }
    context = []
    if place.parent_id and place.parent and place.parent.name != place.name:
        context.append(place.parent.name)
    if place.country_id:
        context.append(place.country.name)
    return {
        "name": place.name,
        "code": place.iata_code or "",
        "context": " · ".join(context),
        "country": place.country_id or "",
    }


def request_route_nodes(delivery_request) -> list[dict]:
    """Pickup and delivery as route nodes."""

    return [
        place_node(
            getattr(delivery_request, "pickup_place", None),
            getattr(
                getattr(delivery_request, "pickup_location", None), "public_label", ""
            ),
        ),
        place_node(
            getattr(delivery_request, "delivery_place", None),
            getattr(
                getattr(delivery_request, "delivery_location", None), "public_label", ""
            ),
        ),
    ]


def journey_route_nodes(journey) -> list[dict]:
    """Ordered stops, each carrying the leg that arrives at it.

    ``mode`` on a node is the mode of the leg *into* that node, which is what
    lets the route render as ``CDG --flight--> ALG --drive--> Jijel`` rather
    than as an undifferentiated arrow chain.
    """

    legs = list(journey.legs.all())
    if not legs:
        return [
            place_node(
                getattr(journey, "start_place", None),
                getattr(getattr(journey, "start_location", None), "public_label", ""),
            ),
            place_node(
                getattr(journey, "destination_place", None),
                getattr(
                    getattr(journey, "destination_location", None), "public_label", ""
                ),
            ),
        ]
    nodes = [
        place_node(
            getattr(legs[0], "origin_place", None),
            getattr(getattr(legs[0], "origin", None), "public_label", ""),
        )
    ]
    for leg in legs:
        node = place_node(
            getattr(leg, "destination_place", None),
            getattr(getattr(leg, "destination", None), "public_label", ""),
        )
        node["mode"] = leg.mode
        node["mode_label"] = leg.get_mode_display()
        node["flight_number"] = leg.flight_number or ""
        nodes.append(node)
    return nodes


def route_cell(nodes: list[dict]) -> dict:
    """A route rendered inside a table cell rather than flattened to a string."""

    return {"primary": "", "kind": "route", "nodes": nodes, "secondary": "", "href": ""}


def parcel_summary(delivery_request) -> str:
    title = delivery_request.title or delivery_request.get_category_display()
    weight = delivery_request.actual_weight_kg
    return f"{title} · {weight} kg" if weight is not None else title


def state_look(value) -> dict:
    """The colour and drawing of a stored state (`_state` in templatetags/console.py)."""

    # A state listed as inert is over; an unlisted one is only on its way.
    over = STATUS_TONES.get(str(value or "").strip().lower()) == TONE_MUTE
    return {"tone": tone_for(value), "icon": "off" if over else ""}


def status_cell(value: str, label: str | None = None, secondary: str = "") -> dict:
    """A state: a word in the colour of what staff should do about it, and why."""

    return {
        "primary": label or str(value or "—").replace("_", " ").title(),
        "secondary": secondary,
        "kind": "status",
        **state_look(value),
    }


def state_cell(label: str, tone: str, secondary: str = "") -> dict:
    """A state whose words and colour the page chooses (`_state` in templatetags/console.py)."""

    return {"primary": label, "secondary": secondary, "kind": "status", "tone": tone, "icon": ""}


def text_cell(
    primary,
    secondary: str = "",
    *,
    href: str = "",
    kind: str = "",
    opens_row: bool = False,
    aria_label: str = "",
    secondary_href: str = "",
    secondary_before: str = "",
) -> dict:
    """One cell.

    ``opens_row`` marks this cell's link as the record the whole row stands
    for. It is the only declaration a list has to make to become clickable
    everywhere rather than on one word: the anchor stays exactly where it was
    and keeps doing the navigating, and the row around it becomes a surface
    that activates it. A row may declare at most one — a second one would make
    "click the row" ambiguous, and ``build_table`` refuses it.
    """

    return {
        "primary": "—" if primary in (None, "") else str(primary),
        "secondary": secondary,
        "href": href,
        "kind": kind,
        "is_primary": bool(opens_row and href),
        # A visible "Review" is enough for an eye that has the row in front of
        # it and useless to a screen reader reading links out of context, so a
        # generic label names its record instead. The accessible name still
        # begins with the visible word, which is what label-in-name asks for.
        "aria_label": aria_label,
        # J6.4: the secondary line can name a second person (a Deal's Traveler
        # beside its Sender) and link to them too, after a plain word.
        "secondary_href": secondary_href,
        "secondary_before": secondary_before,
    }


def lead_cell(
    primary, secondary: str = "", *, href: str, icon: str = "", person=None, aria_label: str = ""
) -> dict:
    """The first cell of a list: what the row is, and the record it opens.

    With ``icon`` or ``person`` the row starts with a drawing or a person's letters.
    """

    return {
        **text_cell(
            primary, secondary, href=href, kind="lead", opens_row=True, aria_label=aria_label
        ),
        "icon": icon,
        "person": person,
    }


def open_cell(label: str, *, href: str, aria_label: str = "") -> dict:
    """The row's own record, for a list with no column to hang its link on.

    ``build_table`` lifts it out of the row's cells and into the arrow at the
    row's edge, so the target is always visible.
    """

    return {
        "primary": label,
        "kind": "open",
        "href": href,
        "secondary": "",
        "aria_label": aria_label or label,
        "is_primary": bool(href),
    }


def ref_cell(value, secondary: str = "", *, href: str = "", opens_row: bool = False) -> dict:
    """A reference; the first cell of its row when it opens the record."""

    if opens_row:
        return lead_cell(value or "—", secondary, href=href)
    return text_cell(value or "—", secondary, href=href)


def money_cell(cents: int | None, secondary: str = "") -> dict:
    """The canonical euro amount; under it, what a provider moved or what became of it."""

    return text_cell(format_eur(cents), secondary, kind="money")


def datetime_cell(value) -> dict:
    """A moment: "Today" or "20 Dec", then the hour, in Algeria time."""

    if value is None:
        return text_cell("—")
    return text_cell(day_label(value), f"{timezone.localtime(value):%H:%M}", kind="time")


#: Where a cell goes when a row becomes a block on a phone (`.stackable.flow` in
#: console.css): state beside the name, moment beside the reference, amount last.
_CELL_CSS = {"status": "s", "time": "w", "money": "r a"}


def build_table(columns: tuple[str, ...], rows: list[dict], *, labelled: bool = False) -> dict:
    """A list for ``admin/console/_table.html``. Each row is ``{"cells": (...)}``.

    ``labelled``: on a phone every cell stands under the name of its column, for a table
    of facts to compare instead of a list to open.
    """

    has_row_links = has_pictures = False
    built = []
    for row in rows:
        primaries = [cell for cell in row["cells"] if cell.get("is_primary")]
        if len(primaries) > 1:
            raise ValueError(
                f"A row declared {len(primaries)} primary cells; "
                "exactly one cell may open the row."
            )
        opener = next((cell for cell in row["cells"] if cell.get("kind") == "open"), None)
        cells = [cell for cell in row["cells"] if cell is not opener]
        built.append({
            **row,
            "cells": tuple(
                {
                    **cell,
                    "label": columns[index] if index < len(columns) else "",
                    "css": cell.get("css", _CELL_CSS.get(cell.get("kind", ""), "")),
                }
                for index, cell in enumerate(cells)
            ),
            "open": opener,
            "openable": bool(primaries),
        })
        has_row_links = has_row_links or bool(primaries)
        has_pictures = has_pictures or any(
            cell.get("icon") or cell.get("person") or cell.get("select") for cell in cells if cell["kind"] == "lead"
        )
    first = built[0]["cells"] if built else ()
    return {
        "columns": [
            # The heading of a column of amounts lines up with its amounts.
            {
                "label": label,
                "numeric": index < len(first) and "r" in first[index]["css"].split(),
            }
            for index, label in enumerate(columns)
        ],
        "rows": built,
        "has_row_links": has_row_links,
        "has_pictures": has_pictures,
        "labelled": labelled,
    }


def format_minor_amount(amount: int | None, exponent: int | None, currency: str) -> str:
    if amount is None:
        return "—"
    exponent = int(exponent or 0)
    sign = "-" if amount < 0 else ""
    absolute = abs(int(amount))
    if exponent <= 0:
        number = f"{absolute:,}"
    else:
        scale = 10**exponent
        whole, fraction = divmod(absolute, scale)
        number = f"{whole:,}.{fraction:0{exponent}d}"
    return f"{sign}{number} {currency or '—'}"


def percent_from_bps(value: int) -> Decimal:
    return Decimal(value) / Decimal(100)


def decimal_eur(cents: int) -> Decimal:
    return Decimal(cents) / Decimal(100)


def decimal_micros(value: int) -> Decimal:
    return Decimal(value) / Decimal(1_000_000)


def age_label(value) -> str:
    """How long ago, in one unit: "40 min", "5 hours", "3 days"."""

    if value is None:
        return "—"
    seconds = max(0, int((timezone.now() - value).total_seconds()))
    if seconds < 3_600:
        return f"{max(1, seconds // 60)} min"
    if seconds < 86_400:
        hours = seconds // 3_600
        return "1 hour" if hours == 1 else f"{hours} hours"
    days = seconds // 86_400
    return "1 day" if days == 1 else f"{days} days"


def day_in_a_sentence(value) -> str:
    """"today", "yesterday" or "20 Dec", to stand in the middle of a sentence."""

    label = day_label(value)
    return label.lower() if label in ("Today", "Yesterday") else label
