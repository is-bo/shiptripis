"""The console's menu: two short menus, daily work and Administration.

A menu line opens one or more pages. Pages that share a line are its tabs, so "where
does this belong" is answered once, here, for the menu, the tabs and the count beside
both. The counts are the work list's own (`worklist.counts`).

Hiding a line is presentation only: every view keeps its own capability check.
"""

from __future__ import annotations

from dataclasses import dataclass

from django.conf import settings
from django.urls import reverse

from . import worklist
from .permissions import has_admin_permission

#: Owner-only pages, instead of a capability.
SUPERUSER = "__superuser__"


@dataclass(frozen=True, slots=True)
class Page:
    label: str
    route: str
    #: Any of these opens the page, as in the view; all of them when ``needs_all``.
    capabilities: tuple[str, ...]
    #: The other url names that belong here, so a record keeps its line lit.
    routes: tuple[str, ...] = ()
    #: The work queue counted beside it.
    queue: str = ""
    query: str = ""
    #: A deployment flag. A line to a page that answers 404 is worse than no line.
    flag: str = ""
    needs_all: bool = False

    @property
    def url(self) -> str:
        url = reverse(f"admin_console:{self.route}")
        return f"{url}?{self.query}" if self.query else url


@dataclass(frozen=True, slots=True)
class Line:
    label: str
    icon: str
    pages: tuple[Page, ...]


def _line(label, icon, route, capabilities, *routes, **options) -> Line:
    return Line(label, icon, (Page(label, route, capabilities, routes, **options),))


_FINANCE = {"flag": "FINANCE_DASHBOARD_ENABLED"}

#: ``(heading, lines)``
MENU: tuple[tuple[str, tuple[Line, ...]], ...] = (
    ("", (
        _line("Overview", "home", "overview", ("view_dashboard",)),
        _line(
            "People", "people", "users", ("view_users",),
            "user-detail", "user-ban", "user-delete", "user-retained-name", "user-photo-remove",
            "user-profile-visibility", "preservation-place", "preservation-lift",
        ),
    )),
    ("Operations", (
        _line("Deliveries", "box", "deals", ("view_deals",), "deal-detail", "deal-no-show",
              "deal-pickup-photo"),
        _line("Trips", "trip", "journeys", ("view_journeys",), "journey-detail", "journey-pause"),
        _line(
            "Parcels", "photo", "requests", ("view_requests",),
            "request-detail", "request-visibility", "request-photo",
        ),
    )),
    ("Support", (
        _line(
            "Messages", "chat", "support", ("answer_support",),
            "support-chat", "support-messages", "support-photo", queue="support",
        ),
        _line(
            "Disputes", "scales", "disputes", ("view_disputes",),
            "dispute-detail", "dispute-chat", "dispute-chat-photo", "dispute-evidence", "dispute-proof",
            queue="disputes",
        ),
        _line(
            "Problems", "warn", "problems", ("view_disputes",), "problem-detail",
            queue="problems",
        ),
    )),
    ("Trust & safety", (
        Line("IDs and tickets", "id", (
            Page(
                "ID checks", "kyc-queue", ("view_kyc",),
                ("verification", "kyc-detail", "kyc-evidence"),
                queue="id_checks", query="status=pending",
            ),
            Page(
                "Tickets", "proof-queue", ("view_flight_proofs",),
                ("proof-detail", "proof-evidence"), queue="tickets", query="status=pending",
            ),
            Page(
                "Names for payouts", "identity-checks", ("attest_payout_identity",),
                ("identity-check-detail",), queue="payout_identity",
            ),
        )),
        _line(
            "Parcel approvals", "approve-box", "requests", ("view_requests", "manage_requests"),
            "request-approval", "request-proof",
            queue="parcel_approvals", query="status=pending_approval", needs_all=True,
        ),
        Line("Member reports", "report", (
            Page("Reviews", "reviews", ("moderate_ratings",), ("review-detail",),
                 queue="reviews"),
            Page("Messages", "chat-reports", ("moderate_chat",),
                 ("chat-report-detail", "chat-report-photo"), queue="chat_reports"),
            Page("Listings", "listing-reports", ("review_safety",), ("listing-report-detail",),
                 queue="listing_reports"),
        )),
    )),
    ("Finance", (
        _line("Finance overview", "chart", "finance-dashboard", ("view_finance_summary",),
              **_FINANCE),
        _line(
            "Payments", "card", "payments", ("view_payment_attempts", "view_payment_orders"),
            "payment-detail", "payment-reconcile", "payment-resolve", queue="payments",
        ),
        Line("Payouts", "wallet", (
            Page("By hand", "finance-dzd", ("view_finance_summary",), **_FINANCE),
            Page("By Stripe", "finance-payouts", ("view_finance_summary",),
                 queue="unresolved_payouts", **_FINANCE),
            Page("Stopped", "finance-exceptions", ("view_finance_summary",), **_FINANCE),
            Page("All", "payouts", ("view_payouts",),
                 ("payout-detail", "payout-approve-destination", "payout-evidence"),
                 queue="payouts"),
        )),
        _line(
            "Refunds", "refund", "refunds", ("issue_refunds", "settle_manual_refunds"),
            "refund-detail", "refund-new", queue="refunds",
        ),
        Line("Payout methods", "bank", (
            Page("Paid by hand", "payout-reviews", ("review_payout_profiles",),
                 ("payout-review-detail", "payout-review-evidence"), queue="payout_methods"),
            Page("Stripe accounts", "payout-accounts", ("view_finance_summary",),
                 ("payout-account-retire", "payout-account-remind")),
        )),
        Line("Accounting", "book", (
            Page("Summary", "finance-reconciliation", ("view_finance_summary",),
                 **_FINANCE),
            Page("Line by line", "finance-rows", ("view_finance_summary",), **_FINANCE),
            Page("Ledger", "ledger", ("reconcile_finance",)),
            Page("Exports", "finance-exports", ("export_finance",)),
        )),
    )),
)

