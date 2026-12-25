"""J2's mandatory H5 financial regression, on synthetic TEST data.

Boosts have their own order. A paid increase counts once toward the deal,
and the commission only enters earnings at funding.

The world below runs the whole sender-side path through production services and
the real mock provider rail: the full posting price paid by a guest, a Boost,
the sender paying the Boost balance, funding, and a settled Deal. Then every
comparison H5 makes has to report a zero difference and zero row mismatches, the
ledger has to balance transaction by transaction, and integrity has to say `ok`.

No real provider is contacted. Captures are built as rows and driven through
`reconcile_attempt`, which is the path a provider webhook takes once the network
is already behind it -- the same technique the H3/H5 harness uses -- and the
module asserts the TEST mode and the absence of any live key explicitly.

The world runs with payout profiles on, the payout path production takes, so
H5's traveler comparisons read the Payout row production would write.
"""

from __future__ import annotations

import pytest
from django.conf import settings
from django.db import connection
from django.db.models import Sum
from django.test import override_settings
from django.utils import timezone

from apps.finance.tests.factories import boost_order
from apps.finance.control_plane.filters import Scope
from apps.finance.control_plane.snapshot import build_snapshot
from apps.finance.models import (
    LedgerEntry,
    PaymentAttempt,
    PaymentOrder,
    Payout,
    PayoutMethodVersion,
    StripePayoutAccount,
)
from apps.finance.payout_profiles import set_preference
from apps.finance.services import (
    create_guest_link,
    reconcile_attempt,
)
from apps.finance.settlement import assert_deal_reconciles

from .factories import build_scenario, posting_order_for
from .payout_execution_harness import BANK, CONNECTED, CONTROLLER_SUMMARY, H3_SETTINGS

pytestmark = [
    pytest.mark.django_db(transaction=True),
    pytest.mark.skipif(
        connection.vendor != "postgresql", reason="H5 requires PostgreSQL snapshots"
    ),
]

#: Reward 2000 + commission 500 + boost 800 + boost commission 200.
EXPECTED_BALANCE = 3_500
#: Reward 2000 + commission 500: the full fixed posting price.
DEPOSIT = 2_500


@pytest.fixture(autouse=True)
def seeded_business_settings():
    """A transactional test truncates tables; the seeded revision must return.

    Rebuilt through J2's own migration function rather than a hand-written
    policy dict, so this test can never pass against a set of commercial inputs
    the migration does not actually produce.
    """

    from apps.core.tests.business_settings_seed import seed_business_settings

    # Testing "is anything active?" is not enough: a revision restored from
    # part-way along the chain is active and still has no J2 boost commission.
    seed_business_settings()


def _scope(**values) -> Scope:
    return Scope.parse({"mode": "test", **values})


def _capture(order, *, tag, **extra):
    """Settle one order on the Stripe TEST rail through the webhook path."""

    outstanding = int(order.outstanding_eur_cents)
    attempt = PaymentAttempt.objects.create(
        order=order,
        provider="stripe",
        provider_mode="test",
        amount_eur_cents=outstanding,
        payment_currency="EUR",
        provider_amount_minor=outstanding,
        idempotency_key=f"j2h5-{tag}",
        provider_session_id=f"cs_j2h5_{tag}",
        provider_payment_id=f"pi_j2h5_{tag}",
        status=PaymentAttempt.Status.CHECKOUT_PENDING,
        **extra,
    )
    reconcile_attempt(
        attempt_id=attempt.pk,
        outcome="succeeded",
        provider_payment_id=f"pi_j2h5_{tag}",
        provider_amount_minor=outstanding,
        provider_currency="EUR",
    )
    attempt.refresh_from_db()
    return attempt


