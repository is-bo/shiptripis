"""Navigation and display tags for the operations console."""

from __future__ import annotations

from dataclasses import dataclass

from django import template
from django.apps import apps
from django.conf import settings
from django.db.models import Q
from django.urls import NoReverseMatch, reverse
from django.utils.html import format_html, mark_safe

from apps.admin_panel.permissions import has_admin_permission
from apps.core.admin_display import (
    format_eur,
    humanize_action,
    humanize_object,
    tone_for,
)

register = template.Library()

register.filter("eur", format_eur)
register.filter("status_tone", tone_for)


@register.simple_tag(takes_context=True)
def admin_querystring(context, **replacements):
    """Copy the current query and replace only explicitly supplied keys.

    ``QueryDict.urlencode`` performs the escaping; repeated filters are kept,
    while pagination callers replace only ``page``.  Passing ``None`` removes
    a key, which also gives list templates a deterministic reset primitive.
    """

    request = context.get("request")
    if request is None:
        return ""
    query = request.GET.copy()
    for key, value in replacements.items():
        if value is None or value == "":
            query.pop(key, None)
        else:
            query[key] = str(value)
    return query.urlencode()


# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

#: ``(section, ((label, route, capabilities, highlight_routes), ...))``.
#: ``highlight_routes`` lists every url name that should keep the destination
#: lit, so opening one ID submission never makes the console look like it
#: left Verification. ``__superuser__`` is the owner-only escape hatch.
NAVIGATION = (
    (
        "Overview",
        (("Overview", "admin_console:overview", ("view_dashboard",), ("overview",)),),
    ),
    (
        "Operations",
        (
            (
                "Deliveries",
                "admin_console:deals",
                ("view_deals",),
                ("deals", "deal-detail", "deal-no-show"),
            ),
            (
                "Trips",
                "admin_console:journeys",
                ("view_journeys",),
                ("journeys", "journey-detail"),
            ),
            (
                "Parcels",
                "admin_console:requests",
                ("view_requests",),
                ("requests", "request-detail", "request-visibility"),
            ),
        ),
    ),
    (
        "Support",
        (
            (
                "Disputes",
                "admin_console:disputes",
                ("view_disputes",),
                ("disputes", "dispute-detail", "dispute-evidence"),
            ),
            (
                "Problems",
                "admin_console:problems",
                ("view_disputes",),
                ("problems", "problem-detail"),
            ),
        ),
    ),
    (
        "Trust & safety",
        (
            (
                "Verification",
                "admin_console:verification",
                ("view_kyc", "view_flight_proofs"),
                (
                    "verification",
                    "kyc-queue",
                    "kyc-detail",
                    "kyc-evidence",
                    "proof-queue",
                    "proof-detail",
                    "proof-evidence",
                ),
            ),
            (
                "Payout identity checks",
                "admin_console:identity-checks",
                ("attest_payout_identity",),
                ("identity-checks", "identity-check-detail"),
            ),
            (
                "Reported reviews",
                "admin_console:reviews",
                ("moderate_ratings",),
                ("reviews", "review-detail"),
            ),
            (
                "Reported chat messages",
                "admin_console:chat-reports",
                ("moderate_chat",),
                ("chat-reports", "chat-report-detail"),
            ),
            (
                "Reported listings",
                "admin_console:listing-reports",
                ("review_safety",),
                ("listing-reports", "listing-report-detail"),
            ),
            (
                "Paid parcels awaiting approval",
                "admin_console:requests",
                ("view_requests", "manage_requests"),
                (),
            ),
        ),
    ),
    (
        "People",
        (("Users", "admin_console:users", ("view_users",), ("users", "user-detail")),),
    ),
    (
        "Finance",
        (
            (
                "Overview",
                "admin_console:finance-dashboard",
                ("view_finance_summary",),
                ("finance-dashboard",),
            ),
            (
                "Payments",
                "admin_console:payments",
                ("view_payment_attempts", "view_payment_orders"),
                ("payments", "payment-detail"),
            ),
            (
                "Payouts",
                "admin_console:finance-payouts",
                ("view_finance_summary",),
                ("finance-payouts", "payouts", "payout-detail", "payout-accounts"),
            ),
            (
                "Refunds",
                "admin_console:refunds",
                ("issue_refunds", "settle_manual_refunds"),
                ("refunds", "refund-detail", "refund-new"),
            ),
            (
                "Payout methods",
                "admin_console:payout-reviews",
                ("review_payout_profiles",),
                ("payout-reviews", "payout-review-detail", "payout-review-evidence"),
            ),
            (
                "Reconciliation",
                "admin_console:finance-reconciliation",
                ("view_finance_summary",),
                ("finance-reconciliation", "finance-rows"),
            ),
            (
                "Payout accounts",
                "admin_console:payout-accounts",
                ("view_finance_summary",),
                ("payout-accounts",),
            ),
            ("Ledger", "admin_console:ledger", ("reconcile_finance",), ("ledger",)),
            (
                "Manual DZD payouts",
                "admin_console:finance-dzd",
                ("view_finance_summary",),
                ("finance-dzd",),
            ),
            (
                "Refund exceptions",
                "admin_console:finance-exceptions",
                ("view_finance_summary",),
                ("finance-exceptions",),
            ),
            (
                "Exports",
                "admin_console:finance-exports",
                ("export_finance",),
                ("finance-exports",),
            ),
        ),
    ),
    (
        "Administration",
        (
            (
                "Staff & access",
                "admin_console:staff",
                ("manage_admins",),
                (
                    "staff",
                    "staff-role",
                    "staff-access",
                    "staff-two-step-reset",
                    "staff-invitation-action",
                ),
            ),
            (
                "Business settings",
                "admin_console:settings",
                ("view_settings",),
                ("settings",),
            ),
            (
                "System",
                "admin_console:system",
                (
                    "view_provider_health",
                    "view_operational_incidents",
                    "view_scheduled_jobs",
                ),
                ("system",),
            ),
            (
                "Background jobs",
                "admin_console:jobs",
                ("view_scheduled_jobs", "view_operational_incidents"),
                ("jobs",),
            ),
            (
                "Email queue",
                "admin_console:email",
                ("view_provider_health",),
                ("email",),
            ),
            (
                "Geography catalogue",
                "admin_console:geography",
                ("view_operational_incidents", "view_journeys"),
                ("geography",),
            ),
            ("Audit log", "admin_console:audit", ("view_audit_log",), ("audit",)),
            (
                "Technical records",
                "admin_console:technical",
                ("__superuser__",),
                ("technical",),
            ),
            ("Work emails", "admin_console:overview", ("view_dashboard",), ()),
            (
                "AI helper",
                "admin_console:ai-helper",
                ("view_dashboard",),
                ("ai-helper", "ai-helper-create", "ai-helper-stop"),
            ),
        ),
    ),
)

