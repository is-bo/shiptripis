"""The posting payment: publication, funding at acceptance, currency, refunds (FP).

The sender pays the fixed price in full before the request is published. These
tests hold the line at every step: the amount is the server's, publication is
the effect of a reconciled provider event, acceptance funds the deal from that
payment once and only for the right deal, a traveler is paid in the currency
the sender paid in, and every way a paid request can end without a delivery
returns the money.
"""

from __future__ import annotations

from copy import deepcopy
from datetime import timedelta

import pytest

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.boosts.services import set_boost_intent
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
from apps.finance import ledger
from apps.parcels.models import DeliveryRequest, ParcelRequest

from .factories import (
    build_scenario,
    deliver_mock_webhook,
    open_mock_checkout,
    pay_order_with_mock,
    posting_order_for,
    succeed_attempt,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")

BOOST_EUR_CENTS = 500


def _enable_mock_provider(policy_dict: dict) -> dict:
    policy = deepcopy(policy_dict)
    policy["payments"]["providers"]["stripe_enabled"] = True
    return policy


class PostingPaymentTestCase(TestCase):
    """Every test needs the mock rail switched on in policy."""

    prefix = "fpp"

    def setUp(self):
        MockGateway.reset()
        settings_version = get_active_business_settings()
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

    def _paid(self) -> PaymentOrder:
        order = posting_order_for(self.scenario.delivery_request)
        pay_order_with_mock(self.client, order)
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        return order

    def _boost(self):
        set_boost_intent(
            delivery_request_id=self.scenario.delivery_request.pk,
            actor_id=self.scenario.sender.pk,
            amount_eur_cents=BOOST_EUR_CENTS,
        )


class PostingOrderTests(PostingPaymentTestCase):
    prefix = "fpp-order"

    def test_the_order_is_the_whole_fixed_price_and_freezes_it(self):
        order = posting_order_for(self.scenario.delivery_request)
        price = order.terms_snapshot["posting_price"]

        assert order.amount_eur_cents == price["economics"]["sender_total_minor"]
        assert (
            price["traveler_reward_eur_cents"]
            == self.scenario.delivery_request.traveler_reward_eur_cents
        )
        assert order.business_settings_version.version == (
            price["business_settings_version"]
        )
        assert order.currency == "EUR"

    def test_creating_the_order_twice_prices_it_once(self):
        first = posting_order_for(self.scenario.delivery_request)
        second = posting_order_for(self.scenario.delivery_request)

        assert first.pk == second.pk
        assert (
            PaymentOrder.objects.filter(
                delivery_request=self.scenario.delivery_request,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            ).count()
            == 1
        )


class PublicationTests(PostingPaymentTestCase):
    prefix = "fpp-publish"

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
            )

    def test_a_reconciled_payment_publishes_the_request(self):
        order = posting_order_for(self.scenario.delivery_request)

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

        order = posting_order_for(self.scenario.delivery_request)
        attempt = open_mock_checkout(order)

        assert attempt.status == PaymentAttempt.Status.CHECKOUT_PENDING
        order.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        assert order.status == PaymentOrder.Status.PENDING
        assert (
            self.scenario.delivery_request.status
            == ParcelRequest.Status.AWAITING_DEPOSIT
        )

    def test_publication_arms_the_deadline_check(self):
        order = posting_order_for(self.scenario.delivery_request)

        pay_order_with_mock(self.client, order)

        job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND,
            payload__delivery_request_id=self.scenario.delivery_request.pk,
        )
        assert job.status == ScheduledJob.Status.PENDING
        assert job.run_at == self.scenario.delivery_request.deadline_at

    def test_the_capture_is_recorded_in_the_ledger_as_a_held_deposit(self):
        order = posting_order_for(self.scenario.delivery_request)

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


