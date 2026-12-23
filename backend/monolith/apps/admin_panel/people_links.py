"""Who may open a Person profile, and how every console page links to one.

J6.4 makes the Person profile the operational page for a user. Operators reach
people from Finance queues, Deals, disputes and verification, so the profile
cannot be gated on `view_users` alone: Finance and Ops hold no `view_users`,
and a name that 403s when clicked is worse than a name that is not a link.

The gate is therefore *any* capability that already shows this person's name
and email somewhere in the console. Nothing new is exposed by it — the header
of a profile is the name and email those queues already print — and every
section below the header is gated again on the capability that owns its data.

A link can carry a return context (`from`). It is a closed vocabulary resolved
server-side into named routes, never a URL taken from the request, so it cannot
become an open redirect or a way to render an arbitrary link.
"""

from __future__ import annotations

from urllib.parse import urlencode

from django.urls import NoReverseMatch, reverse

from .permissions import has_admin_permission

#: Capabilities that already put a person's name in front of an operator.
PROFILE_CAPABILITIES: tuple[str, ...] = (
    "view_users",
    "view_kyc",
    "view_deals",
    "view_disputes",
    "view_payouts",
    "view_finance_summary",
    "review_payout_profiles",
    "attest_payout_identity",
    "view_payment_orders",
    "view_payment_attempts",
)


def may_open_people(user) -> bool:
    return any(has_admin_permission(user, code) for code in PROFILE_CAPABILITIES)


#: Where a profile was opened from, as breadcrumbs. Each entry is a label and a
#: route name; `None` as the route means "the current page's own crumb".
RETURN_CONTEXTS: dict[str, tuple[tuple[str, str], ...]] = {
    "users": (("People", "admin_console:users"),),
    "payout-reviews": (
        ("Finance", "admin_console:finance-dashboard"),
        ("Payout method reviews", "admin_console:payout-reviews"),
    ),
    "identity-checks": (
        ("Trust & safety", "admin_console:verification"),
        ("Payout identity checks", "admin_console:identity-checks"),
    ),
    "deals": (("Deliveries", "admin_console:deals"),),
    "disputes": (("Disputes", "admin_console:disputes"),),
    "problems": (("Disputes", "admin_console:disputes"), ("Problems", "admin_console:problems")),
    "support": (("Messages", "admin_console:support"),),
    "kyc": (("Trust & safety", "admin_console:verification"), ("ID", "admin_console:kyc-queue")),
    "reviews": (
        ("Trust & safety", "admin_console:verification"),
        ("Reported reviews", "admin_console:reviews"),
    ),
    "chat-reports": (
        ("Trust & safety", "admin_console:verification"),
        ("Reported chat messages", "admin_console:chat-reports"),
    ),
    "listing-reports": (
        ("Trust & safety", "admin_console:verification"),
        ("Reported listings", "admin_console:listing-reports"),
    ),
    "payouts": (("Finance", "admin_console:finance-dashboard"), ("Payouts", "admin_console:payouts")),
}


def person_href(user_id, *, source: str = "", tab: str = "") -> str:
    """The profile URL for one user, optionally remembering where it came from."""

    url = reverse("admin_console:user-detail", args=(user_id,))
    query = {}
    if tab:
        query["tab"] = tab
    if source in RETURN_CONTEXTS:
        query["from"] = source
    return f"{url}?{urlencode(query)}" if query else url


def return_crumbs(source: str, user) -> list[dict]:
    """Use the console navigation permissions for each return destination."""
    from apps.core.templatetags.shiptrip_admin import NAVIGATION, _is_enabled

    trail = RETURN_CONTEXTS.get(source) or RETURN_CONTEXTS["users"]
    reachable = {
        route for _, entries in NAVIGATION for _, route, caps, _ in entries
        if any(has_admin_permission(user, cap) for cap in caps)
        and _is_enabled(route)
    }
    if has_admin_permission(user, "view_kyc"):
        reachable.add("admin_console:kyc-queue")
    if has_admin_permission(user, "view_payouts"):
        reachable.add("admin_console:payouts")
    return [
        {"label": label, "url": reverse(route)} for label, route in trail
        if route in reachable
    ]


def support_chat_href(person_id: int, *, deal_id: int | None = None) -> str:
    """The Wassla Support conversation URL for a member, or empty until routed."""

    try:
        url = reverse("admin_console:support-chat", args=(person_id,))
    except NoReverseMatch:
        return ""
    return f"{url}?{urlencode({'deal': deal_id})}" if deal_id is not None else url


def support_url(actor, person, *, deal_id: int | None = None) -> str:
    """Link to a member's support chat when this staff member may answer it."""

    if (
        person is None
        or actor.pk == person.pk
        or getattr(person, "is_staff", False)
        or not has_admin_permission(actor, "answer_support")
    ):
        return ""
    return support_chat_href(person.pk, deal_id=deal_id)


def support_links(actor, deal) -> list[dict]:
    """One `Write to <name>` link per side of a delivery, when permitted."""

    links = []
    for role, person in (("sender", deal.sender), ("traveler", deal.traveler)):
        url = support_url(actor, person, deal_id=deal.pk)
        if url:
            links.append({"role": role, "name": display_name(person), "url": url})
    return links


def display_name(user) -> str:
    if user is None:
        return "System"
    return (getattr(user, "full_name", "") or "").strip() or user.email


def initials(user) -> str:
    name = (getattr(user, "full_name", "") or "").strip()
    if name:
        parts = [part for part in name.split() if part[:1].isalnum()]
        letters = "".join(part[0] for part in parts[:2])
        if letters:
            return letters.upper()
    return (getattr(user, "email", "") or "?")[:1].upper()
