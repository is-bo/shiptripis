"""Task-focused HTML operations console built on Wassla's audited services.

The REST operations surface remains available for integrations. These views
serve the nontechnical owner/operator: queues, coherent context and explicit
actions in operator units. Every mutating route checks the same named
capability as its API counterpart and delegates to the same domain service.
"""

from __future__ import annotations

import logging
from copy import deepcopy
from contextlib import nullcontext
from datetime import timedelta
from functools import wraps
from urllib.parse import urlencode

import redis
from django.conf import settings
from django.contrib import admin, messages
from django.contrib.auth import get_user_model
from django.core.exceptions import (
    PermissionDenied,
    SuspiciousOperation,
    ValidationError,
)
from django.core.paginator import Paginator
from django.db import DatabaseError, connection, transaction
from django.db.models import (
    Case,
    Count,
    Exists,
    F,
    IntegerField,
    OuterRef,
    Prefetch,
    Q,
    Subquery,
    Value,
    When,
)
from django.db.models.functions import Coalesce
from django.http import Http404, HttpResponseRedirect
from django.shortcuts import get_object_or_404, redirect, render
from django.template.defaultfilters import filesizeformat
from django.urls import reverse
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from django.utils.html import format_html
from django.utils.text import Truncator

from apps.core.admin_display import (
    format_eur,
    humanize_action,
    humanize_object,
    tone_for,
)
from apps.core.business_settings import (
    NoActiveBusinessSettings,
    activate_business_settings,
    get_active_business_settings,
)
from apps.core.marketplace_policy import MarketplacePolicy
from apps.core.models import BusinessSettingsVersion
from apps.core.policy_display import boost_packages
from apps.core.retention_policy import (
    RETENTION_CLASSES,
    InvalidRetentionPolicy,
    parse_retention_days,
)
from apps.core.templatetags.console import day_label, parcel_icon, route, when
from apps.core.storage import readable_many, store_for_bucket, storage_for
from apps.deals.models import Deal
from apps.disputes.models import Dispute, DisputeEvidence, DisputeEvent
from apps.disputes.services import (
    DisputeError,
    evidence_download_url,
    preview_dispute_resolution,
)
from apps.finance.models import (
    HELD_PAYMENT,
    PAID_AFTER_DISPOSITION,
    FinanceHold,
    LedgerEntry,
    LedgerTransaction,
    PaymentAttempt,
    PaymentOrder,
    PaymentProvider,
    PaymentProviderEvent,
    PaymentRefund,
    Payout,
    ScheduledJob,
    StripePayoutAccount,
)
from apps.finance.payout_accounts import evaluate_readiness, mask_account
from apps.finance.operations import (
    payment_attention_queryset,
    queue_payment_reconciliation,
    resolve_failed_job,
    resolve_payment_attention,
    retry_failed_job,
)
from apps.finance.policy import (
    MAX_EUR_DZD_RATE,
    MIN_EUR_DZD_RATE,
    InvalidPaymentPolicy,
    Phase3Policy,
    phase3_policy,
)
from apps.finance.providers import (
    MODE_LIVE,
    MODE_NOT_CONFIGURED,
    MODE_TEST,
    MODE_UNKNOWN,
    available_providers,
)
from apps.finance.local_currency import format_local
from apps.finance.money import format_rate
from apps.finance.services import (
    awaiting_approval_refusal,
    deal_backing_refusal,
    manual_refund_settlement_refusal,
    refund_capacity_refusal,
    refuse_own_payment,
    settle_refund_manually,
    take_refund_by_hand,
)
from apps.finance.settlement import read_deal_money
from apps.core.financial_locks import lock_deal_aggregate
from apps.kyc.models import KycSubmission
from apps.locations.models import (
    AirportLocalityMapping,
    Country,
    GeographyCatalogueImport,
    Place,
)
from apps.notifications.backlog import resend_refusal
from apps.notifications.delivery_policy import email_transport_configured
from apps.notifications.models import OutboundMessage
from apps.parcels import tracking
from apps.parcels.projection import parcel_title
from apps.parcels.models import DeliveryRequest, ParcelCategory, ParcelRequest
from apps.routing.providers import route_provider_status
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof, JourneyLegProgress
from .finance_dashboard_labels import PURPOSES, TRANSACTION_KINDS, provider_word
from apps.trips.proofs import STATE_MISSING as PROOF_STATE_MISSING
from apps.trips.proofs import STATE_PENDING as PROOF_STATE_PENDING
from apps.trips.proofs import STATE_REJECTED as PROOF_STATE_REJECTED
from apps.trips.proofs import leg_proof_state, leg_requires_proof
from apps.trips.stops import effective_stops

from . import console_delivery
from . import console_dispute_page
from .console_account import preservation_panel
from .console_forms import (
    BoostEconomicsSettingsForm,
    DisputeResolutionForm,
    DisputeStatusForm,
    FxSettingsForm,
    InvitationActionForm,
    InvitationForm,
    JobBulkActionForm,
    JobResolutionForm,
    JobRetryForm,
    MarketplaceFeaturesForm,
    ManualRefundForm,
    PaymentAttentionResolutionForm,
    PaymentDispositionForm,
    PaymentReconcileForm,
    PayoutSettingsForm,
    PricingSettingsForm,
    ProviderSettingsForm,
    RefundRequestForm,
    RetentionSettingsForm,
    ReviewDecisionForm,
    TakeRefundByHandForm,
    TicketReviewForm,
    RoleChangeForm,
    StaffAccessForm,
    TwoStepResetForm,
)
from .console_presenters import (
    age_label,
    build_table,
    datetime_cell,
    day_in_a_sentence,
    decimal_eur,
    decimal_micros,
    format_minor_amount,
    journey_route_nodes,
    lead_cell,
    money_cell,
    percent_from_bps,
    place_label,
    place_node,
    request_route_nodes,
    route_cell,
    state_look,
    state_cell,
    status_cell,
    text_cell,
)
from . import console_menu
from . import console_settings
from . import console_staff
from .console_operations import STAGES as DELIVERY_STAGES
from .console_operations import stage_counts, with_delivery_state
from . import staff_actions
from . import tracking_search
from . import two_step
from . import worklist
from . import verification_inbox as inbox
from .console_two_step import require_fresh_two_step, take_kept_form
from apps.admin_helper.console import AdminHelperSettingsForm
from apps.admin_helper.models import AdminHelperKey
from apps.admin_helper.policy import AdminHelperPolicy, InvalidAdminHelperPolicy
from .console_journey_pause import pause_state
from .staff_actions import can_manage_job
from .console_sea import SeaCrossingForm, crossing_lines, may_manage_crossings, sea_switch_state
from .health import storage_health
from .console_notes import notes_panel
from .models import AdminAuditLog, AdminInvitation, AdminNote, StaffAlertSetting
from .ops_serializers import AdminSettingsCreateSerializer
from .people_links import display_name, may_open_people, person_href, support_links
from .console_records import (
    audit_entries,
    case_records,
    item as linked_row,
    next_step,
    person_item,
    queue_place,
    queue_sections,
    record_item,
)
from .permissions import (
    has_admin_access,
    has_admin_permission,
    staff_member_required,
)
from .services import (
    change_admin_role,
    create_admin_invitation,
    record_admin_action,
    TicketLegChanged,
    review_flight_proof,
    review_kyc_submission,
    revoke_admin_invitation,
    set_admin_access,
)
from .utils import admin_redirect, admin_url, bounded_query_text, parse_positive_id, positive_page

logger = logging.getLogger(__name__)
User = get_user_model()

KYC_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(value for value, _ in KycSubmission.Status.choices),
    "page": positive_page,
}
REQUEST_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(value for value, _ in DeliveryRequest.Status.choices),
    "stage": frozenset(
        {"unpaid", "approval", "looking", "matched", "on_the_way", "delivered", "closed"}
    ),
    "page": positive_page,
    "user_id": lambda value: parse_positive_id(value) is not None,
}
PROOF_MODES = (
    (JourneyLeg.Mode.FLIGHT.value, "Plane"),
    (JourneyLeg.Mode.SEA.value, "Boat"),
)
PROOF_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(value for value, _ in JourneyLegProof.Status.choices),
    "mode": frozenset(value for value, _ in PROOF_MODES),
    "page": positive_page,
}
DISPUTE_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(value for value, _ in Dispute.Status.choices),
    "attention": frozenset({"1", "0"}),
    "user_id": lambda value: parse_positive_id(value) is not None,
    "page": positive_page,
}


def capability_required(*codes: str):
    """Require staff authentication and at least one named admin capability."""

    def decorator(view):
        @staff_member_required
        @wraps(view)
        def wrapped(request, *args, **kwargs):
            if not any(has_admin_permission(request.user, code) for code in codes):
                raise PermissionDenied(
                    "You do not have permission to use this operations area."
                )
            return view(request, *args, **kwargs)

        return wrapped

    return decorator


def _render(request, template: str, context: dict | None = None, *, status=200):
    payload = {
        "request_id": getattr(request, "request_id", ""),
        # Every console page may print a person's name; this is what decides
        # whether that name is a link to their profile or plain text.
        "may_open_people": may_open_people(request.user),
        **(context or {}),
    }
    # Render to a concrete response so each guided console route has stable
    # HTML semantics (the technical Django admin remains lazy where it needs
    # its own changelist context). The request is passed through so admin
    # context processors and CSRF helpers behave normally.
    response = render(request, template, payload, status=status)
    response["Cache-Control"] = "private, no-store"
    return response


def permission_denied(request, exception=None):
    """Render an operator-facing 403 for Admin HTML without exposing grants."""

    if request.path.startswith("/admin/"):
        return _render(
            request,
            "admin/console/403.html"
            if has_admin_access(request.user)
            else "admin/gate/no_access.html",
            {
                "title": "Permission required",
                "permission_message": (
                    "Your staff role does not include access to this area or action."
                ),
            },
            status=403,
        )
    from django.views.defaults import permission_denied as django_permission_denied

    return django_permission_denied(request, exception)


def _operation_error(request, label: str, exc: Exception) -> None:
    code = getattr(exc, "code", "operation_failed")
    logger.exception(
        "admin_console.operation_failed action=%s code=%s request_id=%s",
        label,
        code,
        getattr(request, "request_id", ""),
    )
    reference = getattr(request, "request_id", "")
    suffix = f" Reference: {reference}." if reference else ""
    messages.error(
        request,
        f"{label} could not be completed ({code}). "
        f"Review the current record before retrying.{suffix}",
    )


def _query_without_page(request) -> str:
    query = request.GET.copy()
    query.pop("page", None)
    return query.urlencode()


def _page(request, queryset, *, page_size: int = 50):
    """One page of a list. What its rows join is read for the page's rows only."""

    page = Paginator(queryset, page_size).get_page(request.GET.get("page"))
    if queryset.query.select_related:
        ids = page.object_list.select_related(None).values_list("pk", flat=True)
        page.object_list = queryset.filter(pk__in=list(ids))
    return page


def _person_link(request, user, source: str = "") -> str:
    """A profile URL when this operator may open profiles, else nothing (J6.4)."""

    if user is None or not may_open_people(request.user):
        return ""
    return person_href(user.pk, source=source)


def _table(
    request,
    *,
    title: str,
    description: str,
    columns: tuple[str, ...],
    rows: list[dict],
    page_obj,
    empty_title: str,
    empty_text: str,
    filter_choices: tuple[tuple[str, str], ...] = (),
    search_placeholder: str = "Search",
    actions: tuple[dict, ...] = (),
    extra_filters: tuple[dict, ...] = (),
    tabs: list[dict] = (),
    kept: tuple[str, ...] = (),
    template: str = "admin/console/table.html",
    context: dict | None = None,
):
    """One list page. ``tabs`` come from `_choice_tabs`; ``kept`` names the address
    keys the search form must carry along (the tab it was opened from)."""

    filters = list(extra_filters)
    if filter_choices:
        filters.insert(0, {
            "name": "status",
            "label": "Exact state",
            "all_label": "All states",
            "choices": filter_choices,
            "current": request.GET.get("status", ""),
        })
    kept_values = [(name, request.GET[name]) for name in kept if request.GET.get(name)]
    return _render(
        request,
        template,
        {
            "title": title,
            "description": description,
            "table": build_table(columns, rows),
            "page_obj": page_obj,
            "empty_title": empty_title,
            "empty_text": empty_text,
            "extra_filters": filters,
            "has_filter": bool(
                request.GET.get("q") or any(item["current"] for item in filters)
            ),
            "kept": kept_values,
            "clear_url": f"?{urlencode(kept_values)}" if kept_values else "",
            "query": request.GET.get("q", ""),
            "search_placeholder": search_placeholder,
            "actions": actions,
            "tabs": tabs,
            **(context or {}),
        },
    )


def _choice_tabs(request, name: str, choices, *, keep: tuple[str, ...] = ("q",)) -> list[dict]:
    """Tabs that narrow one list: ``(value, label, count or None)`` for the address key
    ``name``. An empty value is the whole list. Changing tab keeps the ``keep`` keys."""

    current = request.GET.get(name, "")
    kept = [(key, request.GET.get(key, "")) for key in keep]
    return [
        {
            "label": label,
            "count": count,
            "current": value == current,
            "url": "?" + urlencode(
                {key: item for key, item in ((name, value), *kept) if item}
            ),
        }
        for value, label, count in choices
    ]


def _leg_route_nodes(leg) -> list[dict]:
    """Origin and destination of one leg, carrying the mode that joins them."""

    origin = place_node(leg.origin_place, getattr(leg.origin, "public_label", ""))
    destination = place_node(
        leg.destination_place, getattr(leg.destination, "public_label", "")
    )
    destination["mode"] = leg.mode
    destination["mode_label"] = leg.get_mode_display()
    destination["flight_number"] = leg.flight_number or ""
    return [origin, destination]


def _filter_choice(queryset, request, *, field="status"):
    value = request.GET.get(field, "").strip()
    if not value:
        return queryset
    model_field = queryset.model._meta.get_field(field)
    allowed = {key for key, _label in model_field.choices}
    if value in allowed:
        return queryset.filter(**{field: value})
    return queryset.none()


def _search(
    queryset,
    request,
    fields: tuple[str, ...],
    *,
    tracking_paths: tuple[str, ...] = (),
):
    """`q` matches any of `fields`, or exactly a tracking number (spec 16)."""

    query = request.GET.get("q", "").strip()[:200]
    if not query:
        return queryset
    condition = Q()
    for field in fields:
        condition |= Q(**{f"{field}__icontains": query})
    by_number = tracking_search.tracking_number_condition(query, tracking_paths)
    if by_number is not None:
        condition |= by_number
    elif not fields:
        return queryset.none()
    return queryset.filter(condition)


#: What each private store holds, in the operator's own words. The label is the
#: point: "kyc" is a bucket name, "Identity evidence" is what breaks when it is
#: unreachable.
_STORAGE_LABELS = {
    "parcel": ("Parcel photos and private media", "Item photos senders upload.", "photo"),
    "proof": ("Ticket proofs", "Flight and ferry tickets awaiting review.", "ticket"),
    "dispute": ("Dispute evidence", "Files parties attach to a dispute.", "scales"),
    "kyc": ("Identity evidence", "KYC documents and selfies awaiting review.", "id"),
}


def _storage_rows() -> list[dict]:
    """Per-class object storage readiness, each probed with its own credential.

    Separate rows rather than one verdict, because the failure this replaces
    was precisely a single verdict: the media bucket answered, the console said
    storage was fine, and KYC evidence had been unreadable for weeks. A bucket
    name is not access and a presigned URL is not access — only a request is.
    """

    rows: list[dict] = []
    health = storage_health()
    classes = health.get("classes", {}) if isinstance(health, dict) else {}
    for name in ("parcel", "proof", "dispute", "kyc"):
        entry = classes.get(name) or {}
        label, purpose, picture = _STORAGE_LABELS[name]
        credential = entry.get("credential", "")
        if not entry.get("bucket_configured"):
            state, tone, detail = (
                "Not configured",
                "bad",
                f"{purpose} No bucket is configured, so nothing can be stored or reviewed.",
            )
        elif entry.get("reachable"):
            state, tone, detail = (
                "Reachable",
                "ok",
                f"{purpose} Answered with the {credential} credential.",
            )
        else:
            state, tone, detail = (
                "Unreachable",
                "bad",
                f"{purpose} The {credential} credential was refused or the store "
                "did not answer; evidence will show as temporarily unavailable.",
            )
        rows.append({"name": label, "label": state, "tone": tone, "detail": detail, "icon": picture})
    return rows


def _provider_rows(settings_version=None) -> list[dict]:
    rows: list[dict] = []
    try:
        policy = (
            phase3_policy()
            if settings_version is None
            else Phase3Policy.from_settings(settings_version)
        )
        for item in available_providers(policy):
            if item.provider not in (PaymentProvider.STRIPE, PaymentProvider.CHARGILY):
                continue
            if item.available:
                label, tone, detail = "Enabled", "ok", "Ready for new checkouts."
            elif item.enabled and item.configured and not item.configuration_valid:
                # The state this phase exists to stop being invisible: the
                # operator switched the rail on, the deployment holds a key, and
                # the configuration still describes an environment nobody can
                # identify. "Enabled" would be a lie and "Disabled" would send
                # them to the wrong switch.
                label, tone, detail = (
                    "Enabled, but unavailable",
                    "bad",
                    "Enabled in business settings and refused for new checkouts: "
                    "the deployment's credentials and API environment do not "
                    "agree, so which environment this payment method would transact in "
                    "cannot be established.",
                )
            elif item.enabled and not item.configured:
                label, tone, detail = (
                    "Configuration incomplete",
                    "bad",
                    "Enabled in business settings, but deployment credentials are incomplete.",
                )
            elif item.configured and not item.enabled:
                label, tone, detail = (
                    "Configured but disabled",
                    "wait",
                    "Credentials are present; business settings do not offer this payment method.",
                )
            elif item.enabled and not item.accepts_new_checkouts:
                label, tone, detail = (
                    "New checkouts disabled",
                    "wait",
                    "Existing webhooks and reconciliation remain available.",
                )
            else:
                label, tone, detail = (
                    "Disabled",
                    "mute",
                    "This payment method is not available for new payments.",
                )
            # Which rail the credentials point at, from their documented shape
            # rather than their value. An operator on a private pre-launch
            # deployment has to be able to see that nothing is armed against
            # real money, and "read the key and check the prefix" is not an
            # acceptable way to find that out.
            mode = {
                MODE_TEST: "Test credentials.",
                MODE_LIVE: "LIVE credentials — real money.",
                MODE_UNKNOWN: "Credential environment could not be identified.",
                MODE_NOT_CONFIGURED: "",
            }.get(item.credential_mode, "")
            if mode:
                detail = f"{detail} {mode}"
                if item.credential_mode == MODE_UNKNOWN and tone == "ok":
                    tone = "wait"
            rows.append(
                {
                    "name": item.provider.title(),
                    "label": label,
                    "tone": tone,
                    "detail": detail,
                }
            )
    except (InvalidPaymentPolicy, NoActiveBusinessSettings):
        rows.extend(
            {
                "name": name,
                "label": "Configuration incomplete",
                "tone": "bad",
                "detail": "The active payment policy could not be read.",
            }
            for name in ("Stripe", "Chargily")
        )

    email_enabled = bool(getattr(settings, "TRANSACTIONAL_EMAIL_ENABLED", False))
    email_configured = bool(
        email_transport_configured()
        and getattr(settings, "DEFAULT_FROM_EMAIL", "")
        and getattr(settings, "EMAIL_SENDING_DOMAIN_VERIFIED", False)
    )
    if email_enabled and email_configured:
        label, tone, detail = "Enabled", "ok", "Transactional dispatch is enabled."
    elif email_enabled:
        label, tone, detail = (
            "Configuration incomplete",
            "bad",
            "Email is enabled but required deployment configuration is incomplete.",
        )
    elif email_configured:
        label, tone, detail = (
            "Configured but disabled",
            "wait",
            "Configuration is present; dispatch remains off.",
        )
    else:
        label, tone, detail = (
            "Disabled",
            "mute",
            "External transactional sending is inactive.",
        )
    rows.append({"name": "Email", "label": label, "tone": tone, "detail": detail})
    return rows


def overview_context(request) -> dict:
    """The overview: one read of the work list, shared with the menu beside it."""

    from django.core.cache import cache
    from apps.core.retention import MEDIA_BACKLOG_KEY

    from . import console_start

    unavailable = {}
    provider_rows = []
    if worklist.sees_providers(request.user):
        try:
            settings_version = get_active_business_settings()
        except NoActiveBusinessSettings:
            unavailable["providers"] = "Unavailable"
        else:
            try:
                with transaction.atomic() if connection.in_atomic_block else nullcontext():
                    provider_rows = _provider_rows(settings_version)
            except DatabaseError:
                unavailable["providers"] = "Failed to load"
    now = timezone.now()
    items = worklist.work_items(
        request.user, provider_rows=provider_rows, unavailable=unavailable, now=now
    )
    request._console_waiting = {item.code: item.count for item in items}
    raised = [item for item in items if item.raised]
    return {
        "title": "What needs attention",
        "now": now,
        "media_backlog": has_admin_permission(request.user, "view_settings")
        and cache.get(MEDIA_BACKLOG_KEY, False),
        "items": items,
        "start": console_start.first(request.user, raised, now),
        "urgent_items": [item for item in raised if item.severity == worklist.URGENT],
        "today_items": [item for item in raised if item.severity != worklist.URGENT],
        # "Nothing to do" and "not checked" must never look the same, so a cleared
        # queue stays on the page, beside the work.
        "clear_items": [item for item in items if not item.raised],
        "unavailable_items": [
            {"code": queue.code, "label": queue.label, "url": queue.url,
             "state": unavailable[queue.code]}
            for queue in worklist.QUEUES if queue.code in unavailable
        ],
    }


@capability_required("view_dashboard")
def overview(request):
    return _render(request, "admin/console/overview.html", overview_context(request))


@capability_required("view_dashboard")
def staff_alerts(request):
    """The admin's own choice of work emails (`apps.admin_panel.staff_alerts`)."""

    if request.method == "POST":
        mode = request.POST.get("mode", "")
        if mode not in StaffAlertSetting.Mode.values:
            messages.error(request, "Choose one of the email options. Nothing was changed.")
        else:
            with transaction.atomic():
                setting, _ = StaffAlertSetting.objects.select_for_update().get_or_create(user=request.user)
                if setting.mode != mode:
                    setting.mode = mode
                    setting.notified = {}
                    setting.last_checked_at = None
                    setting.save(update_fields=("mode", "notified", "last_checked_at"))
            messages.success(request, "Your work emails are saved.")
        return redirect("admin_console:staff-alerts")
    setting = StaffAlertSetting.objects.filter(user=request.user).first()
    return _render(request, "admin/console/work_emails.html", {
        "title": "Work emails",
        "alert_mode": setting.mode if setting else StaffAlertSetting.default_mode(request.user),
        "answers_support": has_admin_permission(request.user, "answer_support"),
    })