class FundingTests(PostingPaymentTestCase):
    prefix = "fpp-fund"

    def test_acceptance_funds_the_deal_from_the_posting_payment(self):
        posting = self._paid()
        deal = self.scenario.accept()

        deal.refresh_from_db()
        balance = self.scenario.balance_order()
        terms = deal.terms
        assert deal.status == Deal.Status.FUNDED
        assert balance.amount_eur_cents == int(terms.sender_total_minor)
        assert balance.amount_eur_cents == posting.paid_eur_cents
        assert balance.credited_eur_cents == posting.paid_eur_cents
        assert balance.outstanding_eur_cents == 0
        assert balance.credit_source_id == posting.pk
        # The offer carried the frozen price, not a recomputed one.
        assert int(terms.traveler_reward_minor) == (
            self.scenario.delivery_request.traveler_reward_eur_cents
        )
        # Nothing was charged twice and nothing was left over to return.
        assert not PaymentAttempt.objects.filter(order=balance).exists()
        assert not PaymentRefund.objects.filter(order=posting).exists()

    def test_the_credit_is_a_balanced_ledger_move_with_no_new_cash(self):
        posting = self._paid()
        clearing_before = ledger.account_balance(LedgerAccount.PROVIDER_CLEARING)
        terms = self.scenario.accept().terms

        assert (
            ledger.account_balance(LedgerAccount.PROVIDER_CLEARING) == clearing_before
        )
        assert (
            ledger.account_balance(
                LedgerAccount.SENDER_DEPOSIT, user_id=self.scenario.sender.pk
            )
            == 0
        )
        # Funded at acceptance: the credited funds are split at once into
        # what the traveler and Wassla are owed, so nothing stays pooled.
        assert ledger.account_balance(LedgerAccount.DEAL_FUNDS) == 0
        assert ledger.account_balance(
            LedgerAccount.TRAVELER_PAYABLE, user_id=self.scenario.traveler.pk
        ) == -int(terms.traveler_reward_minor)
        assert ledger.account_balance(LedgerAccount.PLATFORM_COMMISSION) == -int(
            terms.platform_fee_minor
        )
        assert int(terms.sender_total_minor) == int(posting.paid_eur_cents)

    def test_an_unpaid_request_cannot_be_proposed_even_if_open(self):
        from apps.finance.services import PostingPaymentMissing

        posting_order_for(self.scenario.delivery_request)
        ParcelRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            status=ParcelRequest.Status.OPEN
        )
        self.scenario.delivery_request.refresh_from_db()

        with self.assertRaises(PostingPaymentMissing):
            self.scenario.propose()

    def test_another_senders_payment_can_never_be_applied(self):
        """Credit eligibility is owner- and request-scoped, not amount-scoped."""

        self._paid()
        stranger = build_scenario(prefix="fpp-fund-other", open_request=False)
        stranger_order = posting_order_for(stranger.delivery_request)
        pay_order_with_mock(self.client, stranger_order)

        self.scenario.accept()
        balance = self.scenario.balance_order()

        assert balance.credit_source_id != stranger_order.pk
        stranger_order.refresh_from_db()
        assert not PaymentOrder.objects.filter(credit_source=stranger_order).exists()

    def test_a_boost_is_the_only_thing_left_to_pay(self):
        posting = self._paid()
        self._boost()
        deal = self.scenario.accept()
        balance = self.scenario.balance_order()

        assert deal.status == Deal.Status.PAYMENT_REQUIRED
        assert balance.credited_eur_cents == posting.paid_eur_cents
        assert balance.outstanding_eur_cents == (
            deal.terms.sender_total_with_boost_minor - int(posting.paid_eur_cents)
        )
        attempt = pay_order_with_mock(self.client, balance)

        deal.refresh_from_db()
        balance.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        assert balance.outstanding_eur_cents == 0
        assert int(attempt.amount_eur_cents) == (
            deal.terms.sender_total_with_boost_minor - int(posting.paid_eur_cents)
        )


