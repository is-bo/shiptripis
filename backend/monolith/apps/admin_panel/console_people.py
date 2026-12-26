"""The Person profile: one operational page for everything about one user.

Before J6.4 a user's page was a card of four counts, and everything else about
the same person — their requests, journeys, Deals, payments, payout method,
disputes — was a different screen with a `?user_id=` filter, when it was
reachable at all. J6.4 makes this page the place an operator goes to understand
a person.

Three rules shape it.

**Bounded, not exhaustive.** A person with years of history must not make this
page expensive, and the Finance dashboard beside it already costs ninety
queries. So the page loads one tab at a time. The Overview is a fixed set of
grouped aggregates — one query per fact, whatever the history holds — and every
history tab is its own paginated list with its related rows joined or
prefetched up front. The query count of a tab does not grow with the history.

**Every section is gated on the capability that owns its data.** Reaching the
page needs any capability that already shows this person's name somewhere in
the console (`people_links.PROFILE_CAPABILITIES`), so the header adds nothing an
operator could not already see. Below it, Payments need payment capabilities,
Payouts need payout capabilities, Audit needs the audit log, and so on. A tab a
role cannot read is not rendered, not merely empty.

**Nothing sensitive by default.** No payout account value, masked or otherwise,
appears here: the payout method shows its review state and links to the review
page, where the audited reveal lives. No ID document is embedded: the Identity
tab links to the KYC review, which audits every open. No chat content: the
console has no authorized support access to conversations, so this page does
not invent one. Ratings are shown only once the product's own blind rule has
revealed them.
"""

from __future__ import annotations

from urllib.parse import urlencode

from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied
from django.core.paginator import Paginator
from django.db.models import (
    Avg,
    CharField,
    Count,
    Exists,
    OuterRef,
    Prefetch,
    Q,
    Subquery,
)
from django.db.models.fields.json import KeyTextTransform
from django.db.models.functions import Cast
from django.shortcuts import get_object_or_404
from django.urls import reverse
from django.utils import timezone

from apps.accounts.deletion import (
    DELETION_FOLLOWUP_AFTER,
    DELETION_FOLLOWUP_NOTICE,
    blockers_for,
)
from apps.accounts.models import AccountDeletionRequest
from apps.core.admin_display import format_eur, humanize_action, humanize_object
from apps.core.templatetags.console import day_label, parcel_icon, when
from apps.deals.activity import ACTIVE, ACTIVITY_STATES, CANCELLED, COMPLETED, activity_q
from apps.deals.models import Deal, DealTermsSnapshot
from apps.discovery.models import PublicProfile
from apps.disputes.models import Dispute, DisputeEvidence
from apps.finance.models import (
    DzdPayoutProfileRevision,
    FinanceHold,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
    PayoutEvidence,
    PayoutIdentityAttestation,
    PayoutIdentityReviewAssignment,
    StripePayoutAccount,
    TravelerPayoutMethod,
)
from apps.finance.operations import payment_attention_queryset
from apps.kyc.models import KycSubmission
from apps.matching.models import Offer
from apps.matching.offer_economics import OfferEconomicsReader
from apps.notifications.models import Notification
from apps.parcels import tracking
from apps.parcels.lifecycle import with_lifecycle
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.projection import parcel_title
from apps.problems.models import ShipmentProblem
from apps.ratings.models import Rating, RatingModeration
from apps.ratings.moderation import MODERATE_PERMISSION
from apps.ratings.public import countable
from apps.trips.models import Journey, JourneyLeg

from .console_account import (
    blocker_words,
    delete_action,
    header_action,
    preservation_panel,
    restore_panel,
)
from .console_notes import notes_panel
from .console_operations import with_delivery_state
from .console_photos import photo_summary
from .console_presenters import (
    build_table,
    datetime_cell,
    format_minor_amount,
    journey_route_nodes,
    lead_cell,
    money_cell,
    request_route_nodes,
    route_cell,
    state_look,
    status_cell,
    text_cell,
)
from .console_problems import STATES as PROBLEM_STATES
from .console_problems import waiting as waiting_problems
from .console_records import item
from .console_views import _render, _stage_cell, capability_required
from .finance_dashboard import default_mode
from .models import AdminAuditLog, AdminNote
from .people_links import (
    PROFILE_CAPABILITIES,
    RETURN_CONTEXTS,
    display_name,
    may_open_people,
    person_href,
    return_link,
    support_url,
)
from .permissions import ROLE_GROUP_NAMES, has_admin_permission, user_admin_roles
from .utils import bounded_query_text, parse_positive_id, positive_page

User = get_user_model()

PAGE_SIZE = 20
#: How many rows of each list a tab shows before "All ...".
PREVIEW_SIZE = 5

#: The tabs, in reading order, and the capabilities that may see each one. An
#: empty tuple means "anyone who can open the profile".
TABS: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    ("overview", "Overview", ()),
    ("identity", "Identity", ("view_users", "view_kyc", "review_payout_profiles", "attest_payout_identity")),
    ("activity", "Activity", ("view_requests", "view_journeys", "view_deals", "view_matches")),
    ("deliveries", "Deliveries", ("view_deals",)),
    ("payments", "Payments", ("view_payment_orders", "view_payment_attempts")),
    ("payouts", "Payouts", ("view_payouts", "view_finance_summary", "review_payout_profiles")),
    (
        "trust",
        "Trust and support",
        ("view_disputes", "view_ratings", MODERATE_PERMISSION, "view_support_context"),
    ),
    ("discovery", "Public profile", ("view_users",)),
    ("audit", "Audit", ("view_audit_log",)),
)

ACTIVITY_VIEWS = (
    ("requests", "Parcels sent", ("view_requests",)),
    ("journeys", "Trips", ("view_journeys",)),
    ("offers", "Requests to carry", ("view_deals", "view_matches")),
)

TRUST_VIEWS = (
    ("disputes", "Disputes", ("view_disputes",)),
    # L13A: whoever decides reported reviews also reads a person's ratings.
    ("ratings", "Ratings", ("view_ratings", MODERATE_PERMISSION)),
    ("notifications", "What the app told them", ("view_support_context",)),
)

PAYOUT_CAPS = ("view_payouts", "view_finance_summary", "review_payout_profiles")
FINANCE_ISSUE_CAPS = ("view_payment_attempts", "view_payouts")

ACTIVE_REQUEST_STATES = (
    ParcelRequest.Status.AWAITING_DEPOSIT,
    ParcelRequest.Status.PENDING_APPROVAL,
    ParcelRequest.Status.OPEN,
    ParcelRequest.Status.MATCHED,
    ParcelRequest.Status.IN_TRANSIT,
)
ACTIVE_JOURNEY_STATES = (
    Journey.Status.PENDING_VERIFICATION,
    Journey.Status.ACTIVE,
    Journey.Status.IN_PROGRESS,
)
REQUEST_STATUS_LABELS = dict(ParcelRequest.Status.choices)
ROLE_WORDS = {
    User.Role.SENDER: "Send",
    User.Role.TRAVELER: "Carry",
    User.Role.BOTH: "Send and carry",
}


class Capabilities:
    """`has_admin_permission` per code, read once per request.

    Django caches a user's permission set on first read, so this is about
    keeping the templates and builders terse rather than about queries.
    """

    def __init__(self, user):
        self.user = user
        self._seen: dict[str, bool] = {}

    def __call__(self, *codes: str) -> bool:
        return any(self._one(code) for code in codes)

    def _one(self, code: str) -> bool:
        if code not in self._seen:
            self._seen[code] = has_admin_permission(self.user, code)
        return self._seen[code]


# ---------------------------------------------------------------------------
# Small shared pieces
# ---------------------------------------------------------------------------


def _source(request) -> str:
    source = request.GET.get("from", "")
    return source if source in RETURN_CONTEXTS else ""


def directory_params(request):
    if request.GET.get("from") != "users" or not has_admin_permission(request.user, "view_users"):
        return {}
    params = {"from": "users"}
    for key, valid in (("uq", bounded_query_text), ("us", {"active", "restricted", "deletion"}),
                       ("up", positive_page)):
        value = request.GET.get(key, "")
        if (valid(value) if callable(valid) else value in valid):
            params[key] = value
    return params


