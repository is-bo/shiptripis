"""The owner's refund policy of 2026-12-03, and the M4 two-currency split.

**Part 1.** The owner fixed what a late sender cancellation moves: the traveler
gets 25% of the base reward (rounded up, Boost excluded) capped at EUR 15.00,
Wassla keeps its base service fee, and everything else goes back to the sender.
A sender no-show moves the same money; a traveler no-show, a dispute decided
for the sender and an unmatched request refund in full, fee included. The
tests assert the ledger, not just the response, because a plausible number with
stranded cents would otherwise pass.

**Part 2 (M4).** A posting deposit captured in another currency than the
payout's may pay only Wassla's fee. When a split lowers the fee below that
credit, the sender's refund must take the excess out of the deposit first, in
the deposit's own currency, so the balance still covers the traveler's award
in a currency its payout planner accepts. Both directions are exercised, with
the real planners proving the award stays payable.
"""

from __future__ import annotations

from copy import deepcopy
from datetime import timedelta

import pytest

from django.db import transaction
from django.test import TestCase, override_settings
from django.utils import timezone

from apps.boosts.services import set_boost_intent
from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.deals.cancellation import (
    cancel_funded_deal,
    late_sender_split,
    record_no_show,
)
from apps.deals.models import Deal, DealEvent, DealLegAllocation
from apps.deals.tests.phase4_factories import (
    Phase4Scenario,
    confirm_pickup,
    enable_mock_rail,
    fund_scenario,
    record_recipient,
)
from apps.disputes.models import Dispute
from apps.disputes.services import open_dispute, resolve_dispute
from apps.finance import jobs
from apps.finance.models import (
    LedgerAccount,
    LedgerEntry,
    PaymentAttempt,
    PaymentRefund,
    Payout,
    PayoutFundingAllocation,
)
from apps.finance.payout_execution import plan_source_slices
from apps.finance.policy import Phase3Policy
from apps.finance.services import ensure_posting_deposit_order
from apps.finance.settlement import (
    DealMoney,
    SettlementError,
    apply_settlement,
    assert_deal_reconciles,
    plan_settlement,
    read_deal_money,
)
from apps.finance.tests import test_p_series_cross_currency_deposit as p_series
from apps.finance.tests import test_posting_deposit as posting_deposits
from apps.finance.tests.factories import (
    build_scenario,
    enable_test_chargily,
    pay_order_with_mock,
    pending_test_capture,
    reconcile_test_capture,
)
from apps.finance.tests.test_p_series_cross_currency_deposit import (  # noqa: F401
    _reviewed_dzd_traveler,
    manual_dzd_setup,
)
from apps.parcels.models import DeliveryRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

POLICY = {
    "sender_free_cutoff_seconds": 86_400,
    "sender_late_compensation_bps": 2_500,
    "sender_late_compensation_cap_eur_cents": 1_500,
    "sender_late_platform_fee_bps": 10_000,
}


def _money(
    *,
    reward: int,
    fee: int,
    collected: int,
    boost: int = 0,
    boost_fee: int = 0,
) -> DealMoney:
    return DealMoney(
        deal_id=1,
        balance_order_id=1,
        deposit_order_id=None,
        balance_cash_eur_cents=collected,
        deposit_cash_eur_cents=0,
        credited_eur_cents=0,
        base_traveler_reward_eur_cents=reward,
        base_platform_fee_eur_cents=fee,
        traveler_reward_eur_cents=reward + boost,
        platform_fee_eur_cents=fee + boost_fee,
        sender_total_eur_cents=reward + boost + fee + boost_fee,
    )


def _refunds(deal_id: int) -> int:
    return int(
        sum(
            PaymentRefund.objects.filter(order__deal_id=deal_id)
            .exclude(status=PaymentRefund.Status.FAILED)
            .values_list("amount_eur_cents", flat=True)
        )
    )


def _late(scenario: Phase4Scenario) -> None:
    Deal.objects.filter(pk=scenario.deal.pk).update(
        agreed_pickup_at=timezone.now() + timedelta(hours=2)
    )


def _early(scenario: Phase4Scenario) -> None:
    Deal.objects.filter(pk=scenario.deal.pk).update(
        agreed_pickup_at=timezone.now() + timedelta(hours=48)
    )


