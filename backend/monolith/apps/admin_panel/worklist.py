"""The one staff work list (spec 20.5, plan L15).

Every queue an admin may have to act on is defined here, once: who sees it,
which rows it counts, since when the oldest has waited, how urgent it is and
where to open it. The console overview and the AI helper's briefing both render
`work_items(admin)`; neither builds a list of its own, so "what needs me" has
one answer whoever asks.

**Severity is a fixed rule written next to each item**, never a guess: an item
starts at its base level and, where a rule says so, becomes ``urgent`` once its
oldest row has waited longer than that rule's limit. Raised items are ordered
most urgent first, then the longest waiting first, then in the order below.
Items with nothing waiting are kept, at the end, so "nothing to do" and "not
checked" never look the same.

**The rows are the count.** An item with a queue (`queue_type`) exposes the
exact rows it counts through `rows(code, admin)`, each annotated with
``waiting_since``, so the helper's `queues/<code>` lists what the count counted.
Items about documents (ID, tickets, payout methods, payout identity), reported
chat messages (chat contents never reach the helper), the email queue (it holds
recipients' addresses) and the changes waiting for the
admin's own confirmation (L16) are a count and a link only.
"""

from __future__ import annotations

import logging
from collections.abc import Callable
from contextlib import nullcontext
from dataclasses import dataclass
from datetime import datetime, timedelta

from django.core.exceptions import EmptyResultSet
from django.db import DatabaseError, connection, transaction
from django.db.models import (
    CharField,
    Count,
    Exists,
    F,
    Min,
    OuterRef,
    Q,
    QuerySet,
    Subquery,
    TextField,
    Value,
)
from django.db.models.functions import Cast, Coalesce, Concat, Now
from django.urls import reverse
from django.utils import timezone

from apps.accounts.deletion import DELETION_FOLLOWUP_AFTER, DELETION_FOLLOWUP_NOTICE
from apps.accounts.models import AccountDeletionRequest
from apps.chat.models import ChatMessageReport
from apps.discovery.models import ListingReport
from apps.disputes.models import Dispute
from apps.finance.models import (
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
    PayoutProviderOperation,
    ScheduledJob,
)
from apps.finance.operations import payment_attention_queryset
from apps.notifications.models import OutboundMessage
from apps.parcels.models import DeliveryRequest
from apps.ratings.models import Rating, RatingReport
from apps.support.models import SupportThread

from . import verification_inbox as inbox
from .permissions import has_admin_permission

logger = logging.getLogger(__name__)

URGENT = "urgent"
TODAY = "today"
INFO = "info"
SEVERITY_RANK = {URGENT: 0, TODAY: 1, INFO: 2}


@dataclass(frozen=True, slots=True)
class Severity:
    """``base`` while the queue is fresh; ``urgent`` once its oldest row has
    waited longer than ``urgent_after`` (when set)."""

    base: str
    urgent_after: timedelta | None = None

    def level(self, count: int, oldest: datetime | None, now: datetime) -> str:
        if not count:
            return INFO
        if self.urgent_after is not None and oldest is not None and now - oldest > self.urgent_after:
            return URGENT
        return self.base


@dataclass(frozen=True, slots=True)
class WorkItem:
    code: str
    #: The capabilities of the console page the item opens: any of them shows
    #: the item, exactly as any of them opens that page.
    permission: tuple[str, ...]
    title: str
    #: The queue's short name on the console.
    label: str
    #: Why it matters, in one sentence.
    hint: str
    #: What staff do with one row, on the console's link.
    verb: str
    #: What to do, in one plain sentence (the helper's ``next_step``).
    next_step: str
    count: int
    oldest_waiting_since: datetime | None
    severity: str
    #: Its oldest row waited longer than the queue's own limit.
    late: bool
    route: str
    query: str
    #: The record type of the rows `rows()` lists, or ``None`` for a count only.
    queue_type: str | None

    @property
    def url(self) -> str:
        return _queue_url(self.route, self.query)

    @property
    def raised(self) -> bool:
        return self.count > 0