def directory_url(params):
    query = {key: params[alias] for key, alias in (("q", "uq"), ("status", "us"), ("page", "up"))
             if alias in params}
    return reverse("admin_console:users") + ("?" + urlencode(query) if query else "")


def _tab_url(person, tab, *, source="", **params) -> str:
    query = [("tab", tab)]
    if source:
        query.append(("from", source))
    if source == "users":
        query.extend((key, value) for key, value in getattr(person, "_directory_params", {}).items()
                     if key != "from")
    query.extend((key, value) for key, value in params.items() if value)
    return f"{reverse('admin_console:user-detail', args=(person.pk,))}?{urlencode(query)}"


def _page(request, queryset, size=PAGE_SIZE):
    """A full list turns its pages; a preview is always the first one."""

    number = request.GET.get("page") if size == PAGE_SIZE else 1
    return Paginator(queryset, size).get_page(number)


def _list(columns, rows, *, page_obj=None, empty="", note="", labelled=False):
    """One list of the profile, drawn by `console/_table.html`."""

    table = build_table(columns, rows, labelled=labelled)
    return {
        "table": table,
        "rows": table["rows"],
        "page_obj": page_obj,
        "empty": empty,
        "note": note,
    }


def _person_cell(user, *, secondary="", self_id=None):
    if user is None:
        return text_cell("—")
    if self_id is not None and user.pk == self_id:
        return text_cell("This person", secondary)
    return text_cell(display_name(user), secondary or user.email, href=person_href(user.pk))


def _sections(request, person, tab, views, builders, caps, source):
    """A tab of several lists: the first rows of each, or one of them in full."""

    keys = [key for key, _ in views]
    current = request.GET.get("view", "")
    if current not in keys:
        current = ""
    sections = []
    for key, label in views:
        if current and key != current:
            continue
        listing = builders[key](request, person, caps, source,
                                PAGE_SIZE if current else PREVIEW_SIZE)
        count = listing["page_obj"].paginator.count
        sections.append({
            "key": key,
            "title": label,
            "count": count,
            "list": listing,
            "paged": bool(current),
            "all_url": _tab_url(person, tab, source=source, view=key)
            if not current and count > PREVIEW_SIZE else "",
        })
    body = {"sections": sections, "views": []}
    if current:
        body["list"] = sections[0]["list"]
        body["views"] = [
            {"label": "Everything", "current": False, "url": _tab_url(person, tab, source=source)},
            *({"label": label, "current": key == current,
               "url": _tab_url(person, tab, source=source, view=key)} for key, label in views),
        ]
    return body


def _kyc_summary(submissions):
    now = timezone.now()
    approved = next(
        (
            row
            for row in submissions
            if row.status == "approved" and not (row.expires_at and row.expires_at <= now)
        ),
        None,
    )
    if approved:
        return {"label": "ID approved", "tone": "ok", "state": "approved", "record": approved}
    pending = next((row for row in submissions if row.status == "pending"), None)
    if pending:
        return {"label": "ID waiting for review", "tone": "attn", "state": "pending",
                "record": pending}
    if submissions:
        latest = submissions[0]
        label = {"rejected": "ID rejected", "expired": "ID expired", "approved": "ID expired"}.get(
            latest.status, "ID not approved"
        )
        return {"label": label, "tone": "bad", "state": latest.status, "record": latest}
    return {"label": "No ID submitted", "tone": "mute", "state": "none", "record": None}


# ---------------------------------------------------------------------------
# Header
# ---------------------------------------------------------------------------


def _account_state(person, leaving: bool) -> dict:
    """The state of the account, as the tag beside the name."""

    label, tone, name = (
        ("Deleted", "", "off")
        if person.deleted_at is not None
        else ("Banned", "bad", "off")
        if person.is_banned
        else ("Sign-in disabled", "bad", "off")
        if not person.is_active
        else ("Being deleted", "on", "")
        if person.deletion_confirmed_at is not None
        else ("Asked to leave", "on", "")
        if leaving
        else ("Active", "ok", "")
    )
    return {"label": label, "tone": tone, "icon": name}


def _header(request, person, caps, *, source):
    from .console_payout_reviews import BUCKET_LABELS, BUCKET_TONES, reviewable_methods

    submissions = list(person.kyc_submissions.order_by("-created_at")[:10])
    kyc = _kyc_summary(submissions)
    record = _deletion_record(person) if caps("view_users") else None
    leaving = record is not None and record.status == AccountDeletionRequest.Status.OPEN
    staff_roles = []
    if person.is_staff:
        staff_roles = [ROLE_GROUP_NAMES[slug] for slug in user_admin_roles(person)]
        if person.is_superuser and "Super Admin" not in staff_roles:
            staff_roles.append("Super Admin")

    payout_review = None
    if caps("review_payout_profiles"):
        method = (
            reviewable_methods()
            .filter(traveler=person)
            .select_related("current_version__dzd_profile_revision")
            .first()
        )
        if method is not None:
            reference = method.current_version.dzd_profile_revision.public_reference
            payout_review = {
                "bucket": method.bucket,
                "label": BUCKET_LABELS[method.bucket],
                "tone": BUCKET_TONES[method.bucket],
                "url": reverse("admin_console:payout-review-detail", args=(reference,))
                + "?from=person",
            }

    actions = []
    if payout_review and payout_review["bucket"] == "waiting":
        actions.append({"label": "Review payout method", "url": payout_review["url"]})
    if kyc["state"] == "pending" and caps("view_kyc"):
        actions.append({
            "label": "Review ID",
            "url": reverse("admin_console:kyc-detail", args=(kyc["record"].pk,)),
        })
    access = header_action(request, person)
    for action in filter(None, (access, delete_action(request, person))):
        if getattr(person, "_directory_params", {}):
            action["url"] += "?" + urlencode(person._directory_params)
        actions.append(action)

    return {
        "name": display_name(person),
        "has_name": bool((person.full_name or "").strip()),
        "photo": photo_summary(request, person),
        "email": person.email,
        "phone": person.phone if caps("view_user_sensitive") else None,
        "id": person.pk,
        "joined": person.date_joined,
        "account": _account_state(person, leaving),
        "role": ROLE_WORDS.get(person.role, person.get_role_display()),
        "staff_roles": staff_roles,
        "kyc": kyc,
        "payout_review": payout_review,
        "deletion_record": record,
        "access": access,
        "actions": actions,
        "back": return_link(source, request.user),
    }


# ---------------------------------------------------------------------------
# Overview
# ---------------------------------------------------------------------------


def _request_counts(person):
    counts = {}
    rows = (
        with_lifecycle(DeliveryRequest.objects.filter(sender=person))
        .values("lifecycle_status")
        .annotate(total=Count("pk"))
        .order_by()
    )
    for row in rows:
        counts[row["lifecycle_status"]] = row["total"]
    return {
        "total": sum(counts.values()),
        "active": sum(counts.get(state, 0) for state in ACTIVE_REQUEST_STATES),
    }


def _journey_counts(person):
    counts = dict(
        Journey.objects.filter(traveler=person)
        .values_list("status")
        .annotate(total=Count("pk"))
        .order_by()
    )
    return {
        "total": sum(counts.values()),
        "active": sum(counts.get(state, 0) for state in ACTIVE_JOURNEY_STATES),
    }


def _deal_counts(person):
    as_sender, as_traveler = Q(sender_id=person.pk), Q(traveler_id=person.pk)
    return Deal.objects.filter(as_sender | as_traveler).aggregate(
        total=Count("pk"),
        sender=Count("pk", filter=as_sender),
        traveler=Count("pk", filter=as_traveler),
        active=Count("pk", filter=activity_q(ACTIVE)),
        completed=Count("pk", filter=activity_q(COMPLETED)),
        cancelled=Count("pk", filter=activity_q(CANCELLED)),
        no_shows=Count(
            "pk",
            filter=(as_sender & Q(no_show_party="sender"))
            | (as_traveler & Q(no_show_party="traveler")),
        ),
        cancelled_by_person=Count("pk", filter=Q(cancelled_by_id=person.pk)),
    )


def _dispute_counts(person):
    return Dispute.objects.filter(
        Q(deal__sender=person) | Q(deal__traveler=person)
    ).aggregate(
        total=Count("pk", distinct=True),
        open=Count("pk", filter=Q(status__in=Dispute.ACTIVE_STATUSES), distinct=True),
    )


