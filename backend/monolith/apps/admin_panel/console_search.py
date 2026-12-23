"""Permission-scoped, read-only search across the guided console."""

from uuid import UUID

from django.conf import settings
from django.contrib.auth import get_user_model
from django.db.models import Exists, OuterRef, Q
from django.urls import reverse
from django.views.decorators.http import require_GET

from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.finance.models import PaymentAttempt, Payout
from apps.parcels.models import DeliveryRequest
from apps.support.models import SupportMessage, SupportThread
from apps.trips.models import Journey

from . import tracking_search
from .console_views import _render, _search, capability_required
from .finance_dashboard import default_mode
from .permissions import has_admin_permission

SEARCH_CAPABILITIES = (
    "view_users", "view_requests", "view_journeys", "view_deals", "view_disputes",
    "view_payment_attempts", "view_payment_orders", "view_payouts", "answer_support",
)
LIMIT = 10


def may_search(user):
    return any(has_admin_permission(user, cap) for cap in SEARCH_CAPABILITIES)


def _matches(queryset, request, fields=(), paths=(), references=(), numeric=False, identifiers=()):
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


@require_GET
@capability_required(*SEARCH_CAPABILITIES)
def search(request):
    query = request.GET.get("q", "").strip()
    groups = []
    prefixes = {"trip": "Trips", "delivery": "Deliveries", "dispute": "Disputes",
                "payment": "Payments", "payout": "Payouts"}
    typed_group = None
    parts = query.split()
    if len(parts) == 2 and parts[0].lower() in prefixes and parts[1].isascii() and parts[1].isdigit():
        typed_group = prefixes[parts[0].lower()]
        query = parts[1]
    valid = len(request.GET.get("q", "").strip()) <= 200 and not (
        query.isascii() and query.isdigit() and len(query) > 18
    ) and (
        2 <= len(query) or (query.isascii() and query.isdigit())
    )
    if valid:
        def add(label, cap, queryset, route, display, *, fields=(), paths=(), references=(), numeric=False, identifiers=()):
            if typed_group and label != typed_group:
                return
            caps = (cap,) if isinstance(cap, str) else cap
            if not any(has_admin_permission(request.user, code) for code in caps):
                return
            if typed_group:
                rows = queryset.filter(pk=int(query)) if len(query) <= 18 else queryset.none()
            else:
                rows = _matches(queryset, request, fields, paths, references, numeric, identifiers)
            rows = rows.order_by("-pk")[:LIMIT]
            results = [
                {"label": display(row), "url": reverse("admin_console:" + route, args=(row.pk,))}
                for row in rows
            ]
            if results:
                groups.append({"label": label, "results": results})

        add("People", "view_users", get_user_model().objects.only("pk", "full_name", "email"), "user-detail",
            lambda row: f"{row.full_name} · {row.email}" if row.full_name else row.email,
            fields=("email", "full_name"))
        add("Parcels", "view_requests", DeliveryRequest.objects.only("pk", "tracking_number"), "request-detail",
            lambda row: row.tracking_number, fields=("sender__email",), paths=tracking_search.REQUEST)
        add("Trips", "view_journeys", Journey.objects.only("pk"), "journey-detail",
            lambda row: f"Trip {row.pk}", fields=("traveler__email",), numeric=True)
        add("Deliveries", "view_deals", Deal.objects.select_related("delivery_request").only("pk", "delivery_request__tracking_number"), "deal-detail",
            lambda row: f"Delivery {row.pk} · {row.delivery_request.tracking_number}",
            fields=("sender__email", "traveler__email"), paths=tracking_search.DEAL, numeric=True)
        add("Disputes", "view_disputes",
            Dispute.objects.exclude(Q(deal__sender=request.user) | Q(deal__traveler=request.user)).only("pk", "public_reference"),
            "dispute-detail", lambda row: f"Dispute {row.pk} · {row.public_reference}",
            paths=tracking_search.DISPUTE, references=("public_reference",), numeric=True)
        add("Payments", ("view_payment_attempts", "view_payment_orders"),
            PaymentAttempt.objects.filter(provider_mode=default_mode()).select_related("order").only("pk", "order__public_reference"),
            "payment-detail", lambda row: f"Payment {row.pk} · {row.order.public_reference}",
            fields=("payer__email",), paths=tracking_search.ATTEMPT,
            references=("order__public_reference",), numeric=True,
            identifiers=("provider_payment_id", "provider_session_id", "provider_charge_id"))
        payouts = Payout.objects.filter(provider_mode=default_mode()).only("pk", "public_reference")
        if not settings.PAYOUT_PROFILES_ENABLED or not all(
            has_admin_permission(request.user, cap)
            for cap in ("view_payout_sensitive", "view_payout_evidence")
        ):
            payouts = payouts.exclude(method=Payout.Method.MANUAL, snapshot_version__gt=0)
        add("Payouts", "view_payouts", payouts,
            "payout-detail", lambda row: f"Payout {row.pk} · {row.public_reference}",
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
                    "label": (
                        f"{row.member.full_name} · {row.member.email}"
                        if row.member.full_name
                        else row.member.email
                    ),
                    "url": reverse("admin_console:support-chat", args=(row.member_id,)),
                }
                for row in rows
            ]
            if results:
                groups.append({"label": "Support messages", "results": results})
    return _render(request, "admin/console/search.html", {
        "title": "Console search", "query": request.GET.get("q", "").strip()[:200], "groups": groups,
        "valid_query": valid,
        "may_search_people": has_admin_permission(request.user, "view_users"),
    })