#: Destinations that exist only while a deployment flag is on. A half-enabled
#: navigation item is worse than a missing one: it advertises a page that
#: answers 404, and an operator cannot tell that from a broken console. The
#: view's own flag check remains the authority; this only keeps the shell
#: honest about where it can actually go.
FLAG_GATED_ROUTES = {
    "admin_console:finance-dashboard": "FINANCE_DASHBOARD_ENABLED",
    "admin_console:finance-payouts": "FINANCE_DASHBOARD_ENABLED",
    "admin_console:finance-dzd": "FINANCE_DASHBOARD_ENABLED",
    "admin_console:finance-exceptions": "FINANCE_DASHBOARD_ENABLED",
    "admin_console:finance-reconciliation": "FINANCE_DASHBOARD_ENABLED",
}


SECTION_ICONS = {
    "Overview": "M3 11.5 12 4l9 7.5M5.5 10.2V19.5h13V10.2",
    "Operations": "M3.6 7.9 12 4l8.4 3.9v8.2L12 20l-8.4-3.9V7.9Zm0 0L12 11.8m0 0 8.4-3.9M12 11.8V20",
    "Support": "M4 5h16v11H9l-5 4V5Z",
    "Trust & safety": "M12 3.5 5.2 6v5.8c0 4 2.9 7.1 6.8 8.7 3.9-1.6 6.8-4.7 6.8-8.7V6L12 3.5Zm-2.6 8.4 2.1 2.1 4-4.2",
    "People": "M12 11.5a3.6 3.6 0 1 0 0-7.2 3.6 3.6 0 0 0 0 7.2ZM4.8 20a7.2 7.2 0 0 1 14.4 0",
    "Finance": "M16 7.6a5.2 5.2 0 1 0 0 8.8M5.4 10.6h7.2M5.4 13.4h7.2",
    "Administration": "M4.6 7.6h14.8M4.6 12h14.8M4.6 16.4h14.8M9 5.6v4M15.4 10v4M11.2 14.4v4",
}


