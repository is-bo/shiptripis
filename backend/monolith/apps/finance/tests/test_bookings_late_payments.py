"""Late or orphaned payments never fund a booking that is already dead.

A balance payment can arrive after the trip was cancelled, after its
reservation expired, or after another parcel took the freed space; a deposit
can arrive after the parcel stopped waiting for one. Each of those is recorded
honestly, refunded, and never revives or funds anything.
"""

from __future__ import annotations

import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from datetime import timedelta
from decimal import Decimal
from threading import Barrier
from unittest.mock import patch

import pytest

from django.db import connection, connections
from django.test import Client, TestCase, TransactionTestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.deals.models import Deal, DealLegAllocation
from apps.deals.services import (
    DealFundingError,
    fund_deal,
    release_expired_reservations,
)
from apps.finance import jobs
from apps.finance.jobs import JobDeferred
from apps.finance.models import PaymentOrder, PaymentRefund, ScheduledJob
from apps.finance.policy import Phase3Policy
from apps.finance.providers.mock import MockGateway
from apps.finance.services import (
    FundingRefused,
    OrderNotCollectable,
    ensure_posting_deposit_order,
)
from apps.handover.models import DealHandoverCode
from apps.matching.v1_services import accept_offer, create_sender_offer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.trips.models import Journey, JourneyLeg
from apps.trips.services import JourneyDomainError, cancel_journey