def _revealed_q(now):
    return Q(review_window_ends_at__lte=now) | Q(both_sides=True)


def _ratings_base(person):
    other_side = Rating.objects.filter(deal_id=OuterRef("deal_id")).exclude(
        rater_role=OuterRef("rater_role")
    )
    return Rating.objects.filter(Q(rater=person) | Q(ratee=person)).alias(
        both_sides=Exists(other_side)
    )


def _rating_summary(person):
    """The rating every card shows (L13A `countable`), and what is left out of it."""

    now = timezone.now()
    received = countable(Rating.objects.filter(ratee=person), at=now).aggregate(
        average=Avg("score"), count=Count("pk")
    )
    removed = RatingModeration.objects.filter(
        rating__ratee=person, state=RatingModeration.State.REMOVED
    ).count()
    return {
        "received_average": received["average"],
        "received": received["count"],
        "removed": removed,
    }


def _rating_detail(ratings) -> str:
    counted = ratings["received"]
    words = f"{counted} counted rating{'' if counted == 1 else 's'}"
    if ratings["removed"]:
        words += f", {ratings['removed']} removed by staff"
    return words


def _payout_readiness(person):
    """The Traveler's payout setup, as the app itself reads it.

    `payout_summary` is the H6A read model the mobile app renders, so this page
    and the Traveler's own screen cannot disagree about whether they can be paid.
    It costs a constant handful of queries for one person.
    """

    from apps.finance.payout_mobile import payout_summary

    summary = payout_summary(person)
    words = {
        "ready": ("Ready", "ok"),
        "pending_review": ("Waiting for review", "attn"),
        "pending_verification": ("Stripe verifying", "wait"),
        "needs_attention": ("Needs attention", "bad"),
        "setup_required": ("Setup not finished", "attn"),
        "not_configured": ("Not set up", "mute"),
        "inactive": ("Switched off", "mute"),
    }
    preference = {
        "both": "EUR and DZD",
        "eur_only": "EUR (Stripe or manual)",
        "dzd_only": "DZD (Algerian CCP)",
        None: "Not chosen",
    }[summary["preference"]]
    eur = words.get(summary["eur"]["state"], (summary["eur"]["state"], "mute"))
    dzd = words.get(summary["dzd"]["state"], (summary["dzd"]["state"], "mute"))
    return {
        "preference": preference,
        "eur": {"label": eur[0], "tone": eur[1], "state": summary["eur"]["state"]},
        "dzd": {"label": dzd[0], "tone": dzd[1], "state": summary["dzd"]["state"]},
        "ready": summary["eur"]["ready"] or summary["dzd"]["ready"],
        "chosen": summary["preference"] is not None,
    }


def _deletion_record(person):
    return (
        AccountDeletionRequest.objects.filter(user=person)
        .order_by("-created_at", "-pk")
        .first()
    )


#: Where staff read each blocker of an account deletion.
BLOCKER_TABS = {
    "open_deliveries": ("box", "deliveries"),
    "open_disputes": ("scales", "trust"),
    "open_problems": ("warn", "trust"),
    "pending_payouts": ("wallet", "payouts"),
    "pending_refunds": ("refund", "payments"),
    "pending_payments": ("card", "payments"),
    "open_requests": ("box", "activity"),
    "active_journeys": ("trip", "activity"),
    "preservation_order": ("lock", "overview"),
}


def _deletion_request(person, record, tab_keys, source):
    """The person's latest deletion request and what still blocks it now."""

    if record is None:
        return None
    is_open = record.status == AccountDeletionRequest.Status.OPEN
    confirmed_at = person.deletion_confirmed_at
    being_deleted = is_open and confirmed_at is not None
    codes = blockers_for(person) if is_open else ()
    rows = []
    for code in codes:
        picture, tab = BLOCKER_TABS.get(code, ("warn", "overview"))
        words = blocker_words(code)
        rows.append(item(
            picture, words[0].upper() + words[1:], "Still open",
            _tab_url(person, tab, source=source) if tab in tab_keys else "",
        ))
    overdue = is_open and (timezone.now() - record.created_at) > DELETION_FOLLOWUP_AFTER
    return {
        "reference": record.reference,
        "open": is_open,
        "being_deleted": being_deleted,
        "confirmed_at": confirmed_at,
        "overdue": overdue,
        "overdue_notice": DELETION_FOLLOWUP_NOTICE if overdue else "",
        "state": "Being deleted" if being_deleted else record.get_status_display(),
        "tone": "wait" if is_open else "mute",
        "requested_at": record.created_at,
        "completed_at": record.completed_at,
        "blockers": [code.replace("_", " ") for code in codes],
        "rows": rows,
    }


def _ban_record(person):
    """Who banned this account, when and why: the newest audit row."""

    return (
        AdminAuditLog.objects.filter(
            target_type="accounts.user", target_id=str(person.pk), action="account.banned"
        )
        .select_related("actor")
        .order_by("-created_at", "-id")
        .first()
    )


def build_overview(request, person, caps, header, source, tab_keys):
    facts, attention = [], []

    def link(tab, **params):
        return _tab_url(person, tab, source=source, **params)

    def fact(picture, label, value, unit, detail, url):
        facts.append(item(
            picture, label, detail, url, value=value, unit=unit, detail=detail,
            end=f"{value} {unit}".strip(),
        ))

    requests = None
    if caps("view_requests"):
        requests = _request_counts(person)
        fact("box", "Sending", requests["active"], "active", f"{requests['total']} in total",
             link("activity", view="requests"))
    journeys = None
    if caps("view_journeys"):
        journeys = _journey_counts(person)
        fact("trip", "Trips", journeys["active"], "active", f"{journeys['total']} in total",
             link("activity", view="journeys"))
    deals = None
    if caps("view_deals"):
        deals = _deal_counts(person)
        fact("done", "Deliveries", deals["active"], "active",
             f"{deals['completed']} completed, {deals['cancelled']} cancelled", link("deliveries"))
    if caps("view_disputes"):
        disputes = _dispute_counts(person)
        fact("scales", "Disputes", disputes["open"], "open", f"{disputes['total']} in total",
             link("trust", view="disputes"))
        if disputes["open"]:
            attention.append(item(
                "scales", f"{disputes['open']} open dispute{'s' if disputes['open'] != 1 else ''}",
                "Payout stays frozen until it is decided.", link("trust", view="disputes"),
                state="Open", tone="attn",
            ))
        problems = waiting_problems().filter(
            Q(deal__sender=person) | Q(deal__traveler=person)
        ).count()
        if problems:
            attention.append(item(
                "warn", f"{problems} problem{'s' if problems != 1 else ''} waiting for staff",
                "Reported on a delivery of this person.", link("trust"),
                state="Waiting for staff", tone="attn",
            ))
    if caps("view_ratings", MODERATE_PERMISSION):
        ratings = _rating_summary(person)
        average = ratings["received_average"]
        fact("star", "Rating received",
             f"{average:.1f}" if average is not None else "New",
             "of 5" if average is not None else "",
             _rating_detail(ratings), link("trust", view="ratings"))

    payout = None
    if caps(*PAYOUT_CAPS):
        payout = _payout_readiness(person)
    review = header["payout_review"]
    if review and review["bucket"] == "waiting":
        attention.append(item(
            "wallet", "Payout method waiting for approval", "Submitted payout details need review.",
            review["url"], state="Waiting for staff", tone="attn",
        ))
    if header["kyc"]["state"] == "pending" and caps("view_kyc"):
        attention.append(item(
            "id", "ID waiting for review", "They cannot publish trips until it is decided.",
            reverse("admin_console:kyc-detail", args=(header["kyc"]["record"].pk,)),
            state="Waiting for staff", tone="attn",
        ))

    issues = None
    if caps(*FINANCE_ISSUE_CAPS):
        issues = {"payments": 0, "payouts": 0}
        if caps("view_payment_attempts"):
            issues["payments"] = payment_attention_queryset(
                PaymentAttempt.objects.filter(order__owner=person, provider_mode=default_mode())
            ).count()
            if issues["payments"]:
                attention.append(item(
                    "card",
                    f"{issues['payments']} payment{'s' if issues['payments'] != 1 else ''}"
                    " needing Finance review",
                    "An unapplied capture or amount anomaly needs a decision.", link("payments"),
                    state="Needs attention", tone="bad",
                ))
        if caps("view_payouts"):
            issues["payouts"] = Payout.objects.filter(
                traveler=person, provider_mode=default_mode(),
                status__in=(Payout.Status.FAILED, Payout.Status.BLOCKED)
            ).count()
            if issues["payouts"]:
                attention.append(item(
                    "wallet",
                    f"{issues['payouts']} payout{'s' if issues['payouts'] != 1 else ''}"
                    " failed or blocked",
                    "Open the payout to see what it is waiting for.", link("payouts"),
                    state="Needs attention", tone="bad",
                ))
        issues["total"] = issues["payments"] + issues["payouts"]

    uses = []
    if (requests and requests["total"]) or (deals and deals["sender"]):
        uses.append("Sender")
    if (journeys and journeys["total"]) or (deals and deals["traveler"]):
        uses.append("Traveler")

    ban = None
    if person.is_banned and caps("view_audit_log"):
        record = _ban_record(person)
        ban = {
            "by": display_name(record.actor) if record else "",
            "at": record.created_at if record else None,
            "reason": record.reason if record else "",
        }

    return {
        "facts": facts,
        "attention": attention,
        "payout": payout,
        "issues": issues,
        "deals": deals,
        "uses": uses,
        "ban": ban,
        "deletion": _deletion_request(person, header["deletion_record"], tab_keys, source),
    }