@capability_required("view_users")
def users(request):
    """The People list, and who has asked to delete their account."""

    from apps.accounts.deletion import DELETION_FOLLOWUP_AFTER, DELETION_FOLLOWUP_NOTICE
    from apps.accounts.models import AccountDeletionRequest
    from apps.deals.activity import ACTIVE, activity_q

    from .console_account import blocker_words

    def related_count(model, field):
        rows = (
            model.objects.filter(**{field: OuterRef("pk")})
            .order_by()
            .values(field)
            .annotate(total=Count("pk"))
            .values("total")[:1]
        )
        return Coalesce(
            Subquery(rows, output_field=IntegerField()),
            Value(0),
            output_field=IntegerField(),
        )

    latest_kyc = KycSubmission.objects.filter(user_id=OuterRef("pk")).order_by(
        "-created_at", "-pk"
    )
    open_deletion = AccountDeletionRequest.objects.filter(
        user_id=OuterRef("pk"), status=AccountDeletionRequest.Status.OPEN
    )

    def active_deliveries(field):
        rows = Deal.objects.filter(**{field: OuterRef("pk")}).filter(activity_q(ACTIVE))
        return Coalesce(Subquery(rows.order_by().values(field).annotate(total=Count("pk"))
                                 .values("total")[:1], output_field=IntegerField()), Value(0))

    states = {
        "active": Q(is_active=True, is_banned=False),
        "restricted": Q(is_active=False) | Q(is_banned=True),
        "deletion": Q(leaving=True),
    }
    searched = _search(User.objects.all(), request, ("email", "full_name"))
    # One query for the four tab counts.
    totals = searched.annotate(leaving=Exists(open_deletion)).aggregate(
        everyone=Count("pk"),
        **{name: Count("pk", filter=condition) for name, condition in states.items()},
    )
    account = request.GET.get("status", "")
    if account not in states:
        account = ""
    leaving_tab = account == "deletion"
    queryset = searched.annotate(leaving=Exists(open_deletion))
    if account:
        queryset = queryset.filter(states[account])
    if leaving_tab:
        # Oldest open request first so requests waiting more than 25 days appear at the top.
        queryset = queryset.annotate(
            deletion_created_at=Subquery(open_deletion.values("created_at")[:1])
        ).order_by("deletion_created_at", "pk")
    else:
        queryset = queryset.order_by("-date_joined").annotate(
            request_count=related_count(ParcelRequest, "sender_id"),
            journey_count=related_count(Journey, "traveler_id"),
            sent_deal_count=related_count(Deal, "sender_id"),
            carried_deal_count=related_count(Deal, "traveler_id"),
            active_sent=active_deliveries("sender_id"),
            active_carried=active_deliveries("traveler_id"),
            latest_kyc_status=Subquery(latest_kyc.values("status")[:1]),
            latest_kyc_at=Subquery(latest_kyc.values("created_at")[:1]),
        )
    page_obj = _page(request, queryset)
    # The requests behind the "asked to leave" rows of this page, in one query.
    leaving = {
        record.user_id: record
        for record in AccountDeletionRequest.objects.filter(
            status=AccountDeletionRequest.Status.OPEN,
            user_id__in=[user.pk for user in page_obj.object_list if user.leaving],
        )
    } if any(user.leaving for user in page_obj.object_list) else {}

    directory = {"from": "users"}
    if bounded_query_text(request.GET.get("q", "")):
        directory["uq"] = request.GET["q"]
    if account:
        directory["us"] = account
    if positive_page(request.GET.get("page", "")):
        directory["up"] = request.GET["page"]

    kyc_labels = dict(KycSubmission.Status.choices)
    now = timezone.now()
    rows = []
    for user in page_obj.object_list:
        href = reverse("admin_console:user-detail", args=(user.pk,)) + "?" + urlencode(directory)
        person = lead_cell(
            user.full_name or "Name not provided", user.email, href=href, person=user
        )
        account_value = (
            "banned" if user.is_banned else ("active" if user.is_active else "disabled")
        )
        record = leaving.get(user.pk)
        confirmed = user.deletion_confirmed_at is not None and user.deleted_at is None
        # The deletion tab already names the request in its own column.
        if confirmed and account_value == "active":
            state = status_cell(
                "pending",
                "Being deleted",
                f"#{user.pk}, since {when(user.deletion_confirmed_at)}"
                if leaving_tab
                else f"#{user.pk}, being deleted ({record.reference})" if record else f"#{user.pk}",
            )
        else:
            state = status_cell(
                account_value,
                secondary=(
                    f"#{user.pk}, being deleted since {when(user.deletion_confirmed_at)}"
                    if confirmed and leaving_tab
                    else f"#{user.pk}, being deleted ({record.reference})"
                    if confirmed and record and not leaving_tab
                    else f"#{user.pk}, asked to leave ({record.reference})"
                    if record and not leaving_tab
                    else f"#{user.pk}"
                ),
            )
        if leaving_tab:
            blockers = [blocker_words(code) for code in record.blockers]
            count = len(blockers)
            blocks = status_cell(
                "pending" if count else "completed",
                f"{count} thing{'' if count == 1 else 's'}" if count else "Nothing",
                (", ".join(blockers).capitalize() + ". " if blockers else "")
                + f"As checked {when(record.updated_at)}",
            )
            asked_at = user.deletion_confirmed_at if confirmed else record.created_at
            overdue = (now - record.created_at) > DELETION_FOLLOWUP_AFTER
            asked = (
                {
                    **status_cell(
                        "pending",
                        f"{age_label(record.created_at)}, late",
                        f"{record.reference} · {DELETION_FOLLOWUP_NOTICE}",
                    ),
                    "tone": "needs",
                    "icon": "clock",
                    "css": "k",
                }
                if overdue
                else {**text_cell(when(asked_at), record.reference), "css": "k"}
            )
            rows.append({"cells": (person, state, asked, blocks)})
            continue
        latest_status = user.latest_kyc_status
        identity = status_cell(
            latest_status or "none",
            f"Waiting {age_label(user.latest_kyc_at)}" if latest_status == "pending"
            else kyc_labels.get(latest_status, "Not sent"),
        )
        counted = [
            f"{count} {singular if count == 1 else plural}"
            for count, singular, plural in (
                (user.request_count, "parcel", "parcels"),
                (user.journey_count, "trip", "trips"),
                (user.sent_deal_count + user.carried_deal_count, "delivery", "deliveries"),
            )
            if count
        ]
        under_way = user.active_sent + user.active_carried
        rows.append({"cells": (
            person,
            state,
            {**identity, "css": "k"},
            text_cell("Sender and traveler" if user.role == User.Role.BOTH
                      else user.get_role_display()),
            text_cell(", ".join(counted) if counted else "No activity yet",
                      f"{under_way} under way" if under_way else ""),
            {**datetime_cell(user.date_joined), "css": "x k"},
        )})

    return _table(
        request,
        title="People",
        description="Everyone with an account.",
        columns=("Person", "Account", "Asked", "What still blocks it") if leaving_tab
        else ("Person", "Account", "ID", "Role", "Activity", "Joined"),
        rows=rows,
        page_obj=page_obj,
        empty_title="Nobody has asked to leave" if leaving_tab else "Nobody found",
        empty_text="Try a different name or email." if not leaving_tab else
        "A member who asks to delete their account shows here until it is done.",
        tabs=_choice_tabs(request, "status", (
            ("", "All", totals["everyone"]),
            ("active", "Active", totals["active"]),
            ("restricted", "Restricted", totals["restricted"]),
            ("deletion", "Asked to leave", totals["deletion"]),
        )),
        kept=("status",),
        search_placeholder="Name or email",
        template="admin/console/people.html",
        context={
            "list_css": "care-list flat free" if leaving_tab else "care-list flat six people",
            "leaving_tab": leaving_tab,
        },
    )


def kyc_evidence_slots(submission, *, user, request=None):
    """The stored ID images of one KYC submission, checked before they render.

    Reachability is checked here rather than left to the browser. A presigned
    URL is produced by local signing and is well-formed even when the credential
    has no grant on the bucket, so rendering one blind is how a storage failure
    turns into a broken image with no explanation. One HEAD per slot, and only
    for a reviewer who may see evidence at all. Shared by KYC review, the payout
    identity check and the payout-method review page, so all three say the same
    thing about the same document.

    The HEADs run side by side on a bounded, no-retry probe, so a storage
    outage costs the page one short probe rather than three long ones in
    series, and every slot then reads "temporarily unavailable, try again".

    A submission whose media passed its retention period is not probed at all:
    its objects are deliberately gone, so every slot reads "deleted after the
    retention period" and nothing is signed or linked.
    """

    may_view_evidence = has_admin_permission(user, "view_evidence")
    slots = [
        (slot, label, key)
        for slot, label, key in (
            ("front", "Document front", submission.front_image_key),
            ("back", "Document back", submission.back_image_key),
            ("selfie", "Applicant selfie", submission.selfie_image_key),
        )
        if key
    ]
    if getattr(submission, "media_deleted_at", None) is not None:
        return [
            {
                "slot": slot,
                "label": label,
                "previewable": False,
                "available": False,
                "deleted": True,
                "url": reverse(
                    "admin_console:kyc-evidence", args=(submission.pk, slot)
                ),
            }
            for slot, label, _key in slots
        ], False
    store = storage_for("kyc")
    evidence = []
    unavailable = False
    reachability = (
        readable_many(store, (key for _slot, _label, key in slots))
        if may_view_evidence
        else {}
    )
    for slot, label, key in slots:
        reachable = reachability[key] if may_view_evidence else True
        if not reachable:
            unavailable = True
            logger.error(
                "admin_console.kyc_evidence_unreachable submission=%s slot=%s "
                "store=%s request_id=%s",
                submission.pk,
                slot,
                store.name,
                getattr(request, "request_id", ""),
            )
        evidence.append(
            {
                "slot": slot,
                "label": label,
                "previewable": reachable,
                "available": reachable,
                "deleted": False,
                "url": reverse(
                    "admin_console:kyc-evidence", args=(submission.pk, slot)
                ),
            }
        )
    return evidence, unavailable


def _kyc_queryset(request):
    queryset = (
        KycSubmission.objects.select_related("user")
        .prefetch_related("user__kyc_submissions")
        .order_by("-created_at")
    )
    queryset = _filter_choice(queryset, request)
    return _search(queryset, request, ("user__email", "user__full_name"))


@capability_required("view_kyc", "view_flight_proofs")
def verification(request):
    """Spec 13's one inbox entry: open the first tab with work waiting, else ID."""

    return redirect(console_menu.ids_and_tickets_url(request))


_DECIDED_LOOKS = {
    "approved": ("ok", ""),
    "rejected": ("bad", ""),
    inbox.RESUBMISSION_REQUESTED: ("", "upload"),
    "expired": ("", "off"),
}


def _wait_limit(queue: str):
    return worklist.queue_definition(queue).severity.urgent_after


def _decision_look(record, requested, limit) -> dict:
    """The state of a verification record: how long it has waited, or what was decided."""

    if record.status == inbox.WAITING_STATUS:
        return {
            "label": f"Waiting {age_label(record.created_at)}",
            "tone": "needs" if timezone.now() - record.created_at > limit else "",
            "icon": "clock",
        }
    key, label = inbox.decision_label(record, requested)
    tone, icon = _DECIDED_LOOKS.get(key, ("", ""))
    return {"label": label, "tone": tone, "icon": icon}


def _verification_state_cell(look: dict, secondary: str) -> dict:
    cell = status_cell("", look["label"], secondary)
    return {**cell, "tone": look["tone"], "icon": look["icon"]}


def _reviewer_names(request, ids) -> dict:
    """Who decided, for a role that may read the audit log (where it is written)."""

    if not has_admin_permission(request.user, "view_audit_log"):
        return {}
    wanted = {pk for pk in ids if pk}
    return {user.pk: display_name(user) for user in User.objects.filter(pk__in=wanted)}


def _longest_wait_first(queryset):
    """What waits, oldest first; then the decided rows, newest first."""

    waiting = Q(status=inbox.WAITING_STATUS)
    return queryset.order_by(
        Case(When(waiting, then=Value(0)), default=Value(1)),
        Case(When(waiting, then=F("created_at"))),
        "-created_at",
        "-pk",
    )


def _verification_sections(request, page_obj, columns, row_for, *, waiting_empty, empty):
    """One page of a verification list, as the sections Waiting and Decided."""

    status = request.GET.get("status", "")
    records = list(page_obj.object_list)
    every_state = request.GET.copy()
    every_state.pop("status", None)
    every_state.pop("page", None)
    return queue_sections(
        columns,
        records,
        row_for,
        is_waiting=lambda record: record.status == inbox.WAITING_STATUS,
        show_waiting=status == inbox.WAITING_STATUS
        or (not status and bool(records) and page_obj.number == 1),
        note="Longest wait first",
        waiting_empty=waiting_empty,
        empty=empty,
        every_state_url=f"?{every_state.urlencode()}" if status else "",
    )


def _state_filter(request, choices) -> dict:
    return {
        "name": "status",
        "label": "State",
        "all_label": "All states",
        "choices": tuple(choices),
        "current": request.GET.get("status", ""),
    }


@capability_required("view_kyc")
def kyc_queue(request):
    page_obj = _page(request, _longest_wait_first(_kyc_queryset(request)))
    previous_of = {
        submission.pk: next(
            (
                other
                for other in sorted(
                    submission.user.kyc_submissions.all(),
                    key=lambda row: row.created_at,
                    reverse=True,
                )
                if other.created_at < submission.created_at
            ),
            None,
        )
        for submission in page_obj.object_list
    }
    requested = inbox.resubmission_requested(
        KycSubmission,
        [
            *(submission.pk for submission in page_obj.object_list),
            *(other.pk for other in previous_of.values() if other),
        ],
    )
    reviewers = _reviewer_names(
        request, [submission.reviewed_by_id for submission in page_obj.object_list]
    )
    limit = _wait_limit("id_checks")
    hours = int(limit.total_seconds() // 3600)

    def row_for(submission):
        look = _decision_look(submission, requested, limit)
        if submission.status == inbox.WAITING_STATUS:
            note = f"The limit is {hours} hours" if look["tone"] else f"Within {hours} hours"
        else:
            note = ", ".join(filter(None, (
                day_label(submission.reviewed_at) if submission.reviewed_at else "",
                reviewers.get(submission.reviewed_by_id, ""),
            )))
        previous = previous_of[submission.pk]
        earlier = text_cell("First try")
        if previous:
            earlier = text_cell(
                inbox.decision_label(previous, requested)[1],
                ", ".join(filter(None, (
                    day_label(previous.created_at),
                    Truncator(previous.rejection_reason or "").chars(60),
                ))),
            )
        return {"cells": (
            lead_cell(
                submission.user.full_name or submission.user.email,
                submission.user.email,
                href=admin_url(
                    request,
                    "admin_console:kyc-detail",
                    route_kwargs={"pk": submission.pk},
                    preserve_query=KYC_QUEUE_QUERY,
                ),
                person=submission.user,
            ),
            text_cell(submission.get_document_type_display()),
            _verification_state_cell(look, note),
            earlier,
            datetime_cell(submission.created_at),
        )}

    return _table(
        request,
        title="IDs and tickets",
        description="A traveler cannot publish a trip until the ID is approved.",
        columns=(),
        rows=[],
        page_obj=page_obj,
        empty_title="",
        empty_text="",
        extra_filters=(_state_filter(request, KycSubmission.Status.choices),),
        search_placeholder="Name or email",
        template="admin/console/queue.html",
        context={
            "list_css": "care-list five",
            "sections": _verification_sections(
                request,
                page_obj,
                ("Person", "Document", "State", "Earlier try", "Sent"),
                row_for,
                waiting_empty=(
                    "No ID checks waiting",
                    "Nothing is waiting on an identity decision right now.",
                ),
                empty=("No ID checks", "No submission matches these filters."),
            ),
        },
    )


def _handle_review(request, form, *, kind: str, object_id: int):
    if not form.is_valid():
        return False
    try:
        if kind == "kyc":
            review_kyc_submission(
                actor=request.user,
                submission_id=object_id,
                decision=form.cleaned_data["decision"],
                reason=form.cleaned_data.get("reason", ""),
            )
        else:
            review_flight_proof(
                actor=request.user,
                proof_id=object_id,
                expected_leg_revision=form.cleaned_data["expected_leg_revision"],
                decision=form.cleaned_data["decision"],
                reason=form.cleaned_data.get("reason", ""),
            )
    except TicketLegChanged as exc:
        form.add_error(None, str(exc))
        return False
    except Exception as exc:
        _operation_error(request, "Review decision", exc)
        return False
    return True


def _waiting_place(request, record, *, kind):
    """Where `record` stands in what this reviewer may decide, longest wait first,
    and the address of the next one."""

    if kind == "kyc":
        queryset = _kyc_queryset(request).exclude(user_id=request.user.pk)
        route, rules = "admin_console:kyc-detail", KYC_QUEUE_QUERY
    else:
        queryset = _proof_queryset(request).exclude(
            leg__journey__traveler_id=request.user.pk
        )
        route, rules = "admin_console:proof-detail", PROOF_QUEUE_QUERY
    place, next_pk = queue_place(
        queryset.filter(status=inbox.WAITING_STATUS)
        .order_by("created_at", "pk")
        .values_list("pk", flat=True),
        record.pk,
    )
    url = admin_url(request, route, route_kwargs={"pk": next_pk}, preserve_query=rules)         if next_pk else ""
    return place, url


@capability_required("view_kyc")
def kyc_detail(request, pk: int):
    submission = get_object_or_404(KycSubmission.objects.select_related("user"), pk=pk)
    own_case = request.user.pk == submission.user_id
    form = ReviewDecisionForm(request.POST or None)
    if request.method == "POST":
        if own_case:
            raise PermissionDenied("You cannot review your own identity submission.")
        if not has_admin_permission(request.user, "review_kyc"):
            raise PermissionDenied("KYC review permission is required.")
        if _handle_review(request, form, kind="kyc", object_id=submission.pk):
            messages.success(
                request,
                "KYC decision saved and audited. Review the Decision section for the current status.",
            )
            return admin_redirect(
                request,
                "admin_console:kyc-detail",
                route_kwargs={"pk": submission.pk},
                fragment="st-decision-head",
                preserve_query=KYC_QUEUE_QUERY,
            )
    # Identity slots are always stored images, so each one gets a real preview
    # rather than a link an operator has to open before they can judge it.
    #
    # Reachability is checked here rather than left to the browser. A presigned
    # URL is produced by local signing and is well-formed even when the
    # credential has no grant on the bucket, so rendering one blind is how a
    # storage failure turns into a broken image with no explanation. One HEAD
    # per slot, and only for a reviewer who may see evidence at all.
    may_view_evidence = not own_case and has_admin_permission(request.user, "view_evidence")
    evidence, evidence_unavailable = (kyc_evidence_slots(
        submission, user=request.user, request=request
    ) if not own_case else ([], False))
    previous = list(
        submission.user.kyc_submissions.exclude(pk=submission.pk).order_by(
            "-created_at"
        )[:8]
    )
    requested = inbox.resubmission_requested(
        KycSubmission, [submission.pk, *(other.pk for other in previous)]
    )
    limit = _wait_limit("id_checks")
    may_review = not own_case and has_admin_permission(request.user, "review_kyc")
    place, next_url = (
        _waiting_place(request, submission, kind="kyc") if may_review else (None, "")
    )
    newer = None
    if submission.status != inbox.WAITING_STATUS:
        newer = next(
            (
                other
                for other in previous
                if other.status == inbox.WAITING_STATUS
                and other.created_at > submission.created_at
            ),
            None,
        )
    earlier = []
    for other in previous:
        look = _decision_look(other, requested, limit)
        text = f"Sent {when(other.created_at)}."
        if other.rejection_reason:
            text += f" “{other.rejection_reason}”"
        earlier.append(linked_row(
            "id",
            other.get_document_type_display(),
            text,
            reverse("admin_console:kyc-detail", args=(other.pk,)),
            state=look["label"],
            tone=look["tone"],
            icon=look["icon"],
        ))
    applicant = submission.user
    return _render(
        request,
        "admin/console/verification_detail.html",
        {
            "title": f"{applicant.full_name or applicant.email}’s ID",
            "kind": "kyc",
            "record": submission,
            "applicant": applicant,
            "first_name": (applicant.full_name or "").split()[:1],
            "evidence": evidence,
            "evidence_unavailable": evidence_unavailable,
            "evidence_reference": getattr(request, "request_id", ""),
            "alt_suffix": ", submitted for review",
            "form": form,
            "may_review": may_review,
            "own_case": own_case,
            "may_view_evidence": may_view_evidence,
            "place": place,
            "next_url": next_url,
            "queue_url": admin_url(
                request,
                "admin_console:kyc-queue",
                preserve_query=KYC_QUEUE_QUERY,
            ),
            "state": _decision_look(submission, requested, limit),
            "decided_by": _reviewer_names(request, [submission.reviewed_by_id]).get(
                submission.reviewed_by_id, ""
            ),
            "newer": newer,
            "newer_url": reverse("admin_console:kyc-detail", args=(newer.pk,)) if newer else "",
            "earlier": earlier,
            "earlier_heading": "Other tries"
            if any(other.created_at > submission.created_at for other in previous)
            else "Earlier tries",
            "linked": [person_item(request, applicant, "Applicant", "kyc")],
        },
    )


def _evidence_unavailable(request, *, target, action: str):
    """Say that stored evidence exists but cannot be served right now.

    Deliberately not `_operation_error`: an operator needs to tell "nothing was
    submitted" from "something was submitted and the object store is refusing
    us", and neither answer may mention a bucket, a credential, an access key
    or a provider error string. The request reference is what support and the
    logs are correlated on.
    """

    reference = getattr(request, "request_id", "")
    suffix = f" Reference: {reference}." if reference else ""
    messages.error(
        request,
        "Evidence is temporarily unavailable. The submission is intact; the "
        f"secure document store could not be reached.{suffix}",
    )
    is_kyc = action.startswith("kyc.")
    return admin_redirect(
        request,
        "admin_console:kyc-detail" if is_kyc else "admin_console:proof-detail",
        route_kwargs={"pk": target.pk},
        fragment="st-evidence-head",
        preserve_query=KYC_QUEUE_QUERY if is_kyc else PROOF_QUEUE_QUERY,
    )


def _private_object_redirect(
    request, *, store, key: str, target, action: str, metadata: dict
):
    """Hand an authorized reviewer a short-lived URL for one private object.

    `store` is a logical `apps.core.storage` class, not a bucket name, because
    the credential that may read a bucket is a property of the bucket and
    getting that pairing wrong is invisible at signing time: presigning is a
    local HMAC that succeeds with any key, and the denial only happens later in
    the reviewer's browser. `readable()` is therefore checked *before* signing,
    so a storage problem becomes a sentence rather than a broken image.
    """

    if getattr(target, "media_deleted_at", None) is not None:
        # Deliberately gone under the retention rule: nothing to sign.
        raise Http404
    if not store.bucket or not key:
        raise Http404
    if not store.readable(key):
        logger.error(
            "admin_console.evidence_unreachable store=%s action=%s request_id=%s",
            store.name,
            action,
            getattr(request, "request_id", ""),
        )
        return _evidence_unavailable(request, target=target, action=action)
    try:
        url = store.presigned_get(
            key,
            expires_in=int(getattr(settings, "DISPUTE_EVIDENCE_URL_TTL_SECONDS", 300)),
            content_disposition="inline",
        )
        record_admin_action(
            actor=request.user,
            action=action,
            target=target,
            metadata=metadata,
        )
    except Exception as exc:
        _operation_error(request, "Private evidence access", exc)
        return redirect(
            "admin_console:kyc-detail"
            if action.startswith("kyc.")
            else "admin_console:proof-detail",
            pk=target.pk,
        )
    response = HttpResponseRedirect(url)
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response


@capability_required("view_kyc")
def kyc_evidence(request, pk: int, slot: str):
    if not has_admin_permission(request.user, "view_evidence"):
        raise PermissionDenied("Private evidence access is required.")
    submission = get_object_or_404(KycSubmission, pk=pk)
    if submission.user_id == request.user.pk:
        raise PermissionDenied("You cannot open your own private evidence.")
    keys = {
        "front": submission.front_image_key,
        "back": submission.back_image_key,
        "selfie": submission.selfie_image_key,
    }
    if slot not in keys or not keys[slot]:
        raise Http404
    return _private_object_redirect(
        request,
        store=storage_for("kyc"),
        key=keys[slot],
        target=submission,
        action="kyc.evidence_viewed",
        metadata={"slot": slot},
    )


def _proof_queryset(request=None):
    queryset = JourneyLegProof.objects.select_related(
        "leg__journey__traveler",
        "leg__origin_place__parent",
        "leg__origin_place__country",
        "leg__destination_place__parent",
        "leg__destination_place__country",
        "leg__origin",
        "leg__destination",
    ).order_by("-created_at")
    if request is None:
        return queryset
    queryset = _filter_choice(queryset, request)
    mode = request.GET.get("mode", "").strip()
    if mode:
        known = mode in dict(PROOF_MODES)
        queryset = queryset.filter(leg__mode=mode) if known else queryset.none()
    return _search(
        queryset,
        request,
        (
            "leg__journey__traveler__email",
            "leg__journey__traveler__full_name",
            "leg__flight_number",
        ),
    )


#: What the traveler's document is called, by the kind the app stores.
_DOCUMENT_KINDS = {
    "ticket": "Ticket",
    "boarding_pass": "Boarding pass",
    "booking_confirmation": "Booking confirmation",
}


def _document_kind(proof) -> str:
    return _DOCUMENT_KINDS.get(proof.kind, proof.kind.replace("_", " ").capitalize())


def _ticket_reference(proof) -> str:
    """What identifies this ticket in a list: a flight number, else the document.

    A ferry leg has no flight number and the app records no booking reference
    for it, so the queue names the document the traveler sent instead.
    """

    leg = proof.leg
    if leg.mode == JourneyLeg.Mode.FLIGHT:
        return f"Flight {leg.flight_number}" if leg.flight_number else "Flight number not provided"
    return f"Ferry, {_document_kind(proof).lower()}"


@capability_required("view_flight_proofs")
def flight_proof_queue(request):
    page_obj = _page(request, _longest_wait_first(_proof_queryset(request)))
    requested = inbox.resubmission_requested(
        JourneyLegProof, [proof.pk for proof in page_obj.object_list]
    )
    reviewers = _reviewer_names(
        request, [proof.reviewer_id for proof in page_obj.object_list]
    )
    limit = _wait_limit("tickets")

    def row_for(proof):
        leg = proof.leg
        traveler = leg.journey.traveler
        note = ""
        if proof.status != inbox.WAITING_STATUS:
            note = ", ".join(filter(None, (
                day_label(proof.reviewed_at) if proof.reviewed_at else "",
                reviewers.get(proof.reviewer_id, ""),
            )))
        return {"cells": (
            lead_cell(
                traveler.full_name or traveler.email,
                traveler.email,
                href=admin_url(
                    request,
                    "admin_console:proof-detail",
                    route_kwargs={"pk": proof.pk},
                    preserve_query=PROOF_QUEUE_QUERY,
                ),
                person=traveler,
            ),
            {**route_cell(_leg_route_nodes(leg)), "secondary": f"Leaves {when(leg.depart_at)}"},
            text_cell(_ticket_reference(proof)),
            _verification_state_cell(_decision_look(proof, requested, limit), note),
            datetime_cell(proof.created_at),
        )}

    return _table(
        request,
        title="IDs and tickets",
        description="A leg cannot be matched with parcels until its ticket is approved.",
        columns=(),
        rows=[],
        page_obj=page_obj,
        empty_title="",
        empty_text="",
        extra_filters=(
            _state_filter(request, JourneyLegProof.Status.choices),
            {
                "name": "mode",
                "label": "How",
                "all_label": "Plane and boat",
                "choices": PROOF_MODES,
                "current": request.GET.get("mode", ""),
            },
        ),
        search_placeholder="Traveler or flight number",
        template="admin/console/queue.html",
        context={
            "list_css": "care-list five",
            "sections": _verification_sections(
                request,
                page_obj,
                ("Traveler", "Leg of the trip", "Ticket", "State", "Sent"),
                row_for,
                waiting_empty=(
                    "No tickets waiting",
                    "No flight or ferry leg is waiting on a ticket decision.",
                ),
                empty=("No tickets", "No ticket matches these filters."),
            ),
        },
    )


@capability_required("view_flight_proofs")
def flight_proof_detail(request, pk: int):
    proof = get_object_or_404(_proof_queryset(), pk=pk)
    own_case = request.user.pk == proof.leg.journey.traveler_id
    form = TicketReviewForm(
        request.POST or None, initial={"expected_leg_revision": proof.leg.updated_at.isoformat()}
    )
    if request.method == "POST":
        if own_case:
            raise PermissionDenied("You cannot review your own ticket.")
        if not has_admin_permission(request.user, "review_flight_proofs"):
            raise PermissionDenied("Ticket review permission is required.")
        if _handle_review(request, form, kind="proof", object_id=proof.pk):
            messages.success(
                request,
                "Ticket decision saved and audited. Review the Decision section for the current status.",
            )
            return admin_redirect(
                request,
                "admin_console:proof-detail",
                route_kwargs={"pk": proof.pk},
                fragment="st-decision-head",
                preserve_query=PROOF_QUEUE_QUERY,
            )
    may_view_evidence = not own_case and has_admin_permission(request.user, "view_evidence")
    proof_deleted = proof.media_deleted_at is not None
    proof_available = (
        store_for_bucket(proof.bucket, default="proof").readable(proof.object_key)
        if may_view_evidence and not proof_deleted
        else not proof_deleted
    )
    if may_view_evidence and not proof_deleted and not proof_available:
        logger.error(
            "admin_console.proof_evidence_unreachable proof=%s request_id=%s",
            proof.pk,
            getattr(request, "request_id", ""),
        )
    leg = proof.leg
    traveler = leg.journey.traveler
    flight = leg.mode == JourneyLeg.Mode.FLIGHT
    nodes = _leg_route_nodes(leg)
    may_review = not own_case and has_admin_permission(request.user, "review_flight_proofs")
    place, next_url = (
        _waiting_place(request, proof, kind="proof") if may_review else (None, "")
    )
    requested = inbox.resubmission_requested(JourneyLegProof, (proof.pk,))
    size = filesizeformat(proof.bytes or 0)
    return _render(
        request,
        "admin/console/verification_detail.html",
        {
            "title": f"{traveler.full_name or traveler.email}’s ticket",
            "kind": "proof",
            "leg_noun": "flight" if flight else "ferry crossing",
            "document_kind": _document_kind(proof),
            "how": {"FLIGHT": "Plane", "SEA": "Boat"}.get(leg.mode, leg.get_mode_display()),
            "record": proof,
            "applicant": traveler,
            "first_name": (traveler.full_name or "").split()[:1],
            "leg": leg,
            "leg_count": leg.journey.legs.count(),
            "route_nodes": nodes,
            "evidence": ({
                "slot": "proof",
                "label": "Flight ticket" if flight else "Ferry ticket",
                "note": f"{proof.content_type or 'Type not recorded'}, {size}",
                "previewable": proof.content_type
                in ("image/jpeg", "image/png", "image/webp"),
                "available": proof_available,
                "deleted": proof_deleted,
                "url": reverse("admin_console:proof-evidence", args=(proof.pk,)),
            },),
            "evidence_unavailable": not proof_deleted and not proof_available,
            "evidence_reference": getattr(request, "request_id", ""),
            "alt_suffix": ", submitted for review",
            "form": form,
            "may_review": may_review,
            "own_case": own_case,
            "may_view_evidence": may_view_evidence,
            "may_link_trip": has_admin_permission(request.user, "view_journeys"),
            "place": place,
            "next_url": next_url,
            "state": _decision_look(proof, requested, _wait_limit("tickets")),
            "decided_by": _reviewer_names(request, [proof.reviewer_id]).get(proof.reviewer_id, ""),
            "queue_url": admin_url(
                request,
                "admin_console:proof-queue",
                preserve_query=PROOF_QUEUE_QUERY,
            ),
            "linked": [
                person_item(request, traveler, "Traveler", "kyc"),
                record_item(
                    request,
                    "view_journeys",
                    "trip",
                    f"Trip {leg.journey_id}",
                    f"{nodes[0]['name']} to {nodes[1]['name']}, {day_label(leg.depart_at)}",
                    "journey-detail",
                    leg.journey_id,
                ),
            ],
        },
    )


@capability_required("view_flight_proofs")
def flight_proof_evidence(request, pk: int):
    if not has_admin_permission(request.user, "view_evidence"):
        raise PermissionDenied("Private evidence access is required.")
    proof = get_object_or_404(JourneyLegProof.objects.select_related("leg__journey"), pk=pk)
    if proof.leg.journey.traveler_id == request.user.pk:
        raise PermissionDenied("You cannot open your own private evidence.")
    return _private_object_redirect(
        request,
        # The row records the bucket it was written to, so a proof stored
        # before the 8F-A bucket move still resolves to the credential that can
        # read it rather than to today's default.
        store=store_for_bucket(proof.bucket, default="proof"),
        key=proof.object_key,
        target=proof,
        action="flight_proof.evidence_viewed",
        metadata={"content_type": proof.content_type, "size_bytes": proof.bytes},
    )


@capability_required("view_requests")
def delivery_requests(request):
    approval_queue = (
        request.GET.get("status", "").strip()
        == DeliveryRequest.Status.PENDING_APPROVAL
    )
    if approval_queue and not has_admin_permission(request.user, "manage_requests"):
        raise PermissionDenied(
            "Paid parcels awaiting approval require manage_requests."
        )
    from .console_requests import parcel_approvals, parcel_list

    return parcel_approvals(request) if approval_queue else parcel_list(request)


JOURNEY_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(Journey.Status.values),
    "stage": frozenset({"issue", "on_the_way", "open", "paused", "over"}),
    "user_id": REQUEST_QUEUE_QUERY["user_id"],
    "page": positive_page,
}


