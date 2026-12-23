"""The staff console's parts: what a page of the console is drawn with.

One tag per part, each with one look (`static/shiptrip/console.css`). A page never
writes a colour or a size of its own.
"""

from __future__ import annotations

from datetime import timedelta

from django import template
from django.forms import CheckboxInput, FileInput, RadioSelect, Select
from django.utils import timezone
from django.utils.formats import date_format
from django.utils.html import format_html, format_html_join, mark_safe

from apps.core.admin_display import (
    TONE_ATTENTION,
    TONE_BAD,
    TONE_INFO,
    TONE_OK,
    TONE_WAIT,
)
from apps.core.console_icons import FLAGS, ICONS

register = template.Library()

# ---------------------------------------------------------------------------
# Drawings
# ---------------------------------------------------------------------------


@register.simple_tag
def icon(name: str, size: int = 20):
    return format_html(
        '<svg width="{0}" height="{0}" viewBox="0 0 24 24" fill="none" stroke="currentColor"'
        ' stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"'
        ' aria-hidden="true">{1}</svg>',
        size,
        mark_safe(ICONS[name]),
    )


@register.simple_tag
def flag(country_code: str):
    """The flag of a launch country; nothing for any other place."""

    name, drawing = FLAGS.get(country_code or "", ("", ""))
    if not drawing:
        return ""
    return format_html(
        '<svg class="flag" width="18" height="12" viewBox="0 0 18 12" role="img"'
        ' aria-label="{}">{}</svg>',
        name,
        mark_safe(drawing),
    )


#: A parcel is drawn by its category's key, else by its parent's.
CATEGORY_ICONS = {
    "documents": "file",
    "clothing": "shirt",
    "shoes": "shoe",
    "phones": "phone",
    "electronics": "headphones",
    "perfumes": "perfume",
    "beauty_care": "perfume",
    "cosmetics": "perfume",
    "personal_care": "perfume",
    "food": "food",
    "sweets": "food",
    "dry_food": "food",
    "other_packaged_food": "food",
    "medicine": "pill",
}
for _child, _parent in (
    ("clothes", "clothing"),
    ("accessories", "clothing"),
    ("computers", "electronics"),
    ("other_electronics", "electronics"),
):
    CATEGORY_ICONS[_child] = CATEGORY_ICONS[_parent]


@register.filter
def parcel_icon(delivery_request) -> str:
    return CATEGORY_ICONS.get(getattr(delivery_request, "category", ""), "box")


@register.simple_tag
def tile(name: str, tone: str = ""):
    return format_html('<span class="tile {}">{}</span>', tone, icon(name))


@register.simple_tag
def avatar(user, size: str = "", verified: bool = False):
    """A person as two letters. ``size`` is ``""``, ``"sm"`` or ``"big"``."""

    if user is None:
        return tile("sliders")
    from apps.admin_panel.people_links import initials

    return format_html(
        '<span class="av p{} {}" aria-hidden="true">{}{}</span>',
        (user.pk or 0) % 4 + 1,
        size,
        initials(user),
        format_html('<span class="v">{}</span>', icon("check", 13 if size == "big" else 9))
        if verified
        else "",
    )


# ---------------------------------------------------------------------------
# States: an icon and a word, one colour per meaning
# ---------------------------------------------------------------------------

#: The stored tones (`admin_display`) as the console's four colours. Blue means the
#: system or somebody else moves next; no colour means nothing is expected.
TONES = {
    TONE_OK: "ok",
    TONE_WAIT: "on",
    TONE_INFO: "on",
    TONE_ATTENTION: "needs",
    TONE_BAD: "bad",
}
TONE_ICONS = {"ok": "done", "on": "clock", "needs": "alert", "bad": "failed", "": "clock"}


def _state(css: str, words, tone: str, name: str):
    tone = TONES.get(tone, tone if tone in TONE_ICONS else "")
    return format_html(
        '<span class="{} {}">{}{}</span>', css, tone, icon(name or TONE_ICONS[tone], 17), words
    )


@register.simple_tag
def st(words, tone: str = "", name: str = ""):
    return _state("st", words, tone, name)


@register.simple_tag
def tag(words, tone: str = "", name: str = ""):
    """The state of the whole record, once, beside the page title."""

    return _state("tag", words, tone, name)


# ---------------------------------------------------------------------------
# Words
# ---------------------------------------------------------------------------


@register.simple_tag
def code(value, full: str = ""):
    """A reference to quote, with a button that copies it."""

    if not value:
        return "—"
    return format_html(
        '<span class="code">{}</span><button class="copy" type="button" data-copy="{}"'
        ' aria-label="Copy {}">{}</button>',
        value,
        full or value,
        value,
        icon("copy", 16),
    )