# ---------------------------------------------------------------------------
# Identity
# ---------------------------------------------------------------------------


def build_identity(request, person, caps, header, source, tab_keys):
    kyc_list = None
    if caps("view_users", "view_kyc"):
        page = _page(request, person.kyc_submissions.order_by("-created_at"))
        rows = []
        for row in page.object_list:
            href = reverse("admin_console:kyc-detail", args=(row.pk,)) if caps("view_kyc") else ""
            rows.append({
                "cells": (
                    lead_cell(row.get_document_type_display(), f"Submission {row.pk}",
                              href=href, icon="id"),
                    status_cell(row.status, row.get_status_display()),
                    datetime_cell(row.created_at),
                    datetime_cell(row.reviewed_at),
                    text_cell(day_label(row.expires_at) if row.expires_at else "No expiry"),
                )
            })
        kyc_list = _list(
            ("Document", "State", "Sent", "Decided", "Expires"), rows, page_obj=page,
            empty="This person has never submitted an ID document.",
        )

    payout_identity = None
    if caps("review_payout_profiles", "attest_payout_identity", "view_kyc"):
        attestations = list(
            PayoutIdentityAttestation.objects.filter(traveler=person)
            .select_related("attested_by", "revocation")
            .annotate(superseded=Exists(
                PayoutIdentityAttestation.objects.filter(supersedes_id=OuterRef("pk"))
            ))
            .order_by("-attested_at", "-pk")[:10]
        )
        checks = list(
            PayoutIdentityReviewAssignment.objects.filter(traveler=person, closed_at__isnull=True)
            .select_related("reviewer")
            .order_by("-pk")[:5]
        )
        rows = [
            item(
                "person", f"Identity check with {display_name(check.reviewer)}",
                f"Asked {when(check.created_at)}",
                reverse("admin_console:identity-check-detail", args=(check.public_reference,))
                if caps("attest_payout_identity") else "",
                state="Open", tone="wait",
            )
            for check in checks
        ]
        for row in attestations:
            state, tone = (
                ("Revoked", "bad") if hasattr(row, "revocation")
                else ("Superseded", "mute") if row.superseded else ("Current", "ok")
            )
            rows.append(item(
                "check", f"Confirmed by {display_name(row.attested_by)}",
                f"{when(row.attested_at)}, against ID submission {row.kyc_submission_id}",
                state=state, tone=tone,
            ))
        payout_identity = {"rows": rows, "attested": bool(attestations)}

    sensitive = caps("view_user_sensitive")
    return {
        "kyc_list": kyc_list,
        "payout_identity": payout_identity,
        "contact": {
            "email_verified": person.is_email_verified,
            "phone_verified": person.is_phone_verified,
            "phone": person.phone if sensitive else None,
            "wilaya": person.get_wilaya_display() if sensitive and person.wilaya else None,
            "sensitive": sensitive,
            "language": person.get_preferred_language_display()
            if person.preferred_language else "Not chosen",
        },
    }


# ---------------------------------------------------------------------------
# Activity: parcels, trips, requests to carry
# ---------------------------------------------------------------------------


def _requests_list(request, person, caps, source, size):
    amounts = caps("view_finance_summary")
    latest_deal = Deal.objects.filter(delivery_request_id=OuterRef("pk")).order_by("-created_at", "-pk")
    queryset = (
        with_lifecycle(DeliveryRequest.objects.filter(sender=person))
        .select_related(
            "pickup_place__parent", "pickup_place__country",
            "delivery_place__parent", "delivery_place__country",
            "pickup_location", "delivery_location",
        )
        .annotate(
            latest_deal_id=Subquery(latest_deal.values("pk")[:1]),
            latest_deal_boost=Subquery(
                DealTermsSnapshot.objects.filter(deal__delivery_request_id=OuterRef("pk"))
                .order_by("-deal__created_at", "-deal_id")
                .values("boost_amount_minor")[:1]
            ),
        )
        .order_by("-created_at", "-pk")
    )
    page = _page(request, queryset, size)
    rows = []
    for parcel in page.object_list:
        if parcel.latest_deal_id and caps("view_deals"):
            href = reverse("admin_console:deal-detail", args=(parcel.latest_deal_id,))
        else:
            href = reverse("admin_console:request-detail", args=(parcel.pk,))
        # The request's own Boost column is the sender's *current* intent; once a
        # Deal exists the Boost that counts is the one frozen into its terms.
        boost = parcel.latest_deal_boost if parcel.latest_deal_id else parcel.boost_eur_cents
        extra = f"{format_eur(boost)} boost" if boost else "No boost" if boost == 0 else ""
        weight = parcel.actual_weight_kg
        number = tracking.for_request(parcel)
        window = " to ".join(
            day_label(value) for value in (parcel.ready_window_start, parcel.ready_window_end) if value
        )
        rows.append({
            "cells": (
                lead_cell(
                    parcel_title(parcel) or "Parcel",
                    number if weight is None else f"{number}, {weight.normalize():f} kg",
                    href=href, icon=parcel_icon(parcel),
                ),
                route_cell(request_route_nodes(parcel)),
                text_cell(window or "No ready window",
                          f"deliver by {day_label(parcel.deadline_at)}" if parcel.deadline_at else ""),
                *((money_cell(parcel.traveler_reward_eur_cents, extra)
                   if parcel.traveler_reward_eur_cents else text_cell("—", extra),)
                  if amounts else ()),
                status_cell(parcel.lifecycle_status,
                            REQUEST_STATUS_LABELS.get(parcel.lifecycle_status),
                            "Delivery agreed" if parcel.latest_deal_id else ""),
                datetime_cell(parcel.created_at),
            )
        })
    return _list(
        ("Parcel", "Route", "Ready", *(("Reward",) if amounts else ()), "State", "Posted"),
        rows, page_obj=page,
        empty="This person has not posted a parcel.",
        note="State follows the delivery. An agreed parcel opens its delivery.",
    )