@dataclass(frozen=True, slots=True)
class _Queue:
    code: str
    #: The gate of the console page at ``route`` (its `capability_required`).
    permission: tuple[str, ...]
    title: str
    label: str
    hint: str
    verb: str
    next_step: str
    route: str
    query: str
    severity: Severity
    #: The rows the item counts, annotated with ``waiting_since``.
    rows: Callable[..., QuerySet] | None = None
    #: Overrides measuring ``rows``: ``(admin) -> (count, oldest)``.
    measure: Callable[..., tuple[int, datetime | None]] | None = None
    queue_type: str | None = None
    #: Optional replacement for ``hint`` once the oldest item passes ``urgent_after``.
    late_hint: str = ""

    @property
    def url(self) -> str:
        return _queue_url(self.route, self.query)


def _queue_url(route: str, query: str) -> str:
    url = reverse(route)
    if not query:
        return url
    return f"{url}{query}" if query.startswith("#") else f"{url}?{query}"


def _since(queryset: QuerySet, expression) -> QuerySet:
    return queryset.annotate(waiting_since=expression)


def _finance_environment(queryset):
    from .finance_dashboard import default_mode

    return queryset.filter(provider_mode=default_mode())


# --- the rows of each queue --------------------------------------------------------


def _id_checks(admin=None):
    return _since(inbox.waiting(inbox.TABS[0]), F("created_at"))


def _tickets(admin=None):
    return _since(inbox.waiting(inbox.TABS[1]), F("created_at"))


def _disputes(admin=None):
    return _since(
        Dispute.objects.filter(status__in=Dispute.ACTIVE_STATUSES), F("opened_at")
    )


def _problems(admin=None):
    from .console_problems import waiting

    return _since(waiting(), Coalesce("escalated_at", "created_at"))


def _open_reports_of(rating_ref):
    return RatingReport.objects.filter(rating_id=rating_ref, status=RatingReport.Status.OPEN)


def _reviews(admin=None):
    first_open = (
        _open_reports_of(OuterRef("pk")).order_by("created_at").values("created_at")[:1]
    )
    return _since(
        Rating.objects.filter(Exists(_open_reports_of(OuterRef("pk")))),
        Subquery(first_open),
    )


def _measure_reviews(admin=None):
    # The same set as `_reviews`: one row per review with an open report, and
    # its oldest open report is the oldest of them all.
    totals = RatingReport.objects.filter(status=RatingReport.Status.OPEN).aggregate(
        count=Count("rating_id", distinct=True), oldest=Min("created_at")
    )
    return totals["count"], totals["oldest"]


def _chat_reports(admin=None):
    return ChatMessageReport.objects.filter(status=ChatMessageReport.Status.OPEN)


def _measure_chat_reports(admin=None):
    # One row per message with an open report; its oldest open report is the
    # oldest of them all.
    totals = _chat_reports().aggregate(
        count=Count("message_id", distinct=True), oldest=Min("created_at")
    )
    return totals["count"], totals["oldest"]


def _measure_listing_reports(admin=None):
    # One row per reported listing (a kind and a target id), in one query.
    totals = ListingReport.objects.filter(status=ListingReport.Status.OPEN).aggregate(
        count=Count(Concat("kind", Value(":"), Cast("target_id", CharField())), distinct=True),
        oldest=Min("created_at"),
    )
    return totals["count"], totals["oldest"]


#: What one row is, in the queues that list no rows.
_COUNTED = {
    "chat_reports": lambda: _chat_reports().values("message_id").distinct(),
    "listing_reports": lambda: ListingReport.objects.filter(status=ListingReport.Status.OPEN)
    .values("kind", "target_id")
    .distinct(),
}


def _support(admin=None):
    queryset = SupportThread.objects.filter(state=SupportThread.State.WAITING_US)
    if admin is not None:
        queryset = queryset.exclude(member=admin)
    return queryset


def _deletion_requests(admin=None):
    return _since(
        AccountDeletionRequest.objects.filter(
            status=AccountDeletionRequest.Status.OPEN
        ),
        F("created_at"),
    )


def _payout_methods(admin=None):
    from .console_payout_reviews import awaiting_review

    return _since(awaiting_review(), F("current_version__created_at"))