class CurrencyTests(PostingPaymentTestCase):
    """A traveler carries a paid parcel only if paid in its currency (FP)."""

    prefix = "fpp-cur"

    def test_a_traveler_paid_in_another_currency_cannot_accept(self):
        from apps.finance.models import TravelerPayoutMethod
        from apps.finance.payout_profiles import set_preference
        from apps.matching.models import Offer

        from .factories import enable_test_chargily

        posting = self._paid()
        offer = self.scenario.propose()
        enable_test_chargily()
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision
        )
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)

        response = self.client_for(traveler).post(
            reverse("offers-accept", args=[offer.pk]), {}, format="json"
        )
        assert response.status_code == 409, response.data
        assert response.data["code"] == "payment_currency_not_accepted"
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert not Deal.objects.filter(
            delivery_request=self.scenario.delivery_request
        ).exists()
        assert not PaymentOrder.objects.filter(credit_source=posting).exists()
        posting.refresh_from_db()
        assert posting.status == PaymentOrder.Status.PAID

    def test_a_traveler_without_a_payout_currency_cannot_accept(self):
        from apps.finance.models import TravelerPayoutMethod
        from apps.finance.payout_profiles import set_preference
        from apps.matching.models import Offer

        posting = self._paid()
        offer = self.scenario.propose()
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision
        )

        response = self.client_for(traveler).post(
            reverse("offers-accept", args=[offer.pk]), {}, format="json"
        )
        assert response.status_code == 409, response.data
        assert response.data["code"] == "payout_preference_required"
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert not PaymentOrder.objects.filter(credit_source=posting).exists()

    def test_profiles_off_preserve_a_paid_posting_without_crediting_an_offer(self):
        from django.test import override_settings

        from apps.finance.models import Payout
        from apps.matching.models import Offer

        posting = self._paid()
        offer = self.scenario.propose()
        with override_settings(PAYOUT_PROFILES_ENABLED=False):
            response = self.client_for(self.scenario.traveler).post(
                reverse("offers-accept", args=[offer.pk]), {}, format="json",
            )
        assert response.status_code == 409, response.data
        assert response.data["code"] == "payout_profiles_disabled"
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert not PaymentOrder.objects.filter(credit_source=posting).exists()
        assert not Payout.objects.filter(
            deal__delivery_request=self.scenario.delivery_request
        ).exists()

    def test_a_dinar_payment_funds_a_dinar_traveler_at_its_own_rate(self):
        from apps.finance.models import Payout, TravelerPayoutMethod
        from apps.finance.money import convert_eur_cents
        from apps.finance.payout_profiles import set_preference

        from .factories import (
            enable_test_chargily,
            pending_test_capture,
            reconcile_test_capture,
        )

        enable_test_chargily()
        posting = posting_order_for(self.scenario.delivery_request)
        rate = 260123456
        capture = pending_test_capture(posting, provider="chargily", rate=rate)
        assert reconcile_test_capture(capture) == "applied"
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision
        )
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)

        deal = self.scenario.accept()

        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        payout = Payout.objects.get(deal=deal)
        assert payout.payout_currency == "DZD"
        assert payout.fx_source_attempt_id == capture.pk
        assert payout.fx_rate_micros == rate
        assert payout.payout_amount_minor == convert_eur_cents(
            int(deal.terms.traveler_total_minor), to_currency="DZD", rate_micros=rate
        )

    def test_a_boost_on_a_dinar_deal_is_priced_at_the_posting_rate(self):
        from dataclasses import replace
        from unittest.mock import patch

        from django.test import override_settings

        from apps.finance.models import Payout, TravelerPayoutMethod
        from apps.finance.money import convert_eur_cents
        from apps.finance.payout_profiles import set_preference
        from apps.finance.policy import phase3_policy
        from apps.finance.providers import CheckoutResult
        from apps.finance.providers.chargily import ChargilyGateway, TEST_API_BASE
        from apps.finance.services import order_payment_options, start_checkout

        from .factories import (
            enable_test_chargily,
            pending_test_capture,
            reconcile_test_capture,
        )

        enable_test_chargily()
        posting = posting_order_for(self.scenario.delivery_request)
        rate = 260123456
        capture = pending_test_capture(posting, provider="chargily", rate=rate)
        assert reconcile_test_capture(capture) == "applied"
        self.scenario.delivery_request.refresh_from_db()
        self._boost()
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision
        )
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        assert order.credit_source_id == posting.pk
        assert order.outstanding_eur_cents > 0
        policy = phase3_policy()
        changed = replace(
            policy, chargily=replace(policy.chargily, eur_dzd_rate_micros=300000000)
        )
        with override_settings(
            CHARGILY_SECRET_KEY="test_sk_c1_deposit", CHARGILY_API_BASE=TEST_API_BASE
        ):
            options = order_payment_options(order, policy=changed)
            # Only the posting payment's own rail can carry the rest.
            assert [row["provider"] for row in options.providers] == ["chargily"]
            chargily = options.providers[0]
            assert chargily["fx_rate_micros"] == rate
            assert chargily["rate_is_indicative"] is False
            assert chargily["settlement_amount_minor"] == convert_eur_cents(
                order.outstanding_eur_cents, to_currency="DZD", rate_micros=rate,
            )
            with patch.object(
                ChargilyGateway,
                "create_checkout",
                return_value=CheckoutResult(
                    provider_session_id="chk_c1_deposit",
                    checkout_url="https://pay.chargily.invalid/c1-deposit",
                ),
            ) as create:
                attempt = start_checkout(
                    order_id=order.pk,
                    provider="chargily",
                    actor_id=order.owner_id,
                    policy=changed,
                ).attempt
            assert create.call_args.args[0].amount_minor == (
                chargily["settlement_amount_minor"]
            )
        assert attempt.fx_settings_version_id == capture.fx_settings_version_id
        assert attempt.fx_snapshot_at == capture.fx_snapshot_at
        assert reconcile_test_capture(attempt) == "applied"
        payout = Payout.objects.get(deal=deal)
        assert payout.fx_source_attempt_id == capture.pk
        assert payout.funding_attempt_id == attempt.pk
        assert payout.fx_rate_micros == rate
        assert payout.payout_amount_minor == convert_eur_cents(
            int(deal.terms.traveler_total_minor), to_currency="DZD", rate_micros=rate
        )

    def test_a_boost_capture_on_another_rail_is_returned(self):
        from apps.finance.models import Payout

        from .factories import (
            enable_test_chargily,
            pending_test_capture,
            reconcile_test_capture,
        )

        posting = self._paid()
        self._boost()
        enable_test_chargily()
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        remaining = order.outstanding_eur_cents
        incompatible = pending_test_capture(order, provider="chargily")
        assert reconcile_test_capture(incompatible) == "unapplied_payment_refunded"
        order.refresh_from_db()
        assert order.credit_source_id == posting.pk
        assert order.outstanding_eur_cents == remaining
        assert incompatible.refunds.get().provider == "chargily"
        assert not Payout.objects.filter(deal=deal).exists()

    def test_a_boost_capture_at_another_rate_or_mode_is_returned(self):
        from apps.finance.models import Payout, TravelerPayoutMethod
        from apps.finance.payout_profiles import set_preference

        from .factories import (
            enable_test_chargily,
            pending_test_capture,
            reconcile_test_capture,
        )

        enable_test_chargily()
        posting = posting_order_for(self.scenario.delivery_request)
        source = pending_test_capture(posting, provider="chargily")
        assert reconcile_test_capture(source) == "applied"
        self.scenario.delivery_request.refresh_from_db()
        self._boost()
        traveler = self.scenario.traveler
        eur = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
        set_preference(
            actor=traveler, currency="EUR", enabled=False, expected_revision=eur.revision
        )
        set_preference(actor=traveler, currency="DZD", enabled=True, expected_revision=0)
        deal = self.scenario.accept()
        order = self.scenario.balance_order()
        outstanding = order.outstanding_eur_cents
        for rate, mode in ((280000000, "test"), (source.fx_rate_micros, "live")):
            with self.subTest(rate=rate, mode=mode):
                attempt = pending_test_capture(
                    order, provider="chargily", provider_mode=mode, rate=rate
                )
                assert reconcile_test_capture(attempt) == "unapplied_payment_refunded"
                assert attempt.refunds.get().provider_mode == mode
                order.refresh_from_db()
                assert order.outstanding_eur_cents == outstanding
                assert not Payout.objects.filter(deal=deal).exists()