def _journeys_list(request, person, caps, source, size):
    legs = JourneyLeg.objects.select_related(
        "origin_place__parent", "origin_place__country",
        "destination_place__parent", "destination_place__country",
        "origin", "destination",
    ).order_by("position")
    queryset = (
        Journey.objects.filter(traveler=person)
        .select_related(
            "start_place__parent", "start_place__country",
            "destination_place__parent", "destination_place__country",
            "start_location", "destination_location",
        )
        .prefetch_related(Prefetch("legs", queryset=legs))
        .annotate(
            deliveries=Count("deals", filter=~Q(deals__status__in=(
                Deal.Status.CANCELLED, Deal.Status.EXPIRED, Deal.Status.REFUNDED,
                Deal.Status.PARTIALLY_REFUNDED,
            )), distinct=True),
        )
        .order_by("-created_at", "-pk")
    )
    page = _page(request, queryset, size)
    rows = []
    for journey in page.object_list:
        journey_legs = list(journey.legs.all())
        modes = " and ".join(dict.fromkeys(leg.get_mode_display() for leg in journey_legs)) or "No legs"
        capacity = min((leg.capacity_kg for leg in journey_legs), default=None)
        rows.append({
            "cells": (
                lead_cell(f"Trip {journey.pk}", modes, icon="trip",
                          href=reverse("admin_console:journey-detail", args=(journey.pk,))),
                route_cell(journey_route_nodes(journey)),
                text_cell(
                    when(journey_legs[0].depart_at) if journey_legs else "—",
                    f"arrives {when(journey_legs[-1].arrive_at)}"
                    if journey_legs and journey_legs[-1].arrive_at else "",
                ),
                text_cell(f"{capacity.normalize():f} kg" if capacity is not None else "—",
                          "on the smallest leg" if capacity is not None else ""),
                text_cell(str(journey.deliveries), "matched" if journey.deliveries else ""),
                status_cell(journey.status, journey.get_status_display()),
            )
        })
    return _list(
        ("Trip", "Route", "Leaves", "Room", "Parcels", "State"), rows, page_obj=page,
        empty="This person has not published a trip.",
    )


def _offers_list(request, person, caps, source, size):
    amounts = caps("view_finance_summary")
    queryset = (
        Offer.objects.filter(Q(match__sender=person) | Q(match__traveler=person))
        .select_related(
            "match", "match__parcel__deliveryrequest", "match__journey", "proposer", "deal__terms",
        )
        .order_by("-created_at", "-pk")
    )
    page = _page(request, queryset, size)
    reader = OfferEconomicsReader()
    rows = []
    for offer in page.object_list:
        match = offer.match
        money = ()
        if amounts:
            projection = reader.project(offer, match)
            money = (
                text_cell("Legacy DZD request")
                if offer.economics_version != Offer.EconomicsVersion.V1_EUR
                else money_cell(offer.traveler_reward_minor),
                money_cell(projection["boost_amount_minor"]) if projection["boost_amount_minor"]
                else text_cell("No boost" if projection["boost_amount_minor"] == 0 else "—"),
                money_cell(projection["traveler_total_minor"])
                if projection["traveler_total_minor"] is not None else text_cell("—"),
            )
        deal_href = ""
        if offer.status == Offer.Status.ACCEPTED and caps("view_deals"):
            deal = getattr(offer, "deal", None) if _has_deal(offer) else None
            if deal is not None:
                deal_href = reverse("admin_console:deal-detail", args=(deal.pk,))
        side = "Sender" if match.sender_id == person.pk else "Traveler"
        sent_by = (
            "sent by this person" if offer.proposer_id == person.pk
            else f"sent by the {offer.get_proposed_by_display().lower()}"
        )
        journey_href = (
            reverse("admin_console:journey-detail", args=(match.journey_id,))
            if match.journey_id and caps("view_journeys") else ""
        )
        parcel = getattr(match.parcel, "deliveryrequest", None)
        rows.append({
            "cells": (
                lead_cell(
                    parcel_title(parcel) or "Parcel",
                    tracking.for_request(match.parcel), href=deal_href,
                    icon=parcel_icon(parcel),
                ),
                text_cell(f"Trip {match.journey_id}" if match.journey_id else "—",
                          f"As {side}, {sent_by}", href=journey_href),
                status_cell(offer.status, offer.get_status_display(),
                            day_label(offer.responded_at) if offer.responded_at else ""),
                *money,
                datetime_cell(offer.created_at),
            )
        })
    return _list(
        ("Parcel", "Trip and side", "State",
         *(("Base reward", "Boost", "Traveler total") if amounts else ()), "Sent"),
        rows, page_obj=page, labelled=True,
        empty="No requests to carry were sent or received by this person.",
        note=("Totals use the request's own figures: fixed at acceptance, provisional while "
              "pending, and not shown for requests that can no longer be accepted.")
        if amounts else "",
    )


def _has_deal(offer):
    try:
        offer.deal  # noqa: B018 - reverse one-to-one, joined by select_related
    except Deal.DoesNotExist:
        return False
    return True


def build_activity(request, person, caps, header, source, tab_keys):
    return _sections(
        request, person, "activity",
        [(key, label) for key, label, codes in ACTIVITY_VIEWS if caps(*codes)],
        {"requests": _requests_list, "journeys": _journeys_list, "offers": _offers_list},
        caps, source,
    )


# ---------------------------------------------------------------------------
# Deliveries
# ---------------------------------------------------------------------------


def build_deliveries(request, person, caps, header, source, tab_keys):
    as_sender, as_traveler = Q(sender=person), Q(traveler=person)
    role = request.GET.get("role", "")
    if role not in ("sending", "carrying"):
        role = "all"
    role_q = {"all": as_sender | as_traveler, "sending": as_sender, "carrying": as_traveler}[role]
    base = Deal.objects.filter(as_sender | as_traveler)
    counts = base.aggregate(
        sending=Count("pk", filter=as_sender),
        carrying=Count("pk", filter=as_traveler),
        all_=Count("pk", filter=role_q),
        active=Count("pk", filter=role_q & activity_q(ACTIVE)),
        completed=Count("pk", filter=role_q & activity_q(COMPLETED)),
        cancelled=Count("pk", filter=role_q & activity_q(CANCELLED)),
    )
    state = request.GET.get("state", "")
    if state not in ACTIVITY_STATES:
        state = "all"
    queryset = base.filter(role_q)
    if state != "all":
        queryset = queryset.filter(activity_q(state))
    finance = caps("view_payment_attempts", "view_payment_orders", "view_finance_summary")
    summary = caps("view_finance_summary")
    payout_access = caps("view_payouts")
    queryset = with_delivery_state(
        queryset.select_related(
            "sender", "traveler",
            "delivery_request__pickup_place__parent", "delivery_request__pickup_place__country",
            "delivery_request__delivery_place__parent", "delivery_request__delivery_place__country",
            "delivery_request__pickup_location", "delivery_request__delivery_location",
        )
        .order_by("-created_at", "-pk")
    )
    if summary:
        queryset = queryset.select_related("terms")
    if payout_access:
        queryset = queryset.select_related("payout")
    if finance:
        queryset = queryset.prefetch_related(Prefetch(
            "payment_orders",
            queryset=PaymentOrder.objects.filter(purpose=PaymentOrder.Purpose.DEAL_BALANCE).exclude(
                status=PaymentOrder.Status.CANCELLED
            ),
            to_attr="balance_orders",
        ))
    page = _page(request, queryset)
    rows = []
    for deal in page.object_list:
        is_sender = deal.sender_id == person.pk
        other = deal.traveler if is_sender else deal.sender
        order = deal.balance_orders[0] if finance and deal.balance_orders else None
        payout = getattr(deal, "payout", None) if payout_access and not is_sender else None
        if payout and payout.provider_mode != default_mode():
            payout = None
        payment = (
            order.get_status_display() if order
            else ("Legacy" if deal.is_legacy else "No balance order") if finance else ""
        )
        if payout:
            money = status_cell(
                payout.status,
                f"{payout.provider_mode.upper()} · {payout.get_status_display()}",
                f"Payment: {payment}" if payment else "",
            )
        elif order:
            money = status_cell(order.status, payment)
        else:
            money = text_cell(payment)
        stage = _stage_cell(deal)
        if deal.stage == "Issue" and not caps("view_disputes"):
            stage["secondary"] = "A case is open"
        terms_amount = text_cell("—")
        if summary and _has_terms(deal):
            terms_amount = money_cell(
                deal.terms.sender_total_with_boost_minor if is_sender
                else deal.terms.traveler_total_minor,
                "Sender pays" if is_sender else "For the traveler",
            )
        rows.append({
            "cells": (
                lead_cell(parcel_title(deal.delivery_request) or "Parcel", tracking.for_deal(deal),
                          href=reverse("admin_console:deal-detail", args=(deal.pk,)),
                          icon=parcel_icon(deal.delivery_request)),
                text_cell("Sender" if is_sender else "Traveler", display_name(other),
                          secondary_before="with ", secondary_href=person_href(other.pk)),
                route_cell(request_route_nodes(deal.delivery_request)),
                stage,
                # Not a second state on a phone: it stands under the stage, named.
                {**money, "css": "k"},
                terms_amount,
                datetime_cell(deal.created_at),
            )
        })

    def url(state_key, role_key):
        return _tab_url(person, "deliveries", source=source,
                        state=state_key if state_key != "all" else "",
                        role=role_key if role_key != "all" else "")

    segments = [
        {"label": label, "count": counts[count], "current": key == state, "url": url(key, role)}
        for key, label, count in (
            ("all", "All", "all_"), ("active", "Active", "active"),
            ("completed", "Completed", "completed"), ("cancelled", "Cancelled", "cancelled"),
        )
    ]
    return {
        "segments": segments,
        "roles": [
            {"label": label, "count": counts.get(key), "current": key == role,
             "url": url(state, key)}
            for key, label in (("all", "Both roles"), ("sending", "Sending"),
                               ("carrying", "Traveling"))
        ],
        "list": _list(
            ("Parcel", "Role", "Route", "Stage", "Money", "Amount", "Created"), rows,
            page_obj=page,
            empty="No deliveries in this state.",
            note=("Delivery and payout finish separately: a completed delivery can still have a "
                  "payout waiting for its 48 hours."),
        ),
    }