def _payout_identity(admin):
    from .console_identity_checks import waiting_rows

    return _since(waiting_rows(admin), F("created_at"))


def _payments(admin=None):
    return _since(
        payment_attention_queryset(_finance_environment(PaymentAttempt.objects.all())),
        F("updated_at"),
    )


def _refunds(admin=None):
    return _since(
        _finance_environment(PaymentRefund.objects.all()).filter(
            requires_manual_action=True,
            status__in=(PaymentRefund.Status.PENDING, PaymentRefund.Status.PROCESSING),
        ),
        F("created_at"),
    )


def _payouts(admin=None):
    return _since(
        _finance_environment(Payout.objects.all()).filter(
            Q(status=Payout.Status.FAILED)
            | Q(status=Payout.Status.ELIGIBLE, method=Payout.Method.MANUAL)
        ),
        Coalesce("eligible_at", "created_at"),
    )


def unresolved_payouts():
    # A `committed` operation past its lease turns `unknown` only once its payout
    # may be dispatched again, so under a hold or block it stays `committed`.
    unresolved = PayoutProviderOperation.objects.filter(
        Q(status="unknown") | Q(status="committed", retry_after__lt=Now()),
        attempt__payout=OuterRef("pk"),
    )
    return _since(
        Payout.objects.filter(Exists(unresolved)),
        Subquery(unresolved.order_by("last_request_at").values("last_request_at")[:1]),
    )


def _unresolved_payouts(admin=None):
    return _finance_environment(unresolved_payouts())


def _email(admin=None):
    return _since(
        OutboundMessage.objects.filter(status=OutboundMessage.Status.FAILED), F("updated_at")
    )


def _jobs(admin=None):
    return _since(
        ScheduledJob.objects.filter(status=ScheduledJob.Status.FAILED, resolution=""),
        Coalesce("completed_at", "updated_at"),
    )


def _helper_changes(admin):
    from apps.admin_helper.prepared import waiting_for

    return _since(waiting_for(admin), F("created_at"))


def _parcel_approvals(admin=None):
    queryset = DeliveryRequest.objects.filter(
        status=DeliveryRequest.Status.PENDING_APPROVAL,
        requires_approval=True,
        payment_orders__purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        payment_orders__status=PaymentOrder.Status.PAID,
        payment_orders__paid_at__isnull=False,
    )
    if admin is not None:
        queryset = queryset.exclude(sender=admin).exclude(target_traveler=admin)
    return _since(queryset, F("payment_orders__paid_at"))