def _journey_queryset(request, *, filtered=True):
    legs = (
        JourneyLeg.objects.select_related(
            "origin_place__parent",
            "origin_place__country",
            "destination_place__parent",
            "destination_place__country",
            "origin",
            "destination",
        )
        .prefetch_related("proofs", Prefetch(
            "progress_reports", queryset=JourneyLegProgress.objects.filter(retracted_at__isnull=True),
            to_attr="console_live_reports",
        ))
        .order_by("position")
    )
    queryset = (
        Journey.objects.select_related(
            "traveler",
            "start_place__parent",
            "start_place__country",
            "destination_place__parent",
            "destination_place__country",
            "start_location",
            "destination_location",
        )
        .prefetch_related(Prefetch("legs", queryset=legs), "stop_details")
        .order_by("-created_at")
    )
    if not filtered:
        return queryset
    queryset = _filter_choice(queryset, request)
    queryset = _search(queryset, request, ("traveler__email", "traveler__full_name"))
    if REQUEST_QUEUE_QUERY["user_id"](request.GET.get("user_id", "")):
        queryset = queryset.filter(traveler_id=request.GET["user_id"])
    return queryset


def _proof_summary(journey) -> tuple[str, str]:
    """One line for the journey list: the worst ticket state among its legs.

    Every state comes from `apps.trips.proofs`, so the console can never
    disagree with publication about which legs need a ticket. Historical
    rejected attempts do not hide a later approval.
    """

    states = {
        leg_proof_state(leg) for leg in journey.legs.all() if leg_requires_proof(leg)
    }
    if not states:
        return "Not needed", ""
    for state, label, tone in (
        (PROOF_STATE_MISSING, "Missing", "bad"),
        (PROOF_STATE_PENDING, "To check", "needs"),
        (PROOF_STATE_REJECTED, "Rejected", "bad"),
    ):
        if state in states:
            return label, tone
    return "Approved", "ok"


@capability_required("view_journeys")
def journeys(request):
    from . import console_trips

    may_view_deliveries = has_admin_permission(request.user, "view_deals")
    stage = request.GET.get("stage", "")
    queryset = console_trips.in_trip_tab(
        console_trips.with_trip_stage(_journey_queryset(request)), stage
    )
    page_obj = _page(
        request,
        console_trips.journey_metrics(queryset) if may_view_deliveries else queryset,
    )
    rows = []
    for journey in page_obj.object_list:
        legs = list(journey.legs.all())
        proof_text, proof_tone = _proof_summary(journey)
        traveler = journey.traveler.full_name or journey.traveler.email
        link = _person_link(request, journey.traveler)
        if link:
            traveler = format_html('<a class="t-link" href="{}" dir="auto">{}</a>', link, traveler)
        arrived = sum(
            any(report.kind == "arrived" for report in leg.console_live_reports) for leg in legs
        )
        state = console_trips.trip_state(journey)
        cells = [
            lead_cell(
                f"Trip {journey.pk}", traveler, icon="trip",
                href=admin_url(request, "admin_console:journey-detail",
                               route_kwargs={"pk": journey.pk},
                               preserve_query=JOURNEY_QUEUE_QUERY),
            ),
            route_cell(journey_route_nodes(journey)),
            text_cell(
                day_label(legs[0].depart_at) if legs else "—",
                f"{arrived} of {len(legs)} arrived" if arrived else "No arrival reported",
            ),
        ]
        if may_view_deliveries:
            count = journey.delivery_count
            cells.append(text_cell(
                f"{count} deliver{'y' if count == 1 else 'ies'}" if count else "None yet",
                console_trips.issue_mark(journey.issue_count) if journey.issue_count
                else "No issue" if count else "",
            ))
        elif journey.has_issue:
            state["secondary"] = " · ".join(
                filter(None, (state["secondary"], "A delivery has an issue"))
            )
        cells.append({"primary": proof_text, "kind": "status", "tone": proof_tone, "css": "x"
                      if proof_tone in ("", "ok") else ""})
        cells.append({**state, "kind": "status"})
        rows.append({"cells": tuple(cells)})
    searched = console_trips.with_trip_stage(
        _search(Journey.objects.all(), request, ("traveler__email", "traveler__full_name"))
    )
    return _table(
        request,
        title="Trips",
        description="Every trip, drafts included. One with an issue is also in its own stage.",
        columns=(
            "Trip and traveler",
            "Route",
            "Leaves",
            *(("On board",) if may_view_deliveries else ()),
            "Tickets",
            "State",
        ),
        rows=rows,
        page_obj=page_obj,
        tabs=_choice_tabs(request, "stage", console_trips.trip_tabs(searched)),
        kept=("stage", "user_id"),
        empty_title="No trips found",
        empty_text="There are no trips in this state or search.",
        filter_choices=tuple(Journey.Status.choices),
        search_placeholder="Traveler’s name or email",
        context={"list_css": "ops-list"},
    )


def _console_stops(journey, legs) -> list[dict]:
    """Every stop with what it accepts and the handover detail staff may read."""

    rows = []
    for stop in effective_stops(journey, legs=legs, include_handover_detail=True):
        position = stop["position"]
        place = (
            legs[0].origin_place if position == 0 else legs[position - 1].destination_place
        )
        window = ""
        if stop["window_start"] and stop["window_end"]:
            window = (f"{when(parse_datetime(stop['window_start']))} to "
                      f"{when(parse_datetime(stop['window_end']))}")
        rows.append(
            {
                "position": position + 1,
                "label": place_label(place),
                "pickup": stop["accepts_pickup"],
                "dropoff": stop["accepts_dropoff"],
                "window": window,
                "note": stop["handover_note"],
            }
        )
    return rows


def _traveler_accepts(journey, legs) -> dict:
    categories = list(journey.refused_categories or [])
    exceptions = dict(journey.category_exceptions or {})
    catalogue = list(ParcelCategory.objects.select_related("parent").all())
    labels = {category.key: category.label_en for category in catalogue}
    nodes = [legs[0].origin_place, *(leg.destination_place for leg in legs)] if legs else []

    category_groups = []
    partial_roots = set()
    for root in (category for category in catalogue if not category.parent_id):
        children = [category for category in catalogue if category.parent_id == root.pk]
        accepted = [bool(exceptions.get(child.key, root.key not in categories)) for child in children]
        if accepted and any(accepted) and not all(accepted):
            category_groups.append(f"{root.label_en}: partially accepted")
            partial_roots.add(root.key)

    def route_label(entry) -> str:
        # A stored pair can predate validation; show the bad data, never crash.
        if (
            isinstance(entry, (list, tuple))
            and len(entry) == 2
            and all(isinstance(position, int) for position in entry)
            and 0 <= entry[0] < entry[1] < len(nodes)
        ):
            return f"{place_label(nodes[entry[0]])} → {place_label(nodes[entry[1]])}"
        return str(entry)

    return {
        "groups": ", ".join(category_groups),
        "refused": ", ".join(
            labels.get(category) or (
                ParcelRequest.ItemType(category).label
                if category in ParcelRequest.ItemType.values else category
            )
            for category in categories if category not in partial_roots
        ),
        "exceptions": ", ".join(
            f"{labels.get(key) or key}: {'accepted' if accepted else 'declined'}"
            for key, accepted in sorted(exceptions.items())
        ),
        "fragile": journey.accepts_fragile,
        "biggest_size": (
            Journey.ParcelSize(journey.max_parcel_size).label
            if journey.max_parcel_size
            else "Any size"
        ),
        "refused_routes": ", ".join(
            route_label(entry) for entry in journey.excluded_routes or []
        ),
    }


@capability_required("view_journeys")
def journey_detail(request, pk: int):
    return _journey_page(request, pk)


def _journey_page(request, pk: int, *, tab: str = "", ask: dict | None = None):
    """The page of one trip. ``ask`` puts a question over it (the pause and the resume)."""

    from apps.matching.compatibility import leg_reservations
    from apps.matching.models import Match

    from . import console_trips

    journey = get_object_or_404(
        console_trips.with_trip_stage(_journey_queryset(request, filtered=False)), pk=pk
    )
    legs = list(journey.legs.all())
    for leg in legs:
        leg.console_route_nodes = _leg_route_nodes(leg)
        leg.console_proof_state = leg_proof_state(leg)
    gates = {
        "deliveries": has_admin_permission(request.user, "view_deals"),
        "requests": has_admin_permission(request.user, "view_matches"),
        "itinerary": True,
        "verification": any(has_admin_permission(request.user, cap)
                            for cap in ("view_flight_proofs", "view_kyc")),
        "audit": has_admin_permission(request.user, "view_audit_log"),
    }
    tab = tab or request.GET.get("tab", "deliveries" if gates["deliveries"] else "itinerary")
    if tab not in gates:
        raise Http404
    if not gates[tab]:
        raise PermissionDenied
    leg = None
    if "leg" in request.GET:
        leg = next((item for item in legs if str(item.pk) == request.GET["leg"]), None)
        if leg is None:
            raise Http404
    base = admin_url(request, "admin_console:journey-detail", route_kwargs={"pk": pk},
                     preserve_query=JOURNEY_QUEUE_QUERY)
    base += "&" if "?" in base else "?"
    reservations = leg_reservations(legs, at=timezone.now())
    for item in legs:
        item.console_reserved = reservations[item.pk]
        item.console_available_weight = item.capacity_kg - item.console_reserved.weight_kg
        item.console_available_volume = (item.capacity_volume_l - item.console_reserved.volume_l
                                         if item.capacity_volume_l is not None else None)
        item.console_available_parcels = (item.capacity_parcels - item.console_reserved.parcels
                                          if item.capacity_parcels is not None else None)
    matches = Match.objects.filter(journey=journey, status=Match.Status.PENDING,
                                   parcel__deliveryrequest__isnull=False)
    counts = {}
    if gates["deliveries"]:
        counts["deliveries"] = Deal.objects.filter(journey=journey).count()
    if gates["requests"]:
        counts["requests"] = matches.count()
    tabs = [{"label": label, "count": counts.get(key), "current": key == tab,
             "url": base + "tab=" + key + (f"&leg={leg.pk}" if leg else "")}
            for key, label in (("deliveries", "Deliveries"), ("requests", "Requests to carry"),
                               ("itinerary", "Itinerary"), ("verification", "Verification"),
                               ("audit", "Audit")) if gates[key]]
    may_manage = (
        has_admin_permission(request.user, "manage_journeys")
        and journey.traveler_id != request.user.pk
    )
    changes = console_trips.schedule_changes(journey)
    identity_check = (
        KycSubmission.objects.only("id", "status", "created_at")
        .filter(user_id=journey.traveler_id).order_by("-created_at", "-pk").first()
        if has_admin_permission(request.user, "view_kyc") else None
    )
    state = console_trips.trip_state(journey)
    pause = pause_state(journey, may_manage=may_manage)
    state_words = state["primary"]
    if journey.trip_stage == "paused":
        state_words = "Paused by staff" if journey.paused_by_staff else "Paused by the traveler"
    nodes = journey_route_nodes(journey)
    dates = ""
    if legs:
        first, last = day_label(legs[0].depart_at), day_label(
            legs[-1].arrive_at or legs[-1].depart_at
        )
        dates = first if first == last else f"{first} to {'today' if last == 'Today' else last}"
    may_view_cases = has_admin_permission(request.user, "view_disputes")
    context = {
        "title": f"Trip {journey.pk}",
        "route_heading": console_trips.route_label((nodes[0], nodes[-1])),
        "journey": journey, "dates": dates, "tab": tab, "tabs": tabs, "ask": ask,
        "back_url": admin_url(request, "admin_console:journeys",
                              preserve_query=JOURNEY_QUEUE_QUERY),
        "traveler_url": _person_link(request, journey.traveler, "journeys"),
        "traveler_name": console_trips.first_name(journey.traveler),
        "state": state, "state_words": state_words, "pause": pause,
        "legs": console_trips.leg_cards(journey, legs, changes),
        "linked": console_trips.trip_links(
            request, journey, legs, identity_check=identity_check),
        "accepts": _traveler_accepts(journey, legs),
    }
    if tab == "deliveries" or (tab == "itinerary" and not gates["deliveries"]):
        context["next"] = console_trips.issue_step(
            journey, may_view_deals=gates["deliveries"], may_view_cases=may_view_cases)
    if tab == "deliveries":
        rows = []
        for _stage, deals_in_stage in console_trips.journey_deliveries(
            journey, leg, may_view_cases=may_view_cases
        ):
            for deal in deals_in_stage:
                sender = deal.sender.full_name or deal.sender.email
                url = _person_link(request, deal.sender, "deals")
                if url:
                    sender = format_html(
                        '<a class="t-link" href="{}" dir="auto">{}</a>', url, sender)
                stage = _stage_cell(deal)
                stage["secondary"] = console_trips.case_words(deal) or stage["secondary"]
                rows.append({"cells": (
                    lead_cell(
                        deal.delivery_request.title
                        or deal.delivery_request.get_category_display(),
                        tracking.for_deal(deal), icon=parcel_icon(deal.delivery_request),
                        href=reverse("admin_console:deal-detail", args=(deal.pk,)),
                    ),
                    text_cell(route(request_route_nodes(deal.delivery_request)),
                              format_html("From {}", sender)),
                    stage,
                    console_trips.handover_cell(deal),
                )})
        context["table"] = build_table(
            ("Parcel", "Route and sender", "Stage", "Handover"), rows)
        if len(legs) > 1:
            on_leg = dict(
                Deal.objects.filter(journey=journey, leg_allocations__journey_leg__in=legs)
                .order_by().values_list("leg_allocations__journey_leg_id")
                .annotate(n=Count("pk", distinct=True))
            )
            context["leg_links"] = [
                {"label": "All legs", "url": base + "tab=deliveries",
                 "current": leg is None, "count": counts["deliveries"]},
                *({"label": console_trips.route_label(item.console_route_nodes),
                   "url": base + f"tab=deliveries&leg={item.pk}", "current": leg == item,
                   "count": on_leg.get(item.pk, 0)} for item in legs),
            ]
    elif tab == "requests":
        may_view_parcels = has_admin_permission(request.user, "view_requests")
        matches = list(matches.select_related(
            "parcel__sender", "parcel__deliveryrequest__pickup_place__parent",
            "parcel__deliveryrequest__pickup_place__country",
            "parcel__deliveryrequest__delivery_place__parent",
            "parcel__deliveryrequest__delivery_place__country",
            "parcel__deliveryrequest__pickup_location",
            "parcel__deliveryrequest__delivery_location",
        ).order_by("created_at", "pk"))
        rows = []
        for match in matches:
            parcel = match.parcel.deliveryrequest
            sender = match.parcel.sender.full_name or match.parcel.sender.email
            url = _person_link(request, match.parcel.sender, "journeys")
            if url:
                sender = format_html('<a class="t-link" href="{}" dir="auto">{}</a>', url, sender)
            weight = (f", {parcel.actual_weight_kg.normalize():f} kg"
                      if parcel.actual_weight_kg else "")
            cells = [
                lead_cell(
                    parcel.title or parcel.get_category_display(),
                    f"{tracking.for_request(parcel)}{weight}", icon=parcel_icon(parcel),
                    href=reverse("admin_console:request-detail", args=(parcel.pk,))
                    if may_view_parcels else "",
                ),
                text_cell(route(request_route_nodes(parcel)), format_html("From {}", sender)),
            ]
            if may_view_parcels:
                cells.append(money_cell(parcel.traveler_reward_eur_cents, "to the traveler"))
            rows.append({"cells": (*cells, datetime_cell(match.created_at))})
        context["table"] = build_table(
            ("Parcel", "Route and sender", *(("Reward",) if may_view_parcels else ()), "Asked"),
            rows,
        )
        if matches:
            name = console_trips.first_name(journey.traveler)
            context["next"] = next_step(
                "clock",
                f"{name.capitalize()} answers {'this one' if len(matches) == 1 else 'these'}",
                f"Staff have nothing to do. If {name} accepts, it becomes a delivery.",
                waiting=True,
            )
    elif tab == "itinerary":
        context.update(
            room=console_trips.room_table(legs),
            stops=console_trips.stops_table(_console_stops(journey, legs)),
            changes=console_trips.change_blocks(changes),
        )
    elif tab == "verification":
        may_kyc = has_admin_permission(request.user, "view_kyc")
        context["may_view_identity"] = may_kyc
        if identity_check:
            context["identity_rows"] = [record_item(
                request, "view_kyc", "id", "Identity check",
                f"Sent {console_trips.said(identity_check.created_at)}", "kyc-detail", identity_check.pk,
                state=identity_check.get_status_display(), **state_look(identity_check.status),
            )]
        if has_admin_permission(request.user, "view_flight_proofs"):
            context["ticket_rows"] = console_trips.ticket_rows(request, legs)
    elif tab == "audit":
        context["entries"] = audit_entries(
            AdminAuditLog.objects.filter(target_type="trips.journey", target_id=str(pk))
            .select_related("actor")[:20]
        )
    return _render(request, "admin/console/journey_detail.html", context)


def _deal_queryset(request):
    queryset = with_delivery_state(Deal.objects.select_related(
        "sender", "traveler",
        "delivery_request__pickup_place__parent",
        "delivery_request__pickup_place__country",
        "delivery_request__delivery_place__parent",
        "delivery_request__delivery_place__country",
        "delivery_request__pickup_location", "delivery_request__delivery_location",
    ).order_by("-created_at"))
    queryset = _filter_choice(queryset, request)
    queryset = _search(queryset, request, ("sender__email", "traveler__email"),
                       tracking_paths=tracking_search.DEAL)
    if REQUEST_QUEUE_QUERY["user_id"](request.GET.get("user_id", "")):
        queryset = queryset.filter(
            Q(sender_id=request.GET["user_id"]) | Q(traveler_id=request.GET["user_id"])
        )
    return queryset


DEAL_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(Deal.Status.values),
    "stage": frozenset(DELIVERY_STAGES),
    "user_id": REQUEST_QUEUE_QUERY["user_id"],
    "page": positive_page,
}


#: A stage in the colour and drawing of who moves next.
STAGE_LOOK = {
    "Issue": {"tone": "bad", "icon": "failed"},
    "Awaiting confirmation": {"tone": "", "icon": "clock"},
    "To collect": {"tone": "on", "icon": "clock"},
    "With the traveler": {"tone": "on", "icon": "plane"},
    "Delivered": {"tone": "ok", "icon": "done"},
    "Closed": {"tone": "", "icon": "off"},
}


def _stage_cell(deal) -> dict:
    reason = deal.get_status_display()
    if deal.stage == "Issue":
        reason = "Dispute open" if deal.has_open_dispute else "Problem reported"
    return {
        **status_cell(deal.status, deal.stage, "" if reason == deal.stage else reason),
        **STAGE_LOOK[deal.stage],
    }


@capability_required("view_deals")
def deals(request):
    queryset = _deal_queryset(request)
    stage = request.GET.get("stage", "")
    if stage:
        queryset = queryset.filter(stage=stage)
    summary = has_admin_permission(request.user, "view_finance_summary")
    if summary:
        queryset = queryset.select_related("terms")
    page_obj = _page(request, queryset)
    finance = summary or any(
        has_admin_permission(request.user, cap)
        for cap in ("view_payment_attempts", "view_payment_orders")
    )
    deals_on_page = list(page_obj.object_list)
    if finance:
        from apps.finance.models import PaymentOrder
        from django.db.models import prefetch_related_objects

        prefetch_related_objects(deals_on_page, Prefetch(
            "payment_orders", queryset=PaymentOrder.objects.only("id", "deal_id", "status"),
            to_attr="console_payment_states",
        ))
    rows = []
    for deal in deals_on_page:
        payment = ""
        if finance:
            payment = ", ".join(dict.fromkeys(
                order.get_status_display() for order in deal.console_payment_states
            )) or "No order"
            if deal.has_open_dispute:
                payment += ", payout frozen"
            elif deal.protection_ends_at and deal.protection_ends_at > timezone.now():
                payment += ", protected"
        terms = getattr(deal, "terms", None) if summary else None
        cells = [
            lead_cell(
                deal.delivery_request.title or deal.delivery_request.get_category_display(),
                tracking.for_deal(deal),
                href=admin_url(request, "admin_console:deal-detail",
                               route_kwargs={"pk": deal.pk}, preserve_query=DEAL_QUEUE_QUERY),
                icon=parcel_icon(deal.delivery_request),
            ),
            text_cell(
                deal.sender.full_name or deal.sender.email,
                deal.traveler.full_name or deal.traveler.email,
                href=_person_link(request, deal.sender, "deals"),
                secondary_before="to ",
                secondary_href=_person_link(request, deal.traveler, "deals"),
            ),
            route_cell(request_route_nodes(deal.delivery_request)),
            _stage_cell(deal),
        ]
        if summary:
            cells.append(money_cell(terms.sender_total_with_boost_minor if terms else None, payment))
        elif finance:
            cells.append(text_cell(payment))
        rows.append({"cells": (*cells, datetime_cell(deal.updated_at))})
    counts = stage_counts()
    return _table(
        request,
        title="Deliveries",
        description="Every parcel that has a traveler.",
        columns=(
            "Parcel", "People", "Route", "Stage",
            *(("Sender pays",) if summary else ("Payment",) if finance else ()),
            "Updated",
        ),
        rows=rows,
        page_obj=page_obj,
        tabs=_choice_tabs(request, "stage", [
            ("", "All", sum(counts.values())),
            *((name, name, counts.get(name, 0)) for name in DELIVERY_STAGES),
        ]),
        kept=("stage", "user_id"),
        empty_title="No deliveries found",
        empty_text="There are no deliveries in this state or search.",
        filter_choices=tuple(
            (key, "Request to carry accepted" if key == Deal.Status.OFFER_ACCEPTED else label)
            for key, label in Deal.Status.choices
        ),
        search_placeholder="Tracking number, sender or traveler",
        context={"list_css": "ops-list ops-when"},
    )


