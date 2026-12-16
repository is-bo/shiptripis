"""P-series: a posting deposit in another currency pays Wassla's fee, and no more.

The owner changed the old rule. A deposit whose rail settles in a currency the
traveler does not accept used to block acceptance; now it pays only the
platform's fee (never the traveler's price, which is collected in full on the
traveler's own rail), the unused part goes back to the sender when the Deal is
funded, and a same-currency deposit keeps today's behaviour. The payout is
always funded from captures that match its own currency, never from the
foreign deposit.
"""

from __future__ import annotations

import base64
import json
from copy import deepcopy
from datetime import timedelta
from unittest import mock

import pytest

from django.test import override_settings
from django.urls import reverse
from django.utils import timezone

from apps.boosts.services import set_boost_intent
from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.deals.models import Deal
from apps.finance.money import convert_eur_cents
from apps.finance.payout_execution import plan_source_slices
from apps.finance.payout_profiles import set_preference
from apps.finance.policy import Phase3Policy, phase3_policy
from apps.finance.providers import CheckoutResult
from apps.finance.providers.chargily import TEST_API_BASE, ChargilyGateway
from apps.finance.services import (
    FundingRefused,
    _fund_deal_if_covered,
    ensure_posting_deposit_order,
    order_payment_options,
    refund_key,
    start_checkout,
)
from apps.finance.models import (
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
    PayoutFundingAllocation,
    TravelerPayoutMethod,
)
from apps.matching.v1_services import accept_offer, create_sender_offer
from apps.parcels.models import ParcelRequest
from apps.trips.models import Journey, JourneyLeg

from .factories import (
    approve_kyc,
    attach_test_eur_account,
    build_scenario,
    deliver_mock_webhook,
    enable_test_chargily,
    make_user,
    pay_order_with_mock,
    pending_test_capture,
    ready_for_test_eur,
    reconcile_test_capture,
    succeed_attempt,
)
from .test_posting_deposit import DepositTestCase

pytestmark = pytest.mark.usefixtures("simulated_stripe")

CHARGILY = {"CHARGILY_SECRET_KEY": "test_sk_p_series", "CHARGILY_API_BASE": TEST_API_BASE}


def _with_chargily_rate(policy, rate):
    from dataclasses import replace

    return replace(policy, chargily=replace(policy.chargily, eur_dzd_rate_micros=rate))


class CrossCurrencyCase(DepositTestCase):
    """Worlds for the deposit scenarios; `setUp` already enables the mock rail."""

    prefix = "pseries"

    def pay_chargily_deposit(self, *, amount, scenario=None):
        scenario = scenario or self.scenario
        deposit = ensure_posting_deposit_order(
            delivery_request=scenario.delivery_request,
            chosen_amount_eur_cents=amount,
        )
        capture = pending_test_capture(deposit, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        scenario.delivery_request.refresh_from_db()
        deposit.refresh_from_db()
        return deposit, capture

    def make_traveler_dzd_only(self, traveler=None):
        traveler = traveler or self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False,
            expected_revision=eur.revision,
        )
        return set_preference(
            actor=traveler, currency="DZD", enabled=True, expected_revision=0,
        )

    def scenario_without_eur_account(self, prefix):
        """A world whose traveler accepts euros but has no payout account yet."""

        with override_settings(PAYOUT_PROFILES_ENABLED=False):
            scenario = build_scenario(prefix=prefix, open_request=False)
        set_preference(
            actor=scenario.traveler, currency="EUR", enabled=True,
            expected_revision=0, country="FR",
        )
        return scenario

    def second_journey(self, traveler):
        base = self.scenario.journey
        leg = self.scenario.leg
        now = timezone.now()
        journey = Journey.objects.create(
            traveler=traveler,
            start_place=base.start_place,
            destination_place=base.destination_place,
            start_location=base.start_location,
            destination_location=base.destination_location,
            status=Journey.Status.ACTIVE,
            published_at=now,
        )
        JourneyLeg.objects.create(
            journey=journey,
            position=0,
            mode=leg.mode,
            origin_place=leg.origin_place,
            destination_place=leg.destination_place,
            origin=leg.origin,
            destination=leg.destination,
            depart_at=now + timedelta(hours=2),
            arrive_at=now + timedelta(hours=8),
            capacity_kg=leg.capacity_kg,
            distance_meters=leg.distance_meters,
        )
        return journey