def _give_traveler_a_eur_payout_route(traveler):
    """The H3 payout profile a real TEST traveler has before a Deal funds."""

    method = set_preference(
        actor=traveler,
        currency="EUR",
        enabled=True,
        country="FR",
        expected_revision=0,
    )
    account = StripePayoutAccount.objects.create(
        traveler=traveler,
        platform_id=settings.STRIPE_CONNECT_PLATFORM_ACCOUNT_ID,
        provider_account_id=CONNECTED,
        provider_mode="test",
        declared_country="FR",
        verified_country="FR",
        creation_operation_key="j2h5-account",
        status="ready",
        transfers_status="active",
        payouts_enabled=True,
        details_submitted=True,
        eur_bank_present=True,
        external_account_id=BANK,
        default_currency="eur",
        controller_summary=dict(CONTROLLER_SUMMARY),
        payout_schedule_interval="manual",
        readiness_checked_at=timezone.now(),
    )
    version = PayoutMethodVersion.objects.create(
        method=method,
        sequence=2,
        rail="stripe_transfer",
        currency="EUR",
        country="FR",
        stripe_account=account,
        policy_version="payout_profile_v1",
        consent_at=timezone.now(),
        created_by=traveler,
    )
    method.current_version, method.status = version, "ready"
    method.save(update_fields=["current_version", "status"])
    return method


def _build_world():
    """One J2 delivery, paid the J2 way, through production services only."""

    from .test_phase8fc_provider_currency import enable_in_active_settings

    enable_in_active_settings(stripe_enabled=True)
    scenario = build_scenario(prefix="j2h5", open_request=False)
    request = scenario.delivery_request

    # The full fixed posting price, computed and frozen by the server.
    deposit = posting_order_for(request)

    # Somebody else pays the deposit. Same order, same rail, same ledger.
    issued = create_guest_link(order_id=deposit.pk, actor_id=scenario.sender.pk)
    _capture(
        deposit,
        tag="deposit",
        guest_link=issued.link,
        guest_email="relative@example.com",
    )
    request.refresh_from_db()

    # Paying it published the request, so the Boost is now the sender's to set.
    boost = boost_order(
        delivery_request_id=request.pk,
        actor_id=scenario.sender.pk,
        amount_eur_cents=800,
    )
    request.refresh_from_db()

    _capture(boost, tag="boost")
    _give_traveler_a_eur_payout_route(scenario.traveler)
    deal = scenario.accept()
    balance = scenario.balance_order()
    return scenario, deal, balance, deposit


@override_settings(
    **H3_SETTINGS,
    STRIPE_WEBHOOK_SECRET="whsec_j2_h5_fixture",
    STRIPE_PUBLISHABLE_KEY="pk_test_j2_h5_fixture",
)
def test_j2_economics_reconcile_in_the_finance_control_plane():
    scenario, deal, balance, deposit = _build_world()

    # --- the money is what J2 says it is ---------------------------------
    assert balance.amount_eur_cents == EXPECTED_BALANCE
    balance.refresh_from_db()
    assert balance.credited_eur_cents == EXPECTED_BALANCE
    assert balance.paid_eur_cents == 0
    assert balance.outstanding_eur_cents == 0
    assert deal.terms.boost_amount_minor == 800
    assert deal.terms.boost_platform_fee_minor == 200
    # The Traveler is owed the reward plus the whole Boost.
    assert Payout.objects.get(deal=deal).amount_eur_cents == 2_800

    # --- the Deal's own subledger nets to zero ---------------------------
    assert assert_deal_reconciles(deal.pk)["net"] == 0

    # --- H5 reconciliation ------------------------------------------------
    snapshot = build_snapshot(_scope())
    integrity = snapshot["integrity"]

    assert integrity["status"] == "ok", integrity
    for name, comparison in integrity["comparisons"].items():
        assert comparison["difference_eur_cents"] == 0, (name, comparison)
        assert comparison["row_mismatches"] == 0, (name, comparison)
    assert integrity["unbalanced_transaction_count"] == 0
    assert not any(integrity["data_issues"].values()), integrity["data_issues"]

    metrics = snapshot["metrics"]
    # Funded volume is the cash that actually arrived: the deposit plus what
    # the balance still needed. The Boost is inside it, counted once.
    assert metrics["gross_funded"]["amount_eur_cents"] == EXPECTED_BALANCE
    assert metrics["deposits_collected"]["amount_eur_cents"] == DEPOSIT
    # Boost commission is recognized only at funding.
    assert metrics["boost_commission"]["amount_eur_cents"] == 200
    # Base commission and Boost commission are both pending until the Deal
    # closes, and neither is double counted.
    assert metrics["pending_earnings"]["amount_eur_cents"] == 700
    assert metrics["recognized_revenue"]["amount_eur_cents"] == 0
    assert metrics["traveler_outstanding"]["amount_eur_cents"] == 2_800
    assert metrics["refunds_finalized"]["amount_eur_cents"] == 0

    # --- every ledger transaction balances --------------------------------
    unbalanced = (
        LedgerEntry.objects.order_by()
        .values("transaction_id")
        .annotate(net=Sum("amount_eur_cents"))
        .exclude(net=0)
        .count()
    )
    assert unbalanced == 0

    # --- and nothing real was charged -------------------------------------
    boost = PaymentOrder.objects.get(purpose=PaymentOrder.Purpose.BOOST, deal=deal)
    assert boost.paid_eur_cents == EXPECTED_BALANCE - DEPOSIT
    providers = set(
        PaymentOrder.objects.filter(pk__in=[boost.pk, deposit.pk])
        .values_list("attempts__provider", flat=True)
        .distinct()
    )
    assert providers == {"stripe"}
    assert settings.STRIPE_SECRET_KEY.startswith("sk_test_")
    modes = set(
        PaymentOrder.objects.filter(pk__in=[boost.pk, deposit.pk])
        .values_list("attempts__provider_mode", flat=True)
        .distinct()
    )
    assert modes == {"test"}
    assert scenario.sender.email.endswith("@example.com")