def _has_terms(deal):
    try:
        deal.terms  # noqa: B018
    except DealTermsSnapshot.DoesNotExist:
        return False
    return True


# ---------------------------------------------------------------------------
# Payments
# ---------------------------------------------------------------------------


def build_payments(request, person, caps, header, source, tab_keys, retained_name=None):
    queryset = (
        PaymentOrder.objects.filter(owner=person)
        .select_related("delivery_request", "deal__delivery_request")
        .prefetch_related(Prefetch(
            "attempts",
            queryset=PaymentAttempt.objects.filter(provider_mode=default_mode()).order_by("-created_at", "-pk"),
        ))
        .order_by("-created_at", "-pk")
    )
    page = _page(request, queryset)
    technical = caps("view_payment_attempts")
    rows, references = [], []
    for order in page.object_list:
        attempts = list(order.attempts.all())
        latest = attempts[0] if attempts else None
        subject = order.tracking_number
        provider = f"{default_mode().upper()} · No attempt yet"
        provider_detail = ""
        if latest is not None:
            provider = f"{latest.provider_mode.upper()} · {latest.get_provider_display()}"
            provider_detail = (
                f"{latest.get_status_display()} · "
                f"{format_minor_amount(latest.provider_amount_minor, latest.provider_amount_exponent, latest.payment_currency)}"
            )
        href = (
            reverse("admin_console:payment-detail", args=(latest.pk,))
            if latest is not None and technical else ""
        )
        purpose = (
            "Delivery payment" if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE
            else order.get_purpose_display()
        )
        rows.append({
            "cells": (
                lead_cell(purpose, subject, href=href, icon="card"),
                money_cell(order.amount_eur_cents),
                text_cell(f"Paid {format_eur(order.paid_eur_cents)}",
                          f"Refunded {format_eur(order.refunded_eur_cents)}" if order.refunded_eur_cents else
                          (f"Credited {format_eur(order.credited_eur_cents)}" if order.credited_eur_cents else "")),
                text_cell(provider, provider_detail),
                status_cell(order.status, order.get_status_display()),
                datetime_cell(order.created_at),
            ),
        })
        if technical:
            # Provider references only, and only behind a fold. No checkout
            # URL, idempotency key or provider secret is ever read here.
            name = f"{purpose}, {subject}"
            references.append((f"{name}: order reference", str(order.public_reference)))
            references.extend(
                (
                    f"{name}: attempt {attempt.pk}, {attempt.get_provider_display()}, {attempt.provider_mode}",
                    attempt.provider_payment_id or attempt.provider_session_id or "No provider reference yet",
                )
                for attempt in attempts[:5]
            )
    accounting_name = None
    if (
        caps("view_payout_sensitive")
        and person.deleted_at is not None
        and AccountDeletionRequest.objects.filter(
            user=person, status=AccountDeletionRequest.Status.COMPLETED
        )
        .exclude(retained_name_sealed="")
        .exists()
    ):
        accounting_name = {
            "reveal_url": reverse("admin_console:user-retained-name", args=(person.pk,)),
            "hide_url": _tab_url(person, "payments", source=source),
            "revealed": retained_name,
        }
    return {
        "retained_name": accounting_name,
        "references": references,
        "list": _list(
            ("Payment", "Amount", "What came in", "How", "State", "Created"), rows, page_obj=page,
            empty="This person owes no payments.",
            note=("What they owe, in euros. The How column shows the current environment and the "
                  "amount charged. What they earn is under Payouts."),
        ),
    }


# ---------------------------------------------------------------------------
# Payouts
# ---------------------------------------------------------------------------


def build_payouts(request, person, caps, header, source, tab_keys):
    from .console_payout_reviews import DECISIONS

    readiness = _payout_readiness(person)
    dzd = None
    method = (
        TravelerPayoutMethod.objects.filter(traveler=person, currency="DZD")
        .select_related("current_version__dzd_profile_revision")
        .first()
    )
    profile = method.current_version.dzd_profile_revision if method and method.current_version_id else None
    if profile is not None:
        latest = profile.reviews.select_related("reviewer").order_by("-pk").first()
        dzd = {
            "revision": profile.sequence,
            "submitted_at": profile.submitted_at,
            "revisions": method.dzd_revisions.count(),
            "latest": (
                {"label": DECISIONS[latest.status][1], "tone": DECISIONS[latest.status][2],
                 "by": display_name(latest.reviewer), "at": latest.created_at}
                if latest else None
            ),
            "review": header["payout_review"],
            "may_review": caps("review_payout_profiles"),
        }
    stripe = None
    if caps("view_finance_summary", "view_payouts"):
        account = (
            StripePayoutAccount.objects.filter(traveler=person, active=True, provider_mode=default_mode())
            .order_by("-created_at").first()
        )
        if account is not None:
            from .console_manual_presenter import HOLD_REASONS, _humanize, hold_amount_text

            account_holds = list(
                FinanceHold.objects.filter(account=account, cleared_at__isnull=True)
                .order_by("pk")
            )
            stripe = {
                "status": account.status.replace("_", " ").capitalize(),
                "payouts_enabled": account.payouts_enabled,
                "bank": account.eur_bank_present,
                "checked_at": account.readiness_checked_at,
                "country": account.verified_country or account.declared_country,
                "mode": account.provider_mode,
                "holds": [
                    {
                        "reason": HOLD_REASONS.get(
                            hold.reason_code, _humanize(hold.reason_code)
                        ),
                        "amount": hold_amount_text(hold),
                        "opened_at": hold.opened_at,
                    }
                    for hold in account_holds
                ],
                "retire_url": reverse("admin_console:payout-account-retire", args=(account.pk,))
                if caps("retry_payouts") else None,
            }

    history = None
    if caps("view_payouts"):
        queryset = (
            Payout.objects.filter(traveler=person, provider_mode=default_mode())
            .select_related("deal__delivery_request")
            .annotate(
                receipts=Count("attempts__manual_receipts", distinct=True),
                confirmed_receipts=Count(
                    "attempts__manual_receipts",
                    filter=Q(attempts__manual_receipts__completed_attested=True),
                    distinct=True,
                ),
            )
            .order_by("-created_at", "-pk")
        )
        page = _page(request, queryset)
        rows = []
        for payout in page.object_list:
            manual = payout.method == Payout.Method.MANUAL and payout.payout_currency in ("DZD", "EUR")
            rail = f"Manual {payout.payout_currency} transfer" if manual else payout.get_method_display()
            settlement = (
                format_minor_amount(payout.payout_amount_minor, payout.payout_amount_exponent or 0, payout.payout_currency)
                if payout.payout_currency and payout.payout_currency != "EUR" else ""
            )
            how = payout.provider_mode.upper()
            if manual:
                how += ", " + (
                    "transfer confirmed" if payout.confirmed_receipts
                    else "receipt attached" if payout.receipts else "no receipt yet"
                )
            parcel = payout.deal.delivery_request
            rows.append({
                "cells": (
                    lead_cell(
                        parcel_title(parcel) or "Parcel",
                        f"{str(payout.public_reference)[:8]}, {tracking.for_deal(payout.deal)}",
                        href=reverse("admin_console:payout-detail", args=(payout.pk,)),
                        icon=parcel_icon(parcel),
                    ),
                    money_cell(payout.amount_eur_cents, settlement),
                    text_cell(rail, how),
                    status_cell(payout.status, payout.get_status_display()),
                    text_cell(when(payout.paid_at) if payout.paid_at else "Not paid",
                              f"due since {day_label(payout.eligible_at)}" if payout.eligible_at else ""),
                    datetime_cell(payout.created_at),
                )
            })
        history = _list(
            ("Payout", "Amount", "How", "State", "Paid", "Created"), rows, page_obj=page,
            empty="No payouts have been created for this person.",
        )
    return {"readiness": readiness, "dzd": dzd, "stripe": stripe, "history": history}