def _may_reach(user, capabilities: tuple[str, ...]) -> bool:
    """UI filtering only. The view's own capability check stays authoritative."""

    if not capabilities:
        return True
    if capabilities == ("__superuser__",):
        return bool(user.is_superuser)
    return any(has_admin_permission(user, code) for code in capabilities)


def _is_enabled(route: str) -> bool:
    flag = FLAG_GATED_ROUTES.get(route)
    if flag is not None and not getattr(settings, flag, False):
        return False
    return True


def _waiting_count(request, route: str) -> int:
    """How many items wait behind a destination; 0 for one that counts nothing.

    Only the verification inbox counts, and it counts through its own module,
    so this number is the sum of the tab counters on the page it opens.
    """

    if route != "admin_console:verification":
        return 0
    from apps.admin_panel.verification_inbox import waiting_total

    return waiting_total(request) or 0


def _navigation_sections(request):
    """The destinations this staff role may reach, grouped into console sections."""
    user = request.user
    sections = []
    for label, entries in NAVIGATION:
        items = []
        for item_label, route, capabilities, routes in entries:
            # Keep the underlying queues reachable for custom roles and when
            # the Finance workspace is disabled.
            if label == "Finance":
                if item_label == "Payouts" and not (
                    _may_reach(user, capabilities) and _is_enabled(route)
                ):
                    route = "admin_console:payouts"
                    capabilities = ("view_payouts",)
                    routes = ("payouts", "payout-detail")
                elif item_label == "Refunds" and not _may_reach(user, capabilities):
                    route = "admin_console:finance-exceptions"
                    capabilities = ("view_finance_summary",)
                    routes = ("finance-exceptions",)
                elif item_label == "Payout accounts" and (
                    _may_reach(user, ("view_finance_summary",))
                    and _is_enabled("admin_console:finance-payouts")
                ):
                    continue
                elif item_label == "Refund exceptions" and not _may_reach(
                    user, ("issue_refunds", "settle_manual_refunds")
                ):
                    continue
            approval = item_label == "Paid parcels awaiting approval"
            allowed = (
                all(has_admin_permission(user, cap) for cap in capabilities)
                if approval
                else _may_reach(user, capabilities)
            )
            if not allowed or not _is_enabled(route):
                continue
            try:
                url = reverse(route)
            except NoReverseMatch:  # pragma: no cover
                continue
            if approval:
                from apps.admin_panel.worklist import queue_definition

                url = queue_definition("parcel_approvals").url
            elif item_label == "Work emails":
                url += "#st-work-emails"
            items.append(
                {
                    "label": item_label,
                    "url": url,
                    "routes": routes,
                    "approval": approval,
                    "waiting": _waiting_count(request, route),
                }
            )
        if items:
            sections.append(
                {
                    "label": label,
                    "items": tuple(items),
                    "waiting": sum(item["waiting"] for item in items),
                }
            )
    return tuple(sections)


def _waiting_badge(count: int):
    """A count of work waiting, read as "4 waiting" by a screen reader."""

    if not count:
        return ""
    return format_html(
        '<span class="st-nav-count">{}<span class="st-visually-hidden"> waiting</span></span>',
        count,
    )


def _section_icon(name: str):
    path = SECTION_ICONS.get(name)
    if not path:
        return ""
    return format_html(
        '<svg class="st-nav-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor"'
        ' stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"'
        ' aria-hidden="true" focusable="false"><path d="{}"/></svg>',
        path,
    )