# --- Part 1: the split itself --------------------------------------------------


class LateSenderSplitTests(TestCase):
    def test_the_quarter_is_rounded_up_to_the_cent(self):
        # 25% of 20.01 EUR is 5.0025 EUR: the traveler is never short-changed.
        compensation, fee_kept = late_sender_split(
            _money(reward=2_001, fee=501, collected=2_502), POLICY
        )
        assert (compensation, fee_kept) == (501, 501)

    def test_the_cap_binds_above_fifteen_euros(self):
        compensation, fee_kept = late_sender_split(
            _money(reward=100_000, fee=25_000, collected=125_000), POLICY
        )
        assert compensation == 1_500
        assert fee_kept == 25_000

    def test_the_boost_and_its_commission_are_not_counted(self):
        compensation, fee_kept = late_sender_split(
            _money(
                reward=2_000,
                fee=500,
                boost=10_000,
                boost_fee=2_500,
                collected=15_000,
            ),
            POLICY,
        )
        assert (compensation, fee_kept) == (500, 500)

    def test_a_small_collection_never_yields_a_negative_refund(self):
        money = _money(reward=2_000, fee=500, collected=300)
        compensation, fee_kept = late_sender_split(money, POLICY)
        assert (compensation, fee_kept) == (300, 0)
        plan = plan_settlement(
            money=money,
            sender_refund_eur_cents=300 - compensation - fee_kept,
            traveler_payout_eur_cents=compensation,
        )
        assert plan.sender_refund_eur_cents == 0
        assert (
            plan.sender_refund_eur_cents
            + plan.traveler_payout_eur_cents
            + plan.platform_fee_eur_cents
            == money.collected_eur_cents
        )


class LateCancellationServiceTests(TestCase):
    def setUp(self):
        self.scenario = fund_scenario(
            self.client, prefix="m4-late", reward_eur_cents=2_000
        )
        record_recipient(self.scenario)
        _late(self.scenario)

    def test_a_late_sender_cancellation_keeps_the_fee_and_pays_a_quarter(self):
        money = read_deal_money(self.scenario.deal)
        quote = cancel_funded_deal(
            deal_id=self.scenario.deal.pk, actor_id=self.scenario.sender.pk
        )

        assert quote.is_late is True
        assert quote.traveler_compensation_eur_cents == 500
        assert quote.platform_fee_eur_cents == 500
        assert quote.sender_refund_eur_cents == money.collected_eur_cents - 1_000
        assert _refunds(self.scenario.deal.pk) == money.collected_eur_cents - 1_000
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.PARTIALLY_REFUNDED

        payout = Payout.objects.get(deal_id=self.scenario.deal.pk)
        assert payout.amount_eur_cents == 500

        balances = assert_deal_reconciles(self.scenario.deal.pk)
        assert balances["net"] == 0
        assert balances[LedgerAccount.PLATFORM_COMMISSION] == -500
        assert balances[LedgerAccount.TRAVELER_PAYABLE] == -500

    def test_the_cap_binds_on_a_large_reward(self):
        scenario = fund_scenario(
            self.client, prefix="m4-late-cap", reward_eur_cents=20_000
        )
        record_recipient(scenario)
        _late(scenario)
        money = read_deal_money(scenario.deal)

        quote = cancel_funded_deal(deal_id=scenario.deal.pk, actor_id=scenario.sender.pk)

        assert quote.traveler_compensation_eur_cents == 1_500
        assert quote.platform_fee_eur_cents == 5_000
        assert quote.sender_refund_eur_cents == money.collected_eur_cents - 6_500
        assert assert_deal_reconciles(scenario.deal.pk)["net"] == 0

    def test_an_early_sender_cancellation_refunds_the_fee_in_full(self):
        _early(self.scenario)
        money = read_deal_money(self.scenario.deal)
        quote = cancel_funded_deal(
            deal_id=self.scenario.deal.pk, actor_id=self.scenario.sender.pk
        )

        assert quote.is_late is False
        assert quote.sender_refund_eur_cents == money.collected_eur_cents
        assert quote.traveler_compensation_eur_cents == 0
        assert quote.platform_fee_eur_cents == 0
        assert _refunds(self.scenario.deal.pk) == money.collected_eur_cents
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.REFUNDED
        assert assert_deal_reconciles(self.scenario.deal.pk)["net"] == 0

    def test_exactly_on_the_cutoff_counts_as_late(self):
        Deal.objects.filter(pk=self.scenario.deal.pk).update(
            agreed_pickup_at=timezone.now() + timedelta(hours=24)
        )
        quote = cancel_funded_deal(
            deal_id=self.scenario.deal.pk, actor_id=self.scenario.sender.pk
        )
        assert quote.is_late is True
        assert quote.traveler_compensation_eur_cents == 500