@override_settings(
    **H3_SETTINGS,
    STRIPE_WEBHOOK_SECRET="whsec_j2_h5_fixture",
    STRIPE_PUBLISHABLE_KEY="pk_test_j2_h5_fixture",
)
def test_control_plane_includes_boost_in_held_credited_and_refunded():
    from apps.parcels.services import cancel_delivery_request

    from apps.finance.tests.factories import posting_order_for

    scenario = build_scenario(prefix="j2h5-open", open_request=False)
    request = scenario.delivery_request
    deposit = posting_order_for(request)
    _capture(deposit, tag="open-deposit")
    request.refresh_from_db()
    boost = boost_order(
        delivery_request_id=request.pk,
        actor_id=scenario.sender.pk,
        amount_eur_cents=800,
    )
    _capture(boost, tag="open-boost")

    held = build_snapshot(_scope())["metrics"]
    assert held["deposits_collected"]["amount_eur_cents"] == DEPOSIT
    assert held["deposits_held"]["amount_eur_cents"] == DEPOSIT + 1_000
    assert held["deposits_refunded"]["amount_eur_cents"] == 0

    cancel_delivery_request(request_id=request.pk, actor_id=scenario.sender.pk)
    from apps.finance.models import PaymentRefund
    from apps.finance.providers.base import RefundResult
    from apps.finance.services import apply_refund_observation

    for refund in PaymentRefund.objects.select_related("attempt"):
        apply_refund_observation(
            refund_id=refund.pk,
            result=RefundResult(
                provider_refund_id=f"re_j2h5_{refund.pk}",
                succeeded=True,
                status="succeeded",
                amount_minor=refund.provider_amount_minor,
                currency=refund.attempt.payment_currency,
                payment_intent=refund.attempt.provider_payment_id,
                metadata_key=refund.idempotency_key,
            ),
        )

    after_refund = build_snapshot(_scope())["metrics"]
    assert after_refund["deposits_held"]["amount_eur_cents"] == 0
    assert after_refund["deposits_refunded"]["amount_eur_cents"] == DEPOSIT + 1_000

    # Credited path includes Boost credit too.
    _, _, _, _ = _build_world()
    credited = build_snapshot(_scope())["metrics"]
    assert credited["deposits_held"]["amount_eur_cents"] == 0
    assert credited["deposits_credited"]["amount_eur_cents"] == EXPECTED_BALANCE