@register.simple_tag(takes_context=True)
def operations_navigation(context):
    """Render accessible, expandable destinations for the current staff role."""
    request = context.get("request")
    user = getattr(request, "user", None)
    if request is None or not getattr(user, "is_authenticated", False):
        return ""
    current = getattr(getattr(request, "resolver_match", None), "url_name", "") or ""
    approval = current == "requests" and request.GET.get("status") == "pending_approval"
    groups = []
    for section in _navigation_sections(request):
        links = []
        secondary = []
        active = False
        for item in section["items"]:
            selected = current in item["routes"] and not (
                current == "requests" and approval
            )
            if item["approval"]:
                selected = approval
            active |= selected
            target = (
                secondary
                if section["label"] == "Finance"
                and item["label"]
                in (
                    "Ledger",
                    "Exports",
                    "Payout accounts",
                    "Refund exceptions",
                    "Manual DZD payouts",
                )
                else links
            )
            target.append(
                format_html(
                    '<a class="st-nav-link{}" href="{}"{}>{}<span>{}</span>{}</a>',
                    " is-current" if selected else "",
                    item["url"],
                    mark_safe(' aria-current="page"' if selected else ""),
                    _section_icon("Overview") if section["label"] == "Overview" else "",
                    item["label"],
                    _waiting_badge(item["waiting"]),
                )
            )
        if secondary:
            links.append(
                format_html(
                    '<details class="st-nav-subgroup"{}><summary>More Finance views</summary>{}</details>',
                    mark_safe(
                        " open"
                        if active
                        and any(
                            current in item["routes"]
                            for item in section["items"]
                            if item["label"]
                            in (
                                "Ledger",
                                "Exports",
                                "Payout accounts",
                                "Refund exceptions",
                                "Manual DZD payouts",
                            )
                        )
                        else ""
                    ),
                    mark_safe("".join(map(str, secondary))),
                )
            )
        if section["label"] == "Overview":
            groups.extend(links)
        else:
            groups.append(
                format_html(
                    '<details class="st-nav-group"{}><summary>{}<span>{}</span></summary>{}</details>',
                    mark_safe(" open" if active else ""),
                    _section_icon(section["label"]),
                    section["label"],
                    mark_safe("".join(map(str, links))),
                )
            )
    return format_html(
        '<nav class="st-console-nav" aria-label="Console navigation">{}</nav>',
        mark_safe("".join(map(str, groups))),
    )


@register.simple_tag(takes_context=True)
def console_header(context):
    from apps.admin_panel.finance_dashboard import default_mode
    from apps.admin_panel.permissions import ROLE_GROUP_NAMES, user_admin_roles

    request = context["request"]
    user = request.user
    search = next(
        (
            route
            for cap, route in (
                ("view_users", "users"),
                ("view_requests", "requests"),
                ("view_deals", "deals"),
                ("view_disputes", "disputes"),
                ("view_payment_attempts", "payments"),
                ("view_payment_orders", "payments"),
            )
            if has_admin_permission(user, cap)
        ),
        None,
    )
    return {
        "search_url": reverse("admin_console:" + search) if search else "",
        "search_label": {
            "users": "Search users",
            "requests": "Search parcels",
            "deals": "Search deliveries",
            "disputes": "Search disputes",
            "payments": "Search payments",
        }.get(search, ""),
        "mode": default_mode().upper(),
        "name": user.full_name or user.email,
        "roles": ", ".join(ROLE_GROUP_NAMES[role] for role in user_admin_roles(user)),
    }


# ---------------------------------------------------------------------------
# People
# ---------------------------------------------------------------------------


@register.simple_tag(takes_context=True)
def person_link(context, user, source="", label=""):
    """A person's name, linked to their profile when this operator may open it.

    J6.4 makes the Person profile the operational page for a user, so a name in
    the console should lead there. Whether it does is decided once per page by
    `may_open_people` (set by the console's `_render`); a role that cannot open
    profiles gets the same name as plain text, never a link that answers 403.
    """

    if user is None:
        return "System"
    from apps.admin_panel.people_links import display_name, person_href

    text = label or display_name(user)
    if not context.get("may_open_people"):
        return text
    return format_html(
        '<a href="{}" class="st-person-link">{}</a>',
        person_href(user.pk, source=source),
        text,
    )


# ---------------------------------------------------------------------------
# Wording
# ---------------------------------------------------------------------------

register.filter("admin_action", humanize_action)
register.filter("object_label", humanize_object)


# ---------------------------------------------------------------------------
# The queue panel on Django's own dashboard
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class Queue:
    """One thing an operator may have to do, and how many of it there are."""

    label: str
    #: What the operator should do about it, in one short line.
    hint: str
    app_label: str
    model_name: str
    #: Query string appended to the changelist so the link lands on the rows
    #: that were counted, not on the unfiltered list.
    query: str
    filters: Q
    #: `bad` outranks `attn` outranks `wait` in the panel ordering.
    tone: str = "attn"