#: The work list, in the order equal items are shown. Each severity rule is the
#: whole rule for its item.
QUEUES: tuple[_Queue, ...] = (
    _Queue(
        code="id_checks",
        permission=(inbox.TABS[0].permission,),
        title="ID checks to review",
        label="ID checks",
        hint="The traveler cannot publish a trip until you decide.",
        verb="Review",
        next_step="Open each ID check, look at the document, then approve, ask for a new upload or reject.",
        route=inbox.TABS[0].route,
        query=f"status={inbox.WAITING_STATUS}",
        # A traveler cannot publish: urgent once one waited over 24 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=24)),
        rows=_id_checks,
    ),
    _Queue(
        code="tickets",
        permission=(inbox.TABS[1].permission,),
        title="Tickets to review",
        label="Tickets",
        hint="The leg cannot be matched until its ticket is approved.",
        verb="Review",
        next_step="Open each ticket, compare it with the trip, then approve, ask for a new upload or reject.",
        route=inbox.TABS[1].route,
        query=f"status={inbox.WAITING_STATUS}",
        # Trips are mostly the same day: urgent once one waited over 2 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=2)),
        rows=_tickets,
    ),
    _Queue(
        code="disputes",
        permission=("view_disputes",),
        title="Open disputes",
        label="Disputes",
        hint="The traveler’s payout stays frozen until you decide.",
        verb="Decide",
        next_step="Open each dispute, read both sides and the evidence, then decide it.",
        route="admin_console:disputes",
        query="attention=1",
        # Money is frozen and two people are waiting: always urgent.
        severity=Severity(URGENT),
        rows=_disputes,
        queue_type="dispute",
    ),
    _Queue(
        code="problems",
        permission=("view_disputes",),
        title="Problems to look at",
        label="Problems",
        hint="A parcel may be moving right now.",
        verb="Look into it",
        next_step="Open each report and acknowledge it, or record the no-show it describes.",
        route="admin_console:problems",
        query="attention=1",
        # A parcel may be moving right now: always urgent.
        severity=Severity(URGENT),
        rows=_problems,
        queue_type="problem",
    ),
    _Queue(
        code="support",
        permission=("answer_support",),
        title="Members waiting for an answer",
        label="Messages to answer",
        hint="Members wrote to Wassla Support and are waiting for a reply.",
        verb="Answer",
        next_step="Open each conversation, read what the member wrote and answer or solve it.",
        route="admin_console:support",
        query="state=waiting_us",
        # Same-day reply promise: urgent once the oldest waited over 2 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=2)),
        rows=_support,
        # A count and a link only: chat contents never reach the AI helper.
    ),
    _Queue(
        code="reviews",
        permission=("moderate_ratings",),
        title="Reported reviews",
        label="Reported reviews",
        hint="Dismiss the report, hide the comment or remove the rating.",
        verb="Review",
        next_step="Open each reported review, read it and the reports, then dismiss, hide the comment or remove it.",
        route="admin_console:reviews",
        query="status=open",
        # Nothing is blocked while it waits: today, urgent after 72 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=72)),
        rows=_reviews,
        measure=_measure_reviews,
        queue_type="review_report",
    ),
    _Queue(
        code="chat_reports",
        permission=("moderate_chat",),
        title="Reported chat messages",
        label="Reported messages",
        hint="Dismiss the report or remove the message.",
        verb="Review",
        next_step="Open each reported message, read it in its conversation, then dismiss the reports or remove it.",
        route="admin_console:chat-reports",
        query="status=open",
        # The stores ask for objectionable content to be acted on within a day.
        severity=Severity(TODAY, urgent_after=timedelta(hours=24)),
        measure=_measure_chat_reports,
        # A count and a link only: chat contents never reach the AI helper.
    ),
    _Queue(
        code="listing_reports",
        permission=("review_safety",),
        title="Reported listings",
        label="Reported listings",
        hint="Public profiles, trips or requests that members reported.",
        verb="Review",
        next_step="Open each reported listing, read the reports, then dismiss them or mark them actioned.",
        route="admin_console:listing-reports",
        query="status=open",
        # The stores ask for objectionable content to be acted on within a day.
        severity=Severity(TODAY, urgent_after=timedelta(hours=24)),
        measure=_measure_listing_reports,
        # A count and a link only: reported people's words never reach the helper.
    ),
    _Queue(
        code="parcel_approvals",
        permission=("manage_requests",),
        title="Paid parcels awaiting approval",
        label="Paid parcels to approve",
        hint="Paid, but hidden from travelers until you approve.",
        verb="Review",
        next_step="Open each paid parcel, read its product declaration and deadline, then approve or reject with a reason.",
        route="admin_console:requests",
        query="status=pending_approval",
        # A paid parcel is waiting to be published: always urgent.
        severity=Severity(URGENT),
        rows=_parcel_approvals,
    ),
    _Queue(
        code="deletion_requests",
        permission=("view_users",),
        title="Account deletion requests",
        label="Account deletion requests",
        hint="Something open still stands in the way of their deletion.",
        verb="Open",
        next_step=(
            "Open each person, read what blocks the deletion, and see it through. "
            "An account marked Being deleted deletes itself within an hour of the last one finishing; "
            "an unconfirmed request waits for them to confirm in the app, or for a Super Admin if they asked by email."
        ),
        route="admin_console:users",
        query="status=deletion",
        # Flag requests still open after 25 days so staff write to the member.
        severity=Severity(TODAY, urgent_after=DELETION_FOLLOWUP_AFTER),
        rows=_deletion_requests,
        late_hint=DELETION_FOLLOWUP_NOTICE,
        # A count and a link only: the console person page carries the detail.
    ),
    _Queue(
        code="payout_methods",
        permission=("review_payout_profiles",),
        title="Payout methods awaiting approval",
        label="Payout methods to approve",
        hint="The traveler cannot be paid by hand until this is approved.",
        verb="Review",
        next_step="Open each payout method, check the details against the documents, then decide.",
        route="admin_console:payout-reviews",
        query="",
        # No payout can be sent there yet: urgent after 48 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=48)),
        rows=_payout_methods,
    ),
    _Queue(
        code="payout_identity",
        permission=("attest_payout_identity",),
        title="Payout identity checks assigned to you",
        label="Names to confirm for payouts",
        hint="Finance waits for you to confirm the legal name.",
        verb="Confirm",
        next_step="Open each check assigned to you and confirm the legal name on the approved ID.",
        route="admin_console:identity-checks",
        query="",
        # Finance is waiting on this person: urgent after 48 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=48)),
        rows=_payout_identity,
    ),
    _Queue(
        code="payments",
        permission=("view_payment_attempts", "view_payment_orders"),
        title="Payments needing finance review",
        label="Payments to check",
        hint="Money that does not match its order.",
        verb="Check",
        next_step="Open each payment and reconcile it or record how it was resolved.",
        route="admin_console:payments",
        query="attention=1",
        # Money was taken that no order absorbed: always urgent.
        severity=Severity(URGENT),
        rows=_payments,
        queue_type="payment",
    ),
    _Queue(
        code="refunds",
        permission=("issue_refunds", "settle_manual_refunds"),
        title="Refunds requiring operator action",
        label="Refunds needing attention",
        hint="The automatic refund has not finished yet.",
        verb="Check",
        next_step=(
            "Open each refund to check its state. Only send money when the page "
            "says it may be settled by hand."
        ),
        route="admin_console:refunds",
        query="manual=1",
        # A person is owed money the system could not return: always urgent.
        severity=Severity(URGENT),
        rows=_refunds,
        queue_type="refund",
    ),
    _Queue(
        code="payouts",
        permission=("view_payouts",),
        title="Payouts requiring action",
        label="Payouts to send",
        hint="Due by hand, or a payout that failed.",
        verb="Send",
        next_step="Open each payout and send it, or fix why it failed.",
        route="admin_console:payouts",
        query="attention=1",
        # A traveler is waiting for earned money: urgent after 24 hours.
        severity=Severity(TODAY, urgent_after=timedelta(hours=24)),
        rows=_payouts,
        queue_type="payout",
    ),
    _Queue(
        code="unresolved_payouts",
        permission=("view_payouts",),
        title="Unresolved payout operations",
        label="Stripe payouts without an answer",
        hint="Stripe may already have moved this money. Check it before anything else.",
        verb="Check",
        next_step=(
            "Open each payout and check its operations at Stripe. Fix the Stripe keys or "
            "settings that stop recovery; a payout held because Stripe's answer did not "
            "match stays held for a Finance decision. \"Hold for Finance review\" stops "
            "automatic recovery until the staff member who placed it releases it on the "
            "payout page."
        ),
        route="admin_console:payouts",
        query="unresolved=1",
        # A replay settles a lost answer within minutes, so one still open after
        # 30 minutes means recovery itself is stuck: urgent.
        severity=Severity(TODAY, urgent_after=timedelta(minutes=30)),
        rows=_unresolved_payouts,
        queue_type="payout",
    ),
    _Queue(
        code="email",
        permission=("view_provider_health",),
        title="Failed transactional email",
        label="Emails that failed",
        hint="Kept, and can be sent again once the cause is fixed.",
        verb="Open",
        next_step="Open the email queue and check why sending failed.",
        route="admin_console:email",
        query="status=failed",
        # The message is kept and can be sent again: today.
        severity=Severity(TODAY),
        rows=_email,
    ),
    _Queue(
        code="jobs",
        permission=("view_scheduled_jobs", "view_operational_incidents"),
        title="Background jobs needing attention",
        label="Background jobs that stopped",
        hint="Work that will not finish without a retry or a decision.",
        verb="Decide",
        next_step="Open each job, read its error category, then retry it or resolve it with a reason.",
        route="admin_console:jobs",
        query="status=failed",
        # A promised piece of work stopped for good: always urgent.
        severity=Severity(URGENT),
        rows=_jobs,
        queue_type="job",
    ),
    _Queue(
        code="helper_changes",
        permission=("view_dashboard",),
        title="Changes waiting for your confirmation",
        label="Changes prepared by your AI helper",
        hint="Nothing happens until you confirm.",
        verb="Read",
        next_step="Open AI helper, read each change and confirm or reject it.",
        route="admin_console:ai-helper",
        query="#st-helper-waiting",
        # The admin's own, and they expire on their own: never urgent. A
        # count and a link only, so the helper cannot list them as work.
        severity=Severity(TODAY),
        rows=_helper_changes,
    ),
    _Queue(
        code="providers",
        permission=("view_provider_health", "view_operational_incidents", "view_scheduled_jobs"),
        title="Provider configuration warnings",
        label="Payment and email providers",
        hint="A provider is switched on without all of its settings.",
        verb="Open",
        next_step="Open System health and fix the provider marked in red.",
        route="admin_console:system",
        query="#providers",
        # Payments or email may be failing for everyone: always urgent.
        severity=Severity(URGENT),
    ),
)
_BY_CODE = {queue.code: queue for queue in QUEUES}
_BY_TITLE = {queue.title: queue for queue in QUEUES}
CODES = tuple(_BY_CODE)

