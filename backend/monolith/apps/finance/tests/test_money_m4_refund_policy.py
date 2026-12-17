"""The owner's refund policy of 2026-12-03, and the M4 two-currency split.

**Part 1.** The owner fixed what a late sender cancellation moves: the traveler
gets 25% of the base reward (rounded up, Boost excluded) capped at EUR 15.00,
Wassla keeps its base service fee, and everything else goes back to the sender.
A sender no-show moves the same money; a traveler no-show, a dispute decided
for the sender and an unmatched request refund in full, fee included. The
tests assert the ledger, not just the response, because a plausible number with
stranded cents would otherwise pass.

**Part 2 (fixed price).** The posting payment funds the whole deal at
acceptance, in the currency the traveler is paid in. A dispute split refunds
the sender from the balance (a Boost) first, then the posting payment, and the
real payout planners prove the award stays payable from what is left.
"""

from __future__ import annotations

from copy import deepcopy
from datetime import timedelta

import pytest

from django.db.models import Q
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
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
    PayoutFundingAllocation,
)
from apps.finance.payout_execution import plan_source_slices
from apps.finance.policy import Phase3Policy
from apps.finance.settlement import (
    DealMoney,
    assert_deal_reconciles,
    plan_settlement,
    read_deal_money,
)
from apps.finance.tests.factories import (
    build_scenario,
    enable_test_chargily,
    pay_order_with_mock,
    pending_test_capture,
    posting_order_for,
    reconcile_test_capture,
)
from apps.finance.tests.test_fp_payout_paths import (  # noqa: F401
    _reviewed_dzd_traveler,
    manual_dzd_setup,
)
from apps.finance.tests.test_fp_posting_payment import PostingPaymentTestCase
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
    """Refunds of the deal's balance order and of its parcel's posting payment."""

    request_id = Deal.objects.values_list("delivery_request_id", flat=True).get(pk=deal_id)
    return int(
        sum(
            PaymentRefund.objects.filter(
                Q(order__deal_id=deal_id)
                | Q(
                    order__purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
                    order__delivery_request_id=request_id,
                )
            )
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
        scenario = build_scenario(prefix="m4-boost", reward_eur_cents=2_000)
        set_boost_intent(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=1_000,
        )
        deal = scenario.accept()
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


class UnmatchedRequestRefundTests(PostingPaymentTestCase):
    prefix = "m4-deposit"

    def test_an_unmatched_request_past_its_choice_window_is_refunded_in_full(self):
        order = self._paid()
        DeliveryRequest.objects.filter(
            pk=self.scenario.delivery_request.pk
        ).update(
            deadline_at=timezone.now()
            - jobs.EXPIRED_REQUEST_CHOICE_WINDOW
            - timedelta(minutes=1)
        )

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


# --- Part 2 (fixed price): a split on a deal its posting payment funded ---------


def _split(scenario, deal, *, sender_refund: int, traveler_payout: int) -> Dispute:
    wrapped = Phase4Scenario(base=scenario)
    record_recipient(wrapped)
    confirm_pickup(wrapped)
    dispute = open_dispute(
        deal_id=deal.pk,
        actor_id=scenario.sender.pk,
        category=Dispute.Category.NOT_DELIVERED,
        reason_text="The parcel never arrived.",
    )
    resolved = resolve_dispute(
        dispute_id=dispute.pk,
        admin_actor_id=scenario.admin.pk,
        resolution=Dispute.Resolution.PARTIAL_SPLIT,
        sender_refund_eur_cents=sender_refund,
        traveler_payout_eur_cents=traveler_payout,
    )
    deal.refresh_from_db()
    return resolved


def _award_slices(payout, balance, posting):
    return plan_source_slices(
        payout,
        balance_order=balance,
        locked_sources=list(
            PaymentAttempt.objects.filter(order_id__in=[balance.pk, posting.pk])
        ),
    )


class PostingFundedSplitTests(PostingPaymentTestCase):
    prefix = "fp-split"

    def test_a_split_refunds_the_sender_out_of_the_posting_payment(self):
        posting = self._paid()
        capture = posting.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)
        deal = self.scenario.accept()
        balance = self.scenario.balance_order()
        assert deal.status == Deal.Status.FUNDED
        money = read_deal_money(deal)
        assert money.balance_cash_eur_cents == 0
        assert money.collected_eur_cents == posting.paid_eur_cents

        award = int(deal.terms.traveler_reward_minor) // 2
        fee = int(deal.terms.platform_fee_minor)
        refund = posting.paid_eur_cents - award - fee
        resolved = _split(
            self.scenario, deal, sender_refund=refund, traveler_payout=award
        )

        assert resolved.platform_fee_eur_cents == fee
        assert not PaymentRefund.objects.filter(order=balance).exists()
        [returned] = PaymentRefund.objects.filter(order=posting)
        assert returned.attempt_id == capture.pk
        assert returned.amount_eur_cents == refund
        balance.refresh_from_db()
        payout = Payout.objects.get(deal=deal)
        # Exactly the refunded part of the credit is released, no more.
        assert balance.credited_eur_cents == posting.paid_eur_cents - refund
        assert payout.amount_eur_cents == award
        slices = _award_slices(payout, balance, posting)
        assert sum(slice.amount_eur_cents for slice in slices) == award
        assert {slice.source_attempt.pk for slice in slices} == {capture.pk}
        assert assert_deal_reconciles(deal.pk)["net"] == 0

    def test_a_boosted_split_refunds_the_boost_payment_first(self):
        posting = self._paid()
        posting_capture = posting.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)
        self._boost()
        deal = self.scenario.accept()
        balance = self.scenario.balance_order()
        with self.captureOnCommitCallbacks(execute=True):
            boost_capture = pay_order_with_mock(self.client, balance)
        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        boost_cash = int(boost_capture.amount_eur_cents)
        collected = read_deal_money(deal).collected_eur_cents
        assert collected == posting.paid_eur_cents + boost_cash

        award = int(deal.terms.traveler_reward_minor) // 2
        refund = collected - award
        resolved = _split(
            self.scenario, deal, sender_refund=refund, traveler_payout=award
        )

        assert resolved.platform_fee_eur_cents == 0
        [from_balance] = PaymentRefund.objects.filter(attempt_id=boost_capture.pk)
        [from_posting] = PaymentRefund.objects.filter(attempt_id=posting_capture.pk)
        assert from_balance.amount_eur_cents == boost_cash
        assert from_posting.amount_eur_cents == refund - boost_cash
        balance.refresh_from_db()
        payout = Payout.objects.get(deal=deal)
        assert payout.amount_eur_cents == award
        slices = _award_slices(payout, balance, posting)
        assert sum(slice.amount_eur_cents for slice in slices) == award
        assert assert_deal_reconciles(deal.pk)["net"] == 0


