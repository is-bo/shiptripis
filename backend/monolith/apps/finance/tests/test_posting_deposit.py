"""Posting deposit: formula, publication gating, credit, and refunds.

The deposit is the first place a client could be tempted to assert a payment.
These tests hold the opposite line at every step: the amount is computed by the
server, publication is the effect of a reconciled provider event, the credit is
applied once and only to the right Deal, and every way a deposited request can
end without a delivery returns the money.
"""

from __future__ import annotations

from copy import deepcopy
from datetime import timedelta

import pytest

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.core.business_settings import get_active_business_settings
from apps.deals.models import Deal
from apps.finance import jobs
from apps.finance.models import (
    LedgerAccount,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    ScheduledJob,
)
from apps.finance.policy import Phase3Policy
from apps.finance.providers.mock import MockGateway
from apps.finance.services import (
    ensure_posting_deposit_order,
    quote_posting_deposit,
)
from apps.finance import ledger
from apps.parcels.models import DeliveryRequest, ParcelMedia, ParcelRequest

from .factories import (
    build_scenario,
    deliver_mock_webhook,
    open_mock_checkout,
    pay_order_with_mock,
    succeed_attempt,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def _enable_mock_provider(policy_dict: dict) -> dict:
    policy = deepcopy(policy_dict)
    policy["payments"]["providers"]["stripe_enabled"] = True
    return policy


class DepositTestCase(TestCase):
    """Every deposit test needs the mock rail switched on in policy."""

    prefix = "dep"

    def setUp(self):
        MockGateway.reset()
        settings_version = get_active_business_settings()
        # Business policy is immutable in the database; for tests we enable the
        # mock rail on an in-memory copy and let the service read that.
        settings_version.policy = _enable_mock_provider(settings_version.policy)
        type(settings_version).objects.filter(pk=settings_version.pk).update(
            policy=settings_version.policy
        )
        self.scenario = build_scenario(prefix=self.prefix, open_request=False)
        self.scenario.policy = Phase3Policy.from_settings(
            get_active_business_settings()
        )

    def client_for(self, user) -> APIClient:
        client = APIClient()
        client.force_authenticate(user=user)
        return client


class DepositFormulaTests(DepositTestCase):
    prefix = "dep-formula"

    def test_the_deposit_is_ten_percent_of_the_recommended_sender_total(self):
        quote = quote_posting_deposit(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        expected = round(quote.estimated_sender_total_eur_cents * 0.10)
        assert quote.percent_bps == 1_000
        # Inside the clamp, the deposit is exactly the percentage.
        if 300 <= expected <= 700:
            assert quote.amount_eur_cents == expected
        assert 300 <= quote.amount_eur_cents <= 700

    def test_the_lower_clamp_binds_for_a_cheap_delivery(self):
        def mutate(policy):
            # 0.1% of any realistic total is far below EUR 3.00.
            policy["payments"]["posting_deposit"]["percent_bps"] = 10

        quote = quote_posting_deposit(
            delivery_request=self.scenario.delivery_request,
            policy=self._policy_with(mutate),
        )

        assert quote.amount_eur_cents == 300
        assert quote.clamped == "min"

    def test_the_upper_clamp_binds_for_an_expensive_delivery(self):
        def mutate(policy):
            policy["payments"]["posting_deposit"]["percent_bps"] = 9_000

        quote = quote_posting_deposit(
            delivery_request=self.scenario.delivery_request,
            policy=self._policy_with(mutate),
        )

        assert quote.amount_eur_cents == 700
        assert quote.clamped == "max"

    def test_the_quote_records_its_own_inputs_for_audit(self):
        quote = quote_posting_deposit(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        # The route estimate now comes from `apps.matching.posting_pricing`,
        # which is the single implementation the sender-facing price quote uses
        # too, so a deposit and a price can never be built on different routes.
        assert quote.inputs["estimate_method"].startswith("posting_estimate")
        assert quote.inputs["estimate_distance_meters"] > 0
        assert quote.inputs["recommended_sender_total_eur_cents"] > 0
        # J2: the recommendation and the floor under a sender's own choice are
        # recorded as different numbers, because they are.
        assert quote.inputs["recommended_deposit_eur_cents"] == quote.amount_eur_cents
        assert quote.inputs["chosen_min_eur_cents"] == 300
        assert quote.inputs["minimum_reward_eur_cents"] > 0

    def test_the_order_freezes_the_inputs_that_priced_it(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        inputs = order.terms_snapshot["posting_deposit_inputs"]
        assert inputs["raw_percentage_eur_cents"] > 0
        assert inputs["recommended_sender_total_eur_cents"] > 0
        assert (
            order.terms_snapshot["payments"]["posting_deposit"]["percent_bps"] == 1_000
        )
        assert order.business_settings_version_id is not None
        assert order.currency == "EUR"

    def test_existing_order_api_keeps_the_full_frozen_guidance(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        response = self.client_for(self.scenario.sender).get(
            reverse("finance-posting-deposit", args=[self.scenario.delivery_request.pk])
        )
        assert response.status_code == 200, response.data
        quote = response.data["quote"]
        assert (
            quote["estimated_sender_total_eur_cents"]
            == order.terms_snapshot["posting_deposit_inputs"][
                "recommended_sender_total_eur_cents"
            ]
        )
        assert quote["amount_eur_cents"] == order.amount_eur_cents
        assert quote["min_eur_cents"] == 300
        assert quote["max_eur_cents"] == 700

    def test_creating_the_deposit_order_twice_prices_it_once(self):
        first = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        second = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        assert first.pk == second.pk
        assert (
            PaymentOrder.objects.filter(
                delivery_request=self.scenario.delivery_request,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            ).count()
            == 1
        )

    def _policy_with(self, mutate) -> Phase3Policy:
        settings_version = get_active_business_settings()
        policy = deepcopy(settings_version.policy)
        mutate(policy)
        settings_version.policy = policy
        return Phase3Policy.from_settings(settings_version)


class DepositPublicationTests(DepositTestCase):
    prefix = "dep-publish"

    def test_a_new_request_is_created_unpublished_in_deposit_mode(self):
        pickup = self.scenario.delivery_request.pickup_location
        dropoff = self.scenario.delivery_request.delivery_location
        at = timezone.now()
        # Phase 8F-B: posting requires a photo of the item, staged before the
        # request exists. The deposit behaviour under test is unchanged by it;
        # what would change is nothing at all if the create call were simply
        # refused, so the fixture supplies one.
        item_photo = ParcelMedia.objects.create(
            parcel=None,
            uploaded_by=self.scenario.sender,
            purpose=ParcelMedia.Purpose.ITEM_PHOTO,
            bucket="shiptrip-parcel-test",
            object_key=f"parcels/staged/{self.scenario.sender.pk}/{self.prefix}.jpg",
            content_type="image/jpeg",
            bytes=1024,
        )
        response = self.client_for(self.scenario.sender).post(
            reverse("parcels-delivery-v1-create"),
            {
                "pickup_place_id": pickup.canonical_place_id,
                "delivery_place_id": dropoff.canonical_place_id,
                "item_photo_media_id": item_photo.pk,
                "pickup_location_id": pickup.pk,
                "delivery_location_id": dropoff.pk,
                "ready_window_start": (at + timedelta(hours=1)).isoformat(),
                "ready_window_end": (at + timedelta(hours=6)).isoformat(),
                "deadline_at": (at + timedelta(days=2)).isoformat(),
                "actual_weight_kg": "2.00",
                "length_cm": "20",
                "width_cm": "20",
                "height_cm": "20",
                "declared_value_eur_cents": 10_000,
                "sender_proposed_reward_eur_cents": 2_000,
                "title": "Deposit gated parcel",
                "description": "Safe test parcel",
                "category": "documents",
                "description_is_accurate": True,
                "item_is_legal": True,
                "no_prohibited_goods": True,
                "declared_value_is_accurate": True,
                "customs_responsibilities_understood": True,
            },
            format="json",
        )

        assert response.status_code == 201, response.data
        created = DeliveryRequest.objects.get(pk=response.data["id"])
        assert created.status == ParcelRequest.Status.AWAITING_DEPOSIT
        assert response.data["posting_deposit"]["status"] == "pending"
        # Not open yet, so no route alert may fire for it.
        assert not ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.DISCOVERY_ROUTE_ALERTS
        ).exists()
        assert response.data["posting_deposit"]["amount_eur_cents"] >= 300

    def test_an_unpublished_request_is_not_discoverable_or_proposable(self):
        response = self.client_for(self.scenario.traveler).get(
            reverse("discovery-requests")
        )

        assert response.status_code == 200
        assert all(
            row["request_id"] != self.scenario.delivery_request.pk
            for row in response.data["results"]
        )

        from apps.matching.v1_services import RequestNotOpen, create_sender_offer

        with self.assertRaises(RequestNotOpen):
            create_sender_offer(
                sender=self.scenario.sender,
                delivery_request=self.scenario.delivery_request,
                journey=self.scenario.journey,
                start_leg_id=self.scenario.leg.pk,
                end_leg_id=self.scenario.leg.pk,
                traveler_reward_eur_cents=2_000,
            )

    def test_a_reconciled_deposit_payment_publishes_the_request(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        pay_order_with_mock(self.client, order)

        self.scenario.delivery_request.refresh_from_db()
        order.refresh_from_db()
        assert order.status == PaymentOrder.Status.PAID
        assert self.scenario.delivery_request.status == ParcelRequest.Status.OPEN
        # Opening is when route alerts fan out (L2A), recorded with the flip.
        assert ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.DISCOVERY_ROUTE_ALERTS,
            key=f"discovery_route_alerts:request:{self.scenario.delivery_request.pk}",
        ).exists()

    def test_a_redirect_alone_never_publishes_the_request(self):
        """Opening a checkout is not paying for it."""

        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        attempt = open_mock_checkout(order)

        assert attempt.status == PaymentAttempt.Status.CHECKOUT_PENDING
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        assert order.status == PaymentOrder.Status.PENDING
        assert (
            self.scenario.delivery_request.status
            == ParcelRequest.Status.AWAITING_DEPOSIT
        )

    def test_publication_arms_the_expiry_refund_obligation(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        pay_order_with_mock(self.client, order)

        job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND,
            payload__delivery_request_id=self.scenario.delivery_request.pk,
        )
        assert job.status == ScheduledJob.Status.PENDING
        assert job.run_at == self.scenario.delivery_request.deadline_at

    def test_the_capture_is_recorded_in_the_ledger_as_a_held_deposit(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        pay_order_with_mock(self.client, order)
        order.refresh_from_db()

        assert (
            ledger.account_balance(LedgerAccount.PROVIDER_CLEARING)
            == order.amount_eur_cents
        )
        assert (
            ledger.account_balance(
                LedgerAccount.SENDER_DEPOSIT, user_id=self.scenario.sender.pk
            )
            == -order.amount_eur_cents
        )


class DepositCreditTests(DepositTestCase):
    prefix = "dep-credit"

    def _paid_deposit(self) -> PaymentOrder:
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        pay_order_with_mock(self.client, order)
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        return order

    def test_the_deposit_is_credited_not_charged_again(self):
        deposit = self._paid_deposit()
        deal = self.scenario.accept(reward_eur_cents=3_200)

        balance = self.scenario.balance_order()
        terms = deal.terms

        assert balance.amount_eur_cents == terms.sender_total_minor
        assert balance.credited_eur_cents == deposit.paid_eur_cents
        assert balance.outstanding_eur_cents == (
            int(terms.sender_total_minor) - int(deposit.paid_eur_cents)
        )
        # The sender is never asked for total + deposit.
        assert balance.outstanding_eur_cents + int(deposit.paid_eur_cents) == int(
            terms.sender_total_minor
        )

    def test_the_credit_links_the_exact_deposit_it_consumed(self):
        deposit = self._paid_deposit()
        self.scenario.accept()

        balance = self.scenario.balance_order()
        assert balance.credit_source_id == deposit.pk

    def test_the_credit_is_a_balanced_ledger_move_with_no_new_cash(self):
        deposit = self._paid_deposit()
        clearing_before = ledger.account_balance(LedgerAccount.PROVIDER_CLEARING)
        self.scenario.accept()

        # No money entered the platform: the deposit liability became deal funds.
        assert (
            ledger.account_balance(LedgerAccount.PROVIDER_CLEARING) == clearing_before
        )
        assert (
            ledger.account_balance(
                LedgerAccount.SENDER_DEPOSIT, user_id=self.scenario.sender.pk
            )
            == 0
        )
        assert ledger.account_balance(LedgerAccount.DEAL_FUNDS) == -int(
            deposit.paid_eur_cents
        )

    def test_an_unpaid_deposit_credits_nothing(self):
        ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        ParcelRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            status=ParcelRequest.Status.OPEN
        )
        self.scenario.delivery_request.refresh_from_db()

        deal = self.scenario.accept()

        balance = self.scenario.balance_order()
        assert balance.credited_eur_cents == 0
        assert balance.outstanding_eur_cents == int(deal.terms.sender_total_minor)

    def test_another_senders_deposit_can_never_be_applied(self):
        """Credit eligibility is owner- and request-scoped, not amount-scoped."""

        self._paid_deposit()
        stranger = build_scenario(prefix="dep-credit-other", open_request=False)
        stranger_deposit = ensure_posting_deposit_order(
            delivery_request=stranger.delivery_request, policy=stranger.policy
        )
        pay_order_with_mock(self.client, stranger_deposit)

        self.scenario.accept()
        balance = self.scenario.balance_order()

        assert balance.credit_source_id != stranger_deposit.pk
        stranger_deposit.refresh_from_db()
        assert stranger_deposit.credited_eur_cents == 0

    def test_paying_the_credited_balance_funds_the_deal_exactly_once(self):
        deposit = self._paid_deposit()
        deal = self.scenario.accept(reward_eur_cents=3_200)
        balance = self.scenario.balance_order()

        attempt = pay_order_with_mock(self.client, balance)

        deal.refresh_from_db()
        balance.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        assert balance.status == PaymentOrder.Status.PAID
        assert balance.outstanding_eur_cents == 0
        assert int(attempt.amount_eur_cents) == (
            int(deal.terms.sender_total_minor) - int(deposit.paid_eur_cents)
        )

    def test_the_worked_example_from_the_specification(self):
        """Total EUR 40, deposit EUR 4 -> outstanding EUR 36, never EUR 44."""

        deposit = self._paid_deposit()
        PaymentOrder.objects.filter(pk=deposit.pk).update(
            amount_eur_cents=400, paid_eur_cents=400
        )
        PaymentAttempt.objects.filter(order=deposit).update(amount_eur_cents=400, provider_amount_minor=400)
        deposit.refresh_from_db()

        self.scenario.accept(reward_eur_cents=3_200)
        balance = self.scenario.balance_order()

        assert balance.amount_eur_cents == 4_000
        assert balance.credited_eur_cents == 400
        assert balance.outstanding_eur_cents == 3_600


    def test_a_deposit_in_another_currency_pays_the_fee_and_acceptance_goes_on(self):
        """P-1: a currency-mismatched deposit no longer blocks a deal.

        The deposit can pay only Wassla's fee; the traveler's price is
        collected in full on the traveler's own rail. Nothing is refunded until
        the deal is funded.
        """

        from apps.finance.payout_profiles import set_preference
        from apps.finance.models import TravelerPayoutMethod
        from apps.matching.models import Offer
        from .factories import enable_test_chargily

        deposit = self._paid_deposit()
        offer = self.scenario.propose(reward_eur_cents=3200)
        enable_test_chargily()
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision)
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)

        response = self.client_for(traveler).post(reverse("offers-accept", args=[offer.pk]), {}, format="json")
        assert response.status_code == 201, response.data
        offer.refresh_from_db()
        assert offer.status == Offer.Status.ACCEPTED
        deal = Deal.objects.get(delivery_request=self.scenario.delivery_request)
        balance = PaymentOrder.objects.get(
            deal=deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )
        deposit.refresh_from_db()
        assert balance.credit_source_id == deposit.pk
        assert balance.credited_eur_cents == min(
            deposit.paid_eur_cents, deal.terms.platform_total_minor
        )
        assert balance.outstanding_eur_cents == (
            int(deal.terms.sender_total_minor) - balance.credited_eur_cents
        )
        assert not PaymentRefund.objects.filter(order=deposit).exists()
        assert deposit.status == PaymentOrder.Status.PAID

    def test_profiles_off_preserve_a_paid_deposit_without_crediting_an_offer(self):
        from django.test import override_settings
        from apps.finance.models import Payout
        from apps.matching.models import Offer

        deposit = self._paid_deposit()
        offer = self.scenario.propose(reward_eur_cents=3200)
        with override_settings(PAYOUT_PROFILES_ENABLED=False):
            response = self.client_for(self.scenario.traveler).post(
                reverse("offers-accept", args=[offer.pk]), {}, format="json",
            )
        assert response.status_code == 409, response.data
        assert response.data["code"] == "payout_profiles_disabled"
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert not PaymentOrder.objects.filter(credit_source=deposit).exists()
        assert not Payout.objects.filter(deal__delivery_request=self.scenario.delivery_request).exists()

    def test_mixed_capture_is_returned_and_the_credited_deposit_stays_applied(self):
        """A capture in a currency the traveler does not accept cannot fund.

        P-1 made an accepted capture valid even beside a deposit from another
        rail, so this test keeps the traveler on euros only: the dinar capture
        accepts no route and is still returned, and the credit stays applied.
        """

        from apps.finance.models import Payout
        from .factories import enable_test_chargily, pending_test_capture, reconcile_test_capture

        deposit = self._paid_deposit()
        enable_test_chargily()
        deal = self.scenario.accept(reward_eur_cents=3200)
        order = self.scenario.balance_order()
        remaining = order.outstanding_eur_cents
        incompatible = pending_test_capture(order, provider="chargily")
        assert reconcile_test_capture(incompatible) == "unapplied_payment_refunded"
        order.refresh_from_db()
        assert order.credit_source_id == deposit.pk
        assert order.outstanding_eur_cents == remaining
        assert incompatible.refunds.get().provider == "chargily"
        assert not Payout.objects.filter(deal=deal).exists()

    def test_counter_acceptance_uses_the_travelers_choice_and_current_deposit(self):
        from apps.finance.models import TravelerPayoutMethod
        from apps.finance.payout_profiles import set_preference
        from apps.matching.models import Offer

        deposit = self._paid_deposit()
        offer = self.scenario.propose(reward_eur_cents=3200)
        traveler = self.scenario.traveler
        counter = self.client_for(traveler).post(
            reverse("offers-counter-v1", args=[offer.pk]),
            {"traveler_reward_eur_cents": 3400}, format="json",
        )
        assert counter.status_code == 201, counter.data
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        eur = set_preference(actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision)
        sender = self.client_for(self.scenario.sender)
        accept = reverse("offers-accept", args=[counter.data["id"]])
        denied = sender.post(accept, {}, format="json")
        assert denied.status_code == 409 and denied.data["code"] == "payout_preference_required"
        assert Offer.objects.get(pk=counter.data["id"]).status == Offer.Status.PENDING
        assert not PaymentOrder.objects.filter(credit_source=deposit).exists()

        set_preference(actor=traveler, currency="EUR", enabled=True, expected_revision=eur.revision, country="FR")
        accepted = sender.post(accept, {}, format="json")
        assert accepted.status_code == 201, accepted.data
        balance = PaymentOrder.objects.get(deal_id=accepted.data["id"], purpose="deal_balance")
        assert balance.credit_source_id == deposit.pk
        assert balance.credited_eur_cents == deposit.paid_eur_cents
        assert balance.amount_eur_cents == 4250

    def test_conflicting_dzd_rate_or_mode_is_unapplied(self):
        from apps.finance.models import Payout
        from apps.finance.payout_profiles import set_preference
        from .factories import enable_test_chargily, pending_test_capture, reconcile_test_capture

        enable_test_chargily()
        deposit = ensure_posting_deposit_order(delivery_request=self.scenario.delivery_request)
        source = pending_test_capture(deposit, provider="chargily")
        assert reconcile_test_capture(source) == "applied"
        set_preference(actor=self.scenario.traveler, currency="DZD", enabled=True, expected_revision=0)
        deal = self.scenario.accept(reward_eur_cents=3200)
        order = self.scenario.balance_order()
        outstanding = order.outstanding_eur_cents
        for rate, mode in ((280000000, "test"), (source.fx_rate_micros, "live")):
            with self.subTest(rate=rate, mode=mode):
                attempt = pending_test_capture(order, provider="chargily", provider_mode=mode, rate=rate)
                assert reconcile_test_capture(attempt) == "unapplied_payment_refunded"
                assert attempt.refunds.get().provider_mode == mode
                order.refresh_from_db()
                assert order.outstanding_eur_cents == outstanding
                assert not Payout.objects.filter(deal=deal).exists()

    def test_dzd_deposit_prices_the_remaining_checkout_and_frozen_payout(self):
        from dataclasses import replace
        from unittest.mock import patch

        from django.test import override_settings

        from apps.finance.models import Payout
        from apps.finance.money import convert_eur_cents
        from apps.finance.payout_profiles import set_preference
        from apps.finance.policy import phase3_policy
        from apps.finance.providers import CheckoutResult
        from apps.finance.providers.chargily import ChargilyGateway, TEST_API_BASE
        from apps.finance.services import order_payment_options, start_checkout
        from .factories import enable_test_chargily, pending_test_capture, reconcile_test_capture

        enable_test_chargily()
        deposit = ensure_posting_deposit_order(delivery_request=self.scenario.delivery_request)
        rate = 260123456
        capture = pending_test_capture(deposit, provider="chargily", rate=rate)
        assert reconcile_test_capture(capture) == "applied"
        set_preference(actor=self.scenario.traveler, currency="DZD", enabled=True, expected_revision=0)
        deal = self.scenario.accept(reward_eur_cents=3200)
        order = self.scenario.balance_order()
        assert order.credit_source_id == deposit.pk
        policy = phase3_policy()
        changed = replace(policy, chargily=replace(policy.chargily, eur_dzd_rate_micros=300000000))
        with override_settings(CHARGILY_SECRET_KEY="test_sk_c1_deposit", CHARGILY_API_BASE=TEST_API_BASE):
            options = order_payment_options(order, policy=changed)
            # The 300-cent DZD credit is below the platform fee, so P-1 also
            # lets a euro route carry it as fee credit; the DZD row is the one
            # this test prices, and it keeps the deposit's own rate.
            chargily = next(
                row for row in options.providers if row["provider"] == "chargily"
            )
            assert chargily["provider"] == "chargily"
            assert chargily["fx_rate_micros"] == rate
            assert chargily["rate_is_indicative"] is False
            assert chargily["settlement_amount_minor"] == convert_eur_cents(
                order.outstanding_eur_cents, to_currency="DZD", rate_micros=rate,
            )
            with patch.object(ChargilyGateway, "create_checkout", return_value=CheckoutResult(
                provider_session_id="chk_c1_deposit",
                checkout_url="https://pay.chargily.invalid/c1-deposit",
            )) as create:
                attempt = start_checkout(
                    order_id=order.pk, provider="chargily", actor_id=order.owner_id, policy=changed,
                ).attempt
            assert create.call_args.args[0].amount_minor == chargily["settlement_amount_minor"]
        assert attempt.fx_settings_version_id == capture.fx_settings_version_id
        assert attempt.fx_snapshot_at == capture.fx_snapshot_at
        assert reconcile_test_capture(attempt) == "applied"
        payout = Payout.objects.get(deal=deal)
        assert payout.fx_source_attempt_id == capture.pk
        assert payout.funding_attempt_id == attempt.pk
        assert payout.fx_rate_micros == rate
        assert payout.payout_amount_minor == convert_eur_cents(3200, to_currency="DZD", rate_micros=rate)


class DepositRefundTests(DepositTestCase):
    prefix = "dep-refund"

    def _paid_deposit(self) -> PaymentOrder:
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        pay_order_with_mock(self.client, order)
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        return order

    def test_an_unmatched_expiry_refunds_the_deposit(self):
        deposit = self._paid_deposit()
        DeliveryRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            deadline_at=timezone.now() - timedelta(minutes=1)
        )

        with self.captureOnCommitCallbacks(execute=True):
            report = jobs.run_due_jobs(
                limit=10, at=timezone.now() + timedelta(hours=48)
            )

        assert report.claimed >= 1
        deposit.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        assert self.scenario.delivery_request.status == ParcelRequest.Status.EXPIRED
        assert deposit.status == PaymentOrder.Status.REFUNDED
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents

    def test_the_expiry_refund_runs_once_no_matter_how_often_it_fires(self):
        deposit = self._paid_deposit()
        DeliveryRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            deadline_at=timezone.now() - timedelta(minutes=1)
        )
        later = timezone.now() + timedelta(hours=48)

        with self.captureOnCommitCallbacks(execute=True):
            jobs.run_due_jobs(limit=10, at=later)
        # Force the same obligation to run again, as a crashed worker would.
        ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND
        ).update(status=ScheduledJob.Status.PENDING, run_at=timezone.now())
        jobs.run_due_jobs(limit=10, at=later)
        jobs.run_due_jobs(limit=10, at=later)

        deposit.refresh_from_db()
        assert PaymentRefund.objects.filter(order=deposit).count() == 1
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents

    def test_a_matched_request_is_not_refunded_by_the_expiry_job(self):
        deposit = self._paid_deposit()
        self.scenario.accept()
        DeliveryRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            deadline_at=timezone.now() - timedelta(minutes=1)
        )

        jobs.run_due_jobs(limit=10, at=timezone.now() + timedelta(hours=48))

        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == 0
        assert PaymentRefund.objects.filter(order=deposit).count() == 0

    def test_cancelling_before_an_accepted_offer_refunds_in_full(self):
        deposit = self._paid_deposit()

        with self.captureOnCommitCallbacks(execute=True):
            response = self.client_for(self.scenario.sender).post(
                reverse("parcels-cancel", args=[self.scenario.delivery_request.pk])
            )

        assert response.status_code == 200, response.data
        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents
        assert PaymentRefund.objects.get(order=deposit).reason == (
            PaymentRefund.Reason.SENDER_CANCELLED
        )

    def test_cancelling_after_an_expired_unpaid_deal_refunds_in_full(self):
        from apps.deals.services import release_pending_deal_reservation

        deposit = self._paid_deposit()
        deal = self.scenario.accept()
        balance = self.scenario.balance_order()
        assert balance.credit_source_id == deposit.pk
        with self.captureOnCommitCallbacks(execute=True):
            release_pending_deal_reservation(
                deal_id=deal.pk, reason="payment_grace_expired"
            )
        self.scenario.delivery_request.refresh_from_db()
        assert self.scenario.delivery_request.status == ParcelRequest.Status.OPEN

        with self.captureOnCommitCallbacks(execute=True):
            response = self.client_for(self.scenario.sender).post(
                reverse("parcels-cancel", args=[self.scenario.delivery_request.pk])
            )

        assert response.status_code == 200, response.data
        deposit.refresh_from_db()
        balance.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        assert self.scenario.delivery_request.status == ParcelRequest.Status.CANCELLED
        assert balance.credit_source_id is None
        assert deposit.refunded_eur_cents == deposit.paid_eur_cents
        assert PaymentRefund.objects.get(order=deposit).reason == (
            PaymentRefund.Reason.SENDER_CANCELLED
        )

    def test_cancelling_an_unpaid_request_closes_the_obligation(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )

        response = self.client_for(self.scenario.sender).post(
            reverse("parcels-cancel", args=[self.scenario.delivery_request.pk])
        )

        assert response.status_code == 200, response.data
        order.refresh_from_db()
        assert order.status == PaymentOrder.Status.CANCELLED
        assert PaymentRefund.objects.filter(order=order).count() == 0

    def test_a_refund_leaves_the_original_capture_intact(self):
        deposit = self._paid_deposit()
        attempt = PaymentAttempt.objects.get(order=deposit)

        with self.captureOnCommitCallbacks(execute=True):
            self.client_for(self.scenario.sender).post(
                reverse("parcels-cancel", args=[self.scenario.delivery_request.pk])
            )

        attempt.refresh_from_db()
        assert attempt.status == PaymentAttempt.Status.SUCCEEDED
        assert attempt.succeeded_at is not None
        # The ledger nets to zero but both facts are still on the record.
        assert ledger.account_balance(LedgerAccount.PROVIDER_CLEARING) == 0
        assert (
            ledger.LedgerTransaction.objects.filter(kind="customer_payment").count()
            == 1
        )
        assert ledger.LedgerTransaction.objects.filter(kind="refund").count() == 1

    def test_a_late_success_after_cancellation_is_refunded_not_applied(self):
        order = ensure_posting_deposit_order(
            delivery_request=self.scenario.delivery_request,
            policy=self.scenario.policy,
        )
        attempt = open_mock_checkout(order)
        self.client_for(self.scenario.sender).post(
            reverse("parcels-cancel", args=[self.scenario.delivery_request.pk])
        )

        response = deliver_mock_webhook(self.client, succeed_attempt(attempt))

        assert response.status_code == 200
        attempt.refresh_from_db()
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        assert attempt.status == PaymentAttempt.Status.SUCCEEDED
        assert attempt.is_unapplied is True
        # The cancelled request is not revived by a late payment.
        assert self.scenario.delivery_request.status == ParcelRequest.Status.CANCELLED
        assert order.status == PaymentOrder.Status.CANCELLED
        assert PaymentRefund.objects.filter(
            attempt=attempt, reason=PaymentRefund.Reason.UNAPPLIED_PAYMENT
        ).exists()