#: Alert emails whose failures must not loop back into another alert email.
_ALERT_MAIL_KINDS = (
    OutboundMessage.Kind.STAFF_ALERT,
    OutboundMessage.Kind.SUPPORT_WAITING,
)

#: The lookups of rows about the admin's own account (S6): alert emails never
#: ask staff to decide a case about themselves.
_OWN_CASE_LOOKUPS: dict[str, tuple[str, ...]] = {
    "id_checks": ("user",),
    "tickets": ("leg__journey__traveler",),
    "disputes": ("deal__sender", "deal__traveler"),
    "problems": ("deal__sender", "deal__traveler"),
    "support": ("member",),
    "reviews": ("rater", "ratee"),
    "chat_reports": ("message__sender",),
    "listing_reports": ("subject",),
    "parcel_approvals": ("sender",),
    "deletion_requests": ("user",),
    "payout_methods": ("traveler",),
    "payout_identity": ("traveler",),
    "payments": ("payer", "order__owner", "order__deal__traveler"),
    "refunds": ("attempt__payer", "order__owner", "order__deal__traveler"),
    "payouts": ("traveler", "deal__sender"),
    "unresolved_payouts": ("traveler", "deal__sender"),
    "email": ("recipient_user",),
}


def visible(queue: _Queue, admin) -> bool:
    """The admin may open the item's console page, so they see the item."""

    return any(has_admin_permission(admin, code) for code in queue.permission)