@pytest.mark.django_db
def test_the_dzd_award_stays_fundable_after_a_split(
    manual_dzd_setup, client  # noqa: F811
):
    """A dinar posting payment, a manual DZD payout, a split in between.

    The sender's share goes back on the dinar capture itself, and the manual
    DZD planner prepares the award from what is left of that same capture.
    """

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix="m4-dzd", open_request=False)
    version = get_active_business_settings()
    policy = deepcopy(version.policy)
    policy["payments"]["providers"]["stripe_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)
    scenario.policy = Phase3Policy.from_settings(get_active_business_settings())
    enable_test_chargily()

    posting = posting_order_for(scenario.delivery_request)
    capture = pending_test_capture(posting, provider="chargily", rate=300_000_000)
    assert reconcile_test_capture(capture) == "applied"
    scenario.delivery_request.refresh_from_db()
    posting.refresh_from_db()

    _reviewed_dzd_traveler(scenario)
    deal = scenario.accept()
    deal.refresh_from_db()
    assert deal.status == Deal.Status.FUNDED
    payout = Payout.objects.get(deal=deal)
    assert payout.payout_currency == "DZD"

    award = int(deal.terms.traveler_reward_minor) // 2
    refund = posting.paid_eur_cents - award
    _split(scenario, deal, sender_refund=refund, traveler_payout=award)
    payout.refresh_from_db()
    assert payout.amount_eur_cents == award

    [returned] = PaymentRefund.objects.filter(
        attempt_id=capture.pk,
        reason=PaymentRefund.Reason.DISPUTE_RESOLUTION,
    )
    assert returned.amount_eur_cents == refund
    assert returned.provider == "chargily"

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
    assert allocation.source_attempt_id == capture.pk
    assert allocation.amount_eur_cents == award