from .factories import (
    build_scenario,
    deliver_mock_webhook,
    open_mock_checkout,
    pay_order_with_mock,
    reconcile_test_capture,
    request_like,
    succeed_attempt,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")

POSTGRES_ONLY = unittest.skipUnless(
    connection.vendor == "postgresql",
    "Late-payment races are PostgreSQL row-lock behaviour.",
)


def _enable_mock_provider(policy_dict: dict) -> dict:
    policy = deepcopy(policy_dict)
    policy["payments"]["providers"]["stripe_enabled"] = True
    return policy


def _enable_mock_rail() -> None:
    settings_version = get_active_business_settings()
    policy = _enable_mock_provider(settings_version.policy)
    BusinessSettingsVersion.objects.filter(pk=settings_version.pk).update(policy=policy)


def _second_deal(scenario, **request_fields):
    """Accept another parcel on the same leg and return its Deal and order."""

    second_request = request_like(scenario.delivery_request, **request_fields)
    offer = create_sender_offer(
        sender=scenario.sender,
        delivery_request=second_request,
        journey=scenario.journey,
        start_leg_id=scenario.leg.pk,
        end_leg_id=scenario.leg.pk,
        traveler_reward_eur_cents=2_000,
    )
    deal = accept_offer(pending_offer=offer, actor=scenario.traveler).deal
    order = PaymentOrder.objects.get(
        deal=deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
    )
    return deal, order


class LatePaymentTestCase(TestCase):
    prefix = "late"
    open_request = True

    def setUp(self):
        MockGateway.reset()
        _enable_mock_rail()
        self.scenario = build_scenario(
            prefix=self.prefix, open_request=self.open_request
        )
        self.scenario.policy = Phase3Policy.from_settings(
            get_active_business_settings()
        )

    def accepted(self, *, reward_eur_cents: int = 3_200):
        self.scenario.accept(reward_eur_cents=reward_eur_cents)
        return self.scenario.deal, self.scenario.balance_order()

    def assert_refunded_as_unapplied(self, attempt, *, reason=None):
        attempt.refresh_from_db()
        assert attempt.is_unapplied is True
        refund = PaymentRefund.objects.get(attempt=attempt)
        assert refund.reason == (reason or PaymentRefund.Reason.UNAPPLIED_PAYMENT)
        return refund

    def assert_deal_never_funded(self, deal):
        deal.refresh_from_db()
        assert deal.status != Deal.Status.FUNDED
        assert not DealHandoverCode.objects.filter(deal_id=deal.pk).exists()
        for allocation in DealLegAllocation.objects.filter(deal_id=deal.pk):
            assert allocation.status != DealLegAllocation.Status.FUNDED


class LateBalancePaymentTests(LatePaymentTestCase):
    prefix = "late-balance"

    def test_a_balance_payment_after_the_trip_was_cancelled_is_refunded(self):
        deal, order = self.accepted()
        attempt = open_mock_checkout(order)
        # The crash window: the cancellation committed, its release did not.
        Journey.objects.filter(pk=self.scenario.journey.pk).update(
            status=Journey.Status.CANCELLED
        )

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200, response.content
        self.assert_refunded_as_unapplied(attempt)
        self.assert_deal_never_funded(deal)

    def test_a_balance_payment_after_the_reservation_expired_is_refunded(self):
        deal, order = self.accepted()
        attempt = open_mock_checkout(order)
        DealLegAllocation.objects.filter(deal=deal).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200, response.content
        self.assert_refunded_as_unapplied(attempt)
        self.assert_deal_never_funded(deal)
        assert set(
            DealLegAllocation.objects.filter(deal=deal).values_list(
                "status", flat=True
            )
        ) == {DealLegAllocation.Status.PENDING_PAYMENT}


class LegCapacityPaymentTests(LatePaymentTestCase):
    """A late payment cannot fund capacity another parcel has taken."""

    prefix = "late-cap"

    def _funded_second_deal_scenario(self, *, prefix):
        scenario = build_scenario(prefix=f"{self.prefix}-{prefix}")
        scenario.accept(reward_eur_cents=3_200)
        second_deal, second_order = _second_deal(
            scenario,
            actual_weight_kg=Decimal("2.00"),
            length_cm=Decimal("20"),
            width_cm=Decimal("20"),
            height_cm=Decimal("20"),
        )
        pay_order_with_mock(self.client, scenario.balance_order())
        scenario.deal.refresh_from_db()
        assert scenario.deal.status == Deal.Status.FUNDED
        # Opened while the leg is still free; the limit drops afterwards.
        attempt = open_mock_checkout(second_order)
        return scenario, second_deal, second_order, attempt

    def assert_funded_within(self, leg, *, weight_kg=None, volume_l=None, parcels=None):
        funded = DealLegAllocation.objects.filter(
            journey_leg=leg, status=DealLegAllocation.Status.FUNDED
        )
        if weight_kg is not None:
            total = sum((row.allocated_weight_kg for row in funded), Decimal("0"))
            assert total <= weight_kg, total
        if volume_l is not None:
            total = sum(
                (row.allocated_volume_l or Decimal("0") for row in funded),
                Decimal("0"),
            )
            assert total <= volume_l, total
        if parcels is not None:
            assert funded.count() <= parcels

    def test_weight_capacity(self):
        scenario, second_deal, _order, attempt = self._funded_second_deal_scenario(
            prefix="weight"
        )
        leg = scenario.leg
        JourneyLeg.objects.filter(pk=leg.pk).update(capacity_kg=Decimal("3.00"))

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200, response.content
        self.assert_refunded_as_unapplied(attempt)
        second_deal.refresh_from_db()
        assert second_deal.status != Deal.Status.FUNDED
        leg.refresh_from_db()
        self.assert_funded_within(leg, weight_kg=leg.capacity_kg)

    def test_volume_capacity(self):
        scenario, second_deal, _order, attempt = self._funded_second_deal_scenario(
            prefix="volume"
        )
        leg = scenario.leg
        JourneyLeg.objects.filter(pk=leg.pk).update(
            capacity_volume_l=Decimal("10.000")
        )

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200, response.content
        self.assert_refunded_as_unapplied(attempt)
        second_deal.refresh_from_db()
        assert second_deal.status != Deal.Status.FUNDED
        leg.refresh_from_db()
        self.assert_funded_within(leg, volume_l=leg.capacity_volume_l)

    def test_parcel_slots_capacity(self):
        scenario, second_deal, _order, attempt = self._funded_second_deal_scenario(
            prefix="slots"
        )
        leg = scenario.leg
        JourneyLeg.objects.filter(pk=leg.pk).update(capacity_parcels=1)

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200, response.content
        self.assert_refunded_as_unapplied(attempt)
        second_deal.refresh_from_db()
        assert second_deal.status != Deal.Status.FUNDED
        leg.refresh_from_db()
        self.assert_funded_within(leg, parcels=leg.capacity_parcels)


class FundingRefusalTests(LatePaymentTestCase):
    """`fund_deal` names why it refuses, and never half-funds."""

    prefix = "late-refusal"

    def test_a_cancelled_journey_refuses_with_journey_not_active(self):
        deal, order = self.accepted()
        Journey.objects.filter(pk=self.scenario.journey.pk).update(
            status=Journey.Status.CANCELLED
        )

        with pytest.raises(DealFundingError) as caught:
            fund_deal(deal_id=deal.pk, order_id=order.pk)

        assert caught.value.code == "journey_not_active"
        self.assert_deal_never_funded(deal)

    def test_an_expired_reservation_refuses_with_reservation_expired(self):
        deal, order = self.accepted()
        DealLegAllocation.objects.filter(deal=deal).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )

        with pytest.raises(DealFundingError) as caught:
            fund_deal(deal_id=deal.pk, order_id=order.pk)

        assert caught.value.code == "reservation_expired"
        self.assert_deal_never_funded(deal)

    def test_an_overfull_leg_refuses_with_capacity_exceeded(self):
        self.scenario.accept(reward_eur_cents=2_000)
        first_deal = self.scenario.deal
        second_deal, second_order = _second_deal(self.scenario)
        JourneyLeg.objects.filter(pk=self.scenario.leg.pk).update(
            capacity_kg=Decimal("3.00")
        )

        with pytest.raises(DealFundingError) as caught:
            fund_deal(deal_id=second_deal.pk, order_id=second_order.pk)

        assert caught.value.code == "capacity_exceeded"
        self.assert_deal_never_funded(second_deal)
        self.assert_deal_never_funded(first_deal)