def _without_own_cases(queryset: QuerySet, code: str, admin) -> QuerySet:
    for lookup in _OWN_CASE_LOOKUPS.get(code, ()):
        queryset = queryset.filter(
            ~Q(**{lookup: admin}) | Q(**{f"{lookup}__isnull": True})
        )
    return queryset


def _alert_rows(
    queue: _Queue, admin, provider_rows
) -> list[tuple[str, datetime | None]]:
    """One queue's active alert cases as ``(identifier, waiting_since)``.

    One query per queue, selecting only identifiers and waiting dates. Own
    cases, the alert system's own failed staff alert mail and the outbound jobs
    that reference those messages stay out so an email never loops back into
    another email; other failed outbound jobs stay in.
    """

    if queue.code == "providers":
        return [
            (str(row["name"]), None)
            for row in provider_rows
            if row.get("tone") == "bad"
        ]
    if queue.code == "chat_reports":
        queryset = _without_own_cases(
            ChatMessageReport.objects.filter(status=ChatMessageReport.Status.OPEN),
            queue.code,
            admin,
        )
        rows = (
            queryset.order_by()
            .values("message_id")
            .annotate(waiting_since=Min("created_at"))
            .values_list("message_id", "waiting_since")
        )
        return [(str(identity), since) for identity, since in rows]
    if queue.code == "listing_reports":
        queryset = _without_own_cases(
            ListingReport.objects.filter(status=ListingReport.Status.OPEN),
            queue.code,
            admin,
        )
        rows = (
            queryset.order_by()
            .values("kind", "target_id")
            .annotate(waiting_since=Min("created_at"))
            .values_list("kind", "target_id", "waiting_since")
        )
        return [
            (f"{kind}:{target}", since) for kind, target, since in rows
        ]
    queryset = queue.rows(admin)
    if queue.code == "email":
        queryset = queryset.exclude(kind__in=_ALERT_MAIL_KINDS)
    elif queue.code == "jobs":
        staff_alert_mail = OutboundMessage.objects.annotate(
            identity_text=Cast("pk", TextField())
        ).filter(
            kind__in=_ALERT_MAIL_KINDS,
            identity_text=Cast(OuterRef("payload__message_id"), TextField()),
        )
        queryset = queryset.exclude(
            Exists(staff_alert_mail),
            kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
        )
    queryset = _without_own_cases(queryset, queue.code, admin)
    field = "current_version_id" if queue.code == "payout_methods" else "pk"
    rows = queryset.order_by().values_list(field, "waiting_since")
    return [(str(identity), since) for identity, since in rows]


