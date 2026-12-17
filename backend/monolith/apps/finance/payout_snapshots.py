"""H0 routing freezes intent at funding; readiness never selects currency."""

from dataclasses import dataclass

from django.conf import settings
from django.core.exceptions import ValidationError
from django.db import transaction
from django.utils import timezone

from .models import (
    PaymentAttempt,
    PaymentOrder,
    Payout,
    PayoutEvent,
    TravelerPayoutMethod,
)
from .money import CURRENCY_EXPONENTS, convert_eur_cents


def deal_funding_order(deal_id):
    """The Deal's balance order whose capture funds its payout."""
    return (
        PaymentOrder.objects.filter(deal_id=deal_id, purpose="deal_balance")
        .exclude(status="cancelled")
        .order_by("-pk")
        .first()
    )


def funding_attempt(order):
    """Balance capture authority, with credited-deposit-only fallback."""
    attempt = (
        PaymentAttempt.objects.filter(
            order=order,
            status="succeeded",
            is_unapplied=False,
            succeeded_at__isnull=False,
        )
        .order_by("-succeeded_at", "-pk")
        .first()
    )
    if (
        attempt is None
        and order.credit_source_id
        and order.credited_eur_cents > 0
        and order.paid_eur_cents == 0
        and order.outstanding_eur_cents == 0
    ):
        attempt = (
            PaymentAttempt.objects.filter(
                order_id=order.credit_source_id,
                status="succeeded",
                is_unapplied=False,
                succeeded_at__isnull=False,
            )
            .order_by("-succeeded_at", "-pk")
            .first()
        )
    return attempt


SETTLEMENT_CURRENCY = {"stripe": "EUR", "chargily": "DZD"}
PROVIDER_FOR_SETTLEMENT = {
    currency: provider for provider, currency in SETTLEMENT_CURRENCY.items()
}


def posting_payment_currency(delivery_request_id: int) -> str | None:
    """The currency the request's paid posting payment settled in."""
    attempt = (
        PaymentAttempt.objects.filter(
            order__delivery_request_id=delivery_request_id,
            order__purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            order__status=PaymentOrder.Status.PAID,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
            succeeded_at__isnull=False,
        )
        .order_by("-succeeded_at", "-pk")
        .first()
    )
    return SETTLEMENT_CURRENCY.get(attempt.provider) if attempt else None


def choose_method(methods, provider):
    currency = SETTLEMENT_CURRENCY.get(provider)
    return next((m for m in methods if m.enabled and m.currency == currency), None)


def applied_sources(order, *, deposit=None):
    ids = [order.pk, deposit.pk] if deposit else source_order_ids(order)
    return tuple(
        PaymentAttempt.objects.filter(
            order_id__in=ids, status=PaymentAttempt.Status.SUCCEEDED, is_unapplied=False
        ).order_by("succeeded_at", "pk")
    )


def source_matches(attempt, *, currency, mode, rate=None):
    """Check the frozen rail, amount, environment and, for dinars, FX evidence."""
    if (
        SETTLEMENT_CURRENCY.get(attempt.provider) != currency
        or attempt.payment_currency != currency
        or mode not in ("test", "live")
        or attempt.provider_mode != mode
        or attempt.provider_amount_exponent != CURRENCY_EXPONENTS[currency]
    ):
        return False
    if currency == "EUR":
        return attempt.provider_amount_minor == attempt.amount_eur_cents
    return bool(
        attempt.fx_rate_micros
        and (rate is None or attempt.fx_rate_micros == rate)
        and attempt.fx_settings_version_id
        and attempt.fx_snapshot_at
        and attempt.fx_source
        and attempt.provider_amount_minor == convert_eur_cents(
            attempt.amount_eur_cents, to_currency="DZD", rate_micros=attempt.fx_rate_micros
        )
    )


def payout_source_matches(payout, attempt):
    return (
        attempt.status == PaymentAttempt.Status.SUCCEEDED
        and attempt.succeeded_at is not None
        and not attempt.is_unapplied
        and (payout.payout_currency != "DZD" or payout.fx_rate_micros)
        and source_matches(
            attempt, currency=payout.payout_currency, mode=payout.provider_mode,
            rate=payout.fx_rate_micros,
        )
    )


@dataclass(frozen=True, slots=True)
class FundingRoute:
    method: TravelerPayoutMethod
    funding_attempt: PaymentAttempt | None
    fx_source: PaymentAttempt | None