class ChargilyDepositEurTravelerTests(CrossCurrencyCase):
    prefix = "p1"

    def test_the_deposit_pays_the_fee_and_stripe_pays_the_traveler_in_full(self):
        enable_test_chargily()
        deposit, capture = self.pay_chargily_deposit(amount=500)
        deal = self.scenario.accept(reward_eur_cents=3200)
        balance = self.scenario.balance_order()
        terms = deal.terms

        assert terms.platform_total_minor == 800
        assert balance.credited_eur_cents == min(
            deposit.paid_eur_cents, terms.platform_total_minor
        )
        assert balance.credited_eur_cents == 500
        assert balance.outstanding_eur_cents == int(terms.sender_total_minor) - 500

        attempt = pay_order_with_mock(self.client, balance)

        deal.refresh_from_db()
        balance.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        assert balance.status == PaymentOrder.Status.PAID
        payout = Payout.objects.get(deal=deal)
        assert payout.payout_currency == "EUR"
        assert payout.amount_eur_cents == terms.traveler_total_minor
        assert payout.funding_attempt_id == attempt.pk

        slices = plan_source_slices(
            payout,
            balance_order=balance,
            locked_sources=list(
                PaymentAttempt.objects.filter(order_id__in=[balance.pk, deposit.pk])
            ),
        )
        assert sum(slice.amount_eur_cents for slice in slices) == payout.amount_eur_cents
        assert {slice.source_attempt.pk for slice in slices} == {attempt.pk}
        assert {slice.source_attempt.provider for slice in slices} == {"stripe"}
        assert capture.pk not in {slice.source_attempt.pk for slice in slices}


class DepositSizingTests(CrossCurrencyCase):
    prefix = "p2"

    def _fund(self, prefix, *, paid, expected_credit):
        scenario = build_scenario(prefix=prefix, open_request=False)
        deposit, capture = self.pay_chargily_deposit(amount=paid, scenario=scenario)
        deal = scenario.accept(reward_eur_cents=3200)
        balance = scenario.balance_order()
        assert deal.terms.platform_total_minor == 800
        assert balance.credited_eur_cents == expected_credit

        with self.captureOnCommitCallbacks(execute=True):
            attempt = pay_order_with_mock(self.client, balance)

        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        return deposit, capture, attempt

    def test_a_deposit_smaller_than_the_fee_is_credited_whole(self):
        deposit, capture, _attempt = self._fund(
            "p2-small", paid=300, expected_credit=300
        )
        assert not PaymentRefund.objects.filter(attempt=capture).exists()
        assert deposit.paid_eur_cents == 300

    def test_a_deposit_equal_to_the_fee_is_credited_whole(self):
        _deposit, capture, _attempt = self._fund("p2-equal", paid=800, expected_credit=800)
        assert not PaymentRefund.objects.filter(attempt=capture).exists()

    def test_a_deposit_larger_than_the_fee_refunds_the_unused_part_once(self):
        deposit, capture, attempt = self._fund(
            "p2-large", paid=1000, expected_credit=800
        )

        [refund] = PaymentRefund.objects.filter(attempt=capture)
        assert refund.amount_eur_cents == 200
        assert refund.provider == "chargily"
        assert refund.reason == PaymentRefund.Reason.DEPOSIT_UNUSED
        assert refund.status == PaymentRefund.Status.PENDING
        assert refund.requires_manual_action is True
        assert refund.idempotency_key == refund_key(capture.pk, "deposit_unused")

        # Replaying the funding event and re-running the funding check writes
        # no second refund.
        with self.captureOnCommitCallbacks(execute=True):
            deliver_mock_webhook(
                self.client, succeed_attempt(attempt, event_id="evt_p2_replay")
            )
        _fund_deal_if_covered(PaymentOrder.objects.get(pk=attempt.order_id))
        assert PaymentRefund.objects.filter(attempt=capture).count() == 1
        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == 0  # Chargily's refund is manual