def alert_cases(
    admin, *, provider_rows=None
) -> dict[str, list[tuple[str, datetime | None]]]:
    """Active alert cases per visible queue, by identifier and waiting date.

    The dashboard and helper keep using ``work_items``; staff alert emails use
    this narrower read so a pass costs one identifier-only query per visible
    queue.
    """

    cases: dict[str, list[tuple[str, datetime | None]]] = {}
    for queue in QUEUES:
        if not visible(queue, admin):
            continue
        if queue.code == "providers":
            provider_rows = _providers(queue, provider_rows)
        cases[queue.code] = _alert_rows(queue, admin, provider_rows or ())
    return cases


def _alert_measure(queue: _Queue, admin, provider_rows) -> tuple[int, datetime | None]:
    rows = _alert_rows(queue, admin, provider_rows)
    dates = [since for _identity, since in rows if since is not None]
    return len(rows), min(dates) if dates else None


def _measure(queue: _Queue, admin, provider_rows) -> tuple[int, datetime | None]:
    if queue.code == "providers":
        return sum(1 for row in provider_rows if row["tone"] == "bad"), None
    if queue.measure is not None:
        return queue.measure(admin)
    if queue.rows is None:
        raise WorkSourceUnavailable(queue.code)
    totals = queue.rows(admin).aggregate(count=Count("pk"), oldest=Min("waiting_since"))
    return totals["count"], totals["oldest"]


class WorkSourceUnavailable(LookupError):
    """A queue has no available measurement source."""


def _work_item(queue: _Queue, count: int, oldest: datetime | None, now: datetime) -> WorkItem:
    severity = queue.severity.level(count, oldest, now)
    late = severity == URGENT and queue.severity.base != URGENT
    return WorkItem(
        code=queue.code,
        permission=queue.permission,
        title=queue.title,
        label=queue.label,
        hint=queue.late_hint if late and queue.late_hint else queue.hint,
        verb=queue.verb,
        next_step=queue.next_step,
        count=count,
        oldest_waiting_since=oldest if count else None,
        severity=severity,
        late=late,
        route=queue.route,
        query=queue.query,
        queue_type=queue.queue_type,
    )


def _item(queue: _Queue, admin, provider_rows, now: datetime) -> WorkItem:
    count, oldest = _measure(queue, admin, provider_rows)
    return _work_item(queue, int(count or 0), oldest, now)


def _providers(queue: _Queue, provider_rows):
    if queue.code != "providers" or provider_rows is not None:
        return provider_rows or ()
    from .console_views import _provider_rows

    return _provider_rows()