# ---------------------------------------------------------------------------
# Trust and support
# ---------------------------------------------------------------------------


def _own_disputes(person):
    return (
        Dispute.objects.filter(Q(deal__sender=person) | Q(deal__traveler=person))
        .select_related("deal__delivery_request", "opened_by")
        .order_by("-opened_at", "-pk")
    )


def _disputes_list(request, person, caps, source, size):
    page = _page(request, _own_disputes(person), size)
    rows = []
    for dispute in page.object_list:
        deal_href = reverse("admin_console:deal-detail", args=(dispute.deal_id,)) if caps("view_deals") else ""
        rows.append({
            "cells": (
                lead_cell(dispute.get_category_display(), str(dispute.public_reference)[:8],
                          href=reverse("admin_console:dispute-detail", args=(dispute.pk,)),
                          icon="scales"),
                text_cell(tracking.for_deal(dispute.deal), href=deal_href),
                _person_cell(dispute.opened_by, secondary=dispute.get_opened_by_role_display(),
                             self_id=person.pk),
                status_cell(dispute.status, dispute.get_status_display()),
                datetime_cell(dispute.opened_at),
                text_cell(dispute.get_resolution_display() if dispute.resolution else "—",
                          day_label(dispute.resolved_at) if dispute.resolved_at else ""),
            )
        })
    return _list(
        ("Dispute", "Delivery", "Opened by", "State", "Opened", "Resolution"), rows, page_obj=page,
        empty="This person has not been part of a dispute.",
    )


def _case_rows(person) -> tuple[list[dict], bool]:
    """The newest disputes and problems of one person, as rows; and whether there are more problems."""

    rows = [
        item(
            "scales", f"Dispute: {row.get_category_display().lower()}",
            f"{parcel_title(row.deal.delivery_request)}. Opened {when(row.opened_at)}",
            reverse("admin_console:dispute-detail", args=(row.pk,)),
            state=row.get_status_display(), **state_look(row.status),
        )
        for row in _own_disputes(person)[:PREVIEW_SIZE]
    ]
    problems = list(
        ShipmentProblem.objects.filter(Q(deal__sender=person) | Q(deal__traveler=person))
        .select_related("deal__delivery_request")
        .order_by("-created_at", "-pk")[:PREVIEW_SIZE * 2 + 1]
    )
    for row in problems[:PREVIEW_SIZE * 2]:
        words, tone, name = PROBLEM_STATES[row.status]
        rows.append(item(
            "warn", f"Problem: {row.get_kind_display().lower()}",
            f"{parcel_title(row.deal.delivery_request)}. Reported {when(row.created_at)}",
            reverse("admin_console:problem-detail", args=(row.pk,)),
            state=words, tone=tone, icon=name,
        ))
    return rows, len(problems) > PREVIEW_SIZE * 2


#: How a staff decision reads under a score in the person's ratings list.
_MODERATION_NOTES = {
    RatingModeration.State.COMMENT_HIDDEN: "Comment hidden by staff",
    RatingModeration.State.REMOVED: "Removed by staff, not counted",
}


def _moderation_state(rating) -> str | None:
    try:
        return rating.moderation.state
    except RatingModeration.DoesNotExist:
        return None


def _ratings_list(request, person, caps, source, size):
    now = timezone.now()
    base = _ratings_base(person)
    queryset = (
        base.filter(_revealed_q(now))
        .select_related("rater", "ratee", "deal__delivery_request", "moderation")
        .order_by("-created_at", "-pk")
    )
    may_moderate = caps(MODERATE_PERMISSION)
    page = _page(request, queryset, size)
    hidden = base.exclude(_revealed_q(now)).count()
    rows = []
    for rating in page.object_list:
        received = rating.ratee_id == person.pk
        other = rating.rater if received else rating.ratee
        rows.append({
            "cells": (
                lead_cell(display_name(other), "Received" if received else "Given",
                          href=person_href(other.pk), person=other),
                text_cell(
                    f"{rating.score} of 5", _MODERATION_NOTES.get(_moderation_state(rating), ""),
                    href=reverse("admin_console:review-detail", args=(rating.pk,))
                    if may_moderate else "",
                ),
                text_cell(tracking.for_deal(rating.deal),
                          href=reverse("admin_console:deal-detail", args=(rating.deal_id,))
                          if caps("view_deals") else ""),
                datetime_cell(rating.created_at),
            )
        })
    note = ""
    if hidden:
        note = (f"{hidden} rating{'s are' if hidden != 1 else ' is'} still inside the blind review "
                "window and not shown, exactly as the app keeps it from the other party.")
    return _list(
        ("Person", "Score", "Delivery", "When"), rows, page_obj=page,
        empty="No revealed ratings yet.", note=note,
    )


def _notifications_list(request, person, caps, source, size):
    queryset = (
        Notification.objects.filter(recipient=person)
        .annotate(deal_ref=KeyTextTransform("deal_id", "payload"))
        .only("pk", "channel", "created_at", "read_at")
        .order_by("-created_at", "-pk")
    )
    page = _page(request, queryset, size)
    deal_ids = {
        deal_id
        for row in page.object_list
        if (deal_id := parse_positive_id(str(row.deal_ref or ""))) is not None
    }
    # One query for the page: the parcel each notification is about.
    numbers = {
        deal.pk: tracking.for_deal(deal)
        for deal in Deal.objects.filter(pk__in=deal_ids).select_related("delivery_request")
    } if deal_ids else {}
    rows = []
    for row in page.object_list:
        deal_id = parse_positive_id(str(row.deal_ref or ""))
        rows.append({
            "cells": (
                text_cell(humanize_action(row.channel), kind="strong"),
                text_cell(numbers.get(deal_id, "—"),
                          href=reverse("admin_console:deal-detail", args=(deal_id,))
                          if deal_id in numbers and caps("view_deals") else ""),
                datetime_cell(row.created_at),
                {**text_cell("Read" if row.read_at else "Not read yet"), "kind": "status",
                 "tone": "mute" if row.read_at else "info", "css": "s"},
            )
        })
    return _list(
        ("Notification", "About", "Sent", "State"), rows, page_obj=page,
        empty="No in-app notifications have been sent to this person.",
        note=("What was sent and whether it was read. Message contents are not shown, and chats "
              "between members are private."),
    )


def build_trust(request, person, caps, header, source, tab_keys):
    views = [(key, label) for key, label, codes in TRUST_VIEWS if caps(*codes)]
    body = _sections(
        request, person, "trust", views,
        {"disputes": _disputes_list, "ratings": _ratings_list, "notifications": _notifications_list},
        caps, source,
    )
    if "list" not in body and caps("view_disputes"):
        # The first screen reads the cases as one short list; "All disputes" is the table.
        section = body["sections"][0]
        section["rows"], section["more_problems"] = _case_rows(person)
        section["title"] = "Disputes and problems"
    body["summary"] = {
        "deals": _deal_counts(person) if caps("view_deals") else None,
        "disputes": _dispute_counts(person) if caps("view_disputes") else None,
        "rating": None,
    }
    if caps("view_ratings", MODERATE_PERMISSION):
        ratings = _rating_summary(person)
        average = ratings["received_average"]
        body["summary"]["rating"] = {
            "value": f"{average:.1f} of 5" if average is not None else "New",
            "detail": _rating_detail(ratings),
        }
    return body