class StripeDepositDzdTravelerTests(CrossCurrencyCase):
    prefix = "p3"

    def test_the_dzd_balance_and_payout_use_the_policy_rate_not_the_euro_deposit(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        deposit = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            chosen_amount_eur_cents=1000,
        )
        deposit_capture = pay_order_with_mock(self.client, deposit)
        self.scenario.delivery_request.refresh_from_db()

        deal = self.scenario.accept(reward_eur_cents=3200)
        balance = self.scenario.balance_order()
        assert balance.credited_eur_cents == 800

        rate = 300_000_000
        # The preview uses the policy rate: no DZD source exists yet.
        changed = _with_chargily_rate(phase3_policy(), rate)
        with override_settings(**CHARGILY):
            options = order_payment_options(balance, policy=changed)
            [row] = options.providers
            assert row["provider"] == "chargily"
            assert row["fx_rate_micros"] == rate
            assert row["rate_is_indicative"] is True

            with mock.patch.object(
                ChargilyGateway,
                "create_checkout",
                return_value=CheckoutResult(
                    provider_session_id="chk_p3",
                    checkout_url="https://pay.chargily.invalid/p3",
                ),
            ):
                attempt = start_checkout(
                    order_id=balance.pk,
                    provider="chargily",
                    actor_id=balance.owner_id,
                    policy=changed,
                ).attempt

        assert attempt.fx_rate_micros == rate
        assert attempt.amount_eur_cents == balance.outstanding_eur_cents
        with self.captureOnCommitCallbacks(execute=True):
            assert reconcile_test_capture(attempt) == "applied"

        deal.refresh_from_db()
        balance.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        payout = Payout.objects.get(deal=deal)
        assert payout.payout_currency == "DZD"
        assert payout.fx_rate_micros == rate
        assert payout.fx_source_attempt_id == attempt.pk
        assert payout.payout_amount_minor == convert_eur_cents(
            deal.terms.traveler_total_minor, to_currency="DZD", rate_micros=rate
        )

        [refund] = PaymentRefund.objects.filter(attempt=deposit_capture)
        assert refund.amount_eur_cents == 200
        assert refund.provider == "stripe"
        assert refund.reason == PaymentRefund.Reason.DEPOSIT_UNUSED
        assert refund.status == PaymentRefund.Status.SUCCEEDED


class ReverseDirectionTests(CrossCurrencyCase):
    prefix = "p4"

    def test_the_sender_accepts_the_travelers_counter_with_the_fee_credit(self):
        enable_test_chargily()
        deposit, _capture = self.pay_chargily_deposit(amount=500)
        offer = self.scenario.propose(reward_eur_cents=2000)
        traveler = self.scenario.traveler

        counter = self.client_for(traveler).post(
            reverse("offers-counter-v1", args=[offer.pk]),
            {"traveler_reward_eur_cents": 3000},
            format="json",
        )
        assert counter.status_code == 201, counter.data

        accepted = self.client_for(self.scenario.sender).post(
            reverse("offers-accept", args=[counter.data["id"]]), {}, format="json"
        )
        assert accepted.status_code == 201, accepted.data

        deal = Deal.objects.get(pk=accepted.data["id"])
        balance = PaymentOrder.objects.get(
            deal=deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )
        assert balance.credit_source_id == deposit.pk
        assert balance.credited_eur_cents == min(
            deposit.paid_eur_cents, deal.terms.platform_total_minor
        )