#: Ordered by how bad it is for the row to sit unattended, not by app.
QUEUES: tuple[Queue, ...] = (
    Queue(
        label="Disputes awaiting a decision",
        hint="Payout is frozen while these are open.",
        app_label="disputes",
        model_name="dispute",
        query="status__in=open,awaiting_evidence,under_review",
        filters=Q(status__in=("open", "awaiting_evidence", "under_review")),
        tone="bad",
    ),
    Queue(
        label="Refunds needing manual action",
        hint="The provider could not settle these automatically.",
        app_label="finance",
        model_name="paymentrefund",
        query="requires_manual_action__exact=1",
        filters=Q(requires_manual_action=True),
        tone="bad",
    ),
    Queue(
        label="Payments received but unapplied",
        hint="Money arrived that no order could be credited with.",
        app_label="finance",
        model_name="paymentattempt",
        query="is_unapplied__exact=1",
        filters=Q(is_unapplied=True),
        tone="bad",
    ),
    Queue(
        label="Payouts eligible for manual settlement",
        hint="Protection has closed and no dispute is open.",
        app_label="finance",
        model_name="payout",
        query="status__exact=eligible&method__exact=manual",
        filters=Q(status="eligible", method="manual"),
    ),
    Queue(
        label="ID checks to review",
        hint="A traveler cannot be matched until this is decided.",
        app_label="kyc",
        model_name="kycsubmission",
        query="status__exact=pending",
        filters=Q(status="pending"),
    ),
    Queue(
        label="Tickets to review",
        hint="A flight or ferry leg is unmatchable until its ticket is approved.",
        app_label="trips",
        model_name="journeylegproof",
        query="status__exact=pending",
        filters=Q(status="pending"),
    ),
    Queue(
        label="Provider events not applied",
        hint="A webhook failed its signature check or its handler.",
        app_label="finance",
        model_name="paymentproviderevent",
        query="processing_result__in=retryable,failed",
        filters=Q(processing_result__in=("retryable", "failed")),
    ),
    Queue(
        label="Scheduled jobs failed",
        hint="Requeue once the cause is understood.",
        app_label="finance",
        model_name="scheduledjob",
        query="status__exact=failed",
        filters=Q(status="failed"),
    ),
    Queue(
        label="Transactional email failed",
        hint="The obligation is durable; the send is not getting through.",
        app_label="notifications",
        model_name="outboundmessage",
        query="status__exact=failed",
        filters=Q(status="failed"),
    ),
)


def _row(queue: Queue) -> dict | None:
    """Resolve one queue, or `None` if its model or admin is not available."""

    try:
        model = apps.get_model(queue.app_label, queue.model_name)
    except LookupError:
        return None
    try:
        url = reverse(f"admin:{queue.app_label}_{queue.model_name}_changelist")
    except NoReverseMatch:
        return None
    count = model._default_manager.filter(queue.filters).count()
    return {
        "label": queue.label,
        "hint": queue.hint,
        "count": count,
        "url": f"{url}?{queue.query}",
        # A queue at zero is not an alarm, whatever its configured tone is.
        "tone": queue.tone if count else "mute",
        "raised": bool(count),
    }


@register.simple_tag(takes_context=True)
def needs_attention(context):
    """Render the queue panel. Silent for a user who cannot see any of it."""

    request = context.get("request")
    if request is None or not getattr(request.user, "is_active", False):
        return ""
    if not (request.user.is_staff and request.user.is_superuser):
        # Least privilege: the panel counts rows across finance, KYC and
        # disputes at once, so it is shown only to an operator who could open
        # every one of those changelists anyway.
        return ""
    rows = [row for row in (_row(queue) for queue in QUEUES) if row is not None]
    if not rows:
        return ""
    raised = sum(1 for row in rows if row["raised"])
    summary = (
        f"{raised} queue{'s' if raised != 1 else ''} with work waiting"
        if raised
        else "Every queue is empty right now."
    )
    list_items = []
    for row in rows:
        list_items.append(
            format_html(
                '<li class="st-attention-row st-attention-{}"><a href="{}">'
                '<span class="st-attention-count">{}</span>'
                '<span class="st-attention-label">{}</span>'
                '<span class="st-attention-hint">{}</span></a></li>',
                row["tone"],
                row["url"],
                row["count"],
                row["label"],
                row["hint"],
            )
        )
    return format_html(
        '<section class="st-attention" aria-labelledby="st-attention-title">'
        '<div class="st-attention-head"><h2 id="st-attention-title">Needs attention</h2>'
        '<p class="st-attention-summary">{}</p></div>'
        '<ul class="st-attention-list">{}</ul>'
        '<p class="st-attention-foot">Each number is a count of rows in that state, '
        "linked to the changelist filtered to exactly those rows.</p></section>",
        summary,
        mark_safe("".join(str(item) for item in list_items)),
    )