@capability_required("view_deals")
def deal_detail(request, pk: int):
    from apps.trips.schedule_changes import applied_pickup_shift

    from .console_operations import handover_actions
    from .console_problems import no_show_recordable

    tab = request.GET.get("tab", "overview")
    gates = {
        "overview": True, "tracking": True,
        "payments": any(has_admin_permission(request.user, cap) for cap in
                        ("view_payment_attempts", "view_payment_orders", "view_finance_summary",
                         "view_payouts", "issue_refunds", "settle_manual_refunds")),
        "cases": has_admin_permission(request.user, "view_disputes"),
        "audit": has_admin_permission(request.user, "view_audit_log"),
    }
    if tab not in gates:
        raise Http404
    if not gates[tab]:
        raise PermissionDenied
    deal = get_object_or_404(with_delivery_state(Deal.objects.select_related(
        "sender", "traveler", "delivery_request__pickup_place__parent",
        "delivery_request__pickup_place__country", "delivery_request__delivery_place__parent",
        "delivery_request__delivery_place__country", "delivery_request__pickup_location",
        "delivery_request__delivery_location",
        "journey__start_place", "journey__destination_place",
    ).prefetch_related("journey__legs__origin_place", "journey__legs__destination_place")
        .annotate(applied_pickup_shift=applied_pickup_shift())), pk=pk)
    base = admin_url(request, "admin_console:deal-detail", route_kwargs={"pk": pk},
                     preserve_query=DEAL_QUEUE_QUERY)
    # Without the cases capability the page says that a case is open, never what it is.
    problems = list(deal.problems.order_by("-created_at", "-pk")) if gates["cases"] else []
    disputes = list(deal.disputes.order_by("-created_at", "-pk")) if gates["cases"] else []
    tabs = [
        {
            "label": label, "url": base + ("&" if "?" in base else "?") + "tab=" + key,
            "current": key == tab,
            "count": len(problems) + len(disputes) if key == "cases" else None,
        }
        for key, label in (("overview", "Overview"), ("tracking", "Tracking"),
                           ("payments", "Payments"), ("cases", "Cases"), ("audit", "Audit"))
        if gates[key]
    ]
    finance = console_delivery.finance_records(request, deal)
    no_show = has_admin_permission(request.user, "record_no_show") and no_show_recordable(deal)
    context = {
        "title": deal.delivery_request.title or deal.delivery_request.get_category_display(),
        "deal": deal, "tracking_number": tracking.for_deal(deal),
        "tab": tab, "tabs": tabs, "stage": deal.stage, "stage_look": STAGE_LOOK[deal.stage],
        "route_nodes": request_route_nodes(deal.delivery_request),
        "progress": console_delivery.progress(deal),
        "back_url": admin_url(request, "admin_console:deals", preserve_query=DEAL_QUEUE_QUERY),
        "linked": console_delivery.linked_records(request, deal, finance),
        "support_links": support_links(request.user, deal),
    }
    if tab in ("overview", "cases"):
        context.update(
            next=console_delivery.next_action(
                request, deal, disputes=disputes, problems=problems, no_show=no_show),
            cases=console_delivery.case_items(request, disputes, problems),
            may_view_cases=gates["cases"],
        )
    if tab == "overview":
        context.update(
            preservation=preservation_panel(request.user, deal=deal),
            handover=handover_actions(deal),
            **console_delivery.pickup_differences(request, deal),
            schedule_changes=_deal_schedule_changes(deal),
            notes=notes_panel(request, AdminNote.TargetType.DEAL, deal.pk),
        )
    elif tab == "tracking":
        allocations = (
            deal.leg_allocations.select_related(
                "journey_leg__origin_place", "journey_leg__destination_place")
            .prefetch_related("journey_leg__progress_reports")
            .order_by("journey_leg__position")
        )
        context.update(
            table=console_delivery.times_table(deal, allocations),
            allocations=allocations,
            events=console_delivery.event_log(deal),
            schedule_changes=_deal_schedule_changes(deal),
            arrival_reports=deal.arrival_reports.all(),
        )
    elif tab == "payments":
        context.update(finance)
    elif tab == "audit":
        context["entries"] = audit_entries(
            AdminAuditLog.objects.filter(target_type="deals.deal", target_id=str(deal.pk))
            .select_related("actor")[:20]
        )
    return _render(request, "admin/console/deal_detail.html", context)


def _deal_schedule_changes(deal) -> list[dict]:
    """Every schedule change that touched this deal, with this deal's line of it."""

    from apps.trips.models import JourneyScheduleChange, JourneyScheduleChangeConsent

    changes = JourneyScheduleChange.objects.filter(
        journey_id=deal.journey_id, affected__contains=[{"deal_id": deal.pk}]
    ).prefetch_related("consents").order_by("-created_at", "-pk")
    rows = []
    for change in changes:
        line = next(row for row in change.affected if row["deal_id"] == deal.pk)
        consent = next((row for row in change.consents.all() if row.deal_id == deal.pk), None)
        rows.append(
            {
                "change": change,
                "material": line["material"],
                "informed": line["informed"],
                "reasons": [
                    JourneyScheduleChangeConsent.Reason(reason).label for reason in line["reasons"]
                ],
                "arrival_before": parse_datetime(line["arrival_before"]),
                "arrival_after": parse_datetime(line["arrival_after"]),
                "consent": consent,
            }
        )
    return rows


def _dispute_queryset(request=None):
    """Every case; with a request, the person and the search of the address (not the tab)."""

    queryset = (
        Dispute.objects.select_related(
            "deal__delivery_request",
            "deal__sender",
            "deal__traveler",
            "deal__terms",
            "deal__payout",
            "opened_by",
            "resolved_by",
        )
        .prefetch_related(Prefetch("evidence", queryset=DisputeEvidence.objects.select_related("submitted_by")))
        .order_by("-opened_at")
    )
    if request is None:
        return queryset
    if (user_id := parse_positive_id(request.GET.get("user_id", ""))) is not None:
        queryset = queryset.filter(
            Q(deal__sender_id=user_id)
            | Q(deal__traveler_id=user_id)
            | Q(opened_by_id=user_id)
        )
    return _search(
        queryset,
        request,
        ("public_reference", "deal__sender__email", "deal__traveler__email"),
        tracking_paths=tracking_search.DISPUTE,
    )


@capability_required("view_disputes")
def disputes(request):
    matching = _dispute_queryset(request)
    active = Q(status__in=Dispute.ACTIVE_STATUSES)
    # One rule for a tab's number and for its list: ``attention`` 1 is open, 0 is decided.
    counts = matching.aggregate(
        open=Count("pk", filter=active), decided=Count("pk", filter=~active)
    )
    group = request.GET.get("attention", "")
    queryset = matching
    if group in ("1", "0"):
        queryset = queryset.filter(active if group == "1" else ~active)
    # Open cases first, the longest wait on top; then the latest decisions.
    queryset = _filter_choice(queryset, request).order_by(
        Case(When(active, then=Value(0)), default=Value(1), output_field=IntegerField()),
        Case(When(active, then=F("opened_at"))).asc(),
        Coalesce("resolved_at", "closed_at", "opened_at").desc(),
        "pk",
    )
    page_obj = _page(request, queryset)

    def person_link(user):
        return _person_link(request, user, "disputes")

    rows, grouped = [], {True: [], False: []}
    for dispute in page_obj.object_list:
        row = console_dispute_page.list_row(
            dispute,
            href=admin_url(
                request,
                "admin_console:dispute-detail",
                route_kwargs={"pk": dispute.pk},
                preserve_query=DISPUTE_QUEUE_QUERY,
            ),
            person_link=person_link,
        )
        rows.append(row)
        grouped[dispute.is_active].append((dispute, row))
    columns = ("Dispute", "People", "State", "Files", "At stake")
    sections = []
    for is_active, title, last in ((True, "Open", "Open for"), (False, "Decided", "Decided")):
        if not grouped[is_active]:
            continue
        note = ""
        if is_active and page_obj.number == 1:
            note = f"Oldest {age_label(grouped[is_active][0][0].opened_at)}"
        sections.append({
            "title": title,
            "note": note,
            "table": build_table((*columns, last), [row for _, row in grouped[is_active]]),
        })
    return _table(
        request,
        title="Disputes",
        description="A payout stays frozen until its dispute is decided.",
        columns=(*columns, "Open for"),
        rows=rows,
        page_obj=page_obj,
        empty_title={"1": "No open disputes", "0": "No decided disputes"}.get(
            group, "No disputes found"
        ),
        empty_text="No case has been decided."
        if group == "0"
        else "No case is waiting on a decision.",
        filter_choices=tuple(Dispute.Status.choices),
        search_placeholder="Tracking number, reference or email",
        tabs=_choice_tabs(request, "attention", [
            ("", "All", counts["open"] + counts["decided"]),
            ("1", "Open", counts["open"]),
            ("0", "Decided", counts["decided"]),
        ], keep=("q", "user_id")),
        kept=("attention", "user_id"),
        template="admin/console/case_list.html",
        context={"sections": sections, "list_css": "six"},
    )


def _dispute_context(
    request, dispute, *, status_form=None, resolution_form=None, preview=None
):
    audits = []
    if has_admin_permission(request.user, "view_audit_log"):
        audits = AdminAuditLog.objects.filter(
            Q(target_type="disputes.dispute", target_id=str(dispute.pk))
            | Q(target_type="deals.deal", target_id=str(dispute.deal_id))
        ).select_related("actor")[:30]
    deal = dispute.deal
    own_case = request.user.pk in (deal.sender_id, deal.traveler_id)
    def may(cap):
        return has_admin_permission(request.user, cap)
    from apps.core.case_retention import delivery_media_expired

    from .console_requests import dispute_proof_lines
    money = _dispute_money(dispute)
    payout = getattr(deal, "payout", None)
    orders = ()
    if may("view_payment_orders") or may("view_payment_attempts"):
        source_ids = (*money.boost_order_ids, money.deposit_order_id) if money else ()
        orders = PaymentOrder.objects.filter(
            Q(deal=deal) | Q(pk__in=[pk for pk in source_ids if pk],
                             delivery_request_id=deal.delivery_request_id, owner_id=deal.sender_id)
        ).prefetch_related("attempts")
    refunds = ()
    if may("issue_refunds") or may("settle_manual_refunds"):
        refunds = PaymentRefund.objects.filter(
            idempotency_key__startswith=f"settlement:dispute_resolution:{dispute.pk}:attempt:"
        ).order_by("pk")
    may_view_evidence = may("view_evidence") and not own_case
    media_expired = delivery_media_expired(deal=deal, staff_review=True)
    decided = not dispute.is_active
    frozen = bool(dispute.is_active and payout and payout.status == Payout.Status.FROZEN)
    return {
        "title": f"{dispute.get_category_display()} · {tracking.for_deal(deal)}",
        "head": console_dispute_page.head_tag(dispute, preview),
        "opened_line": console_dispute_page.opened_line(dispute),
        "answered_line": console_dispute_page.answered_line(dispute),
        "route_nodes": request_route_nodes(deal.delivery_request),
        "decided": console_dispute_page.decided_block(dispute) if decided else None,
        "resolver": console_dispute_page.resolver(dispute) if decided else None,
        "frozen": frozen,
        "sides": console_dispute_page.sides(dispute, media_expired=media_expired)
        if may_view_evidence else [],
        "money_rows": console_dispute_page.money_rows(
            refunds, orders, payout if may("view_payouts") else None
        ),
        "history": console_dispute_page.history(dispute, audits),
        "linked": case_records(request, deal, "disputes"),
        **console_delivery.pickup_differences(request, deal),
        "sender_name": display_name(deal.sender),
        "traveler_name": display_name(deal.traveler),
        "dispute": dispute,
        "preservation": preservation_panel(request.user, deal=deal),
        "tracking_number": tracking.for_deal(deal),
        "status_form": status_form or DisputeStatusForm(
            initial={"status": dispute.status}, auto_id="id_status_%s"
        ),
        "resolution_form": resolution_form or DisputeResolutionForm(),
        "resolution_preview": preview,
        "may_manage": may("manage_disputes") and not own_case,
        "may_resolve": may("resolve_disputes") and not own_case,
        "own_case": own_case,
        "may_view_evidence": may_view_evidence,
        "proof_lines": dispute_proof_lines(request.user, dispute),
        "audits": audits,
        "terms": getattr(deal, "terms", None),
        "money": money,
        "refunds": refunds,
        "may_view_refunds": may("issue_refunds") or may("settle_manual_refunds"),
        "support_links": support_links(request.user, deal),
        "dispute_chat_url": (
            reverse("admin_console:dispute-chat", args=(dispute.pk,))
            if dispute.is_active
            and not own_case
            and may("view_disputes")
            and may("view_evidence")
            else ""
        ),
        "notes": notes_panel(request, AdminNote.TargetType.DISPUTE, dispute.pk),
        "queue_url": admin_url(
            request, "admin_console:disputes", preserve_query=DISPUTE_QUEUE_QUERY
        ),
    }


def _dispute_money(dispute):
    if not hasattr(dispute.deal, "terms"):
        return None
    with transaction.atomic():
        aggregate = lock_deal_aggregate(dispute.deal_id)
        return read_deal_money(aggregate.deal)


@capability_required("view_disputes")
def dispute_detail(request, pk: int):
    dispute = get_object_or_404(
        _dispute_queryset()
        .select_related(*(
            f"deal__delivery_request__{end}_{part}"
            for end in ("pickup", "delivery")
            for part in ("place__country", "place__parent", "location")
        ))
        .prefetch_related(
            Prefetch("events", queryset=DisputeEvent.objects.select_related("actor")),
        ),
        pk=pk,
    )
    status_form = DisputeStatusForm(
        initial={"status": dispute.status}, auto_id="id_status_%s"
    )
    resolution_form = DisputeResolutionForm()
    preview = None
    if request.method == "POST":
        action = request.POST.get("action")
        if request.user.pk in (dispute.deal.sender_id, dispute.deal.traveler_id):
            raise PermissionDenied("You cannot decide a case about your own account.")
        if action == "status":
            if not has_admin_permission(request.user, "manage_disputes"):
                raise PermissionDenied("Dispute management permission is required.")
            status_form = DisputeStatusForm(request.POST, auto_id="id_status_%s")
            if status_form.is_valid():
                try:
                    _, changed = staff_actions.change_dispute_status(
                        actor=request.user,
                        dispute_id=dispute.pk,
                        status=status_form.cleaned_data["status"],
                        note=status_form.cleaned_data["note"],
                    )
                    if changed:
                        messages.success(
                            request,
                            "Dispute review state updated and audited. Continue in Resolution.",
                        )
                    else:
                        messages.info(
                            request,
                            "This dispute is already in that review state. No change was made.",
                        )
                    return admin_redirect(
                        request,
                        "admin_console:dispute-detail",
                        route_kwargs={"pk": dispute.pk},
                        fragment="st-dispute-resolution",
                        preserve_query=DISPUTE_QUEUE_QUERY,
                    )
                except Exception as exc:  # domain errors are sanitized for the operator
                    _operation_error(request, "Dispute state update", exc)
                    dispute.refresh_from_db()
        elif action in ("preview-resolution", "confirm-resolution"):
            if not has_admin_permission(request.user, "resolve_disputes"):
                raise PermissionDenied("Dispute resolution permission is required.")
            resolution_form = DisputeResolutionForm(request.POST)
            if resolution_form.is_valid():
                values = resolution_form.service_values()
                try:
                    if action == "preview-resolution":
                        preview = preview_dispute_resolution(
                            dispute_id=dispute.pk,
                            resolution=values["resolution"],
                            sender_refund_eur_cents=values["sender_refund_eur_cents"],
                            traveler_payout_eur_cents=values[
                                "traveler_payout_eur_cents"
                            ],
                        )
                    elif request.POST.get("confirm_resolution") == "yes":
                        _, changed = staff_actions.resolve_dispute(
                            actor=request.user, dispute_id=dispute.pk, **values
                        )
                        if changed:
                            messages.success(
                                request,
                                "Dispute resolved and settlement audited. Review the result and financial ledger.",
                            )
                        else:
                            messages.info(
                                request,
                                "This dispute was already resolved with the same decision. No change was made.",
                            )
                        return admin_redirect(
                            request,
                            "admin_console:dispute-detail",
                            route_kwargs={"pk": dispute.pk},
                            fragment="st-dispute-resolution",
                            preserve_query=DISPUTE_QUEUE_QUERY,
                        )
                    else:
                        messages.error(
                            request,
                            "Confirm the financial consequence before resolving.",
                        )
                except Exception as exc:
                    _operation_error(request, "Dispute resolution", exc)
                    dispute.refresh_from_db()
    return _render(
        request,
        "admin/console/dispute_detail.html",
        _dispute_context(
            request,
            dispute,
            status_form=status_form,
            resolution_form=resolution_form,
            preview=preview,
        ),
    )


@capability_required("view_disputes")
def dispute_evidence(request, pk: int, evidence_id: int):
    if not has_admin_permission(request.user, "view_evidence"):
        raise PermissionDenied("Private evidence access is required.")
    evidence = get_object_or_404(DisputeEvidence, pk=evidence_id, dispute_id=pk)
    try:
        url = evidence_download_url(
            evidence_id=evidence.pk,
            actor_id=request.user.pk,
            is_staff=True,
        )
    except DisputeError as exc:
        _operation_error(request, "Evidence access", exc)
        return admin_redirect(
            request,
            "admin_console:dispute-detail",
            route_kwargs={"pk": pk},
            fragment="st-dispute-evidence",
            preserve_query=DISPUTE_QUEUE_QUERY,
        )
    record_admin_action(
        actor=request.user,
        action="dispute.evidence_viewed",
        reason="Review dispute evidence",
        target=evidence,
        metadata={"kind": evidence.kind, "content_type": evidence.content_type},
    )
    response = HttpResponseRedirect(url)
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response


def _finance_mode(request):
    from .finance_dashboard import default_mode
    from .finance_dashboard_labels import MODES

    if len(request.GET.getlist("mode")) > 1:
        raise SuspiciousOperation("Repeated financial environment.")
    mode = request.GET.get("mode") or default_mode()
    if mode not in MODES:
        raise SuspiciousOperation("Invalid financial environment.")
    return mode


def _finance_scope(queryset, request):
    mode = _finance_mode(request)
    return queryset.filter(provider_mode=mode)


def _finance_filters(request):
    from .finance_dashboard_labels import MODES

    return (
        {
            "name": "mode",
            "label": "Environment",
            "all_label": "Select a valid environment",
            "choices": tuple(MODES.items()),
            "current": _finance_mode(request) or "",
        },
    )


def _finance_can_act(request, mode):
    from .finance_dashboard import default_mode

    return mode == default_mode() and _finance_mode(request) == mode


def _require_finance_mode(request, mode):
    if not _finance_can_act(request, mode):
        raise PermissionDenied(
            "This financial environment is read-only in the console."
        )


FINANCE_QUEUE_QUERY = {
    "q": bounded_query_text,
    "status": frozenset(
        (
            *PaymentAttempt.Status.values,
            *PaymentRefund.Status.values,
            *Payout.Status.values,
        )
    ),
    "mode": frozenset(("test", "live", "legacy_unknown")),
    "attention": frozenset({"1"}),
    "group": frozenset({"open", "ended", "provider"}),
    "manual": frozenset({"1"}),
    "unresolved": frozenset({"1"}),
    "page": positive_page,
}


#: The list's tabs: the words staff use, and the address that shows each.
PAYMENT_TABS = (
    ("All", {}),
    ("To check", {"attention": "1"}),
    ("Paid", {"status": "succeeded"}),
    ("Not finished", {"group": "open"}),
    ("Failed", {"status": "failed"}),
    ("Expired or cancelled", {"group": "ended"}),
)
PAYMENT_GROUPS = {"open": PaymentAttempt.OPEN_STATUSES, "ended": ("expired", "cancelled")}
PAYMENT_WORDS = {
    "checkout_pending": "Payment page open",
    "processing": "Being processed",
    "succeeded": "Paid",
}


def _payment_word(attempt) -> str:
    return PAYMENT_WORDS.get(attempt.status, attempt.get_status_display())


def _payment_parcel(order):
    if order.delivery_request_id:
        return order.delivery_request
    return order.deal.delivery_request if order.deal_id else None


def _parcel_name(parcel) -> str:
    return (parcel.title or parcel.get_category_display()) if parcel else ""


def _payer_name(attempt) -> str:
    return display_name(attempt.payer) if attempt.payer_id else "Guest payer"


def _payment_url(request, attempt, route: str = "admin_console:payment-detail") -> str:
    return admin_url(
        request, route, route_kwargs={"pk": attempt.pk}, preserve_query=FINANCE_QUEUE_QUERY
    )


def _payment_next(request, to_check: list[int]) -> dict | None:
    """The oldest payment that waits for a decision, over the list."""

    if not to_check:
        return None
    first = PaymentAttempt.objects.select_related("order", "payer").get(pk=to_check[0])
    held = PaymentAttempt.objects.filter(HELD_PAYMENT, pk=first.pk).exists()
    name = _payer_name(first) if first.payer_id else "a guest payer"
    return next_step(
        "card",
        f"Check one payment from {name}"
        if len(to_check) == 1
        else f"{len(to_check)} payments need a decision, the oldest from {name}",
        "The provider reported a payment that could not be verified. "
        "The order takes no new payment until you decide."
        if held
        else "Check the linked refunds and provider state before resolving the unapplied capture.",
        ("Check it", _payment_url(request, first)),
    )


@capability_required("view_payment_attempts", "view_payment_orders")
def payments(request):
    queryset = PaymentAttempt.objects.select_related(
        "order__owner",
        "order__delivery_request",
        "order__deal__delivery_request",
        "payer",
    ).order_by("-created_at")
    queryset = _finance_scope(queryset, request)
    # The tabs count the whole environment, whatever is searched for.
    by_status = dict(queryset.order_by().values_list("status").annotate(Count("pk")))
    to_check = list(
        payment_attention_queryset(queryset).order_by("created_at").values_list("pk", flat=True)
    )
    attention = request.GET.get("attention") == "1"
    group = "" if attention else request.GET.get("group", "")
    if attention:
        queryset = payment_attention_queryset(queryset)
    else:
        queryset = _filter_choice(queryset, request)
        if group:
            queryset = queryset.filter(status__in=PAYMENT_GROUPS.get(group, ()))
    queryset = _search(
        queryset,
        request,
        (
            "order__public_reference",
            "payer__email",
            "guest_email",
            "provider_payment_id",
        ),
        tracking_paths=tracking_search.ATTEMPT,
    )
    page_obj = _page(request, queryset)
    needs = set(to_check)
    rows = []
    for attempt in page_obj.object_list:
        order = attempt.order
        parcel = _payment_parcel(order)
        email = attempt.payer.email if attempt.payer_id else attempt.guest_email
        name = _parcel_name(parcel) or f"Payment {attempt.pk}"
        # Only a payment for something else than the parcel itself says what it is for.
        if order.purpose != PaymentOrder.Purpose.POSTING_DEPOSIT:
            name += f", {PURPOSES.get(order.purpose, order.get_purpose_display()).lower()}"
        dzd = (
            format_minor_amount(
                attempt.provider_amount_minor,
                attempt.provider_amount_exponent,
                attempt.payment_currency,
            )
            if attempt.payment_currency != "EUR"
            else ""
        )
        rows.append(
            {
                "cells": (
                    lead_cell(
                        name,
                        order.tracking_number,
                        href=_payment_url(request, attempt),
                        icon=parcel_icon(parcel),
                        aria_label=f"Review payment attempt {attempt.pk}",
                    ),
                    text_cell(
                        _payer_name(attempt),
                        ", ".join(filter(None, (
                            f"Through {provider_word(attempt.provider, in_sentence=True)}", email
                        ))),
                        href=_person_link(request, attempt.payer),
                    ),
                    {**money_cell(order.amount_eur_cents), "css": "r k"},
                    {
                        **money_cell(attempt.amount_eur_cents, f"{dzd} at the provider" if dzd else ""),
                        "css": "r k",
                    },
                    status_cell(
                        "needs_review" if attempt.pk in needs else attempt.status,
                        "Needs finance review" if attempt.pk in needs else _payment_word(attempt),
                        attempt.provider_payment_id or attempt.provider_session_id,
                    ),
                    datetime_cell(attempt.updated_at),
                )
            }
        )
    chosen = {key: request.GET[key] for key in ("attention", "status", "group") if request.GET.get(key)}
    kept = {key: request.GET[key] for key in ("q", "mode") if request.GET.get(key)}
    counts = (
        sum(by_status.values()),
        len(to_check),
        by_status.get("succeeded", 0),
        sum(by_status.get(state, 0) for state in PAYMENT_GROUPS["open"]),
        by_status.get("failed", 0),
        sum(by_status.get(state, 0) for state in PAYMENT_GROUPS["ended"]),
    )
    return _table(
        request,
        title="Payments",
        description="Every time a sender tried to pay, newest first.",
        columns=("Parcel", "Paid by", "Order expects", "This try", "State", "Updated"),
        rows=rows,
        page_obj=page_obj,
        empty_title="No payments require attention" if attention else "No payments found",
        empty_text="No payment attempt matches this view.",
        filter_choices=tuple(
            (value, PAYMENT_WORDS.get(value, label))
            for value, label in PaymentAttempt.Status.choices
        ),
        extra_filters=_finance_filters(request),
        search_placeholder="Tracking number, payer or reference",
        tabs=[
            {
                "label": label,
                "count": count,
                "current": params == chosen,
                "url": "?" + urlencode({**params, **kept}),
            }
            for (label, params), count in zip(PAYMENT_TABS, counts)
        ],
        kept=("attention", "group"),
        template="admin/console/payments.html",
        context={"next": _payment_next(request, to_check)},
    )