# ---------------------------------------------------------------------------
# Audit
# ---------------------------------------------------------------------------


def _ids(queryset):
    return queryset.annotate(_audit_id=Cast("pk", CharField())).values("_audit_id")


def audit_about_q(person) -> Q:
    """Audit rows whose target is this person or a record that belongs to them.

    One indexed `(target_type, target_id)` predicate per record type, OR'd into
    one query. Record types are listed explicitly rather than discovered, so a
    new audited model is a deliberate addition here, not a silent leak.
    """

    parties = Q(sender=person) | Q(traveler=person)
    targets = {
        "accounts.user": None,
        "kyc.kycsubmission": KycSubmission.objects.filter(user=person),
        "finance.travelerpayoutmethod": TravelerPayoutMethod.objects.filter(traveler=person),
        "finance.dzdpayoutprofilerevision": DzdPayoutProfileRevision.objects.filter(method__traveler=person),
        "finance.payoutidentityattestation": PayoutIdentityAttestation.objects.filter(traveler=person),
        "finance.payoutidentityreviewassignment": PayoutIdentityReviewAssignment.objects.filter(traveler=person),
        "finance.payoutevidence": PayoutEvidence.objects.filter(owner=person),
        "finance.stripepayoutaccount": StripePayoutAccount.objects.filter(traveler=person),
        "finance.payout": Payout.objects.filter(traveler=person),
        "finance.financehold": FinanceHold.objects.filter(
            Q(payout__traveler=person) | Q(deal__sender=person) | Q(deal__traveler=person)
        ),
        "finance.paymentattempt": PaymentAttempt.objects.filter(order__owner=person),
        "finance.paymentrefund": PaymentRefund.objects.filter(order__owner=person),
        "deals.deal": Deal.objects.filter(parties),
        "disputes.dispute": Dispute.objects.filter(Q(deal__sender=person) | Q(deal__traveler=person)),
        "disputes.disputeevidence": DisputeEvidence.objects.filter(
            Q(dispute__deal__sender=person) | Q(dispute__deal__traveler=person)
        ),
        "discovery.publicprofile": PublicProfile.objects.filter(user=person),
    }
    condition = Q(target_type="accounts.user", target_id=str(person.pk))
    for target_type, queryset in targets.items():
        if queryset is not None:
            condition |= Q(target_type=target_type, target_id__in=_ids(queryset))
    return condition


#: Record types as an operator names them. Anything unlisted falls back to the
#: console's generic wording.
AUDIT_RECORDS = {
    "accounts.user": "Account",
    "kyc.kycsubmission": "ID submission",
    "finance.travelerpayoutmethod": "Payout method",
    "finance.dzdpayoutprofilerevision": "Manual payout details",
    "finance.payoutidentityattestation": "Identity confirmation",
    "finance.payoutidentityreviewassignment": "Identity check",
    "finance.payoutevidence": "Payout document",
    "finance.stripepayoutaccount": "Stripe payout account",
    "finance.payout": "Payout",
    "finance.financehold": "Finance hold",
    "finance.paymentattempt": "Payment",
    "finance.paymentrefund": "Refund",
    "deals.deal": "Delivery",
    "disputes.dispute": "Dispute",
    "disputes.disputeevidence": "Dispute evidence",
    "discovery.publicprofile": "Public profile",
}

#: Recorded automatically every time a review page computes the name check, so
#: a single look at a payout method writes several. They remain in the full
#: audit log; on a person's page they would bury the decisions.
AUDIT_AUTOMATIC = ("payout_identity.compared",)


def build_audit(request, person, caps, header, source, tab_keys):
    views = [("about", "About this person")]
    if person.is_staff:
        views.append(("by", "Actions by this person"))
    current = request.GET.get("view", "")
    if current not in dict(views):
        current = "about"
    queryset = AdminAuditLog.readable_by(request.user)
    queryset = (
        queryset.filter(actor=person)
        if current == "by"
        else queryset.filter(audit_about_q(person)).exclude(action__in=AUDIT_AUTOMATIC)
    )
    page = _page(request, queryset.order_by("-created_at", "-id"))
    rows = []
    for entry in page.object_list:
        rows.append({
            "cells": (
                text_cell(when(entry.created_at)),
                text_cell(humanize_action(entry.action), entry.reason[:120] if entry.reason else "", kind="strong"),
                (_person_cell(entry.actor, self_id=person.pk) if entry.actor_id else text_cell("System")),
                text_cell(
                    AUDIT_RECORDS.get(entry.target_type)
                    or (humanize_object(entry.target_type) if entry.target_type else "—"),
                    f"#{entry.target_id}" if entry.target_id else "",
                ),
            )
        })
    listing = _list(
        ("When", "What happened", "By", "Record"), rows, page_obj=page,
        empty="No audited staff action concerns this person.",
        note=("Account, identity, public profile, payout, payment, delivery and dispute "
              "actions. Values are never recorded, only that something happened. Automatic "
              "name checks are in the full audit log."),
    )
    listing["more"] = {"label": "Full audit log", "url": reverse("admin_console:audit")}
    return {
        "views": [
            {"label": label, "current": key == current,
             "url": _tab_url(person, "audit", source=source, view=key)}
            for key, label in views
        ] if len(views) > 1 else [],
        "list": listing,
    }


def build_discovery(request, person, caps, header, source, tab_keys, forms=None):
    from .console_discovery import build_discovery as build

    return build(request, person, caps, header, source, forms=forms or {},
                 sections=_sections, page=_page, list_=_list)


BUILDERS = {
    "overview": build_overview,
    "identity": build_identity,
    "activity": build_activity,
    "deliveries": build_deliveries,
    "payments": build_payments,
    "payouts": build_payouts,
    "trust": build_trust,
    "discovery": build_discovery,
    "audit": build_audit,
}


# ---------------------------------------------------------------------------
# The view
# ---------------------------------------------------------------------------


@capability_required(*PROFILE_CAPABILITIES)
def person_profile(request, pk: int):
    person = get_object_or_404(User, pk=pk)
    return person_page(request, person)


def person_page(request, person, *, tab="", ask=None, forms=None, retained_name=None):
    """The page of one person. ``tab``, ``ask`` and ``forms`` are for the action
    addresses (ban, photo, profile), which put their question or their errors on it."""

    # The actions have their own capability; reading the page needs this one too.
    if not may_open_people(request.user):
        raise PermissionDenied("Your staff role cannot open a person's page.")
    person._directory_params = directory_params(request)
    caps = Capabilities(request.user)
    source = _source(request)
    tabs = [(key, label) for key, label, codes in TABS if not codes or caps(*codes)]
    keys = [key for key, _ in tabs]
    if not tab:
        tab = request.GET.get("tab", "")
        if tab not in keys:
            tab = "overview"
    header = _header(request, person, caps, source=source)
    extra = (
        {"forms": forms}
        if tab == "discovery"
        else {"retained_name": retained_name}
        if tab == "payments"
        else {}
    )
    body = BUILDERS[tab](request, person, caps, header, source, keys, **extra)
    directory = directory_url(person._directory_params) if person._directory_params else ""
    return _render(
        request,
        "admin/console/person.html",
        {
            "title": header["name"],
            "preservation": preservation_panel(request.user, person=person),
            "person": person,
            "support_url": support_url(request.user, person),
            "header": header,
            "tab": tab,
            "tabs": [
                {"key": key, "label": label, "current": key == tab,
                 "url": _tab_url(person, key, source=source)}
                for key, label in tabs
            ],
            "body": body,
            # L16: staff notes on this person, on the Overview tab.
            "notes": notes_panel(request, AdminNote.TargetType.PERSON, person.pk)
            if tab == "overview"
            else None,
            # A banned account is restored from a panel on its overview, unless
            # the question is already open over the page.
            "restore": restore_panel(person, header["access"])
            if tab == "overview" and person.is_banned and ask is None else None,
            "source": source,
            "directory_url": directory,
            "back": {"url": directory, "label": "People"} if directory else header["back"],
            "caps": {
                "payouts": caps(*PAYOUT_CAPS),
                "view_payouts": caps("view_payouts"),
                "review_payout_profiles": caps("review_payout_profiles"),
            },
            "ask": ask,
        },
    )
