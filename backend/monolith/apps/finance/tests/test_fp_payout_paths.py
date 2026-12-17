"""Payout paths when the posting payment funds the deal (FP).

The deal is funded at acceptance from the posting payment. These tests follow
that money to the payout: a euro payout that waits for the traveler's Stripe
account, a credit released by a lapsed deal and reused by the next traveler,
a Boost's split between Wassla and the traveler, the Chargily floor, and a
manual dinar payout allocated against the posting capture.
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
from apps.finance.payout_profiles import set_preference
from apps.finance.providers.chargily import TEST_API_BASE
from apps.finance.services import FundingRefused
from apps.finance.models import (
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
    enable_test_chargily,
    make_user,
    pay_order_with_mock,
    pay_posting_in_full,
    pending_test_capture,
    posting_order_for,
    ready_for_test_eur,
    reconcile_test_capture,
)
from .test_fp_posting_payment import PostingPaymentTestCase

pytestmark = pytest.mark.usefixtures("simulated_stripe")

CHARGILY = {"CHARGILY_SECRET_KEY": "test_sk_fp_paths", "CHARGILY_API_BASE": TEST_API_BASE}
BOOST_EUR_CENTS = 1_000


class PayoutPathCase(PostingPaymentTestCase):
    prefix = "fppath"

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


class PayoutSetupAfterFundingTests(PayoutPathCase):
    prefix = "fp5"

    def test_acceptance_funds_the_deal_and_the_payout_waits_for_setup(self):
        from apps.finance.payout_setup_reconciliation import release_after_account_ready

        scenario = self.scenario_without_eur_account("fp5-fund")
        posting = pay_posting_in_full(scenario.delivery_request)
        method = TravelerPayoutMethod.objects.get(traveler=scenario.traveler, currency="EUR")
        placeholder = method.current_version

        with override_settings(SHIPTRIP_ENVIRONMENT="production"):
            offer = scenario.propose()
            accepted = self.client_for(scenario.traveler).post(
                reverse("offers-accept", args=[offer.pk]), {}, format="json"
            )
            assert accepted.status_code == 201, accepted.data
            deal = Deal.objects.get(pk=accepted.data["id"])
            assert deal.status == Deal.Status.FUNDED
            balance = PaymentOrder.objects.get(deal=deal, purpose="deal_balance")
            assert balance.credit_source_id == posting.pk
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

    def test_an_account_in_another_mode_refuses_acceptance(self):
        from apps.matching.models import Offer

        scenario = self.scenario_without_eur_account("fp5-mode")
        posting = pay_posting_in_full(scenario.delivery_request)
        method = TravelerPayoutMethod.objects.get(traveler=scenario.traveler, currency="EUR")
        attach_test_eur_account(method, mode="live")
        offer = scenario.propose()
        with override_settings(SHIPTRIP_ENVIRONMENT="production"):
            with self.assertRaises(FundingRefused) as caught:
                accept_offer(pending_offer=offer, actor=scenario.traveler)
        assert caught.exception.code == "funding_route_unavailable"
        offer.refresh_from_db()
        assert offer.status == Offer.Status.PENDING
        assert not PaymentOrder.objects.filter(credit_source=posting).exists()


class ReleasedCreditTests(PayoutPathCase):
    prefix = "fp8"

    def test_a_released_credit_funds_a_later_traveler_without_a_refund(self):
        from apps.deals.services import release_pending_deal_reservation

        posting = self._paid()
        # Only a Boost leaves a deal unpaid after acceptance.
        set_boost_intent(
            delivery_request_id=self.scenario.delivery_request.pk,
            actor_id=self.scenario.sender.pk,
            amount_eur_cents=BOOST_EUR_CENTS,
        )
        deal = self.scenario.accept()
        balance = self.scenario.balance_order()
        assert balance.credited_eur_cents == posting.paid_eur_cents

        release_pending_deal_reservation(
            deal_id=deal.pk, reason="payment_grace_expired"
        )

        balance.refresh_from_db()
        self.scenario.delivery_request.refresh_from_db()
        posting.refresh_from_db()
        assert balance.credit_source_id is None
        assert balance.credited_eur_cents == 0
        assert self.scenario.delivery_request.status == ParcelRequest.Status.OPEN
        assert posting.refunded_eur_cents == 0
        assert not PaymentRefund.objects.filter(order=posting).exists()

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
        )
        accepted = accept_offer(pending_offer=offer, actor=later)

        second_balance = PaymentOrder.objects.get(
            deal=accepted.deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )
        assert second_balance.credit_source_id == posting.pk
        assert second_balance.credited_eur_cents == posting.paid_eur_cents
        assert not PaymentRefund.objects.filter(order=posting).exists()


class BoostedDealTests(PayoutPathCase):
    prefix = "fp9"

    def test_the_boost_fee_is_inside_the_platform_total_and_the_bonus_in_the_payout(self):
        posting = self._paid()
        set_boost_intent(
            delivery_request_id=self.scenario.delivery_request.pk,
            actor_id=self.scenario.sender.pk,
            amount_eur_cents=BOOST_EUR_CENTS,
        )
        self.scenario.delivery_request.refresh_from_db()
        reward = self.scenario.delivery_request.traveler_reward_eur_cents
        price = posting.terms_snapshot["posting_price"]["economics"]
        deal = self.scenario.accept()
        terms = deal.terms

        assert terms.traveler_reward_minor == reward
        assert terms.boost_amount_minor == BOOST_EUR_CENTS
        assert terms.platform_total_minor == (
            price["platform_fee_minor"] + terms.boost_platform_fee_minor
        )
        assert terms.traveler_total_minor == reward + BOOST_EUR_CENTS

        balance = self.scenario.balance_order()
        assert balance.amount_eur_cents == terms.sender_total_with_boost_minor
        assert balance.credited_eur_cents == posting.paid_eur_cents
        assert balance.outstanding_eur_cents == (
            BOOST_EUR_CENTS + terms.boost_platform_fee_minor
        )

        pay_order_with_mock(self.client, balance)
        deal.refresh_from_db()
        assert deal.status == Deal.Status.FUNDED
        payout = Payout.objects.get(deal=deal)
        assert payout.amount_eur_cents == reward + BOOST_EUR_CENTS


class ChargilyFloorTests(PayoutPathCase):
    prefix = "fp10"

    def test_an_amount_below_the_chargily_floor_is_published_by_name(self):
        enable_test_chargily()
        self.make_traveler_dzd_only()
        scenario = self.scenario
        posting = posting_order_for(scenario.delivery_request)
        capture = pending_test_capture(posting, provider="chargily")
        assert reconcile_test_capture(capture) == "applied"
        scenario.delivery_request.refresh_from_db()
        set_boost_intent(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=BOOST_EUR_CENTS,
        )

        scenario.accept()
        balance = scenario.balance_order()
        assert balance.outstanding_eur_cents > 0

        version = get_active_business_settings()
        policy = deepcopy(version.policy)
        # Above the Boost balance (625 cents at 260 DZD/EUR), at the policy maximum.
        policy["payments"]["chargily"]["min_amount_dzd"] = 1_000_000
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
def test_the_manual_dzd_payout_prepares_against_the_posting_capture(
    manual_dzd_setup, client
):
    """A dinar posting payment funds a manual DZD payout on its own (FP).

    The deal is funded at acceptance from the posting capture, so `prepare`
    allocates that capture, at its own frozen rate.
    """

    from apps.finance.payout_manual import begin, prepare
    from apps.finance.payout_release import evaluate_payout_release

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix="p11-manual", open_request=False)
    enable_test_chargily()
    posting = posting_order_for(scenario.delivery_request)
    rate = 300_000_000
    posting_capture = pending_test_capture(posting, provider="chargily", rate=rate)
    assert reconcile_test_capture(posting_capture) == "applied"
    scenario.delivery_request.refresh_from_db()

    _reviewed_dzd_traveler(scenario)
    deal = scenario.accept()
    balance = scenario.balance_order()
    assert balance.credited_eur_cents == posting.amount_eur_cents
    assert balance.outstanding_eur_cents == 0

    deal.refresh_from_db()
    assert deal.status == Deal.Status.FUNDED
    payout = Payout.objects.get(deal=deal)
    assert payout.payout_currency == "DZD"
    assert payout.fx_source_attempt_id == posting_capture.pk
    assert payout.fx_rate_micros == rate
    assert payout.amount_eur_cents == deal.terms.traveler_total_minor
    assert payout.payout_amount_minor == convert_eur_cents(
        deal.terms.traveler_total_minor, to_currency="DZD", rate_micros=rate
    )
    assert not PaymentRefund.objects.filter(attempt=posting_capture).exists()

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
    assert allocation.source_attempt_id == posting_capture.pk
    assert allocation.amount_eur_cents == payout.amount_eur_cents