def order_methods(order, *, lock=False):
    traveler_id = order.deal.traveler_id
    if lock:
        from apps.core.financial_locks import lock_payout_method_set

        return lock_payout_method_set(traveler_id)
    return tuple(
        TravelerPayoutMethod.objects.filter(traveler_id=traveler_id, enabled=True)
        .select_related("current_version__stripe_account")
    )


def preflight(*, order, provider, mode, methods, sources, incoming=None):
    """One decision for a new checkout, a prospective capture, or deposit credit."""
    from .mode_safety import enforced, require_object_mode
    from .services import FundingRefused

    if not settings.PAYOUT_PROFILES_ENABLED:
        raise FundingRefused("payout_profiles_disabled", "Payment is paused until payout profiles are available.")
    if not any(method.enabled for method in methods):
        raise FundingRefused("payout_preference_required", "The traveler must choose a payout currency before payment.")
    method = choose_method(methods, provider)
    if method is None:
        raise FundingRefused("payment_currency_not_accepted", "The traveler does not accept this payment currency.")
    if method.currency == "EUR" and method.method == "manual":
        from .payout_manual_eur import manual_eur_enabled

        if not manual_eur_enabled():
            raise FundingRefused(
                "manual_eur_payouts_disabled", "Manual euro payouts are disabled."
            )

    credit = order.credited_eur_cents
    credit_sources = [attempt for attempt in sources if attempt.order_id == order.credit_source_id]
    balance_sources = [attempt for attempt in sources if attempt.order_id == order.pk]

    # P-1: a posting deposit captured in a currency this route does not settle
    # may pay Wassla's fee and nothing more. Its capture still backs that
    # credit in canonical cents, but it is not this route's funding: it is
    # never checked against the route and never chosen as its FX source (a
    # DZD route must not inherit a EUR deposit's rate). Credit past the fee --
    # a same-currency full credit after the traveler switched currency -- is a
    # route this balance cannot fund.
    fee_ids = {
        attempt.pk
        for attempt in credit_sources
        if SETTLEMENT_CURRENCY.get(attempt.provider) != method.currency
    }
    if fee_ids:
        deal = getattr(order, "deal", None)
        terms = getattr(deal, "terms", None) if deal is not None else None
        if credit > (int(terms.platform_total_minor) if terms else 0):
            raise FundingRefused(
                "funding_route_unavailable",
                "The existing payment cannot fund this route. Choose a compatible traveler or cancel and request a refund.",
            )
    matching_credit = [attempt for attempt in credit_sources if attempt.pk not in fee_ids]
    fx_source = (
        (matching_credit or balance_sources or [incoming])[0]
        if method.currency == "DZD"
        else None
    )
    rate = fx_source.fx_rate_micros if fx_source else None
    if (
        sum(attempt.amount_eur_cents for attempt in credit_sources) < credit
        or sum(attempt.amount_eur_cents for attempt in balance_sources) < order.paid_eur_cents
        or any(
            not attempt.succeeded_at
            or not source_matches(attempt, currency=method.currency, mode=mode, rate=rate)
            for attempt in sources
            if attempt.pk not in fee_ids
        )
        or incoming is not None and not source_matches(incoming, currency=method.currency, mode=mode, rate=rate)
    ):
        raise FundingRefused(
            "funding_route_unavailable",
            "The existing payment cannot fund this route. Choose a compatible traveler or cancel and request a refund.",
        )

    if enforced() and method.currency == "EUR":
        version = method.current_version
        if version and version.stripe_account:
            require_object_mode(version.stripe_account.provider_mode)
    if mode == "live" and method.currency == "DZD" and not settings.PAYOUT_DZD_EXECUTION_ENABLED:
        raise FundingRefused("funding_route_unavailable", "Manual DZD settlement is disabled for live funding.")
    funding_source = incoming or (balance_sources or matching_credit or [None])[-1]
    return FundingRoute(method, funding_source, fx_source)


def source_order_ids(order):
    ids = [order.pk]
    if order.credit_source_id and order.credited_eur_cents:
        ids.append(order.credit_source_id)
    return [pk for pk in ids if pk is not None]