def day_label(value) -> str:
    """"Today", "Yesterday", "20 Dec", or "3 Jan 2027" in another year."""

    local = timezone.localtime(value)
    today = timezone.localdate()
    if local.date() == today:
        return "Today"
    if local.date() == today - timedelta(days=1):
        return "Yesterday"
    return date_format(local, "j M" if local.year == today.year else "j M Y")


@register.filter
def when(value) -> str:
    """"Today, 08:57" or "20 Dec, 09:30", in the console's time zone."""

    if not value:
        return "—"
    return f"{day_label(value)}, {timezone.localtime(value):%H:%M}"


@register.filter
def day(value) -> str:
    return day_label(value) if value else "—"


@register.filter
def clock(value) -> str:
    return f"{timezone.localtime(value):%H:%M}" if value else ""


@register.filter
def age(value) -> str:
    from apps.admin_panel.console_presenters import age_label

    return age_label(value)


# ---------------------------------------------------------------------------
# A route
# ---------------------------------------------------------------------------

_MODES = {"FLIGHT": ("plane", "then by flight to"), "DRIVE": ("car", "then by road to"),
          "SEA": ("ship", "then by sea to")}


@register.simple_tag
def route(nodes):
    """Ordered stops (`console_presenters.*_route_nodes`) on one line."""

    parts = []
    for index, node in enumerate(nodes):
        if index:
            name, words = _MODES.get(node.get("mode"), ("arrow", "to"))
            parts.append((format_html('{}<span class="hid"> {} </span>', icon(name, 15), words),))
        parts.append((format_html("<span>{}{}</span>", flag(node.get("country")), node["name"]),))
    return format_html('<span class="route">{}</span>', format_html_join("", "{}", parts))


# ---------------------------------------------------------------------------
# Forms
# ---------------------------------------------------------------------------


@register.inclusion_tag("admin/console/_field.html")
def field(
    bound,
    unit: str = "",
    placeholder: str = "",
    label: str = "",
    help: str | None = None,
    optional: bool = True,
    row: bool = False,
):
    """One form field: its label, its control, its help and its own error.

    ``label`` and ``help`` replace the form's words where a page says them better.
    ``optional=False`` drops the "optional" mark, for a field the view itself requires.
    ``row`` sets a short number on the right of its words, among a list of switches.
    """

    widget = bound.field.widget
    kind = "text"
    for candidate, classes in (
        ("check", CheckboxInput), ("radio", RadioSelect), ("select", Select), ("file", FileInput)
    ):
        if isinstance(widget, classes):
            kind = candidate
            break
    attrs = {}
    if kind in ("text", "select", "file"):
        attrs["class"] = f'in {widget.attrs.get("class", "")}'.strip()
    if placeholder:
        attrs["placeholder"] = placeholder
    help = bound.help_text if help is None else help
    described = [
        f"{bound.id_for_label}_{part}"
        for part, there in (("helptext", help), ("error", bound.errors))
        if there
    ]
    if described and kind != "radio":
        attrs["aria-describedby"] = " ".join(described)
    # After a refusal the keyboard starts at the first field to correct.
    if next((name for name in bound.form.fields if name in bound.form.errors), "") == bound.name:
        attrs["autofocus"] = True
    return {
        "bound": bound,
        "kind": kind,
        "switch": widget.attrs.get("role") == "switch",
        "control": bound.as_widget(attrs=attrs),
        "unit": unit,
        "label": label or bound.label,
        "help": help,
        "optional": optional,
        "row": row,
    }


# ---------------------------------------------------------------------------
# The shell
# ---------------------------------------------------------------------------


@register.simple_tag(takes_context=True)
def console_shell(context) -> dict:
    """The menu, the search, LIVE or TEST, and who is signed in."""

    from apps.admin_panel import console_menu
    from apps.admin_panel.console_search import may_search
    from apps.admin_panel.finance_dashboard import default_mode
    from apps.admin_panel.permissions import ROLE_GROUP_NAMES, user_admin_roles

    request = context["request"]
    return {
        "menu": console_menu.menu(request),
        "may_search": may_search(request.user),
        "query": context.get("query", "")
        if getattr(request.resolver_match, "url_name", "") == "search"
        else "",
        "live": default_mode() == "live",
        "roles": ", ".join(ROLE_GROUP_NAMES[role] for role in user_admin_roles(request.user))
        or "Staff",
    }


@register.inclusion_tag("admin/console/_tabs.html", takes_context=True)
def section_tabs(context):
    """The pages that share this page's menu line (`console_menu`)."""

    from apps.admin_panel import console_menu

    return {"tabs": console_menu.tabs(context["request"]), "tabs_label": "Sections"}


@register.simple_tag
def environment():
    """``live`` or ``test``, for the pages outside the shell."""

    from apps.admin_panel.finance_dashboard import default_mode

    return default_mode()