class BoostedLateCancellationTests(TestCase):
    def test_the_boost_and_its_commission_go_back_to_the_sender(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="m4-boost")
        set_boost_intent(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=1_000,
        )
        deal = scenario.accept(reward_eur_cents=2_000)
        pay_order_with_mock(self.client, scenario.balance_order())
        wrapped = Phase4Scenario(base=scenario)
        record_recipient(wrapped)
        _late(wrapped)

        quote = cancel_funded_deal(deal_id=deal.pk, actor_id=scenario.sender.pk)

        assert deal.terms.boost_amount_minor == 1_000
        assert deal.terms.boost_platform_fee_minor == 250
        # 25% of the base reward and the base fee; never the Boost or its fee.
        assert quote.traveler_compensation_eur_cents == 500
        assert quote.platform_fee_eur_cents == 500
        assert quote.collected_eur_cents == 3_750
        assert quote.sender_refund_eur_cents == 3_750 - 1_000
        assert assert_deal_reconciles(deal.pk)["net"] == 0


class FullRefundTests(TestCase):
    def setUp(self):
        self.scenario = fund_scenario(self.client, prefix="m4-full")
        record_recipient(self.scenario)
        # A no-show is recorded only once the pickup time has passed (A6).
        Deal.objects.filter(pk=self.scenario.deal.pk).update(
            agreed_pickup_at=timezone.now() - timedelta(minutes=1)
        )

    def test_a_traveler_cancellation_refunds_the_fee_in_full(self):
        money = read_deal_money(self.scenario.deal)
        quote = cancel_funded_deal(
            deal_id=self.scenario.deal.pk, actor_id=self.scenario.traveler.pk
        )
        assert quote.sender_refund_eur_cents == money.collected_eur_cents
        assert quote.platform_fee_eur_cents == 0
        assert _refunds(self.scenario.deal.pk) == money.collected_eur_cents
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.REFUNDED

    def test_a_traveler_no_show_refunds_the_fee_in_full(self):
        money = read_deal_money(self.scenario.deal)
        result = record_no_show(
            deal_id=self.scenario.deal.pk,
            party=Deal.NoShowParty.TRAVELER,
            admin_actor_id=self.scenario.admin.pk,
        )
        assert result["sender_refunded"] is True
        assert _refunds(self.scenario.deal.pk) == money.collected_eur_cents
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.REFUNDED
        assert assert_deal_reconciles(self.scenario.deal.pk)["net"] == 0