ADMINISTRATION: tuple[tuple[str, tuple[Line, ...]], ...] = (
    ("Rules", (
        _line("Business settings", "sliders", "settings", ("view_settings",)),
        _line("Parcel catalogue", "grid", "catalogue", ("view_settings",),
              "catalogue-new", "catalogue-edit"),
    )),
    ("Team", (
        _line(
            "Staff and access", "staff", "staff", ("manage_admins",),
            "staff-role", "staff-access", "staff-two-step-reset", "staff-invitation-action",
        ),
        _line("Audit log", "history", "audit", ("view_audit_log",)),
    )),
    ("Health", (
        _line(
            "System", "pulse", "system",
            ("view_provider_health", "view_operational_incidents", "view_scheduled_jobs"),
        ),
        _line(
            "Background jobs", "again", "jobs",
            ("view_scheduled_jobs", "view_operational_incidents"),
            "job-detail", "job-bulk", "job-retry", "job-resolve",
            query="attention=1",
        ),
        _line("Email queue", "mail", "email", ("view_provider_health",), "email-detail", "email-decide"),
        _line(
            "Places and routes", "place", "geography",
            ("view_operational_incidents", "view_journeys"),
            "sea-crossing-new", "sea-crossing-toggle",
        ),
        _line("Technical records", "records", "technical", (SUPERUSER,)),
    )),
    ("Just for you", (
        _line("Work emails", "mail", "staff-alerts", ("view_dashboard",)),
        _line(
            "AI helper", "key", "ai-helper", ("view_dashboard",),
            "ai-helper-create", "ai-helper-stop", "ai-helper-change", "ai-helper-instructions",
            "ai-helper-skill",
        ),
    )),
)


#: The queues counted beside a menu line.
QUEUES = frozenset(
    page.queue for _heading, lines in MENU for line in lines for page in line.pages if page.queue
)