def _finance_related(request, *, order=None, deal=None, person=None):
    """Link only to console pages this operator can open."""
    links = []
    if order is not None:
        deal = order.deal if order.deal_id else None
        parcel = order.delivery_request if order.delivery_request_id else (
            deal.delivery_request if deal else None
        )
    else:
        parcel = deal.delivery_request if deal else None
    if deal and has_admin_permission(request.user, "view_deals"):
        links.append(("Delivery", reverse("admin_console:deal-detail", args=(deal.pk,))))
    if parcel and has_admin_permission(request.user, "view_requests"):
        links.append(("Parcel", reverse("admin_console:request-detail", args=(parcel.pk,))))
    if person and (url := _person_link(request, person)):
        links.append(("Person profile", url))
    return links


def _payment(pk: int) -> PaymentAttempt:
    return get_object_or_404(
        PaymentAttempt.objects.select_related(
            "order__delivery_request",
            "order__deal__delivery_request",
            "payer",
            "operational_resolved_by",
        ),
        pk=pk,
    )


def _resolution_form(data, attempt, held: bool):
    if not held:
        return PaymentAttentionResolutionForm(data)
    form = PaymentDispositionForm(
        data,
        initial={"failure_code": attempt.failure_code},
        returned_only=attempt.failure_code == PAID_AFTER_DISPOSITION,
    )
    unit = "EUR cents" if attempt.payment_currency == "EUR" else "DZD"
    form.fields["returned_amount_minor"].label = f"Amount returned in {unit} (if returned)"
    return form


def _card_amount(charge) -> str:
    return format_local(charge.charged_minor, charge.charged_currency, "en")


def _render_payment(request, attempt, *, panel: str = "", form=None):
    """The page of one payment. ``panel`` names the action whose own address was asked for
    (``reconcile`` or ``resolve``); ``form`` is its form, bound after a refusal."""

    order = attempt.order
    is_actionable = payment_attention_queryset(
        PaymentAttempt.objects.filter(pk=attempt.pk)
    ).exists()
    held = PaymentAttempt.objects.filter(HELD_PAYMENT, pk=attempt.pk).exists()
    if attempt.operational_resolution:
        state = attempt.get_operational_resolution_display()
        state_code = attempt.operational_resolution
    elif is_actionable:
        state, state_code = "Needs finance review", "needs_review"
    else:
        state, state_code = _payment_word(attempt), attempt.status
    acting = _finance_can_act(request, attempt.provider_mode)
    reconciling = acting and has_admin_permission(request.user, "reconcile_finance")
    reconcile_form = resolve_form = None
    if panel == "reconcile":
        reconcile_form = form
    elif reconciling and (
        attempt.status != PaymentAttempt.Status.SUCCEEDED or attempt.is_unapplied
    ):
        # Its own ids: the resolution form on the same page also has a reason and a tick.
        reconcile_form = PaymentReconcileForm(auto_id="reconcile_%s")
    if panel == "resolve":
        resolve_form = form
    elif reconciling and is_actionable:
        resolve_form = _resolution_form(None, attempt, held)

    refund_url = refund_refused = ""
    if acting and has_admin_permission(request.user, "issue_refunds") and refund_offered(attempt):
        refund_refused = refund_refusal(request.user, attempt)
        if not refund_refused:
            refund_url = admin_url(
                request,
                "admin_console:refund-new",
                route_kwargs={"attempt_id": attempt.pk},
                preserve_query=FINANCE_QUEUE_QUERY,
            )
    refunds = []
    if any(has_admin_permission(request.user, cap) for cap in
           ("issue_refunds", "settle_manual_refunds")):
        refunds = [
            linked_row(
                "refund",
                f"Refund {refund.pk}",
                refund.get_status_display() + (
                    f", {_card_amount(refund)} to the card"
                    if (
                        refund.charged_currency
                        and refund.settled_by_id is None
                        and not refund.requires_manual_action
                        and refund.provider_status != "by_hand"
                    )
                    else ""
                ),
                admin_url(request, "admin_console:refund-detail",
                          route_kwargs={"pk": refund.pk}, preserve_query=FINANCE_QUEUE_QUERY),
                end=format_minor_amount(
                    refund.provider_amount_minor,
                    attempt.provider_amount_exponent,
                    attempt.payment_currency,
                ),
            )
            for refund in attempt.refunds.filter(provider_mode=attempt.provider_mode).order_by("-created_at")
        ]
    attempts = list(
        order.attempts.filter(provider_mode=attempt.provider_mode).order_by("-created_at")
    )
    tries = [
        linked_row(
            "card",
            _payment_word(other),
            f"{when(other.created_at)}, through {provider_word(other.provider, in_sentence=True)}"
            + (", this page" if other.pk == attempt.pk else ""),
            "" if other.pk == attempt.pk else _payment_url(request, other),
            end=format_eur(other.amount_eur_cents),
        )
        for other in attempts
    ] if len(attempts) > 1 else []

    parcel = _payment_parcel(order)
    related = _finance_related(request, order=order, person=attempt.payer)
    if attempt.payer_id:
        payer_row = person_item(request, attempt.payer, "Payer")
    else:
        payer_row = linked_row("person", "Guest payer", attempt.guest_email or "Email unavailable")
    linked = [payer_row] + [
        linked_row(
            "box" if label == "Delivery" else parcel_icon(parcel),
            label,
            _parcel_name(parcel),
            url,
        )
        for label, url in related
        if label != "Person profile"
    ]

    dzd = attempt.payment_currency != "EUR"
    facts = [
        ("Order expects", format_eur(order.amount_eur_cents)),
        ("This try", format_eur(attempt.amount_eur_cents)),
        ("Provider amount", format_minor_amount(
            attempt.provider_amount_minor, attempt.provider_amount_exponent, attempt.payment_currency
        )),
        ("Paid by", _payer_name(attempt)),
        ("Provider", provider_word(attempt.provider)),
        ("Capture state", attempt.get_status_display()),
        ("Order paid so far", format_eur(order.paid_eur_cents)),
        ("Order refunded so far", format_eur(order.refunded_eur_cents)),
        ("Order", f"{PURPOSES.get(order.purpose, order.get_purpose_display())}, "
                  f"{order.get_status_display().lower()}"),
    ]
    if attempt.charged_currency:
        facts.insert(3, ("Charged to the card", _card_amount(attempt)))
    if dzd and attempt.fx_rate_micros:
        facts.insert(3, ("Rate", f"{format_rate(attempt.fx_rate_micros)} DZD per euro"))

    if held and is_actionable:
        next_ = next_step("alert", "Decide what became of this payment",
                          "Check the provider for a debit before closing this held payment.")
    elif attempt.is_unapplied and is_actionable:
        next_ = next_step("alert", "Check the money that matched no order",
                          "Check the linked refunds and provider state before resolving the unapplied capture.")
    elif is_actionable:
        next_ = next_step("alert", "Review this payment", "Review the provider state.")
    else:
        next_ = next_step("done", "Nothing to decide",
                          "This payment has no outstanding finance decision.", waiting=True)

    return _render(
        request,
        "admin/console/payment_detail.html",
        {
            "title": f"{format_eur(attempt.amount_eur_cents)} from "
                     + (_payer_name(attempt) if attempt.payer_id else "a guest payer"),
            "attempt": attempt,
            "provider": provider_word(attempt.provider, in_sentence=True),
            "tracking_number": order.tracking_number,
            "parcel_name": _parcel_name(parcel),
            "purpose": PURPOSES.get(order.purpose, order.get_purpose_display()),
            "state": state,
            "state_tone": tone_for(state_code),
            "next": next_,
            "facts": facts,
            # The provider's own words about a payment that could not be verified.
            "reported": attempt.failure_message if held else "",
            "tries": tries,
            "refunds": refunds,
            "refund_url": refund_url,
            "refund_refused": refund_refused,
            "related_links": related,
            "linked": linked,
            "details": (
                ("Failure category", attempt.failure_code or "None"),
                ("Provider reference", attempt.provider_payment_id
                 or attempt.provider_session_id or "Not assigned"),
                ("Order reference", str(order.public_reference)),
                ("Attention reason", attempt.failure_code or ("Held payment" if held else "Unapplied capture"))
                if is_actionable else ("Attention state", "Historical / clear"),
                ("Unapplied capture", "Yes" if attempt.is_unapplied else "No"),
                ("Resolution reason", attempt.operational_resolution_reason or "Not resolved"),
                ("Resolved by", attempt.operational_resolved_by.get_username()
                 if attempt.operational_resolved_by_id else "Not resolved"),
                ("Resolved at", when(attempt.operational_resolved_at)
                 if attempt.operational_resolved_at else "Not resolved"),
            ),
            "held": held,
            "panel": panel,
            "reconcile_form": reconcile_form,
            "resolve_form": resolve_form,
            "reconcile_url": _payment_url(request, attempt, "admin_console:payment-reconcile"),
            "resolve_url": _payment_url(request, attempt, "admin_console:payment-resolve"),
            "detail_url": _payment_url(request, attempt),
            "back_url": admin_url(
                request, "admin_console:payments", preserve_query=FINANCE_QUEUE_QUERY
            ),
            "environment": attempt.provider_mode,
            "read_only": not acting,
        },
    )


@capability_required("view_payment_attempts", "view_payment_orders")
def payment_detail(request, pk: int):
    return _render_payment(request, _payment(pk))


@capability_required("view_payment_attempts", "view_payment_orders")
@capability_required("reconcile_finance")
def payment_reconcile(request, pk: int):
    attempt = _payment(pk)
    _require_finance_mode(request, attempt.provider_mode)
    form = PaymentReconcileForm(request.POST or None, auto_id="reconcile_%s")
    if request.method == "POST" and form.is_valid():
        try:
            with transaction.atomic():
                job, recovery_kind = queue_payment_reconciliation(attempt_id=attempt.pk)
                record_admin_action(
                    actor=request.user,
                    action="payment.reconciliation_queued",
                    target=attempt,
                    after={"job_id": job.pk, "recovery_kind": recovery_kind},
                    reason=form.cleaned_data["reason"],
                )
            messages.success(
                request,
                "Reconciliation was queued through the existing idempotent handler.",
            )
            return admin_redirect(
                request,
                "admin_console:payment-detail",
                route_kwargs={"pk": attempt.pk},
                preserve_query=FINANCE_QUEUE_QUERY,
            )
        except Exception as exc:
            _operation_error(request, "Payment reconciliation", exc)
    return _render_payment(request, attempt, panel="reconcile", form=form)


@capability_required("view_payment_attempts", "view_payment_orders")
@capability_required("reconcile_finance")
def payment_resolve(request, pk: int):
    attempt = _payment(pk)
    _require_finance_mode(request, attempt.provider_mode)
    held = PaymentAttempt.objects.filter(HELD_PAYMENT, pk=attempt.pk).exists()
    form = _resolution_form(request.POST or None, attempt, held)
    if request.method == "POST" and form.is_valid():
        try:
            # One transaction: the attempt's row lock, the decision and its
            # audit row (G1).
            with transaction.atomic():
                locked = PaymentAttempt.objects.select_for_update(no_key=True).get(
                    pk=attempt.pk
                )
                before = {
                    "status": locked.status,
                    # Not "failure_code": the audit log redacts keys naming a code.
                    "failure": locked.failure_code,
                    "is_unapplied": locked.is_unapplied,
                    "operational_resolution": locked.operational_resolution,
                    "provider_payment_id": locked.provider_payment_id,
                }
                resolved = resolve_payment_attention(
                    attempt_id=attempt.pk,
                    actor_id=request.user.pk,
                    resolution=form.cleaned_data["resolution"],
                    reason=form.cleaned_data["reason"],
                    failure_code=form.cleaned_data.get("failure_code", ""),
                    provider_reference=form.cleaned_data.get("provider_reference", ""),
                    return_reference=form.cleaned_data.get("return_reference", ""),
                    returned_amount_minor=form.cleaned_data.get(
                        "returned_amount_minor"
                    ),
                )
                record_admin_action(
                    actor=request.user,
                    action="payment.hold_closed"
                    if held
                    else "payment.attention_resolved",
                    target=resolved,
                    before=before,
                    after={
                        "operational_resolution": resolved.operational_resolution,
                        "provider_payment_id": resolved.provider_payment_id,
                        "return_reference": resolved.operational_return_reference,
                        "returned_amount_minor": resolved.operational_returned_amount_minor,
                    },
                    reason=form.cleaned_data["reason"],
                )
            messages.success(
                request,
                "The held payment was closed; the order can take a payment again."
                if held
                else "The attention item was archived; financial history was retained.",
            )
            return admin_redirect(
                request,
                "admin_console:payment-detail",
                route_kwargs={"pk": attempt.pk},
                preserve_query=FINANCE_QUEUE_QUERY,
            )
        except Exception as exc:
            _operation_error(request, "Payment attention resolution", exc)
    return _render_payment(request, attempt, panel="resolve", form=form)


def refund_offered(attempt: PaymentAttempt) -> bool:
    """A captured payment some order took: the payment page offers "Request
    refund" (and the AI helper may prepare one)."""

    return attempt.status == PaymentAttempt.Status.SUCCEEDED and not attempt.is_unapplied


def refund_refusal(user, attempt: PaymentAttempt) -> str:
    """Why the server would refuse every refund of this payment by this person, "" if it
    would not. `request_refund` decides again under its locks; one cent asks whether
    anything at all can go back."""

    try:
        refuse_own_payment(user.pk, attempt)
    except PermissionDenied as exc:
        return str(exc)
    refusal = (
        awaiting_approval_refusal(attempt)
        or refund_capacity_refusal(attempt, 1)
        or deal_backing_refusal(attempt, 1)
    )
    return str(refusal) if refusal else ""


@capability_required("issue_refunds")
def refund_request(request, attempt_id: int):
    attempt = get_object_or_404(
        PaymentAttempt.objects.select_related(
            "order__owner",
            "order__delivery_request",
            "order__deal__delivery_request",
            "payer",
        ),
        pk=attempt_id,
    )
    _require_finance_mode(request, attempt.provider_mode)
    form = RefundRequestForm(
        request.POST or None,
        initial={"amount_eur": decimal_eur(attempt.amount_eur_cents)},
    )
    if request.method == "POST" and form.is_valid():
        try:
            refund = staff_actions.request_refund(
                actor=request.user,
                attempt_id=attempt.pk,
                amount_eur_cents=form.amount_eur_cents(),
                reason=form.cleaned_data["reason"],
                idempotency_key=form.cleaned_data["request_id"],
            )
            messages.success(request, "The refund request is recorded and audited.")
            return admin_redirect(
                request,
                "admin_console:refund-detail",
                route_kwargs={"pk": refund.pk},
                preserve_query=FINANCE_QUEUE_QUERY,
            )
        except Exception as exc:
            _operation_error(request, "Refund request", exc)
    order = attempt.order
    parcel = _payment_parcel(order)
    may_open = any(
        has_admin_permission(request.user, cap)
        for cap in ("view_payment_attempts", "view_payment_orders")
    )
    linked = [
        linked_row(
            "card",
            "Payment",
            f"{format_eur(attempt.amount_eur_cents)}, {_payment_word(attempt).lower()}",
            _payment_url(request, attempt) if may_open else "",
        )
    ]
    if parcel:
        linked.append(
            record_item(
                request, "view_requests", parcel_icon(parcel), "Parcel",
                _parcel_name(parcel), "request-detail", parcel.pk,
            )
        )
    return _render(
        request,
        "admin/console/refund_new.html",
        {
            "title": "New refund",
            "tracking_number": order.tracking_number,
            "parcel_name": _parcel_name(parcel),
            "environment": attempt.provider_mode,
            # The page stops offering what `request_refund` would refuse.
            "refused": refund_refusal(request.user, attempt)
            if refund_offered(attempt)
            else "",
            "facts": (
                ("Paid by", _payer_name(attempt)),
                ("Amount", format_eur(attempt.amount_eur_cents)),
                ("Provider amount", format_minor_amount(
                    attempt.provider_amount_minor,
                    attempt.provider_amount_exponent,
                    attempt.payment_currency,
                )),
                ("Provider", provider_word(attempt.provider)),
                ("Capture state", attempt.get_status_display()),
                ("Order refunded so far", format_eur(order.refunded_eur_cents)),
            ),
            "linked": linked,
            "form": form,
            "back_url": admin_url(
                request, "admin_console:payments", preserve_query=FINANCE_QUEUE_QUERY
            ),
        },
    )


#: The list's tabs, as on Payments.
REFUND_TABS = (
    ("All", {}),
    ("Needs attention", {"manual": "1"}),
    ("With the provider", {"group": "provider"}),
    ("Returned", {"status": "succeeded"}),
    ("Failed", {"status": "failed"}),
)
REFUND_WORDS = {"succeeded": "Returned"}
OPEN_REFUNDS = (PaymentRefund.Status.PENDING, PaymentRefund.Status.PROCESSING)


def _refund_url(request, refund) -> str:
    return admin_url(
        request, "admin_console:refund-detail",
        route_kwargs={"pk": refund.pk}, preserve_query=FINANCE_QUEUE_QUERY,
    )


def _refund_list_label(refund: PaymentRefund) -> str:
    if refund.status == PaymentRefund.Status.SUCCEEDED:
        return "Paid by hand" if refund.settled_by_id else "Automatic"
    if refund.status == PaymentRefund.Status.FAILED:
        return "Failed"
    refusal = manual_refund_settlement_refusal(refund)
    if refusal is None:
        return "Ready to settle by hand"
    code = refusal[0]
    if code == "taken_back_by_bank":
        return "Disputed at bank"
    if code == "take_over_required":
        return "Card refund refused"
    if refund.requires_manual_action:
        return "Waiting for card company"
    return "Automatic"


def _refund_next(request, by_hand) -> dict | None:
    """The oldest refund needing attention, over the list."""

    count = by_hand.count()
    if not count:
        return None
    first = by_hand.select_related("attempt__payer").order_by("created_at").first()
    name = _payer_name(first.attempt) if first.attempt.payer_id else "a guest payer"
    amount = format_eur(first.amount_eur_cents)
    refusal = manual_refund_settlement_refusal(first)
    refusal_code = refusal[0] if refusal else ""
    if count == 1:
        if refusal is None:
            heading = f"Send {amount} back to {name}"
            detail = f"{first.failure_message or 'The system could not return this money.'} Asked {when(first.created_at)}."
        elif refusal_code == "take_over_required":
            heading = f"Check the refused {amount} refund to {name}"
            detail = f"The card refund was refused. Wassla tries again every few hours. Asked {when(first.created_at)}."
        elif refusal_code == "taken_back_by_bank":
            heading = f"Check the disputed {amount} refund to {name}"
            detail = f"The payer's bank opened a dispute on this payment. Do not send this money. Asked {when(first.created_at)}."
        else:
            heading = f"Check the {amount} refund to {name}"
            detail = f"Do not send this money yet. The card refund may still arrive. Asked {when(first.created_at)}."
    else:
        heading = f"{count} refunds need attention, the oldest {amount} to {name}"
        if refusal is None:
            detail = f"{first.failure_message or 'The system could not return this money.'} Asked {when(first.created_at)}."
        else:
            detail = f"Open each refund to check whether it may be settled by hand or is still waiting for the provider. Oldest asked {when(first.created_at)}."
    return next_step(
        "refund",
        heading,
        detail,
        ("Open the refund", _refund_url(request, first)),
    )


@capability_required("issue_refunds", "settle_manual_refunds")
def refunds(request):
    queryset = PaymentRefund.objects.select_related(
        "order__owner",
        "order__delivery_request",
        "order__deal__delivery_request",
        "attempt__payer",
    ).order_by("-created_at")
    queryset = _finance_scope(queryset, request)
    # The tabs count the whole environment, whatever is searched for.
    by_state = {
        (row["status"], row["requires_manual_action"]): row["n"]
        for row in queryset.order_by()
        .values("status", "requires_manual_action")
        .annotate(n=Count("pk"))
    }
    by_hand = queryset.filter(requires_manual_action=True, status__in=OPEN_REFUNDS)
    queryset = _filter_choice(queryset, request)
    queryset = _search(queryset, request, (), tracking_paths=tracking_search.REFUND)
    manual = request.GET.get("manual") == "1"
    if manual:
        queryset = queryset.filter(requires_manual_action=True, status__in=OPEN_REFUNDS)
    group = request.GET.get("group", "")
    if group:
        queryset = (
            queryset.filter(requires_manual_action=False, status__in=OPEN_REFUNDS)
            if group == "provider"
            else queryset.none()
        )
    page_obj = _page(
        request, queryset.prefetch_related("attempt__providerdispute_set")
    )
    rows = []
    for refund in page_obj.object_list:
        order, attempt = refund.order, refund.attempt
        parcel = _payment_parcel(order)
        returned = (
            refund.amount_eur_cents
            if refund.status == PaymentRefund.Status.SUCCEEDED
            else None
        )
        rows.append(
            {
                "cells": (
                    lead_cell(
                        _parcel_name(parcel) or f"Refund {refund.pk}",
                        order.tracking_number,
                        href=_refund_url(request, refund),
                        icon=parcel_icon(parcel),
                        aria_label=f"Open refund {refund.pk}",
                    ),
                    text_cell(
                        _payer_name(attempt),
                        f"Paid through {provider_word(refund.provider, in_sentence=True)}",
                        href=_person_link(request, attempt.payer),
                    ),
                    {**money_cell(refund.amount_eur_cents), "css": "r k"},
                    {
                        **money_cell(
                            returned,
                            _refund_list_label(refund),
                        ),
                        "css": "r k",
                    },
                    status_cell(
                        refund.status,
                        REFUND_WORDS.get(refund.status, refund.get_status_display()),
                        refund.get_reason_display(),
                    ),
                    datetime_cell(refund.created_at),
                )
            }
        )
    chosen = {key: request.GET[key] for key in ("manual", "status", "group") if request.GET.get(key)}
    kept = {key: request.GET[key] for key in ("q", "mode") if request.GET.get(key)}
    counts = (
        sum(by_state.values()),
        sum(by_state.get((state, True), 0) for state in OPEN_REFUNDS),
        sum(by_state.get((state, False), 0) for state in OPEN_REFUNDS),
        by_state.get(("succeeded", False), 0) + by_state.get(("succeeded", True), 0),
        by_state.get(("failed", False), 0) + by_state.get(("failed", True), 0),
    )
    return _table(
        request,
        title="Refunds",
        description="Money going back to senders.",
        columns=("Parcel", "Goes back to", "Asked", "Returned", "State", "Asked on"),
        rows=rows,
        page_obj=page_obj,
        empty_title="No refunds requiring action" if manual else "No refunds found",
        empty_text="No money is waiting to go back to a Sender.",
        filter_choices=tuple(
            (value, REFUND_WORDS.get(value, label))
            for value, label in PaymentRefund.Status.choices
        ),
        extra_filters=_finance_filters(request),
        search_placeholder="Tracking number",
        tabs=[
            {
                "label": label,
                "count": count,
                "current": params == chosen,
                "url": "?" + urlencode({**params, **kept}),
            }
            for (label, params), count in zip(REFUND_TABS, counts)
        ],
        kept=("manual", "group"),
        template="admin/console/payments.html",
        context={"next": _refund_next(request, by_hand)},
    )