class SenderNoShowTests(TestCase):
    def setUp(self):
        self.scenario = fund_scenario(self.client, prefix="m4-noshow")
        record_recipient(self.scenario)
        # A no-show is recorded only once the pickup time has passed (A6).
        Deal.objects.filter(pk=self.scenario.deal.pk).update(
            agreed_pickup_at=timezone.now() - timedelta(minutes=1)
        )

    def test_the_default_moves_the_same_money_as_a_late_cancellation(self):
        money = read_deal_money(self.scenario.deal)
        result = record_no_show(
            deal_id=self.scenario.deal.pk,
            party=Deal.NoShowParty.SENDER,
            admin_actor_id=self.scenario.admin.pk,
        )

        assert result["sender_refunded"] is True
        assert _refunds(self.scenario.deal.pk) == money.collected_eur_cents - 1_000
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.PARTIALLY_REFUNDED
        assert DealLegAllocation.objects.filter(
            deal_id=self.scenario.deal.pk
        ).exclude(status=DealLegAllocation.Status.RELEASED).count() == 0
        event = DealEvent.objects.get(
            deal_id=self.scenario.deal.pk,
            kind=DealEvent.Kind.COMPENSATION_APPLIED,
        )
        assert event.payload["basis"] == "sender_no_show"
        assert event.payload["traveler_compensation_eur_cents"] == 500
        assert assert_deal_reconciles(self.scenario.deal.pk)["net"] == 0

    def test_the_full_refund_override_returns_everything(self):
        money = read_deal_money(self.scenario.deal)
        result = record_no_show(
            deal_id=self.scenario.deal.pk,
            party=Deal.NoShowParty.SENDER,
            admin_actor_id=self.scenario.admin.pk,
            refund_sender=True,
        )
        assert result["sender_refunded"] is True
        assert _refunds(self.scenario.deal.pk) == money.collected_eur_cents
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.REFUNDED
        assert not DealEvent.objects.filter(
            deal_id=self.scenario.deal.pk,
            kind=DealEvent.Kind.COMPENSATION_APPLIED,
        ).exists()

    def test_the_record_only_override_moves_no_money(self):
        result = record_no_show(
            deal_id=self.scenario.deal.pk,
            party=Deal.NoShowParty.SENDER,
            admin_actor_id=self.scenario.admin.pk,
            refund_sender=False,
        )
        assert result["sender_refunded"] is False
        assert not PaymentRefund.objects.filter(
            order__deal_id=self.scenario.deal.pk
        ).exists()
        self.scenario.deal.refresh_from_db()
        assert self.scenario.deal.status == Deal.Status.PICKUP_READY
        assert self.scenario.deal.no_show_party == Deal.NoShowParty.SENDER
        assert self.scenario.deal.cancelled_at is None


class DisputeFullSenderRefundTests(TestCase):
    def test_the_resolution_returns_the_fee_too(self):
        scenario = fund_scenario(self.client, prefix="m4-dispute")
        record_recipient(scenario)
        confirm_pickup(scenario)
        dispute = open_dispute(
            deal_id=scenario.deal.pk,
            actor_id=scenario.sender.pk,
            category=Dispute.Category.NOT_DELIVERED,
            reason_text="Nothing arrived.",
        )
        money = read_deal_money(scenario.deal)

        resolved = resolve_dispute(
            dispute_id=dispute.pk,
            admin_actor_id=scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
        )

        assert resolved.platform_fee_eur_cents == 0
        assert _refunds(scenario.deal.pk) == money.collected_eur_cents
        scenario.deal.refresh_from_db()
        assert scenario.deal.status == Deal.Status.REFUNDED
        assert assert_deal_reconciles(scenario.deal.pk)["net"] == 0