def waiting(request) -> dict[str, int]:
    """Rows waiting per queue of the menu, measured once per request.

    The menu, the tabs and the overview all ask on the same page. A queue that could
    not be read has no entry: the menu shows no number rather than a zero.
    """

    counts = getattr(request, "_console_waiting", None)
    if counts is None:
        counts = request._console_waiting = worklist.counts(request.user, QUEUES)
    return counts


def _reachable(user, page: Page) -> bool:
    if page.flag and not getattr(settings, page.flag, False):
        return False
    if page.capabilities == (SUPERUSER,):
        return bool(user.is_superuser)
    test = all if page.needs_all else any
    return test(has_admin_permission(user, code) for code in page.capabilities)


def line_of(route: str) -> Line:
    """The menu line that holds the page named ``route``."""

    return next(
        line
        for menu in (MENU, ADMINISTRATION)
        for _heading, lines in menu
        for line in lines
        for page in line.pages
        if page.route == route
    )


def may_open(user, route: str) -> bool:
    """Whether the page of the menu named ``route`` is there for this user."""

    return any(
        page.route == route and _reachable(user, page)
        for menu in (MENU, ADMINISTRATION)
        for _heading, lines in menu
        for line in lines
        for page in line.pages
    )


def _current(request) -> str:
    match = getattr(request, "resolver_match", None)
    name = getattr(match, "url_name", "") or ""
    # The approval queue is the parcel list filtered to one state.
    if name == "requests" and request.GET.get("status") == "pending_approval":
        return "request-approval"
    return name


def _is_current(page: Page, current: str) -> bool:
    if page.route == "requests" and page.needs_all:
        return current in page.routes
    return current == page.route or current in page.routes


def _sections(request, menu) -> list[dict]:
    current = _current(request)
    sections = []
    for heading, lines in menu:
        items = []
        for line in lines:
            pages = [page for page in line.pages if _reachable(request.user, page)]
            if pages:
                items.append({
                    "label": line.label,
                    "icon": line.icon,
                    "pages": pages,
                    "current": any(_is_current(page, current) for page in pages),
                })
        if items:
            sections.append({"heading": heading, "items": items})
    return sections


def _landing(pages, counts) -> str:
    """A line opens the first of its pages that has work, else its first page."""

    return next((page for page in pages if counts.get(page.queue)), pages[0]).url


def ids_and_tickets_url(request) -> str:
    """Where the old single address of the verification inbox lands."""

    line = next(line for _heading, lines in MENU for line in lines if line.icon == "id")
    return _landing(
        [page for page in line.pages if _reachable(request.user, page)], waiting(request)
    )


def menu(request) -> dict:
    """The menu for this page and this role, with the work waiting behind each line."""

    administration = _sections(request, ADMINISTRATION)
    in_administration = any(
        item["current"] for section in administration for item in section["items"]
    )
    sections = administration if in_administration else _sections(request, MENU)
    counts = {} if in_administration else waiting(request)
    for section in sections:
        for item in section["items"]:
            item["count"] = sum(counts.get(page.queue, 0) for page in item["pages"])
            item["url"] = _landing(item["pages"], counts)
    return {
        "sections": sections,
        "in_administration": in_administration,
        "administration_url": (
            administration[0]["items"][0]["pages"][0].url if administration else ""
        ),
    }


def tabs(request) -> list[dict]:
    """The pages that share this page's menu line; empty when it stands alone."""

    current = _current(request)
    for section in _sections(request, MENU):
        for item in section["items"]:
            if item["current"] and len(item["pages"]) > 1:
                counts = waiting(request)
                return [
                    {
                        "label": page.label,
                        "url": page.url,
                        # What waits for a person, as in the menu; a 0 would read as "no records".
                        "count": counts.get(page.queue) or None,
                        "current": _is_current(page, current),
                    }
                    for page in item["pages"]
                ]
    return []
