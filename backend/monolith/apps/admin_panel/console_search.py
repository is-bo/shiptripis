"""Permission-scoped, read-only search across the guided console."""

from uuid import UUID

from django.conf import settings
from django.contrib.auth import get_user_model
from django.db.models import Exists, OuterRef, Q
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_GET

from apps.core.admin_display import format_eur
from apps.core.templatetags.console import day_label, parcel_icon
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.finance.models import PaymentAttempt, Payout
from apps.parcels.models import DeliveryRequest
from apps.support.models import SupportMessage, SupportThread
from apps.trips.models import Journey

from . import tracking_search
from .console_operations import with_delivery_state
from .console_presenters import state_look
from .console_views import STAGE_LOOK, _render, _search, capability_required
from .finance_dashboard import default_mode
from .permissions import has_admin_permission

SEARCH_CAPABILITIES = (
    "view_users", "view_requests", "view_journeys", "view_deals", "view_disputes",
    "view_payment_attempts", "view_payment_orders", "view_payouts", "answer_support",
)
LIMIT = 10


def may_search(user):
    return any(has_admin_permission(user, cap) for cap in SEARCH_CAPABILITIES)


def _matches(queryset, request, *, fields=(), paths=(), references=(), numeric=False, identifiers=()):
    query = request.GET["q"].strip()
    digits = query.isascii() and query.isdigit()
    matched = _search(queryset, request, () if digits else fields, tracking_paths=paths)
    exact = Q(pk__in=matched.values("pk"))
    try:
        reference = UUID(query)
    except ValueError:
        reference = None
    if reference:
        for field in references:
            exact |= Q(**{field: reference})
    for field in identifiers:
        exact |= Q(**{field: query})
    if numeric and digits and len(query) <= 18:
        exact |= Q(pk=int(query))
    return queryset.filter(exact)


def _name(user):
    return user.full_name or user.email


def _on(value):
    return f"{day_label(value)} at {timezone.localtime(value):%H:%M}"


#: "Trip 2841" is that trip only.
PREFIXES = {
    "trip": "Trips",
    "delivery": "Deliveries",
    "dispute": "Disputes",
    "payment": "Payments",
    "payout": "Payouts",
}