class PayoutSetupAfterFundingTests(CrossCurrencyCase):
    prefix = "p5"

    def test_acceptance_before_setup_in_both_directions(self):
        enable_test_chargily()
        for counter in (False, True):
            scenario = self.scenario_without_eur_account(f"p5-{counter}")
            deposit, _ = self.pay_chargily_deposit(amount=500, scenario=scenario)
            offer = scenario.propose(reward_eur_cents=3200)
            offer_id = offer.pk
            accepter = scenario.traveler
            with override_settings(SHIPTRIP_ENVIRONMENT="production"):
                if counter:
                    response = self.client_for(scenario.traveler).post(
                        reverse("offers-counter-v1", args=[offer_id]),
                        {"traveler_reward_eur_cents": 3400},
                        format="json",
                    )
                    assert response.status_code == 201, response.data
                    offer_id = response.data["id"]
                    accepter = scenario.sender
                accepted = self.client_for(accepter).post(
                    reverse("offers-accept", args=[offer_id]), {}, format="json"
                )
            assert accepted.status_code == 201, accepted.data
            balance = PaymentOrder.objects.get(deal_id=accepted.data["id"])
            assert balance.credit_source_id == deposit.pk
            assert balance.credited_eur_cents == 500

    def test_checkout_funds_the_deal_but_the_payout_waits_for_setup(self):
        from apps.finance.payout_setup_reconciliation import release_after_account_ready

        enable_test_chargily()
        scenario = self.scenario_without_eur_account("p5-checkout")
        self.pay_chargily_deposit(amount=500, scenario=scenario)
        deal = scenario.accept(reward_eur_cents=3200)
        balance = scenario.balance_order()
        owner = self.client_for(scenario.sender)
        method = TravelerPayoutMethod.objects.get(traveler=scenario.traveler, currency="EUR")
        placeholder = method.current_version

        with override_settings(SHIPTRIP_ENVIRONMENT="production"):
            detail = owner.get(
                reverse("finance-order-detail", args=[balance.public_reference])
            )
            assert detail.status_code == 200, detail.data
            assert [row["provider"] for row in detail.data["providers"]] == ["stripe"]
            assert not detail.data.get("payment_options_reason")

            checkout = owner.post(
                reverse("finance-order-checkout", args=[balance.public_reference]),
                {"provider": "stripe"},
                format="json",
            )
            assert checkout.status_code == 201, checkout.data
            assert reconcile_test_capture(PaymentAttempt.objects.get(order=balance)) == "applied"
            deal.refresh_from_db()
            assert deal.status == Deal.Status.FUNDED
            payout = Payout.objects.get(deal=deal)
            assert payout.block_reason == "payout_setup_required"
            assert payout.active_instruction_version_id == placeholder.pk
            assert payout.stripe_account_id is None
            assert not payout.attempts.exists()

            attach_test_eur_account(method)
            for _ in range(2):
                release_after_account_ready(account_id=method.current_version.stripe_account_id)

        payout.refresh_from_db()
        amendment = payout.instruction_amendments.get()
        assert amendment.reason_code == "initial_payout_setup_completed"
        assert amendment.old_version_id == placeholder.pk
        assert payout.active_instruction_version_id == method.current_version_id
        assert payout.payout_currency == "EUR"
        assert payout.payout_amount_minor == deal.terms.traveler_total_minor
        assert not payout.attempts.exists()

    def test_existing_account_in_another_mode_still_blocks_checkout(self):
        from apps.finance.providers.base import ProviderConfigurationInvalid

        enable_test_chargily()
        scenario = self.scenario_without_eur_account("p5-mode")
        self.pay_chargily_deposit(amount=500, scenario=scenario)
        scenario.accept(reward_eur_cents=3200)
        balance = scenario.balance_order()
        method = TravelerPayoutMethod.objects.get(traveler=scenario.traveler, currency="EUR")
        attach_test_eur_account(method, mode="live")
        with override_settings(SHIPTRIP_ENVIRONMENT="production"):
            options = order_payment_options(balance, policy=phase3_policy())
            with pytest.raises(ProviderConfigurationInvalid):
                start_checkout(order_id=balance.pk, provider="stripe", actor_id=balance.owner_id)
        assert not options.providers
        assert options.refusal == "provider_configuration_invalid"
        assert not PaymentAttempt.objects.filter(order=balance).exists()