@transaction.atomic
def create_snapshot(*, deal_id, traveler_id, amount_eur_cents, order=None, route=None):
    from apps.core.financial_locks import lock_deal_aggregate
    from .money import require_positive_cents
    from .services import FundingRefused

    require_positive_cents(amount_eur_cents)
    deal = lock_deal_aggregate(deal_id).deal
    if deal.traveler_id != traveler_id:
        raise ValidationError("Payout traveler does not own this Deal.")
    existing = Payout.objects.filter(deal_id=deal_id).first()
    if existing:
        return existing
    order = order or deal_funding_order(deal_id)
    if not order or order.deal_id != deal_id or order.purpose != "deal_balance":
        raise ValidationError("Payout funding order does not belong to this Deal.")
    if order.status != PaymentOrder.Status.PAID or order.outstanding_eur_cents:
        raise FundingRefused("funding_route_unavailable", "A fully covered balance is required for a payout.")
    if route is None:
        sources = applied_sources(order)
        source = funding_attempt(order)
        if source is None:
            raise FundingRefused("funding_route_unavailable", "Applied funding is required for a payout.")
        route = preflight(
            order=order, provider=source.provider, mode=source.provider_mode,
            methods=order_methods(order, lock=True), sources=sources,
        )
    source = route.funding_attempt
    if source is None:
        raise FundingRefused("funding_route_unavailable", "Applied funding is required for a payout.")

    method = route.method
    now = timezone.now()
    version = method.current_version
    if version and (version.method_id != method.pk or version.currency != method.currency):
        version = None
    if version and version.rail != ("manual" if method.method == "manual" else "stripe_transfer"):
        version = None
    profile = version.dzd_profile_revision if version else None
    if profile and profile.method_id != method.pk:
        profile = None
    account = version.stripe_account if version else None
    rail = version.rail if version else ("manual" if method.method == "manual" else "stripe_transfer")
    payout_method = "manual" if rail == "manual" else "stripe_transfer"
    amount = amount_eur_cents
    block = "" if version and method.status == "ready" else "payout_setup_required"
    values = dict(
        deal_id=deal_id,
        traveler_id=traveler_id,
        amount_eur_cents=amount,
        funded_amount_eur_cents=amount,
        snapshot_version=1,
        routing_policy_version="payout_routing_v2",
        snapshot_at=now,
        funding_attempt=source,
        funding_provider_snapshot=source.provider,
        provider_mode=source.provider_mode,
        state_version=1,
        method=payout_method,
        payout_currency=method.currency,
        payout_amount_exponent=CURRENCY_EXPONENTS[method.currency],
        method_version=version,
        active_instruction_version=version,
        stripe_account=account,
        dzd_profile_revision=profile,
    )
    if payout_method == "stripe_transfer":
        if account and (
            account.traveler_id != traveler_id or account.provider_mode != source.provider_mode
        ):
            block = "provider_mode_mismatch"
            values["stripe_account"] = None
        elif (
            not account or not account.active or not account.payouts_enabled
            or account.transfers_status != "active" or not account.eur_bank_present
        ):
            block = "payout_setup_required"
    elif method.currency == "EUR":
        from .payout_manual_profiles import approved_profile

        if not approved_profile(profile):
            block = "payout_setup_required"
    else:
        from .payout_manual_profiles import approved_profile

        if not approved_profile(profile):
            block = "payout_setup_required"
        fx = route.fx_source
        amount = convert_eur_cents(amount, to_currency="DZD", rate_micros=fx.fx_rate_micros)
        values.update(
            fx_source_attempt=fx,
            fx_rate_micros=fx.fx_rate_micros,
            fx_settings_version_id=fx.fx_settings_version_id,
            fx_snapshot_at=fx.fx_snapshot_at,
            fx_source=fx.fx_source,
            rounding_policy="ceil_whole_dzd_v1",
        )
    values.update(
        payout_amount_minor=amount,
        original_settlement_amount_minor=amount,
        block_reason=block,
    )
    # Protection is still open; block_reason is the separate setup projection.
    payout = Payout.objects.create(**values)
    PayoutEvent.objects.create(
        payout=payout,
        sequence=1,
        new_state=payout.status,
        reason_code="funding_snapshot",
    )
    from datetime import timedelta
    from .services import schedule_job
    from .models import ScheduledJob

    schedule_job(
        kind=ScheduledJob.Kind.PAYOUT_RELEASE_CHECK,
        key=f"payout_release_check:{payout.pk}",
        run_at=now + timedelta(hours=48),
        payload={"payout_id": payout.pk},
    )
    return payout