@capability_required("issue_refunds", "settle_manual_refunds")
def refund_detail(request, pk: int):
    refund = get_object_or_404(
        PaymentRefund.objects.select_related(
            "order__owner",
            "order__delivery_request",
            "order__deal__delivery_request",
            "attempt",
            "requested_by",
            "settled_by",
        ),
        pk=pk,
    )
    mode_matches = refund.provider_mode == refund.attempt.provider_mode
    post_action = request.POST.get("action", "settle") if request.method == "POST" else ""
    form = ManualRefundForm(request.POST if post_action == "settle" else None)
    take_form = TakeRefundByHandForm(
        request.POST if post_action == "take_by_hand" else None
    )
    unit = "EUR cents" if refund.attempt.payment_currency == "EUR" else "DZD"
    form.fields["settled_amount_minor"].label = f"Amount sent in {unit}"
    if request.method == "POST":
        if not mode_matches:
            raise PermissionDenied("Refund and payment environments do not match.")
        _require_finance_mode(request, refund.provider_mode)
        if not has_admin_permission(request.user, "settle_manual_refunds"):
            raise PermissionDenied("Manual refund settlement permission is required.")
        say = done = None
        try:
            if post_action == "take_by_hand" and take_form.is_valid():
                take_refund_by_hand(
                    refund_id=refund.pk,
                    admin_actor_id=request.user.pk,
                    reason=take_form.cleaned_data["reason"],
                )
                say = messages.success
                done = "The automatic refund is stopped. Send the money, then record it here."
            elif post_action == "settle" and form.is_valid():
                updated = settle_refund_manually(
                    refund_id=refund.pk,
                    admin_actor_id=request.user.pk,
                    settled_amount_minor=form.cleaned_data["settled_amount_minor"],
                    settlement_reference=form.cleaned_data["settlement_reference"],
                    settlement_note=form.cleaned_data.get("settlement_note", ""),
                )
                say = messages.success
                done = "The manual refund evidence was recorded."
                if updated.settlement_reference != form.cleaned_data["settlement_reference"]:
                    say = messages.error
                    done = (
                        "This refund was already complete, so nothing was recorded. If you "
                        "sent the money too, the payer may have been paid twice."
                    )
        except Exception as exc:
            _operation_error(request, "Manual refund", exc)
        if done:
            say(request, done)
            return admin_redirect(
                request,
                "admin_console:refund-detail",
                route_kwargs={"pk": refund.pk},
                preserve_query=FINANCE_QUEUE_QUERY,
            )
        refund.refresh_from_db()
    attempt = refund.attempt
    parcel = _payment_parcel(refund.order)
    same_mode = attempt.provider_mode == refund.provider_mode
    payment_url = _payment_url(request, attempt) if same_mode and any(
        has_admin_permission(request.user, cap)
        for cap in ("view_payment_attempts", "view_payment_orders")
    ) else ""
    acting = mode_matches and _finance_can_act(request, refund.provider_mode)
    may_settle = has_admin_permission(request.user, "settle_manual_refunds")
    refusal = manual_refund_settlement_refusal(refund)
    refusal_code = refusal[0] if refusal else ""
    taken_back = refusal_code == "taken_back_by_bank"
    may_act = may_settle and acting and refusal is None
    may_take_over = (
        may_settle
        and acting
        and refund.status == PaymentRefund.Status.PENDING
        and refusal_code == "take_over_required"
    )
    still_waiting = (
        refund.status in OPEN_REFUNDS
        and refund.requires_manual_action
        and refusal_code in ("awaiting_provider", "provider_check_in_progress")
    )
    double_refund = refund.failure_code == "provider_refund_after_manual"
    amount_sent = format_minor_amount(
        refund.provider_amount_minor,
        attempt.provider_amount_exponent,
        attempt.payment_currency,
    )
    returned = refund.status == PaymentRefund.Status.SUCCEEDED
    if returned:
        settlement = "Returned"
    elif refund.status == PaymentRefund.Status.FAILED:
        settlement = "Failed"
    elif still_waiting:
        settlement = "Waiting for the card company"
    elif refusal_code == "take_over_required":
        settlement = "Card refund refused"
    elif refusal is None:
        settlement = "Manual settlement required"
    else:
        settlement = "Automatic"
    facts = [
        ("Payer", (attempt.payer.full_name or attempt.payer.email)
         if attempt.payer_id else f"Guest payer · {attempt.guest_email or 'Email unavailable'}"),
        ("Reason", refund.get_reason_display()),
        ("Provider", provider_word(refund.provider)),
        ("Settlement", settlement),
        ("Amount", format_eur(refund.amount_eur_cents)),
        ("Provider amount", amount_sent),
        ("Settlement state", "Returned" if returned else "Return not confirmed"),
        ("Order reference", str(refund.order.public_reference)),
    ]
    if may_settle:
        if refund.settlement_reference:
            facts.append(("Settlement reference", refund.settlement_reference))
        if refund.settled_by_id:
            facts.append(("Recorded by", str(refund.settled_by)))
        if refund.settlement_note:
            facts.append(("Settlement note", refund.settlement_note))
    if refund.succeeded_at:
        facts.append(("Returned at", when(refund.succeeded_at)))
    if refund.failure_message:
        facts.append(("What went wrong", refund.failure_message))
    related = _finance_related(request, order=refund.order, person=attempt.payer)
    linked = [linked_row("card", "Original payment", format_eur(attempt.amount_eur_cents), payment_url)] + [
        linked_row(
            {"Delivery": "box", "Person profile": "person"}.get(label, parcel_icon(parcel)),
            label,
            _payer_name(attempt) if label == "Person profile" else _parcel_name(parcel),
            url,
        )
        for label, url in related
    ]
    return _render(
        request,
        "admin/console/refund_detail.html",
        {
            "title": f"{format_eur(refund.amount_eur_cents)} back to "
            + (_payer_name(attempt) if attempt.payer_id else "a guest payer"),
            "record": refund,
            "tracking_number": refund.order.tracking_number,
            "parcel_name": _parcel_name(parcel),
            "state": REFUND_WORDS.get(refund.status, refund.get_status_display()),
            "state_tone": tone_for(refund.status),
            "facts": facts,
            "related_links": related,
            "linked": linked,
            "payment_url": payment_url,
            "refund_amount": amount_sent,
            "form": form,
            "take_form": take_form,
            "may_act": may_act,
            "may_take_over": may_take_over,
            "still_waiting": still_waiting,
            "taken_back": taken_back,
            "double_refund": double_refund,
            "read_only": not acting,
            "back_url": admin_url(
                request, "admin_console:refunds", preserve_query=FINANCE_QUEUE_QUERY
            ),
        },
    )


#: Where a payout’s money is, when the Finance control plane’s stage says more than the
#: stored status can: ``(words, tone, icon, why)``.
_STAGE_STATES = {
    "held": ("On hold", "needs", "pause", "On the account or the payment"),
    "failed_or_returned": ("Returned by the bank", "bad", "failed", "Still owed to the traveler"),
    "connected_balance_pending": ("At the Stripe account", "on", "clock", "Not yet available to pay out"),
    "connected_funds": ("At the Stripe account", "on", "clock", "Not paid yet"),
    "bank_processing": ("Bank transfer starting", "on", "clock", "Stripe is preparing it"),
    "bank_in_transit": ("Sent to the bank", "on", "clock", "Not confirmed yet"),
    "transfer_committed_or_unknown": ("Outcome not confirmed", "on", "clock", "Nothing new is sent for it"),
    "inconsistent": ("Books and payout disagree", "bad", "failed", "Check before acting"),
}


def _with_holds(payouts):
    """Each payout with its active holds, read with the page rather than once per row.

    Deal-scoped holds count too: a dispute hold is written against the Deal, and a row
    that does not show it reads as ready when it is not.
    """
    return payouts.annotate(
        payout_holds=Count("holds", filter=Q(holds__cleared_at__isnull=True), distinct=True),
        deal_holds=Count(
            "deal__finance_holds",
            filter=Q(deal__finance_holds__cleared_at__isnull=True),
            distinct=True,
        ),
    )


def _payout_how(payout) -> str:
    """How the traveler is paid, as every payout list says it."""

    if payout.method == Payout.Method.MANUAL and payout.payout_currency in ("DZD", "EUR"):
        return ("Dinar" if payout.payout_currency == "DZD" else "Euro") + ", by hand"
    if payout.method == Payout.Method.STRIPE_TRANSFER:
        return "Euro, by Stripe"
    return payout.get_method_display()


def _payout_state(payout, *, holds: int, stage: str = "") -> dict:
    """The state cell of a payout row: a word, its colour and what it waits for.

    ``stage`` is the Finance control plane’s stage of the payout, for the lists that have it:
    a dispute or a hold kept elsewhere, and the bank’s part of the money.
    """

    from .console_manual_presenter import BLOCK_REASONS, TAG_LOOKS

    status = payout.status
    manual = payout.method == Payout.Method.MANUAL and payout.payout_currency in ("DZD", "EUR")
    stripe = payout.method == Payout.Method.STRIPE_TRANSFER
    tone, icon = TAG_LOOKS.get(status, ("", "clock"))
    if stage == "disputed":
        tone, icon = "bad", "lock"
        label, why = "Frozen by a dispute", "Decide the dispute first"
    elif holds:
        tone, icon = "needs", "pause"
        label, why = "On hold", "%d active hold%s" % (holds, "s" if holds > 1 else "")
    elif stage in _STAGE_STATES:
        label, tone, icon, why = _STAGE_STATES[stage]
    elif status == Payout.Status.FROZEN:
        label, why = "Frozen by a dispute", "Decide the dispute first"
    elif status == Payout.Status.NOT_ELIGIBLE:
        deal = payout.deal
        ends = deal.protection_ends_at
        if deal.delivery_confirmed_at is None and payout.eligibility_basis in ("", "delivery_protection"):
            label, why = "Not delivered yet", ""
        elif ends and ends > timezone.now():
            label = "Protection period"
            why = f"Ends {day_in_a_sentence(ends)}, {timezone.localtime(ends):%H:%M}"
        else:
            label, why = "Waiting for release", "Not released yet"
    elif status == Payout.Status.BLOCKED or stage == "blocked":
        tone, icon = "needs", "alert"
        label = BLOCK_REASONS.get(
            payout.block_reason,
            (payout.block_reason.replace("_", " ").capitalize() or "Blocked", ""),
        )[0]
        why = "Blocked before release"
    elif status == Payout.Status.ELIGIBLE:
        label = "Ready to send" if manual else "Ready"
        why = "Nobody has claimed it" if manual else "Old manual record"
        if stripe:
            why, tone, icon = "Waiting for Stripe", "on", "clock"
    elif status == Payout.Status.SCHEDULED:
        label, why = ("Scheduled", "Waiting for Stripe") if stripe else ("Claimed", "Not started")
    elif status == Payout.Status.PROCESSING:
        label = "Being sent"
        why = "Waiting for the receipt" if manual else "With Stripe" if stripe else ""
        if manual:
            tone, icon = "needs", "alert"
    elif status == Payout.Status.SENT:
        label, why = "Sent, not confirmed", ""
    else:
        label, why = payout.get_status_display(), ""
        if status == Payout.Status.FAILED:
            why = "Needs recovery review"
    return {"primary": label, "secondary": why, "kind": "status", "tone": tone, "icon": icon}


@capability_required("view_payouts")
def payouts(request):
    scoped = _finance_scope(Payout.objects.all(), request)
    needs_person = Q(status=Payout.Status.FAILED) | Q(
        status=Payout.Status.ELIGIBLE, method=Payout.Method.MANUAL
    )
    unanswered = Q(pk__in=worklist.unresolved_payouts().values("pk"))
    view = next((key for key in ("attention", "unresolved") if request.GET.get(key) == "1"), "")
    queryset = _finance_scope(
        _with_holds(Payout.objects.select_related("traveler", "deal__delivery_request"))
        .order_by("-created_at"),
        request,
    )
    if view:
        queryset = queryset.filter(needs_person if view == "attention" else unanswered)
    else:
        queryset = _filter_choice(queryset, request)
    queryset = _search(queryset, request, (), tracking_paths=tracking_search.PAYOUT)
    page_obj = _page(request, queryset)
    rows = []
    for payout in page_obj.object_list:
        settlement = (
            format_minor_amount(payout.payout_amount_minor, 0, payout.payout_currency)
            if payout.payout_currency and payout.payout_currency != "EUR"
            else ""
        )
        number = tracking.for_deal(payout.deal)
        title = parcel_title(payout.deal.delivery_request)
        rows.append(
            {
                "cells": (
                    # The payout reference is what staff quote to a bank.
                    lead_cell(
                        payout.traveler.full_name or payout.traveler.email,
                        str(payout.public_reference)[:8],
                        href=admin_url(
                            request,
                            "admin_console:payout-detail",
                            route_kwargs={"pk": payout.pk},
                            preserve_query=FINANCE_QUEUE_QUERY,
                        ),
                        person=payout.traveler,
                    ),
                    text_cell(title or number, number if title else ""),
                    # EUR stays the larger line on the DZD rail too: the
                    # obligation is euros and always was.
                    money_cell(payout.amount_eur_cents, settlement),
                    text_cell(_payout_how(payout)),
                    _payout_state(payout, holds=payout.payout_holds + payout.deal_holds),
                    datetime_cell(payout.paid_at or payout.eligible_at),
                )
            }
        )
    keep = [(key, request.GET[key]) for key in ("mode", "q") if request.GET.get(key)]
    tabs = [
        {
            "label": label,
            "count": (scoped.filter(where) if where else scoped).count(),
            "current": view == key,
            "url": "?" + urlencode(keep + ([(key, "1")] if key else [])),
        }
        for key, label, where in (
            ("", "Every payout", None),
            ("attention", "Needs a person", needs_person),
            ("unresolved", "No answer from Stripe", unanswered),
        )
    ]
    return _table(
        request,
        title="Payouts",
        description="What Wassla owes travelers, and where each amount is now.",
        columns=("Traveler", "Parcel", "Amount", "How", "State", "Date"),
        rows=rows,
        page_obj=page_obj,
        empty_title="No payouts requiring action" if view == "attention" else "No payouts found",
        empty_text="No Traveler settlement is waiting.",
        filter_choices=tuple(Payout.Status.choices),
        extra_filters=_finance_filters(request),
        search_placeholder="Search tracking number",
        tabs=tabs,
        kept=(view,) if view else (),
        context={"tabs_class": "seg"},
    )


def _stripe_payout_panel(payout: Payout) -> dict | None:
    """Everything Finance may see about one Stripe EUR payout's execution.

    Safe references only, and deliberately complete: the canonical obligation,
    which captures support it, what left the platform, what is at the connected
    account, what the bank is doing and why anything is stopped. An operator who
    cannot see all of that ends up guessing, and guessing about a payout means
    sending money twice.
    """

    if payout.method != Payout.Method.STRIPE_TRANSFER or not payout.snapshot_version:
        return None
    from apps.finance.models import (
        PayoutProviderOperation,
        StripeDisbursementAllocation,
    )
    from apps.finance.payout_destination import masked_destination
    from apps.finance.payout_domain import active_holds, committed_exposure_cents

    version = payout.active_instruction_version
    account = version.stripe_account if version else None
    allocations = list(
        payout.funding_allocations.select_related("source_attempt__order").order_by(
            "pk"
        )
    )
    operations = list(
        PayoutProviderOperation.objects.filter(attempt__payout=payout)
        .select_related("attempt")
        .order_by("attempt__sequence", "sequence")
    )
    disbursements = list(
        StripeDisbursementAllocation.objects.filter(payout=payout)
        .select_related("disbursement")
        .order_by("pk")
    )
    holds = list(active_holds(payout).select_related("opened_by").order_by("pk"))
    from .console_manual_presenter import hold_amount_text, hold_disputes_by_ref

    disputes_by_ref = hold_disputes_by_ref(holds)
    return {
        "account_reference": masked_destination(account) if account else None,
        "account_status": account.status if account else "",
        "account_status_reason": account.status_reason if account else "",
        "account_bank_present": bool(account and account.eur_bank_present),
        "account_schedule": account.payout_schedule_interval if account else "",
        "account_checked_at": account.readiness_checked_at if account else None,
        "provider_mode": payout.provider_mode,
        "committed_exposure_eur_cents": committed_exposure_cents(payout),
        "allocations": [
            {
                "source_order": allocation.source_attempt.order.purpose,
                "charge": allocation.source_charge_id,
                "amount_eur_cents": allocation.amount_eur_cents,
                "released": hasattr(allocation, "release"),
            }
            for allocation in allocations
        ],
        "operations": [
            {
                "kind": operation.kind,
                "status": operation.status,
                "reference": operation.provider_object_id,
                "amount_eur_cents": operation.amount_minor,
                "reversed_eur_cents": operation.amount_reversed_minor,
                "failure_code": operation.failure_code,
                "first_request_at": operation.first_request_at,
                "reconciled_at": operation.reconciled_at,
            }
            for operation in operations
        ],
        "disbursements": [
            {
                "reference": row.disbursement.provider_payout_id,
                "status": row.disbursement.status,
                "amount_eur_cents": row.amount_eur_cents,
                # Set when Stripe converted the euros: what the bank is paid.
                "bank_amount": format_minor_amount(
                    row.disbursement.amount_minor, 2, row.disbursement.currency
                ) if row.disbursement.currency != "EUR" else "",
                "failure_code": row.disbursement.failure_code,
                "submitted_at": row.disbursement.submitted_at,
                "paid_at": row.disbursement.paid_at,
                "arrival_estimate": row.disbursement.arrival_estimate,
                "active": row.active,
            }
            for row in disbursements
        ],
        "holds": [
            {
                "id": hold.pk,
                "kind": hold.kind,
                "reason": hold.reason_code,
                "amount": hold_amount_text(hold, disputes_by_ref=disputes_by_ref),
                "opened_at": hold.opened_at,
                "opened_by": hold.opened_by.full_name or hold.opened_by.email if hold.opened_by else "",
                "generation": hold.generation,
            }
            for hold in holds
        ],
        "events": [
            {
                "sequence": event.sequence,
                "previous_state": event.previous_state,
                "new_state": event.new_state,
                "reason": event.reason_code,
                "occurred_at": event.occurred_at,
            }
            for event in payout.events.order_by("-sequence")[:30]
        ],
        "unresolved": any(operation.status == "unknown" for operation in operations),
    }


@capability_required("view_payouts")
def payout_evidence(request, pk: int, reference):
    """One document belonging to one manual DZD payout, authenticated and audited.

    Deliberately not a redirect to the object store the way KYC evidence is:
    payout evidence is encrypted at rest with the H1 keyring, so it is decrypted
    in process and streamed. There is no storage URL to leak and nothing here is
    cacheable.
    """

    payout = get_object_or_404(Payout, pk=pk, method="manual", snapshot_version__gt=0)
    from .console_manual_payout import manual_evidence

    return manual_evidence(request, payout, reference)


@capability_required("view_payouts")
def payout_detail(request, pk: int):
    payout = get_object_or_404(
        Payout.objects.select_related("traveler", "deal__delivery_request"), pk=pk
    )
    can_act = _finance_can_act(request, payout.provider_mode)
    if request.method == "POST":
        _require_finance_mode(request, payout.provider_mode)
    if payout.snapshot_version and payout.method == "manual":
        from .console_manual_payout import manual_detail

        return manual_detail(request, payout)
    from .console_manual_presenter import releasable_hold_ids
    from .console_payout_account import destination_review
    from .console_payout_detail import payout_page

    stripe_panel = _stripe_payout_panel(payout)
    action = request.POST.get("action", "")
    if action in ("refresh", "retry_bank", "flag", "clear_hold"):
        return _payout_recovery_action(request, payout, action)
    if request.method == "POST":
        # Nobody marks a payout as paid here: Stripe says so, or a transfer by hand
        # with its own steps (`manual_detail`).
        raise PermissionDenied("This payout has no such action.")
    # Read only where holds are listed: it costs a query.
    releasable = (
        releasable_hold_ids(request.user, payout)
        if can_act and stripe_panel and stripe_panel["holds"]
        else ()
    )
    return _render(
        request,
        "admin/console/payout_detail.html",
        {
            **payout_page(request, payout, stripe_panel, releasable),
            "record": payout,
            "payout_provider_amount": format_minor_amount(
                payout.payout_amount_minor, payout.payout_amount_exponent, payout.payout_currency
            ) if payout.payout_amount_minor is not None and payout.payout_amount_exponent is not None else "",
            "destination": destination_review(request.user, payout)
            if stripe_panel and can_act
            else None,
            "read_only": not can_act,
            "back_url": admin_url(
                request, "admin_console:payouts", preserve_query=FINANCE_QUEUE_QUERY
            ),
            "may_refresh": can_act
            and bool(stripe_panel)
            and has_admin_permission(request.user, "reconcile_finance"),
            "may_retry_bank": can_act
            and has_admin_permission(request.user, "retry_payouts")
            and request.user.pk not in (payout.traveler_id, payout.deal.sender_id)
            and bank_retry_offered(payout, stripe_panel),
            "may_flag": can_act
            and bool(stripe_panel)
            and has_admin_permission(request.user, "manage_payout_holds"),
        },
    )


def bank_retry_offered(payout: Payout, panel: dict | None) -> bool:
    """A failed Stripe bank payout with nothing in flight and no hold: the
    payout page offers "Retry bank payout" (and the AI helper may prepare it).
    ``panel`` is `_stripe_payout_panel(payout)`."""

    return (
        bool(panel)
        and payout.status == Payout.Status.FAILED
        and not panel["unresolved"]
        and not panel["holds"]
        and not any(row["active"] for row in panel["disbursements"])
        and payout.attempts.filter(status="accepted").exists()
    )


def _payout_recovery_action(request, payout: Payout, action: str):
    """The three H3 recovery actions and the hold release, each gated on its own
    capability."""

    from apps.finance.providers import ProviderConfigurationInvalid
    from apps.finance.payout_execution import (
        PayoutExecutionError,
        admin_flag_unresolved_operation,
        admin_refresh_payout,
        admin_retry_bank_payout,
    )
    from .console_manual_payout import ACTION_SUCCESS, release_hold

    try:
        if action == "clear_hold":
            release_hold(request, payout)
            messages.success(request, ACTION_SUCCESS[action])
        elif action == "refresh":
            result = admin_refresh_payout(actor=request.user, payout_id=payout.pk)
            messages.success(request, f"Stripe state re-read: {result}.")
        elif action == "retry_bank":
            expected = int(request.POST.get("expected_state_version") or -1)
            admin_retry_bank_payout(
                actor=request.user,
                payout_id=payout.pk,
                expected_state_version=expected,
                reason=request.POST.get("reason", ""),
            )
            messages.success(
                request,
                "A new bank payout was authorised. The original transfer is "
                "untouched and is not repeated.",
            )
        else:
            admin_flag_unresolved_operation(
                actor=request.user,
                payout_id=payout.pk,
                reason=(request.POST.get("reason") or "operation_under_review")[:64],
            )
            messages.success(
                request,
                "A Finance hold was opened. The reservation is unchanged.",
            )
    except (
        PayoutExecutionError,
        PermissionDenied,
        ValidationError,
        ValueError,
        ProviderConfigurationInvalid,
    ) as exc:
        _operation_error(request, "Payout recovery", exc)
    return redirect("admin_console:payout-detail", pk=payout.pk)


#: A Stripe account's readiness in staff words, with its colour and drawing.
ACCOUNT_STATES = {
    "setup_required": ("Setup not finished", "on", "clock"),
    "pending_review": ("Stripe is checking", "on", "clock"),
    "ready": ("Ready", "ok", "done"),
    "needs_attention": ("Needs attention", "needs", "alert"),
    "unavailable": ("Not possible", "bad", "failed"),
}


@capability_required("view_finance_summary")
def payout_accounts(request):
    """Read-only Stripe Connect setup, for Finance and Super Admin only.

    Deliberately the *minimum* useful visibility: whether each Traveler can be
    paid, and if not, which safe code says why. There is no bank data here and
    there cannot be — none is stored — and the connected-account id is masked,
    because an operator needs to correlate a support conversation, not to act
    on the account. This is not the H5 Finance dashboard.
    """

    return _payout_accounts_page(request)


def _payout_accounts_page(request, ask: dict | None = None):
    """The list; ``ask`` puts the question of retiring one account over it."""

    from apps.finance.payout_requirements import staff_requirements_summary
    from .console_manual_presenter import HOLD_REASONS, hold_amount_text

    queryset = (
        StripePayoutAccount.objects.select_related("traveler")
        # One query for the whole page rather than a hold lookup per row: the
        # readiness evaluator takes the answer, it does not go and find it.
        .prefetch_related(
            Prefetch(
                "holds",
                queryset=FinanceHold.objects.filter(cleared_at__isnull=True).order_by(
                    "pk"
                ),
                to_attr="_active_holds",
            )
        )
        .order_by("-created_at")
    )
    queryset = _finance_scope(queryset, request)
    # The retire question is guarded by another capability than the list.
    if not has_admin_permission(request.user, "view_finance_summary"):
        queryset = queryset.none()
    if request.GET.get("attention") == "1":
        queryset = queryset.exclude(status="ready")
    else:
        queryset = _filter_choice(queryset, request)
    queryset = _search(queryset, request, ("traveler__full_name", "traveler__email"))
    page_obj = _page(request, queryset)
    rows = []
    for account in page_obj.object_list:
        active_holds_list = account._active_holds
        verdict = evaluate_readiness(account, holds_exist=bool(active_holds_list))
        label, tone, icon = ACCOUNT_STATES[verdict.status]
        why = [verdict.reason.replace("_", " ")] if verdict.reason else []
        for hold in active_holds_list:
            reason_text = HOLD_REASONS.get(
                hold.reason_code, hold.reason_code.replace("_", " ")
            )
            amount_text = hold_amount_text(hold)
            why.append(f"{reason_text}: {amount_text}" if amount_text else reason_text)
        rows.append(
            {
                "cells": (
                    lead_cell(
                        account.traveler.full_name or account.traveler.email,
                        account.traveler.email,
                        href=_person_link(request, account.traveler, "payouts"),
                        person=account.traveler,
                    ),
                    text_cell(
                        mask_account(account.provider_account_id),
                        f"{account.provider_mode.upper()}, "
                        f"{account.verified_country or account.declared_country}",
                    ),
                    {
                        "primary": label,
                        "secondary": " · ".join(why + staff_requirements_summary(account))
                        or "Nothing missing",
                        "kind": "status",
                        "tone": tone,
                        "icon": icon,
                    },
                    text_cell(
                        account.transfers_status.replace("_", " ").capitalize(),
                        "payouts enabled" if account.payouts_enabled else "payouts off",
                    ),
                    text_cell(
                        "On file" if account.eur_bank_present else "None",
                        account.payout_schedule_interval or "schedule unknown",
                    ),
                    datetime_cell(account.readiness_checked_at),
                )
            }
        )
    return _table(
        request,
        title="Payout methods",
        description="Whether Stripe can pay each traveler. No bank details are kept here, "
        "and no money moves from this page.",
        columns=(
            "Traveler",
            "Stripe account",
            "Can be paid?",
            "Transfers",
            "Euro bank",
            "Last checked",
        ),
        rows=rows,
        page_obj=page_obj,
        empty_title="No Stripe payout accounts",
        empty_text="No Traveler has started Stripe payout setup yet.",
        extra_filters=_finance_filters(request),
        filter_choices=tuple((value, look[0]) for value, look in ACCOUNT_STATES.items()),
        search_placeholder="Name or email",
        context={"ask": ask} if ask else None,
    )