class SameCurrencyTests(CrossCurrencyCase):
    prefix = "p6"

    def test_a_dzd_deposit_with_a_dzd_traveler_is_credited_whole(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        deposit, capture = self.pay_chargily_deposit(amount=1000)
        deal = self.scenario.accept(reward_eur_cents=3200)
        balance = self.scenario.balance_order()

        assert balance.credited_eur_cents == 1000
        assert balance.outstanding_eur_cents == int(deal.terms.sender_total_minor) - 1000

        with self.captureOnCommitCallbacks(execute=True):
            reconcile_test_capture(
                pending_test_capture(
                    balance, provider="chargily", rate=capture.fx_rate_micros
                )
            )

        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        payout = Payout.objects.get(deal=deal)
        assert payout.fx_rate_micros == capture.fx_rate_micros
        assert not PaymentRefund.objects.filter(attempt=capture).exists()

    def test_a_same_currency_deposit_above_the_deal_refunds_the_excess(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        scenario = self.scenario
        deposit = PaymentOrder.objects.create(
            owner=scenario.sender,
            delivery_request=scenario.delivery_request,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            amount_eur_cents=3000,
            business_settings_version=scenario.policy.settings_version,
            terms_snapshot=scenario.policy.snapshot(),
        )
        capture = pending_test_capture(deposit, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        scenario.delivery_request.refresh_from_db()

        with self.captureOnCommitCallbacks(execute=True):
            deal = scenario.accept(reward_eur_cents=2000)

        balance = scenario.balance_order()
        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        assert balance.credited_eur_cents == int(deal.terms.sender_total_minor) == 2500

        [refund] = PaymentRefund.objects.filter(attempt=capture)
        assert refund.amount_eur_cents == 500
        assert refund.reason == PaymentRefund.Reason.DEPOSIT_UNUSED
        assert refund.status == PaymentRefund.Status.PENDING
        assert refund.requires_manual_action is True

        _fund_deal_if_covered(PaymentOrder.objects.get(pk=balance.pk))
        assert PaymentRefund.objects.filter(attempt=capture).count() == 1


class OversizedNonMatchingCreditTests(CrossCurrencyCase):
    prefix = "p7"

    def test_a_credit_larger_than_the_platform_total_still_refuses_the_route(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        self.pay_chargily_deposit(amount=2000)
        deal = self.scenario.accept(reward_eur_cents=3200)
        balance = self.scenario.balance_order()
        assert balance.credited_eur_cents == 2000
        assert deal.terms.platform_total_minor == 800

        traveler = self.scenario.traveler
        dzd = TravelerPayoutMethod.objects.get(traveler=traveler, currency="DZD")
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="DZD", enabled=False, expected_revision=dzd.revision
        )
        set_preference(
            actor=traveler, currency="EUR", enabled=True,
            expected_revision=eur.revision, country="FR",
        )

        with override_settings(**CHARGILY):
            options = order_payment_options(balance)
        assert options.providers == []
        assert options.refusal == "funding_route_unavailable"

        with override_settings(**CHARGILY):
            with self.assertRaises(FundingRefused) as caught:
                start_checkout(
                    order_id=balance.pk, provider="stripe", actor_id=balance.owner_id
                )
        assert caught.exception.code == "funding_route_unavailable"


class UnfundedReleaseTests(CrossCurrencyCase):
    prefix = "p8"

    def test_a_released_fee_credit_funds_a_later_traveler_without_a_refund(self):
        from apps.deals.services import release_pending_deal_reservation

        enable_test_chargily()
        deposit, _capture = self.pay_chargily_deposit(amount=1000)
        deal = self.scenario.accept(reward_eur_cents=3200)
        balance = self.scenario.balance_order()
        assert balance.credited_eur_cents == 800

        release_pending_deal_reservation(
            deal_id=deal.pk, reason="payment_grace_expired"
        )

        balance.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        deposit.refresh_from_db()
        assert balance.credit_source_id is None
        assert balance.credited_eur_cents == 0
        assert self.scenario.delivery_request.status == ParcelRequest.Status.OPEN
        assert deposit.refunded_eur_cents == 0
        assert not PaymentRefund.objects.filter(order=deposit).exists()

        later = make_user(f"{self.prefix}-later@example.com", is_email_verified=True)
        approve_kyc(later, f"{self.prefix}-later")
        ready_for_test_eur(later)
        journey = self.second_journey(later)
        leg = journey.legs.get()
        offer = create_sender_offer(
            sender=self.scenario.sender,
            delivery_request=self.scenario.delivery_request,
            journey=journey,
            start_leg_id=leg.pk,
            end_leg_id=leg.pk,
            traveler_reward_eur_cents=2000,
        )
        accepted = accept_offer(pending_offer=offer, actor=later)

        second_balance = PaymentOrder.objects.get(
            deal=accepted.deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )
        assert second_balance.credit_source_id == deposit.pk
        assert second_balance.credited_eur_cents == min(
            deposit.paid_eur_cents, accepted.deal.terms.platform_total_minor
        )
        assert not PaymentRefund.objects.filter(order=deposit).exists()


class BoostedDealTests(CrossCurrencyCase):
    prefix = "p9"

    def test_the_boost_fee_is_inside_the_platform_total_and_the_bonus_in_the_payout(self):
        enable_test_chargily()
        # Paying the deposit publishes the request; Boost follows publication.
        self.pay_chargily_deposit(amount=1000)
        self.scenario.delivery_request.refresh_from_db()
        set_boost_intent(
            delivery_request_id=self.scenario.delivery_request.pk,
            actor_id=self.scenario.sender.pk,
            amount_eur_cents=1000,
        )
        self.scenario.delivery_request.refresh_from_db()
        deal = self.scenario.accept(reward_eur_cents=3200)
        terms = deal.terms

        assert terms.boost_amount_minor == 1000
        assert terms.boost_platform_fee_minor == 250
        assert terms.platform_total_minor == 800 + 250
        assert terms.traveler_total_minor == 3200 + 1000

        balance = self.scenario.balance_order()
        assert balance.amount_eur_cents == terms.sender_total_with_boost_minor
        assert balance.credited_eur_cents == 1000

        pay_order_with_mock(self.client, balance)
        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        payout = Payout.objects.get(deal=deal)
        assert payout.amount_eur_cents == 4200


class PayloadAndErrorCodeTests(CrossCurrencyCase):
    prefix = "p10"

    def test_the_order_payload_names_a_fee_credit_and_the_unused_part(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        deposit = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            chosen_amount_eur_cents=1000,
        )
        pay_order_with_mock(self.client, deposit)
        self.scenario.delivery_request.refresh_from_db()
        deposit.refresh_from_db()
        deal = self.scenario.accept(reward_eur_cents=3200)
        balance = self.scenario.balance_order()
        owner = self.client_for(self.scenario.sender)

        payload = owner.get(reverse("finance-deal-payment", args=[deal.pk])).data
        order_payload = payload["order"]
        assert order_payload["deposit_credit_kind"] == "fee"
        assert order_payload["deposit_currency"] == "EUR"
        assert order_payload["deposit_unused_eur_cents"] == (
            deposit.paid_eur_cents - balance.credited_eur_cents
        )

        listed = owner.get(reverse("finance-orders"), {"purpose": "deal_balance"}).data
        row = next(
            row
            for row in listed
            if row["public_reference"] == str(balance.public_reference)
        )
        assert row["deposit_credit_kind"] == "fee"
        assert row["deposit_currency"] == "EUR"
        assert row["deposit_unused_eur_cents"] == 200

        posting = owner.get(
            reverse("finance-posting-deposit", args=[self.scenario.delivery_request.pk])
        ).data
        assert posting["order"]["deposit_credit_kind"] == ""
        assert posting["order"]["deposit_currency"] == ""
        assert posting["order"]["deposit_unused_eur_cents"] == 0

    def test_a_same_currency_credit_is_price_credit(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        self.pay_chargily_deposit(amount=500)
        deal = self.scenario.accept(reward_eur_cents=3200)

        payload = self.client_for(self.scenario.sender).get(
            reverse("finance-deal-payment", args=[deal.pk])
        ).data
        order_payload = payload["order"]
        assert order_payload["deposit_credit_kind"] == "price"
        assert order_payload["deposit_currency"] == "DZD"
        assert order_payload["deposit_unused_eur_cents"] == 0

    def test_an_amount_below_the_chargily_floor_is_published_by_name(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        scenario = self.scenario
        deposit = PaymentOrder.objects.create(
            owner=scenario.sender,
            delivery_request=scenario.delivery_request,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            amount_eur_cents=2499,
            business_settings_version=scenario.policy.settings_version,
            terms_snapshot=scenario.policy.snapshot(),
        )
        capture = pending_test_capture(deposit, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        scenario.delivery_request.refresh_from_db()

        self.scenario.accept(reward_eur_cents=2000)
        balance = scenario.balance_order()
        assert balance.outstanding_eur_cents == 1

        version = get_active_business_settings()
        policy = deepcopy(version.policy)
        policy["payments"]["chargily"]["min_amount_dzd"] = 10_000
        BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)

        with override_settings(**CHARGILY):
            response = self.client_for(scenario.sender).post(
                reverse("finance-order-checkout", args=[balance.public_reference]),
                {"provider": "chargily"},
                format="json",
            )

        assert response.status_code == 503, response.data
        assert response.data["code"] == "amount_below_provider_minimum"


# --- manual DZD settlement path ----------------------------------------------


@pytest.fixture
def manual_dzd_setup(db):
    """The evidence store and keys the DZD manual rail needs, as fh4 sets them."""

    from .test_phase8fh1_foundations import KEYS

    enable_test_chargily()
    objects = {}

    class Store:
        def require_bucket(self):
            return "payout-test"

        def put(self, key, body, mime):
            assert key not in objects and mime == "application/octet-stream"
            objects[key] = body

        def get(self, key):
            return objects[key]

    keys = {
        **KEYS,
        "PAYOUT_DATA_ACTIVE_KEY_ID": "k2",
        "PAYOUT_DATA_KEYRING": json.dumps({"k2": base64.b64encode(b"e" * 32).decode()}),
    }
    with (
        override_settings(**keys, PAYOUT_DZD_EXECUTION_ENABLED=True),
        mock.patch("apps.finance.payout_evidence.storage_for", return_value=Store()),
    ):
        yield


def _reviewed_dzd_traveler(scenario):
    """Make `scenario`'s traveler a ready manual DZD destination, as fh4 does."""

    from apps.admin_panel.permissions import assign_admin_roles
    from apps.finance.payout_evidence import upload_evidence
    from apps.finance.payout_manual_profiles import review_profile
    from apps.finance.payout_profiles import (
        assign_identity_review,
        attest_identity,
        submit_dzd_profile,
    )
    from .test_phase8fh4_manual import CCP, CCP_KEY, RIP, image_upload

    traveler = scenario.traveler
    traveler.role = "traveler"
    traveler.save(update_fields=["role"])
    assign_admin_roles(scenario.admin, ["finance"])
    set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)
    proof = upload_evidence(actor=traveler, upload=image_upload())
    method = submit_dzd_profile(
        actor=traveler,
        expected_revision=1,
        first_name="QA",
        last_name="Synthetic",
        ccp_number=CCP,
        ccp_key=CCP_KEY,
        rip=RIP,
        proof_reference=proof.public_reference,
    )
    assign_admin_roles(scenario.outsider, ["trust_verification"])
    assignment = assign_identity_review(
        actor=scenario.admin,
        traveler_id=traveler.pk,
        reviewer_id=scenario.outsider.pk,
    )
    attest_identity(
        actor=scenario.outsider,
        assignment_reference=assignment.public_reference,
        given_name="QA",
        family_name="Synthetic",
    )
    profile = method.current_version.dzd_profile_revision
    review_profile(actor=scenario.admin, reference=profile.public_reference, approve=True)


@pytest.mark.django_db
def test_the_manual_dzd_payout_prepares_against_the_balance_capture(
    manual_dzd_setup, client
):
    """The manual DZD path funds the payout from the balance capture alone.

    The euro deposit is fee credit here; `prepare` must not allocate it, and
    `_gate` and `_check_allocations` must accept the foreign capture only as
    the balance's fee credit, never as a funding source.
    """

    from apps.finance.payout_manual import begin, prepare
    from apps.finance.payout_release import evaluate_payout_release

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix="p11-manual", open_request=False)
    version = get_active_business_settings()
    policy = deepcopy(version.policy)
    policy["payments"]["providers"]["stripe_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)
    scenario.policy = Phase3Policy.from_settings(get_active_business_settings())

    deposit = ensure_posting_deposit_order(
        delivery_request=scenario.delivery_request,
        chosen_amount_eur_cents=1000,
    )
    deposit_capture = pay_order_with_mock(client, deposit)
    scenario.delivery_request.refresh_from_db()
    deposit.refresh_from_db()

    _reviewed_dzd_traveler(scenario)
    deal = scenario.accept(reward_eur_cents=3200)
    balance = scenario.balance_order()
    assert balance.credited_eur_cents == min(
        deposit.paid_eur_cents, deal.terms.platform_total_minor
    ) == 800

    rate = 300_000_000
    balance_capture = pending_test_capture(balance, provider="chargily", rate=rate)
    assert reconcile_test_capture(balance_capture) == "applied"

    deal.refresh_from_db()
    assert deal.status == Deal.Status.FUNDED
    payout = Payout.objects.get(deal=deal)
    assert payout.payout_currency == "DZD"
    assert payout.fx_source_attempt_id == balance_capture.pk
    assert payout.fx_rate_micros == rate
    assert payout.amount_eur_cents == deal.terms.traveler_total_minor
    assert payout.payout_amount_minor == convert_eur_cents(
        deal.terms.traveler_total_minor, to_currency="DZD", rate_micros=rate
    )

    [refund] = PaymentRefund.objects.filter(attempt=deposit_capture)
    assert refund.amount_eur_cents == 200
    assert refund.reason == PaymentRefund.Reason.DEPOSIT_UNUSED

    now = timezone.now()
    Deal.objects.filter(pk=deal.pk).update(
        status="protection_window",
        pickup_confirmed_at=now - timedelta(hours=96),
        delivery_code_available_at=now - timedelta(hours=95),
        delivery_code_released_at=now - timedelta(hours=95),
        delivery_confirmed_at=now - timedelta(hours=72),
        funded_scheduled_arrival_floor_at=now - timedelta(hours=73),
        protection_ends_at=now - timedelta(hours=24),
    )
    evaluate_payout_release(deal_id=deal.pk)
    payout.refresh_from_db()

    prepare(
        actor=scenario.admin,
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
    )
    begin(actor=scenario.admin, payout_id=payout.pk, sequence=1)

    [allocation] = PayoutFundingAllocation.objects.filter(
        payout=payout, release__isnull=True
    )
    assert allocation.source_attempt_id == balance_capture.pk
    assert allocation.amount_eur_cents == payout.amount_eur_cents == 3200
    assert allocation.source_attempt_id != deposit_capture.pk