@require_GET
@capability_required(*SEARCH_CAPABILITIES)
def search(request):
    typed = query = request.GET.get("q", "").strip()
    groups = []
    typed_group = None
    parts = query.split()
    if len(parts) == 2 and parts[0].lower() in PREFIXES and parts[1].isascii() and parts[1].isdigit():
        typed_group = PREFIXES[parts[0].lower()]
        query = parts[1]
    number = query.isascii() and query.isdigit()
    valid = len(typed) <= 200 and (len(query) <= 18 if number else len(query) >= 2)
    if valid:
        def add(label, cap, queryset, route, display, **by):
            if typed_group and label != typed_group:
                return
            caps = (cap,) if isinstance(cap, str) else cap
            if not any(has_admin_permission(request.user, code) for code in caps):
                return
            rows = queryset.filter(pk=int(query)) if typed_group else _matches(queryset, request, **by)
            results = [
                {**display(row), "url": reverse("admin_console:" + route, args=(row.pk,))}
                for row in rows.order_by("-pk")[:LIMIT]
            ]
            if results:
                groups.append({"label": label, "results": results})

        add("People", "view_users",
            get_user_model().objects.only("pk", "full_name", "email", "is_kyc_verified"),
            "user-detail",
            lambda row: {
                "person": row, "verified": row.is_kyc_verified, "label": _name(row),
                "text": row.email if row.full_name else "",
            },
            fields=("email", "full_name"))
        add("Parcels", "view_requests", DeliveryRequest.objects.select_related("sender"),
            "request-detail",
            lambda row: {
                "picture": parcel_icon(row), "label": row.title or row.get_category_display(),
                "text": f"From {_name(row.sender)}, {row.tracking_number}",
                "state": row.get_status_display(), **state_look(row.status),
            },
            fields=("sender__email",), paths=tracking_search.REQUEST)
        add("Trips", "view_journeys",
            Journey.objects.select_related("traveler", "start_place", "destination_place"),
            "journey-detail",
            lambda row: {
                "picture": "plane", "label": f"Trip {row.pk}", "text": f"By {_name(row.traveler)}",
                "state": row.get_status_display(), **state_look(row.status),
            },
            fields=("traveler__email",), numeric=True)
        add("Deliveries", "view_deals",
            with_delivery_state(Deal.objects.select_related("sender", "traveler", "delivery_request")),
            "deal-detail",
            lambda row: {
                "picture": "box", "label": f"{_name(row.sender)} to {_name(row.traveler)}",
                "text": f"Delivery {row.pk}, {row.delivery_request.tracking_number}",
                "state": row.stage, **STAGE_LOOK[row.stage],
            },
            fields=("sender__email", "traveler__email"), paths=tracking_search.DEAL, numeric=True)
        add("Disputes", "view_disputes",
            Dispute.objects.exclude(Q(deal__sender=request.user) | Q(deal__traveler=request.user)),
            "dispute-detail",
            lambda row: {
                "picture": "scales", "label": row.get_category_display(),
                "text": f"Dispute {row.pk}, {row.public_reference}",
                "state": row.get_status_display(), **state_look(row.status),
            },
            paths=tracking_search.DISPUTE, references=("public_reference",), numeric=True)
        add("Payments", ("view_payment_attempts", "view_payment_orders"),
            PaymentAttempt.objects.filter(provider_mode=default_mode()).select_related("order", "payer"),
            "payment-detail",
            lambda row: {
                "picture": "card",
                "label": format_eur(row.amount_eur_cents) + (f" from {_name(row.payer)}" if row.payer else ""),
                "text": f"Payment {row.pk} by {row.get_provider_display()}, {_on(row.created_at)}",
                "state": row.get_status_display(), **state_look(row.status),
            },
            fields=("payer__email",), paths=tracking_search.ATTEMPT,
            references=("order__public_reference",), numeric=True,
            identifiers=("provider_payment_id", "provider_session_id", "provider_charge_id"))
        payouts = Payout.objects.filter(provider_mode=default_mode()).select_related("traveler")
        if not settings.PAYOUT_PROFILES_ENABLED or not all(
            has_admin_permission(request.user, cap)
            for cap in ("view_payout_sensitive", "view_payout_evidence")
        ):
            payouts = payouts.exclude(method=Payout.Method.MANUAL, snapshot_version__gt=0)
        add("Payouts", "view_payouts", payouts, "payout-detail",
            lambda row: {
                "picture": "wallet", "label": f"{format_eur(row.amount_eur_cents)} to {_name(row.traveler)}",
                "text": f"Payout {row.pk}, {row.public_reference}",
                "state": row.get_status_display(), **state_look(row.status),
            },
            paths=tracking_search.PAYOUT, references=("public_reference",), numeric=True)
        if not typed_group and has_admin_permission(request.user, "answer_support"):
            threads = (
                SupportThread.objects.exclude(member=request.user)
                .select_related("member")
                .only("pk", "member_id", "member__full_name", "member__email")
            )
            condition = Q(member__email__icontains=query) | Q(member__full_name__icontains=query)
            by_number = tracking_search.tracking_number_condition(
                query, ("deal__delivery_request__tracking_number",)
            )
            if by_number is not None:
                condition |= Exists(
                    SupportMessage.objects.filter(by_number, thread_id=OuterRef("pk"))
                )
            rows = threads.filter(condition).order_by("-last_message_at", "-pk")[:LIMIT]
            results = [
                {
                    "person": row.member,
                    "label": _name(row.member),
                    "text": row.member.email if row.member.full_name else "",
                    "url": reverse("admin_console:support-chat", args=(row.member_id,)),
                }
                for row in rows
            ]
            if results:
                groups.append({"label": "Support messages", "results": results})
    return _render(request, "admin/console/search.html", {
        "title": f"Results for {typed[:200]}" if typed else "Search",
        "query": typed[:200],
        "groups": groups,
        "found": sum(len(group["results"]) for group in groups),
        "valid_query": valid,
        "may_search_people": has_admin_permission(request.user, "view_users"),
    })