def work_items(
    admin, *, provider_rows=None, now: datetime | None = None, for_alerts: bool = False,
    unavailable: dict[str, str] | None = None,
) -> list[WorkItem]:
    """The admin's work list: raised items in order, then the clear ones.

    ``provider_rows`` are the console's provider readiness rows; pass them when
    the caller already built them, otherwise they are built here for an admin
    who may see them. ``for_alerts`` counts only the alert cases
    (``alert_cases``) without changing the console's own list.
    """

    now = now or timezone.now()
    items: list[tuple[int, WorkItem]] = []
    for position, queue in enumerate(QUEUES):
        if not visible(queue, admin):
            continue
        if unavailable is not None and queue.code in unavailable:
            continue
        try:
            # A failed query must not poison an enclosing transaction.
            with transaction.atomic() if unavailable is not None and connection.in_atomic_block else nullcontext():
                if queue.code == "providers":
                    provider_rows = _providers(queue, provider_rows)
                if for_alerts:
                    count, oldest = _alert_measure(queue, admin, provider_rows or ())
                    item = _work_item(queue, int(count or 0), oldest, now)
                else:
                    item = _item(queue, admin, provider_rows or (), now)
        except (DatabaseError, WorkSourceUnavailable) as exc:
            if unavailable is None:
                raise
            unavailable[queue.code] = "Failed to load" if isinstance(exc, DatabaseError) else "Unavailable"
            continue
        items.append((position, item))

    def order(entry):
        position, item = entry
        if not item.raised:
            return (1, 0, 0.0, position)
        waited = item.oldest_waiting_since
        return (
            0,
            SEVERITY_RANK[item.severity],
            waited.timestamp() if waited else float("inf"),
            position,
        )

    return [item for _position, item in sorted(items, key=order)]


def work_item(code: str, admin, *, now: datetime | None = None) -> WorkItem | None:
    """One item of the admin's work list, or ``None`` when they may not see it."""

    queue = _BY_CODE.get(code)
    if queue is None or not visible(queue, admin):
        return None
    return _item(queue, admin, _providers(queue, None), now or timezone.now())


def counts(admin, codes) -> dict[str, int]:
    """How many rows wait in each of these queues the admin may see, for the menu.

    The menu is on every page, so the queues are counted in one statement. When it
    fails they are counted one by one, and a queue that cannot be read is left out:
    a page never fails over a number beside its menu.
    """

    queues = [queue for queue in map(_BY_CODE.__getitem__, codes) if visible(queue, admin)]
    try:
        return _count_together(queues, admin)
    except DatabaseError:
        logger.exception("admin_console.menu_counts_failed")
    found = {}
    for queue in queues:
        try:
            with _savepoint():
                found[queue.code] = int(_measure(queue, admin, ())[0] or 0)
        except DatabaseError:
            logger.exception("admin_console.menu_count_failed queue=%s", queue.code)
    return found


def _savepoint():
    return transaction.atomic() if connection.in_atomic_block else nullcontext()


def _count_together(queues, admin) -> dict[str, int]:
    found, selects, params = {}, [], []
    for queue in queues:
        rows = _COUNTED[queue.code]() if queue.rows is None else queue.rows(admin).values("pk")
        try:
            sql, values = rows.order_by().query.sql_with_params()
        except EmptyResultSet:
            found[queue.code] = 0
            continue
        selects.append((queue.code, f"(SELECT COUNT(*) FROM ({sql}) waiting)"))
        params.extend(values)
    if selects:
        with _savepoint(), connection.cursor() as cursor:
            cursor.execute("SELECT " + ", ".join(sql for _code, sql in selects), params)
            found.update(zip((code for code, _sql in selects), cursor.fetchone(), strict=True))
    return found


def sees_providers(admin) -> bool:
    """Whether the admin's work list holds the provider item, so whoever
    renders it should build the provider rows once and pass them in."""

    return visible(_BY_CODE["providers"], admin)


def queue_definition(code: str) -> _Queue | None:
    return _BY_CODE.get(code)


def queue_by_title(title: str) -> _Queue | None:
    return _BY_TITLE.get(title)


def rows(code: str, admin) -> QuerySet:
    """The rows one item counts, oldest first, each with ``waiting_since``."""

    queue = _BY_CODE[code]
    if queue.rows is None:
        raise LookupError(f"Work item {code!r} has no rows.")
    return queue.rows(admin).order_by("waiting_since", "pk")


def oldest_row(code: str, admin, related: tuple[str, ...]):
    """The row of one queue that has waited longest and is not the admin's own case."""

    queryset = _without_own_cases(rows(code, admin), code, admin)
    return queryset.select_related(*related).first()