class CheckoutRefusalTests(LatePaymentTestCase):
    """A checkout the money could not be applied to is never opened."""

    prefix = "late-checkout"

    def test_a_cancelled_journey_refuses_a_balance_checkout(self):
        _deal, order = self.accepted()
        Journey.objects.filter(pk=self.scenario.journey.pk).update(
            status=Journey.Status.CANCELLED
        )

        with pytest.raises(FundingRefused) as caught:
            open_mock_checkout(order)

        assert caught.value.code == "journey_not_active"

    def test_an_expired_reservation_refuses_a_balance_checkout(self):
        deal, order = self.accepted()
        DealLegAllocation.objects.filter(deal=deal).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )

        with pytest.raises(FundingRefused) as caught:
            open_mock_checkout(order)

        assert caught.value.code == "reservation_expired"


class JourneyCancelledSweepTests(LatePaymentTestCase):
    prefix = "late-sweep"

    def test_the_sweep_releases_a_deal_left_on_a_cancelled_journey(self):
        deal, order = self.accepted()
        Journey.objects.filter(pk=self.scenario.journey.pk).update(
            status=Journey.Status.CANCELLED
        )

        results = release_expired_reservations()

        released = [result for result in results if result.deal_id == deal.pk]
        assert len(released) == 1
        assert released[0].changed is True
        deal.refresh_from_db()
        order.refresh_from_db()
        assert deal.status == Deal.Status.CANCELLED
        assert order.status == PaymentOrder.Status.CANCELLED
        allocations = DealLegAllocation.objects.filter(deal=deal)
        assert set(allocations.values_list("status", flat=True)) == {
            DealLegAllocation.Status.RELEASED
        }
        assert set(allocations.values_list("release_reason", flat=True)) == {
            "journey_cancelled"
        }