class RefundTests(PostingPaymentTestCase):
    prefix = "fpp-refund"

    def test_a_matched_request_is_not_refunded_by_the_expiry_job(self):
        deposit = self._paid()
        self.scenario.accept()
        DeliveryRequest.objects.filter(pk=self.scenario.delivery_request.pk).update(
            deadline_at=timezone.now() - timedelta(days=8)
        )
        ScheduledJob.objects.filter(kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND).update(
            run_at=timezone.now() - timedelta(minutes=1)
        )

        jobs.run_due_jobs(limit=10, at=timezone.now())

        deposit.refresh_from_db()
        assert deposit.refunded_eur_cents == 0
        assert PaymentRefund.objects.filter(order=deposit).count() == 0

    def test_cancelling_before_an_accepted_offer_refunds_in_full(self):
        deposit = self._paid()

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

    def test_cancelling_after_a_lapsed_boosted_deal_refunds_in_full(self):
        from apps.deals.services import release_pending_deal_reservation

        deposit = self._paid()
        # Only a Boost leaves a deal unpaid after acceptance (FP).
        self._boost()
        deal = self.scenario.accept()
        balance = self.scenario.balance_order()
        assert balance.credit_source_id == deposit.pk
        assert deal.status == Deal.Status.PAYMENT_REQUIRED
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
        order = posting_order_for(self.scenario.delivery_request)

        response = self.client_for(self.scenario.sender).post(
            reverse("parcels-cancel", args=[self.scenario.delivery_request.pk])
        )

        assert response.status_code == 200, response.data
        order.refresh_from_db()
        assert order.status == PaymentOrder.Status.CANCELLED
        assert PaymentRefund.objects.filter(order=order).count() == 0

    def test_a_refund_leaves_the_original_capture_intact(self):
        deposit = self._paid()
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
        order = posting_order_for(self.scenario.delivery_request)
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