LEDGER_ICONS = {"customer_payment": "card", "refund": "refund", "payout": "wallet"}


@capability_required("reconcile_finance")
def ledger(request):
    queryset = LedgerTransaction.objects.prefetch_related(
        Prefetch(
            "entries",
            queryset=LedgerEntry.objects.select_related("user", "deal").order_by("id"),
        )
    ).order_by("-created_at")
    queryset = _finance_scope(queryset, request)
    page_obj = _page(request, queryset)
    rows = []
    for item in page_obj.object_list:
        entries = list(item.entries.all())
        balanced = (
            bool(entries) and sum(entry.amount_eur_cents for entry in entries) == 0
        )
        amount = (
            sum(abs(entry.amount_eur_cents) for entry in entries) // 2
            if balanced
            else None
        )
        rows.append(
            {
                "cells": (
                    {
                        **text_cell(
                            TRANSACTION_KINDS.get(item.kind, item.get_kind_display()),
                            item.key,
                            kind="lead",
                        ),
                        "icon": LEDGER_ICONS.get(item.kind, "book"),
                    },
                    money_cell(amount),
                    status_cell(
                        "succeeded" if balanced else "needs_review",
                        "Balances" if balanced else "Balance not established",
                        f"{len(entries)} entries",
                    ),
                    text_cell(
                        f"Reverses {item.reverses_id}"
                        if item.reverses_id
                        else "Original transaction"
                    ),
                    datetime_cell(item.created_at),
                )
            }
        )
    return _render(
        request,
        "admin/console/ledger.html",
        {
            "title": "Ledger",
            "table": build_table(
                ("Transaction", "Amount", "Entries", "Correction", "Written"), rows
            ),
            "page_obj": page_obj,
            "mode": _finance_mode(request),
            "modes": _finance_filters(request)[0]["choices"],
        },
    )


@capability_required("manage_admins")
def staff(request):
    """The list and the invitation form; `?edit=<pk>` is one colleague's page."""

    if request.method == "GET":
        member = User.objects.filter(
            pk=parse_positive_id(request.GET.get("edit")), is_staff=True
        ).first()
        if member is not None:
            return _render(
                request,
                "admin/console/staff_member.html",
                console_staff.member_context(request, member),
            )
    form = InvitationForm(request.POST or None)
    if request.method == "POST":
        back = admin_url(request, "admin_console:staff")
        keep = tuple(form.fields)
        if (refused := require_fresh_two_step(request, back, keep=keep)) is not None:
            return refused
    elif (kept := take_kept_form(request)) is not None:
        form = InvitationForm(kept)
    if request.method == "POST" and form.is_valid():
        try:
            create_admin_invitation(
                actor=request.user,
                email=form.cleaned_data["email"],
                role=form.cleaned_data["role"],
                ttl=timedelta(hours=form.cleaned_data["expires_in_hours"]),
                communication_language=form.cleaned_data["communication_language"] or "en",
                reason=form.cleaned_data["reason"],
            )
            messages.success(
                request,
                "Invitation created. The link goes by email and is never shown here.",
            )
            return admin_redirect(
                request,
                "admin_console:staff",
                fragment="st-invitations-head",
            )
        except Exception as exc:
            _operation_error(request, "Staff invitation", exc)
    return _render(
        request, "admin/console/staff.html", console_staff.list_context(request, form)
    )


@capability_required("manage_permissions")
def staff_role(request, pk: int):
    member = get_object_or_404(User, pk=pk, is_staff=True)
    if request.method != "POST":
        return redirect("admin_console:staff")
    back = admin_url(
        request, "admin_console:staff", preserve_query={"edit": {str(member.pk)}}
    )
    if (refused := require_fresh_two_step(request, back)) is not None:
        return refused
    form = RoleChangeForm(request.POST)
    if form.is_valid():
        try:
            change_admin_role(
                actor=request.user,
                user_id=member.pk,
                role=form.cleaned_data["role"],
                reason=form.cleaned_data["reason"],
            )
            messages.success(request, f"{member.email}'s role was updated and audited.")
        except Exception as exc:
            _operation_error(request, "Staff role change", exc)
    else:
        messages.error(request, "Give a reason and confirm the role change.")
    return admin_redirect(
        request, "admin_console:staff", preserve_query={"edit": {str(member.pk)}}
    )


@capability_required("manage_admins")
def staff_access(request, pk: int):
    member = get_object_or_404(User, pk=pk, is_staff=True)
    if request.method != "POST":
        return redirect("admin_console:staff")
    back = admin_url(
        request, "admin_console:staff", preserve_query={"edit": {str(member.pk)}}
    )
    if (refused := require_fresh_two_step(request, back)) is not None:
        return refused
    form = StaffAccessForm(request.POST)
    if form.is_valid():
        try:
            set_admin_access(
                actor=request.user,
                user_id=member.pk,
                enabled=form.cleaned_data["enabled"],
                reason=form.cleaned_data["reason"],
            )
            messages.success(
                request, f"Access for {member.email} was updated and audited."
            )
        except Exception as exc:
            _operation_error(request, "Staff access change", exc)
    else:
        messages.error(request, "Give a reason and confirm the access change.")
    return HttpResponseRedirect(back)


@capability_required("manage_admins")
def staff_two_step_reset(request, pk: int):
    """Spec 19.1: remove someone's second step; they enrol again at sign-in."""

    member = get_object_or_404(User, pk=pk, is_staff=True)
    if request.method != "POST":
        return redirect("admin_console:staff")
    back = admin_url(
        request, "admin_console:staff", preserve_query={"edit": {str(member.pk)}}
    )
    if (refused := require_fresh_two_step(request, back)) is not None:
        return refused
    form = TwoStepResetForm(request.POST)
    if form.is_valid():
        try:
            result = two_step.reset(
                actor=request.user, target=member, reason=form.cleaned_data["reason"]
            )
            ended = result["sessions_ended"]
            keys = result["helper_keys_stopped"]
            stopped = (
                f" {keys} AI helper key{'s' if keys != 1 else ''} stopped." if keys else ""
            )
            messages.success(
                request,
                f"{member.email}'s two-step sign-in was reset and audited. "
                f"{ended} session{'s' if ended != 1 else ''} ended; they set it up "
                f"again at their next sign-in.{stopped}",
            )
        except (PermissionDenied, ValidationError) as exc:
            messages.error(request, " ".join(getattr(exc, "messages", [str(exc)])))
    else:
        messages.error(request, "Give a reason and confirm the reset, then try again.")
    return HttpResponseRedirect(back)


@capability_required("manage_admins")
def staff_invitation_action(request, pk, action: str):
    """The address asks the question on GET and does it on POST."""

    if action not in ("revoke", "replace"):
        raise Http404
    if request.method not in ("GET", "POST"):
        return redirect("admin_console:staff")
    invitation = get_object_or_404(AdminInvitation, pk=pk)
    back = admin_redirect(
        request, "admin_console:staff", fragment=f"invitation-{invitation.pk}"
    )
    # Nothing left to ask about: an accepted link, or one that no longer works.
    if request.method == "GET" and (
        invitation.used_at or (action == "revoke" and not invitation.is_active)
    ):
        return back
    if (refused := require_fresh_two_step(request, request.path)) is not None:
        return refused
    # Its own id prefix: the invitation form under the question also has a reason.
    form = InvitationActionForm(
        request.POST or None,
        auto_id="ask-%s",
        confirm_label="Make this link stop working."
        if action == "revoke"
        else "Send a new link and cancel the old one.",
    )
    if request.method == "POST" and form.is_valid():
        if request.POST.get("confirm") != "yes":
            form.add_error("confirm", "Tick the box to go on.")
        else:
            _act_on_invitation(request, invitation, action, form.cleaned_data["reason"])
            return back
    return _render(
        request,
        "admin/console/staff.html",
        {
            **console_staff.list_context(request, InvitationForm()),
            "ask": console_staff.invitation_question(request, invitation, action, form),
        },
    )


def _act_on_invitation(request, invitation, action: str, reason: str) -> None:
    try:
        if action == "revoke":
            revoke_admin_invitation(actor=request.user, invitation_id=invitation.pk, reason=reason)
            messages.success(request, "The invitation was cancelled.")
        else:
            with transaction.atomic():
                invitation = AdminInvitation.objects.select_for_update().get(pk=invitation.pk)
                if invitation.used_at:
                    raise ValidationError("An accepted invitation cannot be replaced.")
                if invitation.is_active:
                    revoke_admin_invitation(
                        actor=request.user, invitation_id=invitation.pk, reason=reason
                    )
                from apps.notifications.models import OutboundMessage
                language = OutboundMessage.objects.filter(key=f"admin_invitation:{invitation.pk}").values_list("language", flat=True).first() or "en"
                create_admin_invitation(
                    actor=request.user,
                    email=invitation.email,
                    role=invitation.role,
                    reason=reason,
                    ttl=console_staff.REPLACEMENT_LIFE,
                    communication_language=language,
                )
            messages.success(
                request,
                "A new link is on its way by email, and the old one cannot be used.",
            )
    except Exception as exc:
        _operation_error(request, "Invitation action", exc)


def _dig(policy: dict, path: str):
    node = policy
    for part in path.split("."):
        node = node[part]
    return node


def _set_path(policy: dict, path: str, value) -> None:
    # An optional section (`marketplace`) may be absent from the active
    # revision; writing a key creates its parents rather than failing.
    node = policy
    parts = path.split(".")
    for part in parts[:-1]:
        node = node.setdefault(part, {})
    node[parts[-1]] = value


def _save_settings_revision(
    request,
    *,
    path_updates: dict,
    commission_rate_bps: int | None,
    reason: str,
    expected_version: int,
):
    with transaction.atomic():
        active = BusinessSettingsVersion.objects.select_for_update(no_key=True).get(
            status=BusinessSettingsVersion.Status.ACTIVE
        )
        if active.version != expected_version:
            raise ValueError("Business settings changed during confirmation.")
        latest = (
            BusinessSettingsVersion.objects.select_for_update(no_key=True)
            .order_by("-version")
            .first()
        )
        policy = deepcopy(active.policy)
        before = {path: console_settings.peek(policy, path) for path in path_updates}
        if "retention_days" in path_updates:
            try:
                before["retention_days"] = parse_retention_days(policy)
            except InvalidRetentionPolicy:
                before["retention_days"] = None
        for path, value in path_updates.items():
            _set_path(policy, path, value)
        commission = (
            active.commission_rate_bps
            if commission_rate_bps is None
            else commission_rate_bps
        )
        serializer = AdminSettingsCreateSerializer(
            data={
                "commission_rate_bps": commission,
                "pricing_version": active.pricing_version,
                "policy": policy,
                "activate": True,
                "reason": reason,
            }
        )
        serializer.is_valid(raise_exception=True)
        revision = BusinessSettingsVersion.objects.create(
            version=(latest.version if latest else 0) + 1,
            commission_rate_bps=commission,
            pricing_version=active.pricing_version,
            policy=policy,
            created_by=request.user,
        )
        activate_business_settings(revision)
        after = {path: _dig(policy, path) for path in path_updates}
        if commission_rate_bps is not None:
            before["commission_rate_bps"] = active.commission_rate_bps
            after["commission_rate_bps"] = commission_rate_bps
        record_admin_action(
            actor=request.user,
            action="settings.version_created",
            target=revision,
            before=before,
            after={"version": revision.version, **after},
            reason=reason,
        )
    return revision


def _settings_initial(active):
    return {
        "pricing": {
            "commission_percent": percent_from_bps(active.commission_rate_bps),
            "global_floor_eur": decimal_eur(
                _dig(active.policy, "pricing.global_floor_cents")
            ),
            "weight_rate_eur": decimal_eur(
                _dig(active.policy, "pricing.weight_rate_cents_per_kg")
            ),
            "volumetric_divisor": int(
                _dig(active.policy, "pricing.volumetric_divisor")
            ),
            "recommendation_multiplier_percent": percent_from_bps(
                _dig(active.policy, "pricing.recommendation_multiplier_bps")
            ),
        },
        "fx": {
            "eur_dzd_rate": decimal_micros(
                _dig(active.policy, "payments.chargily.eur_dzd_rate_micros")
            )
        },
        "boost": {
            "boost_commission_percent": percent_from_bps(
                _dig(active.policy, "boost.commission_rate_bps")
            ),
        },
        "providers": {
            "stripe_enabled": _dig(active.policy, "payments.providers.stripe_enabled"),
            "chargily_enabled": _dig(
                active.policy, "payments.providers.chargily_enabled"
            ),
            "chargily_new_checkouts": _dig(
                active.policy, "payments.chargily.new_checkouts_enabled"
            ),
        },
    }


@capability_required("view_settings")
def business_settings(request):
    active = get_active_business_settings()
    initial = _settings_initial(active)
    opened = {"expected_version": active.version}
    action = request.POST.get("action") if request.method == "POST" else ""
    section = console_settings.SECTION_OF_ACTION.get(action) or request.GET.get(
        "section", "pricing"
    )
    if section not in console_settings.SECTIONS:
        raise Http404
    # "Show the new price": the server checks the typed value and saves nothing.
    preview = "preview" in request.POST
    saved = redirect(f"{reverse('admin_console:settings')}?section={section}")
    pricing_form = PricingSettingsForm(
        request.POST if action == "pricing" else None,
        initial={**opened, **initial["pricing"]},
        auto_id="id_pricing_%s",
    )
    boost_form = BoostEconomicsSettingsForm(
        request.POST if action == "boost_economics" else None,
        initial={**opened, **initial["boost"]},
        auto_id="id_boost_%s",
    )
    fx_form = FxSettingsForm(
        request.POST if action == "fx" else None,
        initial=opened,
        current_rate=initial["fx"]["eur_dzd_rate"],
        auto_id="id_fx_%s",
    )
    provider_form = ProviderSettingsForm(
        request.POST if action == "providers" else None,
        initial={**opened, **initial["providers"]},
        auto_id="id_providers_%s",
    )
    payout_form = PayoutSettingsForm(
        request.POST if action == "payout" else None,
        initial={
            **opened,
            "manual_eur_enabled": (
                console_settings.peek(active.policy, "payments.payout.manual_eur_enabled")
                is not False
            )
        },
        auto_id="id_payout_%s",
    )
    try:
        days = parse_retention_days(active.policy)
    except InvalidRetentionPolicy:
        days = {}
    retention_form = RetentionSettingsForm(
        request.POST if action == "retention" else None,
        initial={**opened, **days},
        auto_id="id_retention_%s",
    )
    marketplace = MarketplacePolicy.from_settings(active)
    marketplace_form = MarketplaceFeaturesForm(
        request.POST if action == "marketplace" else None,
        initial={
            **opened,
            "listings_enabled": marketplace.discovery.listings_enabled,
            "profiles_enabled": marketplace.discovery.profiles_enabled,
            "interest_daily_cap": marketplace.discovery.interest_daily_cap,
            "trip_fit_alerts_enabled": marketplace.discovery.trip_fit_alerts_enabled,
            "trip_fit_max_travelers": marketplace.discovery.trip_fit_max_travelers,
            "trip_fit_daily_cap": marketplace.discovery.trip_fit_daily_cap,
            "sea_legs_enabled": marketplace.sea_legs_enabled,
            "support_chat_enabled": marketplace.support_chat_enabled,
            "minimum_android_build": marketplace.minimum_android_build,
            "response_deadline_enabled": marketplace.offers.response_deadline_enabled,
            "response_hours": marketplace.offers.response_hours,
            "reminder_before_hours": marketplace.offers.reminder_before_hours,
        },
        auto_id="id_marketplace_%s",
    )
    try:
        helper_now = AdminHelperPolicy.from_settings(active)
    except InvalidAdminHelperPolicy:
        helper_now = AdminHelperPolicy.from_section(None)
    helper_form = AdminHelperSettingsForm(
        request.POST if action == "admin_helper" else None,
        initial={**opened, **AdminHelperSettingsForm.initial_from(helper_now)},
        auto_id="id_helper_%s",
    )
    settings_forms = (
        pricing_form,
        boost_form,
        fx_form,
        provider_form,
        payout_form,
        retention_form,
        marketplace_form,
        helper_form,
    )
    may_manage = has_admin_permission(request.user, "manage_settings")
    if not may_manage:
        for form in settings_forms:
            for field in form.fields.values():
                field.disabled = True
    pricing_form.fields["commission_percent"].help_text = (
        f"Now {console_settings.percent_label(active.commission_rate_bps)}. "
        "Added on top of the traveler’s reward."
    )
    boost_form.fields["boost_commission_percent"].help_text = (
        f"Now {console_settings.percent_label(_dig(active.policy, 'boost.commission_rate_bps'))}. "
        "Added on top of the boost."
    )
    fx_form.fields["eur_dzd_rate"].help_text = (
        f"Now {initial['fx']['eur_dzd_rate']:f}. "
        f"From {MIN_EUR_DZD_RATE} to {MAX_EUR_DZD_RATE} DZD."
    )
    if console_menu.may_open(request.user, "geography"):
        places = format_html(
            '<a class="link" href="{}">Places and routes</a>',
            reverse("admin_console:geography"),
        )
    else:
        places = "Places and routes"
    marketplace_form.fields["sea_legs_enabled"].help_text = format_html(
        "On the crossings that are on, in {}. Off: no sea leg can be added, published "
        "or matched. Paid deliveries are never touched. The owner confirms the legal "
        "and customs rules for parcels by sea before this goes on.",
        places,
    )
    if request.method == "POST":
        if not may_manage:
            raise PermissionDenied(
                "Business settings management permission is required."
            )
        if preview:
            for form in (pricing_form, boost_form, fx_form):
                for name, field in form.fields.items():
                    if name == "reason" or name.startswith("confirm"):
                        field.required = False
    if request.method == "POST" and not preview:
        for form in settings_forms:
            if form.is_valid() and form.cleaned_data["expected_version"] != active.version:
                form.add_error(
                    None, "Settings changed. Reload this page and review the current values."
                )
        try:
            if action == "pricing" and pricing_form.is_valid():
                values = pricing_form.scaled_values()
                _save_settings_revision(
                    request,
                    path_updates={
                        "pricing.global_floor_cents": values["global_floor_cents"],
                        "pricing.weight_rate_cents_per_kg": values[
                            "weight_rate_cents_per_kg"
                        ],
                        "pricing.volumetric_divisor": values["volumetric_divisor"],
                        "pricing.recommendation_multiplier_bps": values[
                            "recommendation_multiplier_bps"
                        ],
                    },
                    commission_rate_bps=values["commission_rate_bps"],
                    reason=pricing_form.cleaned_data["reason"],
                    expected_version=pricing_form.cleaned_data["expected_version"],
                )
                messages.success(
                    request, "Pricing settings were saved as a new audited version."
                )
                return saved
            if action == "boost_economics" and boost_form.is_valid():
                _save_settings_revision(
                    request,
                    path_updates={
                        "boost.commission_rate_bps": (
                            boost_form.boost_commission_rate_bps()
                        )
                    },
                    commission_rate_bps=None,
                    reason=boost_form.cleaned_data["reason"],
                    expected_version=boost_form.cleaned_data["expected_version"],
                )
                messages.success(
                    request,
                    "The boost commission was saved as a new audited version. "
                    "Paid Boosts keep their original rate for any increase.",
                )
                return saved
            if action == "fx" and fx_form.is_valid():
                _save_settings_revision(
                    request,
                    path_updates={
                        "payments.chargily.eur_dzd_rate_micros": fx_form.rate_micros()
                    },
                    commission_rate_bps=None,
                    reason=fx_form.cleaned_data["reason"],
                    expected_version=fx_form.cleaned_data["expected_version"],
                )
                messages.success(
                    request, "The Chargily FX rate was saved for future attempts."
                )
                return saved
            if action == "retention" and retention_form.is_valid():
                data = retention_form.cleaned_data
                _save_settings_revision(
                    request,
                    path_updates={
                        "retention_days": {key: data[key] for key in RETENTION_CLASSES}
                    },
                    commission_rate_bps=None,
                    reason=data["reason"],
                    expected_version=data["expected_version"],
                )
                messages.success(request, "Retention periods saved for the next cleanup.")
                return saved
            if action == "marketplace" and marketplace_form.is_valid():
                data = marketplace_form.cleaned_data
                _save_settings_revision(
                    request,
                    path_updates={
                        "marketplace.discovery.listings_enabled": data[
                            "listings_enabled"
                        ],
                        "marketplace.discovery.profiles_enabled": data[
                            "profiles_enabled"
                        ],
                        "marketplace.discovery.interest_daily_cap": data[
                            "interest_daily_cap"
                        ],
                        "marketplace.discovery.trip_fit_alerts_enabled": data[
                            "trip_fit_alerts_enabled"
                        ],
                        "marketplace.discovery.trip_fit_max_travelers": data[
                            "trip_fit_max_travelers"
                        ],
                        "marketplace.discovery.trip_fit_daily_cap": data[
                            "trip_fit_daily_cap"
                        ],
                        "marketplace.sea_legs_enabled": data["sea_legs_enabled"],
                        "marketplace.support_chat_enabled": data["support_chat_enabled"],
                        "marketplace.minimum_android_build": data["minimum_android_build"],
                        "marketplace.offers.response_deadline_enabled": data[
                            "response_deadline_enabled"
                        ],
                        "marketplace.offers.response_hours": data["response_hours"],
                        "marketplace.offers.reminder_before_hours": data[
                            "reminder_before_hours"
                        ],
                    },
                    commission_rate_bps=None,
                    reason=data["reason"],
                    expected_version=data["expected_version"],
                )
                messages.success(
                    request,
                    "Marketplace features were saved as a new audited version. "
                    "They apply from the next request.",
                )
                return saved
            if action == "admin_helper" and helper_form.is_valid():
                _save_settings_revision(
                    request,
                    path_updates=helper_form.path_updates(),
                    commission_rate_bps=None,
                    reason=helper_form.cleaned_data["reason"],
                    expected_version=helper_form.cleaned_data["expected_version"],
                )
                switched_off = helper_now.enabled and not helper_form.cleaned_data["enabled"]
                messages.success(
                    request,
                    "AI helper settings were saved as a new audited version."
                    + (" The AI helper is off: every key stopped." if switched_off else ""),
                )
                return saved
            if action == "providers" and provider_form.is_valid():
                _save_settings_revision(
                    request,
                    path_updates={
                        "payments.providers.stripe_enabled": provider_form.cleaned_data[
                            "stripe_enabled"
                        ],
                        "payments.providers.chargily_enabled": provider_form.cleaned_data[
                            "chargily_enabled"
                        ],
                        "payments.chargily.new_checkouts_enabled": provider_form.cleaned_data[
                            "chargily_new_checkouts"
                        ],
                    },
                    commission_rate_bps=None,
                    reason=provider_form.cleaned_data["reason"],
                    expected_version=provider_form.cleaned_data["expected_version"],
                )
                messages.success(
                    request, "Provider availability was saved as a new audited version."
                )
                return saved
            if action == "payout" and payout_form.is_valid():
                _save_settings_revision(
                    request,
                    path_updates={
                        "payments.payout.manual_eur_enabled": payout_form.cleaned_data[
                            "manual_eur_enabled"
                        ],
                    },
                    commission_rate_bps=None,
                    reason=payout_form.cleaned_data["reason"],
                    expected_version=payout_form.cleaned_data["expected_version"],
                )
                messages.success(
                    request, "Payout settings were saved as a new audited version."
                )
                return saved
        except Exception as exc:
            _operation_error(request, "Business settings change", exc)
    active = get_active_business_settings()
    latest = BusinessSettingsVersion.objects.order_by("-version").first()
    may_see_reasons = has_admin_permission(request.user, "view_audit_log")
    author = active.created_by
    context = {
        "title": "Business settings",
        "active": active,
        "saved_at": active.activated_at or active.created_at,
        "saved_by": (author.full_name or author.email) if author else "",
        "next_version": latest.version + 1,
        "section": section,
        "sections": console_settings.SECTIONS,
        "may_manage": may_manage,
        # Each page reads the form it shows; the others stay unused.
        "pricing_form": pricing_form,
        "boost_form": boost_form,
        "fx_form": fx_form,
        "provider_form": provider_form,
        "payout_form": payout_form,
        "retention_form": retention_form,
        "marketplace_form": marketplace_form,
        "helper_form": helper_form,
    }
    if section != "all":
        context["versions"] = console_settings.earlier_versions(
            section, may_see_reasons=may_see_reasons
        )
        context["may_see_reasons"] = may_see_reasons
    if section in ("pricing", "boost", "rate"):
        form = {"pricing": pricing_form, "boost": boost_form, "rate": fx_form}[section]
        context["example"] = console_settings.price_example(section, active, form)
    if section == "boost":
        context["boost"] = {
            "minimum": format_eur(_dig(active.policy, "boost.minimum_intent_eur_cents")),
            "maximum": format_eur(_dig(active.policy, "boost.maximum_intent_eur_cents")),
        }
        context["boost_packages"] = boost_packages(active.policy)
    elif section == "rate":
        context["fx_check"] = next(
            (fx_form[name] for name in fx_form.fields if name.startswith("confirm_fx_")),
            None,
        )
    elif section == "providers":
        context["providers"] = _provider_rows()
        context["may_open_system"] = console_menu.may_open(request.user, "system")
    elif section == "retention":
        context["invalid_retention"] = not days
    elif section == "helper":
        live = AdminHelperKey.objects.filter(
            revoked_at__isnull=True, expires_at__gt=timezone.now()
        )
        context["keys"] = live.count()
        context["own_keys"] = live.filter(admin=request.user).count()
        context["may_open_helper"] = console_menu.may_open(request.user, "ai-helper")
    elif section == "all":
        context["rules"] = console_settings.all_rules(active)
    return _render(request, "admin/console/settings.html", context)