class UnmatchedDepositRefundTests(posting_deposits.DepositTestCase):
    prefix = "m4-deposit"

    def test_an_expired_unmatched_request_returns_the_deposit_in_full(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        pay_order_with_mock(self.client, order)
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        DeliveryRequest.objects.filter(
            pk=self.scenario.delivery_request.pk
        ).update(deadline_at=timezone.now() - timedelta(minutes=1))

        with self.captureOnCommitCallbacks(execute=True):
            jobs.run_due_jobs(limit=10, at=timezone.now() + timedelta(hours=48))

        order.refresh_from_db()
        refunds = PaymentRefund.objects.filter(order=order).exclude(
            status=PaymentRefund.Status.FAILED
        )
        assert sum(refunds.values_list("amount_eur_cents", flat=True)) == (
            order.paid_eur_cents
        )
        assert order.refunded_eur_cents == order.paid_eur_cents


# --- Part 2 (M4): the two-currency dispute split --------------------------------


class M4DzdDepositEurPayoutTests(p_series.CrossCurrencyCase):
    """Deposit captured in DZD, award paid by Stripe in EUR."""

    prefix = "m4a"

    def setUp(self):
        super().setUp()
        enable_test_chargily()

    def _funded(self, *, deposit_amount: int = 500):
        deposit, capture = self.pay_chargily_deposit(amount=deposit_amount)
        deal = self.scenario.accept(reward_eur_cents=3_200)
        balance = self.scenario.balance_order()
        with self.captureOnCommitCallbacks(execute=True):
            attempt = pay_order_with_mock(self.client, balance)
        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        payout = Payout.objects.get(deal=deal)
        assert payout.payout_currency == "EUR"
        return deposit, capture, deal, balance, attempt, payout

    def _split(self, deal, *, sender_refund: int, traveler_payout: int) -> Dispute:
        wrapped = Phase4Scenario(base=self.scenario)
        record_recipient(wrapped)
        confirm_pickup(wrapped)
        dispute = open_dispute(
            deal_id=deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.NOT_DELIVERED,
            reason_text="The parcel never arrived.",
        )
        resolved = resolve_dispute(
            dispute_id=dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.PARTIAL_SPLIT,
            sender_refund_eur_cents=sender_refund,
            traveler_payout_eur_cents=traveler_payout,
        )
        deal.refresh_from_db()
        return resolved

    def _slices(self, payout, balance, deposit):
        return plan_source_slices(
            payout,
            balance_order=balance,
            locked_sources=list(
                PaymentAttempt.objects.filter(order_id__in=[balance.pk, deposit.pk])
            ),
        )

    def test_a_fee_below_the_foreign_credit_refunds_the_deposit_first(self):
        deposit, capture, deal, balance, attempt, payout = self._funded()
        assert balance.credited_eur_cents == 500
        assert read_deal_money(deal).collected_eur_cents == 4_000

        # Fee 300 < credit 500: 200 must leave the deposit, the rest the balance.
        resolved = self._split(deal, sender_refund=2_500, traveler_payout=1_200)
        assert resolved.platform_fee_eur_cents == 300

        [foreign] = PaymentRefund.objects.filter(attempt_id=capture.pk)
        assert foreign.amount_eur_cents == 200
        assert foreign.provider == "chargily"
        [local] = PaymentRefund.objects.filter(attempt_id=attempt.pk)
        assert local.amount_eur_cents == 2_300

        balance.refresh_from_db()
        payout.refresh_from_db()
        assert balance.credited_eur_cents == 300
        assert payout.amount_eur_cents == 1_200

        slices = self._slices(payout, balance, deposit)
        assert sum(slice.amount_eur_cents for slice in slices) == 1_200
        assert {slice.source_attempt.pk for slice in slices} == {attempt.pk}
        assert assert_deal_reconciles(deal.pk)["net"] == 0

    def test_a_fee_equal_to_the_credit_refunds_the_balance_only(self):
        deposit, capture, deal, balance, attempt, payout = self._funded()

        resolved = self._split(deal, sender_refund=2_500, traveler_payout=1_000)
        assert resolved.platform_fee_eur_cents == 500

        assert not PaymentRefund.objects.filter(attempt_id=capture.pk).exists()
        [local] = PaymentRefund.objects.filter(attempt_id=attempt.pk)
        assert local.amount_eur_cents == 2_500
        balance.refresh_from_db()
        payout.refresh_from_db()
        assert balance.credited_eur_cents == 500
        assert payout.amount_eur_cents == 1_000
        slices = self._slices(payout, balance, deposit)
        assert sum(slice.amount_eur_cents for slice in slices) == 1_000

    def test_an_unused_deposit_refund_already_in_flight_is_left_alone(self):
        deposit, capture, deal, balance, attempt, payout = self._funded(
            deposit_amount=1_000
        )
        [unused] = PaymentRefund.objects.filter(attempt_id=capture.pk)
        assert (unused.reason, unused.amount_eur_cents) == (
            PaymentRefund.Reason.DEPOSIT_UNUSED,
            200,
        )
        await_unused = unused.pk

        # Fee 300 < credit 800: 500 leaves the deposit on top of the unused 200.
        self._split(deal, sender_refund=2_500, traveler_payout=1_200)

        refunds = PaymentRefund.objects.filter(attempt_id=capture.pk).order_by("pk")
        assert [row.amount_eur_cents for row in refunds] == [200, 500]
        assert refunds.get(pk=await_unused).amount_eur_cents == 200
        balance.refresh_from_db()
        payout.refresh_from_db()
        assert balance.credited_eur_cents == 300
        [local] = PaymentRefund.objects.filter(attempt_id=attempt.pk)
        assert local.amount_eur_cents == 2_000
        assert payout.amount_eur_cents == 1_200
        slices = self._slices(payout, balance, deposit)
        assert sum(slice.amount_eur_cents for slice in slices) == 1_200
        assert {slice.source_attempt.pk for slice in slices} == {attempt.pk}

    def test_a_plan_that_cannot_hold_is_refused_before_any_write(self):
        _deposit, _capture, deal, balance, _attempt, _payout = self._funded()
        money = read_deal_money(deal)
        before_refunds = PaymentRefund.objects.filter(order__deal_id=deal.pk).count()
        before_ledger = LedgerEntry.objects.filter(deal_id=deal.pk).count()

        with self.assertRaises(SettlementError) as caught:
            with transaction.atomic():
                plan = plan_settlement(
                    money=money,
                    sender_refund_eur_cents=100,
                    traveler_payout_eur_cents=3_600,
                )
                apply_settlement(
                    plan=plan,
                    settlement_key="m4_unfundable",
                    refund_reason=PaymentRefund.Reason.DISPUTE_RESOLUTION,
                    note="M4 check",
                    actor_id=None,
                )

        assert caught.exception.code == "settlement_split_not_fundable"
        assert PaymentRefund.objects.filter(order__deal_id=deal.pk).count() == (
            before_refunds
        )
        assert LedgerEntry.objects.filter(deal_id=deal.pk).count() == before_ledger
        balance.refresh_from_db()
        assert balance.credited_eur_cents == 500


@pytest.mark.django_db
def test_the_dzd_award_stays_fundable_after_a_foreign_credit_split(
    manual_dzd_setup, client  # noqa: F811
):
    """The reverse direction: a EUR deposit, a DZD payout.

    The manual DZD planner must be able to prepare the award from the balance
    capture alone after the EUR credit above the revised fee went back on the
    EUR deposit.
    """

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix="m4-dzd", open_request=False)
    version = get_active_business_settings()
    policy = deepcopy(version.policy)
    policy["payments"]["providers"]["stripe_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)
    scenario.policy = Phase3Policy.from_settings(get_active_business_settings())

    deposit = posting_deposits.ensure_posting_deposit_order(
        delivery_request=scenario.delivery_request,
        chosen_amount_eur_cents=1_000,
    )
    deposit_capture = pay_order_with_mock(client, deposit)
    scenario.delivery_request.refresh_from_db()
    deposit.refresh_from_db()

    _reviewed_dzd_traveler(scenario)
    deal = scenario.accept(reward_eur_cents=3_200)
    balance = scenario.balance_order()
    assert balance.credited_eur_cents == 800

    rate = 300_000_000
    balance_capture = pending_test_capture(balance, provider="chargily", rate=rate)
    assert reconcile_test_capture(balance_capture) == "applied"
    deal.refresh_from_db()
    assert deal.status == Deal.Status.FUNDED
    payout = Payout.objects.get(deal=deal)
    assert payout.payout_currency == "DZD"

    wrapped = Phase4Scenario(base=scenario)
    record_recipient(wrapped)
    confirm_pickup(wrapped)
    dispute = open_dispute(
        deal_id=deal.pk,
        actor_id=scenario.sender.pk,
        category=Dispute.Category.NOT_DELIVERED,
        reason_text="The parcel never arrived.",
    )
    resolve_dispute(
        dispute_id=dispute.pk,
        admin_actor_id=scenario.admin.pk,
        resolution=Dispute.Resolution.PARTIAL_SPLIT,
        sender_refund_eur_cents=2_500,
        traveler_payout_eur_cents=1_200,
    )
    balance.refresh_from_db()
    payout.refresh_from_db()
    assert balance.credited_eur_cents == 300
    assert payout.amount_eur_cents == 1_200

    [foreign] = PaymentRefund.objects.filter(
        attempt_id=deposit_capture.pk,
        reason=PaymentRefund.Reason.DISPUTE_RESOLUTION,
    )
    assert foreign.amount_eur_cents == 500
    assert foreign.provider == "stripe"
    [local] = PaymentRefund.objects.filter(attempt_id=balance_capture.pk)
    assert local.amount_eur_cents == 2_000
    assert local.provider == "chargily"

    from apps.finance.payout_manual import prepare

    assert payout.status == "eligible"
    prepare(
        actor=scenario.admin,
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
    )
    [allocation] = PayoutFundingAllocation.objects.filter(
        payout=payout, release__isnull=True
    )
    assert allocation.source_attempt_id == balance_capture.pk
    assert allocation.amount_eur_cents == 1_200