class DepositOnlyWhileAwaitingTests(LatePaymentTestCase):
    prefix = "late-deposit"
    open_request = False

    def setUp(self):
        super().setUp()
        self.request = self.scenario.delivery_request
        self.sender_client = APIClient()
        self.sender_client.force_authenticate(user=self.scenario.sender)

    def _post_deposit(self):
        return self.sender_client.post(
            reverse("finance-posting-deposit", args=[self.request.pk])
        )

    def test_no_deposit_is_created_for_a_cancelled_or_open_parcel(self):
        ParcelRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.CANCELLED
        )
        cancelled = self._post_deposit()
        assert cancelled.status_code == 409, cancelled.data
        assert cancelled.data["code"] == "order_not_collectable"
        assert not PaymentOrder.objects.filter(
            delivery_request_id=self.request.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        ).exists()

        ParcelRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.OPEN
        )
        opened = self._post_deposit()
        assert opened.status_code == 409, opened.data
        assert opened.data["code"] == "order_not_collectable"
        assert not PaymentOrder.objects.filter(
            delivery_request_id=self.request.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        ).exists()

    def test_a_cancelled_parcel_takes_no_deposit_checkout(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.request, policy=self.scenario.policy
        )
        ParcelRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.CANCELLED
        )

        with pytest.raises(OrderNotCollectable) as caught:
            open_mock_checkout(order)

        assert caught.value.code == "order_not_collectable"
        assert not order.attempts.exists()

    def test_a_deposit_captured_after_cancellation_is_unapplied(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.request, policy=self.scenario.policy
        )
        attempt = open_mock_checkout(order)
        ParcelRequest.objects.filter(pk=self.request.pk).update(
            status=ParcelRequest.Status.CANCELLED
        )

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200, response.content
        self.assert_refunded_as_unapplied(attempt)
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.CANCELLED

    def test_a_stale_second_device_capture_is_unapplied_after_publication(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.request, policy=self.scenario.policy
        )
        stale = open_mock_checkout(order)
        # Device A replaces device B's checkout; B's provider session captures
        # anyway after A's payment has already published the parcel.
        paid = open_mock_checkout(order, restart=True)
        assert paid.pk != stale.pk

        response = deliver_mock_webhook(self.client, succeed_attempt(paid))
        assert response.status_code == 200, response.content
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.OPEN

        assert reconcile_test_capture(stale) == "unapplied_payment_refunded"

        self.assert_refunded_as_unapplied(stale)
        self.request.refresh_from_db()
        order.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.OPEN
        assert order.status == PaymentOrder.Status.PAID
        assert (
            ScheduledJob.objects.filter(
                kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND,
                key=f"deposit_expiry_refund:request:{self.request.pk}",
            ).count()
            == 1
        )

    def test_the_expiry_refund_waits_while_the_deal_awaits_payment(self):
        deposit = ensure_posting_deposit_order(
            delivery_request=self.request, policy=self.scenario.policy
        )
        pay_order_with_mock(self.client, deposit)
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.OPEN
        deal = self.scenario.accept()
        # The whole window in the past: the request model refuses a deadline
        # before its ready window, and a release re-saves it.
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            ready_window_start=timezone.now() - timedelta(hours=3),
            ready_window_end=timezone.now() - timedelta(hours=2),
            deadline_at=timezone.now() - timedelta(minutes=1),
        )

        with pytest.raises(JobDeferred) as caught:
            jobs.handle_deposit_expiry_refund(
                {"delivery_request_id": self.request.pk}
            )
        assert caught.value.code == "deal_awaiting_payment"
        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == 0

        # The deal lapses; the request reopens and the deposit must go back.
        DealLegAllocation.objects.filter(deal=deal).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        release_expired_reservations()
        self.request.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.OPEN

        with self.captureOnCommitCallbacks(execute=True):
            jobs.run_due_jobs(limit=50, at=timezone.now() + timedelta(hours=48))

        self.request.refresh_from_db()
        deposit.refresh_from_db()
        assert self.request.status == ParcelRequest.Status.EXPIRED
        assert deposit.status == PaymentOrder.Status.REFUNDED
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents
        assert PaymentRefund.objects.filter(
            order=deposit, reason=PaymentRefund.Reason.DEPOSIT_EXPIRY
        ).exists()


@POSTGRES_ONLY
class LatePaymentConcurrencyTestCase(TransactionTestCase):
    prefix = "late-conc"

    def setUp(self):
        publisher = patch("apps.core.redis_bus.publish_after_commit")
        publisher.start()
        self.addCleanup(publisher.stop)
        MockGateway.reset()
        seed_business_settings()
        _enable_mock_rail()

    def race(self, first, second):
        """Run two callables at the same instant, on their own connections."""

        barrier = Barrier(2, timeout=30)

        def wrap(fn):
            def run():
                connections.close_all()
                try:
                    barrier.wait()
                    return fn()
                except Exception as exc:  # noqa: BLE001 - returned, not hidden
                    return exc
                finally:
                    connections.close_all()

            return run

        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(wrap(first)), pool.submit(wrap(second))]
            return [future.result(timeout=60) for future in futures]


class JourneyCancellationPaymentRaceTests(LatePaymentConcurrencyTestCase):
    prefix = "late-conc-journey"

    def _pay(self, attempt, round_index):
        def pay():
            response = deliver_mock_webhook(
                Client(), succeed_attempt(attempt, event_id=f"evt_late_{round_index}")
            )
            assert response.status_code == 200, response.content
            return "paid"

        return pay

    def _cancel(self, scenario):
        def cancel():
            cancel_journey(journey=scenario.journey, actor=scenario.traveler)
            return "cancelled"

        return cancel

    def test_a_journey_cancellation_and_the_balance_payment_never_both_win(self):
        for round_index in range(8):
            scenario = build_scenario(prefix=f"{self.prefix}-{round_index}")
            scenario.accept(reward_eur_cents=3_200)
            deal = scenario.deal
            order = scenario.balance_order()
            attempt = open_mock_checkout(order)
            MockGateway.mark(attempt.provider_session_id, "succeeded")
            pay = self._pay(attempt, round_index)
            cancel = self._cancel(scenario)
            # Bias both fine orderings across rounds without faking a clock.
            slow_pay = round_index % 2 == 0

            def pay_delayed():
                if slow_pay:
                    time.sleep(0.2)
                return pay()

            def cancel_delayed():
                if not slow_pay:
                    time.sleep(0.2)
                return cancel()

            pay_result, cancel_result = self.race(pay_delayed, cancel_delayed)
            if isinstance(pay_result, Exception):
                raise pay_result

            deal.refresh_from_db()
            order.refresh_from_db()
            attempt.refresh_from_db()
            journey = Journey.objects.get(pk=scenario.journey.pk)

            if deal.status == Deal.Status.FUNDED:
                assert journey.status == Journey.Status.ACTIVE, round_index
                assert isinstance(cancel_result, JourneyDomainError), (
                    round_index,
                    cancel_result,
                )
                assert cancel_result.code == "journey_has_funded_deal"
                assert attempt.is_unapplied is False
            else:
                assert journey.status == Journey.Status.CANCELLED, round_index
                assert deal.status == Deal.Status.CANCELLED, round_index
                assert attempt.is_unapplied is True, round_index
                assert PaymentRefund.objects.filter(
                    attempt=attempt,
                    reason=PaymentRefund.Reason.UNAPPLIED_PAYMENT,
                ).exists()
            assert not (
                journey.status == Journey.Status.CANCELLED
                and deal.status == Deal.Status.FUNDED
            ), round_index


