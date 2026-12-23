"""Display tags shared by the staff console and Django's own admin pages."""

from __future__ import annotations

from dataclasses import dataclass

from django import template
from django.apps import apps
from django.db.models import Q
from django.urls import NoReverseMatch, reverse
from django.utils.html import format_html, mark_safe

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
        '<a href="{}" class="t-link">{}</a>',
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