def _database_status():
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT 1")
            cursor.fetchone()
        return {
            "label": "Healthy",
            "tone": "ok",
            "detail": "Application database query succeeded.",
        }
    except Exception:
        return {
            "label": "Unavailable",
            "tone": "bad",
            "detail": "Database health query failed.",
        }


def _redis_status():
    client = None
    try:
        client = redis.Redis.from_url(
            settings.REDIS_URL, socket_timeout=1, socket_connect_timeout=1
        )
        client.ping()
        return {
            "label": "Healthy",
            "tone": "ok",
            "detail": "Redis responded to the application.",
        }
    except Exception:
        return {
            "label": "Degraded",
            "tone": "attn",
            "detail": "Redis did not respond; durable PostgreSQL obligations remain authoritative.",
        }
    finally:
        if client is not None:
            client.close()


@capability_required(
    "view_provider_health", "view_operational_incidents", "view_scheduled_jobs"
)
def system_status(request):
    from .finance_dashboard import default_mode

    def may(*permissions):
        return any(has_admin_permission(request.user, permission) for permission in permissions)

    jobs_summary = None
    if may("view_scheduled_jobs", "view_operational_incidents"):
        jobs = ScheduledJob.objects.all()
        pending = jobs.filter(status=ScheduledJob.Status.PENDING)
        oldest = pending.order_by("run_at").values_list("run_at", flat=True).first()
        jobs_summary = {
            "pending": pending.count(),
            "running": jobs.filter(status=ScheduledJob.Status.RUNNING).count(),
            "retrying": pending.filter(attempts__gt=0).exclude(last_result__startswith="deferred:").count(),
            "deferred": pending.filter(last_result__startswith="deferred:").count(),
            "failed": jobs.filter(status=ScheduledJob.Status.FAILED, resolution="").count(),
            "resolved": jobs.filter(status=ScheduledJob.Status.FAILED).exclude(resolution="").count(),
            "oldest_age": age_label(oldest) if oldest else "None",
        }
    email_summary = None
    if may("view_provider_health"):
        email_summary = {
            "pending": OutboundMessage.objects.filter(status=OutboundMessage.Status.PENDING).count(),
            "failed": OutboundMessage.objects.filter(status=OutboundMessage.Status.FAILED).count(),
            "dispatched": OutboundMessage.objects.filter(status=OutboundMessage.Status.DISPATCHED).count(),
        }
    mode = default_mode()
    finance = {}
    if may("view_finance_summary"):
        if may("view_provider_events"):
            events = PaymentProviderEvent.objects.filter(provider_mode=mode)
            finance["provider_retryable"] = events.filter(processing_result=PaymentProviderEvent.ProcessingResult.RETRYABLE).count()
            finance["provider_failed"] = events.filter(processing_result=PaymentProviderEvent.ProcessingResult.FAILED).count()
        if may("issue_refunds", "settle_manual_refunds"):
            finance["manual_refunds"] = PaymentRefund.objects.filter(
                provider_mode=mode, requires_manual_action=True,
                status__in=(PaymentRefund.Status.PENDING, PaymentRefund.Status.PROCESSING),
            ).count()
        if may("view_payouts"):
            finance["eligible_payouts"] = Payout.objects.filter(
                provider_mode=mode, status=Payout.Status.ELIGIBLE,
            ).count()
    # K1 gives KYC the same REDIS_URL as every other combined-container child,
    # and the launcher refuses a loopback Redis, so a configured URL is the
    # shared topology.
    limiter = "Shared Redis" if settings.REDIS_URL else "Not configured"
    try:
        routing = route_provider_status()
    except Exception:
        routing = {"available": False, "code": "route_provider_status_unavailable"}
    # Every signal on this page is rendered from the same three fields, so an
    # operator learns one shape rather than four. Nothing here infers a worker
    # heartbeat the platform does not actually record.
    if routing.get("available"):
        routing_signal = {
            "label": "Healthy",
            "tone": "ok",
            "detail": "The routing provider answered.",
        }
    else:
        routing_signal = {
            "label": "Needs attention",
            "tone": "attn",
            "detail": "The routing provider did not answer; distance and detour checks fall back.",
        }
    if limiter == "Shared Redis":
        limiter_signal = {
            "label": "Healthy",
            "tone": "ok",
            "detail": "The shared limiter is active, which is safe on any number of replicas.",
        }
    else:
        limiter_signal = {
            "label": "Needs attention",
            "tone": "attn",
            "detail": "Configure the shared limiter before running more than one replica.",
        }
    services = [
        {"icon": icon, "name": name, **signal}
        for icon, name, signal in (
            ("records", "Database", _database_status()),
            ("pulse", "Live updates", _redis_status()),
            ("place", "Routes and distances", routing_signal),
            ("id", "Limit on ID uploads", limiter_signal),
        )
    ]
    storage = _storage_rows()
    release = getattr(settings, "RELEASE_ID", "") or ""
    return _render(
        request,
        "admin/console/system.html",
        {
            "title": "System",
            "release": "" if release == "unknown" else release,
            "services": services,
            "storage": storage,
            "troubles": [row for row in (*services, *storage) if row.get("tone") != "ok"],
            "providers": _provider_rows() if may("view_provider_health") else [],
            "may_settings": may("view_settings"),
            "may_geography": may("view_operational_incidents", "view_journeys"),
            "finance_mode": mode,
            "jobs": jobs_summary,
            "email": email_summary,
            "finance": finance,
        },
    )


@capability_required("view_scheduled_jobs", "view_operational_incidents")
def background_jobs(request):
    queryset = ScheduledJob.objects.order_by("run_at", "pk")
    status = request.GET.get("status", "").strip()
    history = request.GET.get("history", "")
    if request.GET.get("attention") == "1":
        current = "attention"
    elif history == "resolved":
        current = "resolved"
    else:
        current = "attention" if status == ScheduledJob.Status.FAILED else status
    failed = Q(status=ScheduledJob.Status.FAILED)
    if current == "attention":
        queryset = queryset.filter(failed, resolution="")
    elif current == "resolved":
        queryset = queryset.filter(failed).exclude(resolution="")
    else:
        queryset = _filter_choice(queryset, request)
    query = request.GET.get("q", "").strip()[:200]
    if query:
        queryset = queryset.filter(
            Q(key__icontains=query)
            | Q(last_error_code__icontains=query)
            | Q(last_result__icontains=query)
        )
    page_obj = _page(request, queryset)
    may_bulk = current == "attention" and (
        has_admin_permission(request.user, "reconcile_finance")
        or has_admin_permission(request.user, "manage_lifecycle")
    )
    with_state = current != "attention"
    with_next = current in ("", ScheduledJob.Status.PENDING)
    rows = []
    for job in page_obj.object_list:
        related_label, related_url = _job_related_object(job, request.user)
        kind = _job_kind_label(job)
        first = lead_cell(
            kind,
            f"Job {job.pk}",
            href=reverse("admin_console:job-detail", args=(job.pk,)),
            aria_label=f"{kind}, job {job.pk}",
        )
        first["select"] = job.pk if may_bulk and staff_actions.needs_decision(job) else None
        about = "" if related_label == f"Job {job.pk}" else related_label
        cells = [first, {**text_cell(about, href=related_url), "css": "" if about else "x"}]
        if with_state:
            cells.append(state_cell(*_job_operational_state(job)))
        cells.append({**text_cell(
            when(job.last_attempt_at) if job.last_attempt_at else "Never",
            f"Tries {job.attempts} of {job.max_attempts}",
        ), "css": "k"})
        if with_next:
            pending = job.status == ScheduledJob.Status.PENDING
            cells.append({**datetime_cell(job.run_at if pending else None), "css": "k" if pending else "x"})
        words = _job_error_words(job)
        # "x": on a phone an empty cell is not drawn as a lone dash.
        cells.append({**text_cell(words), "css": "" if words else "x"})
        rows.append({"cells": tuple(cells)})
    counts = ScheduledJob.objects.aggregate(
        attention=Count("pk", filter=failed & Q(resolution="")),
        resolved=Count("pk", filter=failed & ~Q(resolution="")),
        **{
            state: Count("pk", filter=Q(status=state))
            for state in ("pending", "running", "succeeded", "cancelled")
        },
    )
    tabs = [
        {
            "label": label,
            "count": counts.get(key),
            "current": key == current,
            "url": "?" + urlencode({**params, **({"q": query} if query else {})}),
        }
        for key, label, params in (
            ("attention", "Need a decision", {"attention": "1"}),
            ("pending", "Waiting", {"status": "pending"}),
            ("running", "Running", {"status": "running"}),
            ("succeeded", "Done", {"status": "succeeded"}),
            ("cancelled", "Cancelled", {"status": "cancelled"}),
            ("resolved", "Closed by staff", {"history": "resolved"}),
            ("", "All", {}),
        )
    ]
    kept = [
        (name, request.GET[name])
        for name in ("attention", "history", "status")
        if request.GET.get(name)
    ]
    return _render(
        request,
        "admin/console/jobs.html",
        {
            "title": "Background jobs",
            "tabs": tabs,
            "table": build_table(
                (
                    "Job",
                    "About",
                    *(("State",) if with_state else ()),
                    "Last try",
                    *(("Next try",) if with_next else ()),
                    "What went wrong",
                ),
                rows,
            ),
            "page_obj": page_obj,
            "query": query,
            "kept": kept,
            "has_filter": bool(query),
            "clear_url": f"?{urlencode(kept)}",
            "needs_decision": current == "attention",
            "bulk_form": JobBulkActionForm() if may_bulk else None,
            "has_email_jobs": any(
                job.kind == ScheduledJob.Kind.OUTBOUND_MESSAGE for job in page_obj.object_list
            ),
        },
    )


def _job_kind_label(job: ScheduledJob) -> str:
    if job.kind == ScheduledJob.Kind.OUTBOUND_MESSAGE:
        return "Send an email"
    if job.kind == ScheduledJob.Kind.OFFER_RESPONSE_REMINDER:
        return "Request to carry response reminder"
    if job.kind == ScheduledJob.Kind.OFFER_EXPIRY:
        return "Request to carry expiry"
    if job.kind == ScheduledJob.Kind.JOURNEY_CANCEL_MATCHES:
        return "Close cancelled trip matches"
    return job.get_kind_display()


def _job_related_object(job: ScheduledJob, user) -> tuple[str, str]:
    payload = dict(job.payload or {})

    def integer(name: str) -> int | None:
        value = payload.get(name)
        return value if isinstance(value, int) and value > 0 else None

    fallback = (f"Job {job.pk}", "")
    if job.kind in {
        ScheduledJob.Kind.ATTEMPT_EXPIRY,
        ScheduledJob.Kind.PROVIDER_RECONCILE,
    } and (pk := integer("attempt_id")):
        if not any(has_admin_permission(user, cap) for cap in ("view_payment_attempts", "view_payment_orders")):
            return fallback
        return f"Payment attempt {pk}", reverse(
            "admin_console:payment-detail", args=(pk,)
        )
    if job.kind == ScheduledJob.Kind.REFUND_RECONCILE and (pk := integer("refund_id")):
        if not any(has_admin_permission(user, cap) for cap in ("issue_refunds", "settle_manual_refunds")):
            return fallback
        return f"Refund {pk}", reverse("admin_console:refund-detail", args=(pk,))
    if job.kind == ScheduledJob.Kind.PAYOUT_RELEASE_CHECK and (
        pk := integer("payout_id")
    ):
        if not all(has_admin_permission(user, cap) for cap in (
            "view_payouts", "view_payout_sensitive", "view_payout_evidence"
        )):
            return fallback
        return f"Payout {pk}", reverse("admin_console:payout-detail", args=(pk,))
    if job.kind in {
        ScheduledJob.Kind.PAYMENT_GRACE_RELEASE,
        ScheduledJob.Kind.DELIVERY_CODE_RELEASE,
        ScheduledJob.Kind.PROTECTION_EXPIRY,
        ScheduledJob.Kind.RATING_REVEAL,
    } and (pk := integer("deal_id")):
        if not has_admin_permission(user, "view_deals"):
            return fallback
        return f"Delivery {pk}", reverse("admin_console:deal-detail", args=(pk,))
    if job.kind == ScheduledJob.Kind.OUTBOUND_MESSAGE and (pk := integer("message_id")):
        if not has_admin_permission(user, "view_provider_health"):
            return fallback
        return f"Message {pk}", f'{reverse("admin_console:email")}?q={pk}'
    if job.kind == ScheduledJob.Kind.PROVIDER_EVENT_PROCESS and (
        pk := integer("event_id")
    ):
        if not has_admin_permission(user, "view_provider_events"):
            return fallback
        return f"Provider event {pk}", ""
    if job.kind == ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND and (
        pk := integer("delivery_request_id")
    ):
        if not has_admin_permission(user, "view_requests"):
            return fallback
        return f"Parcel {pk}", reverse("admin_console:requests")
    return f"Job {job.pk}", ""


def _job_operational_state(job: ScheduledJob) -> tuple[str, str]:
    """What the job is doing, in words, and the tone of that state."""

    if job.resolution:
        return job.get_resolution_display(), ""
    if job.status == ScheduledJob.Status.FAILED:
        return "Needs a decision", "needs"
    if job.status == ScheduledJob.Status.PENDING and job.last_result.startswith(
        "deferred:"
    ):
        return "On hold", "on"
    if job.status == ScheduledJob.Status.PENDING and job.attempts:
        return "Trying again", "on"
    return {
        ScheduledJob.Status.PENDING: ("Waiting", "on"),
        ScheduledJob.Status.RUNNING: ("Running", "on"),
        ScheduledJob.Status.SUCCEEDED: ("Done", "ok"),
    }.get(job.status, (job.get_status_display(), ""))


def _job_error_category(job: ScheduledJob) -> str:
    """The stored, safe error code; never the raw error or the payload."""

    if job.last_error_code:
        return job.last_error_code
    if job.last_result.startswith("deferred:"):
        return job.last_result.partition(":")[2]
    if job.status == ScheduledJob.Status.FAILED:
        return "legacy_failure"
    return ""


def _job_error_words(job: ScheduledJob) -> str:
    code = _job_error_category(job)
    if code == "legacy_failure":
        return "No reason was recorded"
    if code == "outbound_EmailDeliveryError":
        return "The email could not be sent"
    words = code.replace("_", " ")
    return words[:1].upper() + words[1:]


def _job_page(request, job: ScheduledJob, *, retry_form=None, resolve_form=None):
    """The job, with both decisions on it. `job-retry` and `job-resolve` draw it too,
    so their refusals come back beside the field they are about."""

    if not any(
        has_admin_permission(request.user, code)
        for code in ("view_scheduled_jobs", "view_operational_incidents")
    ):
        raise PermissionDenied("You do not have permission to use this operations area.")
    related_label, related_url = _job_related_object(job, request.user)
    state, tone = _job_operational_state(job)
    may_act = staff_actions.needs_decision(job) and can_manage_job(request.user, job)
    message_id = (job.payload or {}).get("message_id")
    failed_email = (
        OutboundMessage.objects.filter(
            pk=message_id, status=OutboundMessage.Status.FAILED
        ).first()
        if job.kind == ScheduledJob.Kind.OUTBOUND_MESSAGE and isinstance(message_id, int)
        else None
    )
    return _render(
        request,
        "admin/console/job_detail.html",
        {
            "title": f"Background job {job.pk}",
            "job": job,
            "kind": _job_kind_label(job),
            "state": state,
            "state_tone": tone,
            "related_label": "" if related_label == f"Job {job.pk}" else related_label,
            "related_url": related_url,
            "pending": job.status == ScheduledJob.Status.PENDING,
            "error_words": _job_error_words(job),
            "error_code": _job_error_category(job),
            "closed_by": (
                job.resolved_by.get_username()
                if job.resolved_by_id
                else ("System" if job.resolution else "")
            ),
            "email_failed": failed_email is not None,
            "resend_refusal": resend_refusal(failed_email) if failed_email else "",
            "may_act": may_act,
            "retry_form": retry_form or JobRetryForm(auto_id="retry_%s"),
            "resolve_form": resolve_form or JobResolutionForm(auto_id="resolve_%s"),
        },
    )


@capability_required("view_scheduled_jobs", "view_operational_incidents")
def background_job_detail(request, pk: int):
    return _job_page(
        request,
        get_object_or_404(ScheduledJob.objects.select_related("resolved_by"), pk=pk),
    )


@capability_required("reconcile_finance", "manage_lifecycle")
def background_job_retry(request, pk: int):
    job = get_object_or_404(ScheduledJob, pk=pk)
    if not can_manage_job(request.user, job):
        raise PermissionDenied("Your role cannot retry this kind of job.")
    form = JobRetryForm(request.POST or None, auto_id="retry_%s")
    if request.method == "POST" and form.is_valid():
        try:
            staff_actions.retry_job(
                actor=request.user, job_id=job.pk, reason=form.cleaned_data["reason"]
            )
            messages.success(request, "The job was queued for an immediate retry.")
            return redirect("admin_console:job-detail", pk=job.pk)
        except Exception as exc:
            _operation_error(request, "Background job retry", exc)
    return _job_page(request, job, retry_form=form)


@capability_required("reconcile_finance", "manage_lifecycle")
def background_job_resolve(request, pk: int):
    job = get_object_or_404(ScheduledJob, pk=pk)
    if not can_manage_job(request.user, job):
        raise PermissionDenied("Your role cannot resolve this kind of job.")
    form = JobResolutionForm(request.POST or None, auto_id="resolve_%s")
    if request.method == "POST" and form.is_valid():
        try:
            staff_actions.resolve_job(
                actor=request.user,
                job_id=job.pk,
                resolution=form.cleaned_data["resolution"],
                reason=form.cleaned_data["reason"],
            )
            messages.success(
                request, "The failure left the active queue; its history was retained."
            )
            return redirect("admin_console:job-detail", pk=job.pk)
        except Exception as exc:
            _operation_error(request, "Background job resolution", exc)
    return _job_page(request, job, resolve_form=form)


@capability_required("reconcile_finance", "manage_lifecycle")
def background_job_bulk(request):
    if request.method != "POST":
        return redirect("admin_console:jobs")
    form = JobBulkActionForm(request.POST)
    raw_ids = request.POST.getlist("job_ids")
    try:
        job_ids = sorted({int(value) for value in raw_ids if int(value) > 0})
    except (TypeError, ValueError):
        job_ids = []
    if not form.is_valid() or not job_ids or len(job_ids) > 100:
        messages.error(request, "Select between 1 and 100 jobs and confirm the action.")
        return redirect(f'{reverse("admin_console:jobs")}?attention=1')
    try:
        with transaction.atomic():
            # Lock in stable order before any mutation so a concurrent worker
            # or second operator cannot split the selected set.
            locked = list(
                ScheduledJob.objects.select_for_update(no_key=True)
                .filter(pk__in=job_ids)
                .order_by("pk")
            )
            if len(locked) != len(job_ids) or any(
                row.status != ScheduledJob.Status.FAILED or row.resolution
                for row in locked
            ):
                raise ValueError("selected_jobs_changed")
            if any(not can_manage_job(request.user, row) for row in locked):
                raise PermissionDenied(
                    "Your role cannot manage every selected job kind."
                )
            for row in locked:
                before = {
                    "status": row.status,
                    "attempts": row.attempts,
                    "error_code": row.last_error_code,
                }
                if form.cleaned_data["action"] == "retry":
                    changed = retry_failed_job(job_id=row.pk)
                    action = "scheduled_job.retry_queued"
                    after = {"status": changed.status, "run_at": changed.run_at}
                else:
                    changed = resolve_failed_job(
                        job_id=row.pk,
                        actor_id=request.user.pk,
                        resolution=ScheduledJob.Resolution.DISMISSED,
                        reason=form.cleaned_data["reason"],
                    )
                    action = "scheduled_job.resolved"
                    after = {
                        "status": changed.status,
                        "resolution": changed.resolution,
                    }
                record_admin_action(
                    actor=request.user,
                    action=action,
                    target=changed,
                    before=before,
                    after=after,
                    reason=form.cleaned_data["reason"],
                    metadata={"bulk": True, "selection_size": len(locked)},
                )
        messages.success(request, f"Updated {len(job_ids)} audited job records.")
    except Exception as exc:
        _operation_error(request, "Bulk background job action", exc)
    return redirect(f'{reverse("admin_console:jobs")}?attention=1')


@capability_required("view_operational_incidents", "view_journeys")
def geography(request):
    return _geography_page(request)


def _geography_page(request, *, add_form=None, ask=None):
    """Places and routes. The sea views show their form or their question over it."""

    countries = [
        {
            "code": country.code,
            "name": country.name,
            "places": f"{country.place_count:,}",
            "selectable": ""
            if country.active_place_count == country.place_count
            else f"{country.active_place_count:,}",
        }
        for country in Country.objects.annotate(
            place_count=Count("places"),
            active_place_count=Count("places", filter=Q(places__active=True)),
        ).order_by("name")
    ]
    half = (len(countries) + 1) // 2
    places = Place.objects.count()
    active_places = Place.objects.filter(active=True).count()
    primary_mappings = AirportLocalityMapping.objects.filter(
        active=True,
        is_primary=True,
        relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
    ).count()
    airports = Place.objects.filter(place_type=Place.PlaceType.AIRPORT, active=True).count()
    lines = crossing_lines(request.user)
    if add_form is None and may_manage_crossings(request.user):
        add_form = SeaCrossingForm(auto_id="sea_%s")
    return _render(
        request,
        "admin/console/geography.html",
        {
            "title": "Places and routes",
            "country_columns": [countries[:half], countries[half:]] if countries else [],
            "places": f"{places:,}",
            "selectable_places": "" if active_places == places else f"{active_places:,}",
            "airports": f"{airports:,}",
            "primary_mappings": f"{primary_mappings:,}",
            # Which reviewed manifest this database actually holds. Counts alone
            # cannot answer "is this the catalogue the release shipped?" after a
            # partial or a superseded import; the digest can.
            "catalogue_import": GeographyCatalogueImport.objects.first(),
            "sea_switch": sea_switch_state(),
            "lines_on": [line for line in lines if line["is_on"]],
            "lines_off": [line for line in lines if not line["is_on"]],
            "add_form": add_form,
            "may_settings": has_admin_permission(request.user, "view_settings"),
            "ask": ask,
        },
    )


@capability_required("view_audit_log")
def audit_log(request):
    queryset = AdminAuditLog.readable_by(request.user).order_by("-created_at", "-id")
    queryset = _search(
        queryset,
        request,
        ("action", "target_type", "target_id", "reason", "reference", "actor__email"),
    )
    page_obj = _page(request, queryset)
    rows = []
    records = []
    for item in page_obj.object_list:
        rows.append({
            "cells": (
                lead_cell(
                    humanize_action(item.action),
                    display_name(item.actor),
                    href="",
                    person=item.actor,
                    icon="" if item.actor else "sliders",
                ),
                text_cell(
                    humanize_object(item.target_type),
                    f"#{item.target_id}" if item.target_id else "",
                ),
                {
                    **text_cell(item.reason, item.reference),
                    "css": "" if item.reason or item.reference else "x",
                },
                datetime_cell(item.created_at),
            )
        })
        records.append({"cells": (
            datetime_cell(item.created_at),
            text_cell(item.actor.email if item.actor else "System"),
            text_cell(item.action),
            text_cell(f"{item.target_type} {item.target_id}".strip()),
        )})
    return _table(
        request,
        title="Audit log",
        description="Who did what, on which record, when and why. Nothing here can be changed or deleted.",
        columns=("What was done", "On", "Reason", "When"),
        rows=rows,
        page_obj=page_obj,
        empty_title="No administrative actions",
        empty_text="No audited operator action matches this search.",
        search_placeholder="Staff email, record number or reason",
        template="admin/console/audit.html",
        context={"records": build_table(("When", "Who", "Stored action", "Record"), records)},
    )


#: Django app: its name here, and the console page to try before its raw lists.
_TECHNICAL_AREAS = {
    "accounts": ("Accounts", "users"),
    "admin_panel": ("Staff and audit", "audit"),
    "boosts": ("Boosts", "requests"),
    "core": ("Settings and events", "settings"),
    "deals": ("Deliveries", "deals"),
    "disputes": ("Disputes", "disputes"),
    "finance": ("Money", "finance-dashboard"),
    "handover": ("Handover codes", "deals"),
    "kyc": ("ID checks", "kyc-queue"),
    "locations": ("Places", "geography"),
    "matching": ("Matching", "requests"),
    "notifications": ("Notifications", "email"),
    "parcels": ("Parcels", "requests"),
    "ratings": ("Ratings", "reviews"),
    "token_blacklist": ("Sign-in tokens", ""),
    "trips": ("Trips", "journeys"),
}

#: Lists whose name Django builds wrongly from the model's class name.
_TECHNICAL_LISTS = {
    "Country": "Countries",
    "DisputeEvidence": "Dispute evidence",
    "HandoverCodeAccess": "Handover code views",
    "KycSubmission": "KYC submissions",
    "LedgerEntry": "Ledger entries",
    "Match": "Matches",
    "OAuthIdentity": "Sign-in identities",
}


@staff_member_required
def technical_records(request):
    if not admin.site.has_permission(request) or not request.user.is_superuser:
        raise PermissionDenied(
            "Technical records are limited to the owner/Super Admin."
        )
    areas = []
    for app in admin.site.get_app_list(request):
        name, route = _TECHNICAL_AREAS.get(app["app_label"], (app["name"], ""))
        line = console_menu.line_of(route) if route else None
        areas.append(
            {
                "name": name,
                "models": [
                    {**model, "name": _TECHNICAL_LISTS.get(model["object_name"], model["name"])}
                    for model in app["models"]
                ],
                "icon": line.icon if line else "records",
                "first": {"label": line.label, "url": reverse(f"admin_console:{route}")}
                if line and console_menu.may_open(request.user, route)
                else None,
            }
        )
    return _render(
        request,
        "admin/console/technical.html",
        {"title": "Technical records", "areas": areas},
    )