class ExpiredReservationRaceTests(LatePaymentConcurrencyTestCase):
    """The freed space goes to the next parcel; the late payment goes back."""

    prefix = "late-conc-capacity"

    def _race_for_limit(self, *, prefix, limit_field, limit_value):
        scenario = build_scenario(prefix=f"{self.prefix}-{prefix}")
        leg = scenario.leg
        JourneyLeg.objects.filter(pk=leg.pk).update(**{limit_field: limit_value})
        scenario.accept(reward_eur_cents=3_200)
        late_deal = scenario.deal
        late_attempt = open_mock_checkout(scenario.balance_order())
        MockGateway.mark(late_attempt.provider_session_id, "succeeded")

        # The first parcel's reservation lapses without the sweeper running.
        DealLegAllocation.objects.filter(deal=late_deal).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        second_deal, second_order = _second_deal(
            scenario,
            actual_weight_kg=Decimal("2.00"),
            length_cm=Decimal("20"),
            width_cm=Decimal("20"),
            height_cm=Decimal("20"),
        )
        second_attempt = open_mock_checkout(second_order)
        MockGateway.mark(second_attempt.provider_session_id, "succeeded")

        def pay(attempt):
            def run():
                response = deliver_mock_webhook(
                    Client(), succeed_attempt(attempt, event_id=f"evt_{prefix}_{attempt.pk}")
                )
                assert response.status_code == 200, response.content
                return "paid"

            return run

        outcomes = self.race(pay(late_attempt), pay(second_attempt))
        for outcome in outcomes:
            if isinstance(outcome, Exception):
                raise outcome

        second_deal.refresh_from_db()
        late_deal.refresh_from_db()
        assert second_deal.status == Deal.Status.FUNDED
        assert late_deal.status != Deal.Status.FUNDED
        late_attempt.refresh_from_db()
        assert late_attempt.is_unapplied is True
        assert PaymentRefund.objects.filter(
            attempt=late_attempt, reason=PaymentRefund.Reason.UNAPPLIED_PAYMENT
        ).exists()
        assert not DealHandoverCode.objects.filter(deal_id=late_deal.pk).exists()
        return scenario, leg

    def test_weight(self):
        _scenario, leg = self._race_for_limit(
            prefix="weight", limit_field="capacity_kg", limit_value=Decimal("2.00")
        )
        leg.refresh_from_db()
        funded = DealLegAllocation.objects.filter(
            journey_leg=leg, status=DealLegAllocation.Status.FUNDED
        )
        total = sum((row.allocated_weight_kg for row in funded), Decimal("0"))
        assert total <= leg.capacity_kg

    def test_volume(self):
        _scenario, leg = self._race_for_limit(
            prefix="volume",
            limit_field="capacity_volume_l",
            limit_value=Decimal("8.000"),
        )
        leg.refresh_from_db()
        funded = DealLegAllocation.objects.filter(
            journey_leg=leg, status=DealLegAllocation.Status.FUNDED
        )
        total = sum(
            (row.allocated_volume_l or Decimal("0") for row in funded), Decimal("0")
        )
        assert total <= leg.capacity_volume_l

    def test_parcel_slots(self):
        _scenario, leg = self._race_for_limit(
            prefix="slots", limit_field="capacity_parcels", limit_value=1
        )
        leg.refresh_from_db()
        assert (
            DealLegAllocation.objects.filter(
                journey_leg=leg, status=DealLegAllocation.Status.FUNDED
            ).count()
            <= leg.capacity_parcels
        )
