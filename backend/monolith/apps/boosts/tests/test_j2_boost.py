"""The sender pays for each reward increase before it is shown or ranked."""

from __future__ import annotations

from copy import deepcopy
from datetime import timedelta

import pytest

from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient

from apps.boosts.models import BoostIntentEvent
from apps.boosts.services import (
    BoostError,
    NotAuthorized,
    boost_bought_with,
    boost_state,
    calculate_boost_reward,
    set_boost_intent,
)
from apps.core.business_settings import activate_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.core.phase4_policy import phase4_policy
from apps.deals.cancellation import cancel_funded_deal
from apps.deals.services import cancel_pending_deal, release_pending_deal_reservation
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance import ledger
from apps.finance.models import (
    LedgerAccount,
    LedgerTransaction,
    PaymentOrder,
    PaymentRefund,
    Payout,
)
from apps.finance.settlement import assert_deal_reconciles, read_deal_money
from apps.finance.tests.factories import (
    boost_order, build_scenario, pay_boost, pay_order_with_mock, pay_posting_in_full,
)
from apps.matching.policy import Phase2Policy
from apps.matching.ranking import rank_compatible_candidate
from apps.matching.compatibility import evaluate_compatibility
from apps.parcels.models import ParcelRequest
from apps.parcels.services import cancel_delivery_request
from apps.routing.providers import UnavailableRouteProvider


pytestmark = pytest.mark.usefixtures("simulated_stripe")


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def boost_reward(scenario) -> int:
    """What the request's Boost adds to the traveler's pay, as stored."""

    scenario.delivery_request.refresh_from_db()
    return scenario.delivery_request.boost_eur_cents


def set_boost_commission(rate_bps: int) -> BusinessSettingsVersion:
    """Activate a new revision carrying one different Boost commission rate."""

    active = BusinessSettingsVersion.objects.get(status="active")
    policy = deepcopy(active.policy)
    policy["boost"]["commission_rate_bps"] = rate_bps
    revision = BusinessSettingsVersion.objects.create(
        version=active.version + 1,
        status=BusinessSettingsVersion.Status.DRAFT,
        commission_rate_bps=active.commission_rate_bps,
        pricing_version=active.pricing_version,
        policy=policy,
    )
    return activate_business_settings(revision)


# --- economics ----------------------------------------------------------------


class BoostEconomicsTests(TestCase):
    def test_traveler_receives_the_whole_boost_and_commission_is_added_on_top(self):
        policy = phase4_policy()
        reward = calculate_boost_reward(amount_eur_cents=800, policy=policy)

        assert reward.amount_eur_cents == 800
        assert reward.traveler_bonus_eur_cents == 800
        assert reward.commission_rate_bps == 2_500
        assert reward.platform_fee_eur_cents == 200
        assert reward.sender_cost_eur_cents == 1_000
        assert reward.as_dict()["economics_version"] == "additive_commission_v2"

    def test_rounding_is_integer_and_the_ceiling_falls_on_the_platform(self):
        """Every edge the money can land on, with no float anywhere near it."""

        policy = phase4_policy()

        zero = calculate_boost_reward(amount_eur_cents=0, policy=policy)
        assert (zero.platform_fee_eur_cents, zero.sender_cost_eur_cents) == (0, 0)

        # EUR 1 at 25%: 25 exactly.
        assert calculate_boost_reward(
            amount_eur_cents=100, policy=policy
        ).platform_fee_eur_cents == 25

        # An odd-cent boost cannot round in the Traveler's favour by shrinking
        # what they receive, and cannot round in nobody's favour either: the
        # remainder goes to the platform as a ceiling.
        odd = calculate_boost_reward(amount_eur_cents=333, policy=policy)
        assert odd.traveler_bonus_eur_cents == 333
        assert odd.platform_fee_eur_cents == 84  # ceil(333 * 0.25) == 83.25 -> 84

        high = calculate_boost_reward(amount_eur_cents=50_000, policy=policy)
        assert high.platform_fee_eur_cents == 12_500

        set_boost_commission(0)
        free = calculate_boost_reward(amount_eur_cents=777, policy=phase4_policy())
        assert free.platform_fee_eur_cents == 0
        assert free.sender_cost_eur_cents == 777

        set_boost_commission(10_000)
        maximal = calculate_boost_reward(amount_eur_cents=777, policy=phase4_policy())
        assert maximal.platform_fee_eur_cents == 777
        assert maximal.sender_cost_eur_cents == 1_554

    def test_the_boost_rate_is_independent_of_the_delivery_commission(self):
        set_boost_commission(1_000)
        policy = phase4_policy()
        assert policy.settings_version.commission_rate_bps == 2_500
        assert policy.boost.commission_rate_bps == 1_000
        assert (
            calculate_boost_reward(
                amount_eur_cents=1_000, policy=policy
            ).platform_fee_eur_cents
            == 100
        )


    def test_the_sender_pays_the_amount_they_pick(self):
        """The owner's rule of 2026-12-25: €5 picked is €5 paid, €4 to the traveler."""

        for rate, picked, bonus, charged in (
            (2_500, 500, 400, 500),
            (2_500, 1_000, 800, 1_000),
            (2_500, 502, 401, 502),
            # No whole-cent Boost costs €5.01, so the odd cent is not charged.
            (2_500, 501, 400, 500),
            (0, 777, 777, 777),
            (1_000, 1_000, 909, 1_000),
            (10_000, 777, 388, 776),
        ):
            with self.subTest(rate=rate, picked=picked):
                set_boost_commission(rate)
                policy = phase4_policy()
                bought = boost_bought_with(sender_cost_eur_cents=picked, policy=policy)
                price = calculate_boost_reward(amount_eur_cents=bought, policy=policy)
                assert bought == bonus
                assert price.sender_cost_eur_cents == charged

    def test_every_boost_can_be_bought_for_exactly_its_cost(self):
        for rate in (0, 1, 777, 2_500, 9_999):
            set_boost_commission(rate)
            policy = phase4_policy()
            for bonus in (*range(1, 60), 333, 50_000):
                cost = calculate_boost_reward(
                    amount_eur_cents=bonus, policy=policy
                ).sender_cost_eur_cents
                assert boost_bought_with(sender_cost_eur_cents=cost, policy=policy) == bonus


# --- editing ------------------------------------------------------------------


class BoostIntentEditingTests(TestCase):
    def test_only_paid_increases_change_the_open_request(self):
        scenario = build_scenario(prefix="bi1")
        request_id = scenario.delivery_request.pk
        sender_id = scenario.sender.pk

        added = pay_boost(
            delivery_request_id=request_id, actor_id=sender_id, amount_eur_cents=500
        )
        assert added["boost_sender_cost_eur_cents"] == 625
        assert boost_reward(scenario) == 500
        assert added["can_edit"] is True
        # No timer, ever: the Boost is eligible for exactly as long as the
        # request is, and nothing else.
        assert added["policy"]["has_expiry"] is False
        assert added["eligible_until"] == scenario.delivery_request.deadline_at

        raised = pay_boost(
            delivery_request_id=request_id, actor_id=sender_id, amount_eur_cents=1_200
        )
        assert raised["boost_sender_cost_eur_cents"] == 1_500
        assert boost_reward(scenario) == 1_200
        # The cent above €15.00 buys the traveler nothing more.
        for target in (375, 0, 1_500, 1_501):
            with self.assertRaises(BoostError) as caught:
                set_boost_intent(
                    delivery_request_id=request_id, actor_id=sender_id, sender_cost_eur_cents=target,
                )
            assert caught.exception.code == "boost_increase_required"
        assert PaymentOrder.objects.filter(purpose="boost").count() == 2

        reasons = list(
            BoostIntentEvent.objects.filter(delivery_request_id=request_id)
            .order_by("pk")
            .values_list("reason", "previous_eur_cents", "amount_eur_cents")
        )
        assert reasons == [
            ("sender_set", 0, 500),
            ("sender_increased", 500, 1_200),
        ]

    def test_a_boost_is_offered_only_once_the_request_is_published(self):
        """J7E: while the deposit is still owed the request is not published,
        so its Boost is not the sender's to set. Cancelling stays allowed."""

        from apps.parcels.pricing_api import _permitted_actions

        scenario = build_scenario(prefix="bi8", open_request=False)
        request = scenario.delivery_request
        assert request.status == ParcelRequest.Status.AWAITING_DEPOSIT

        state = boost_state(delivery_request=request, viewer_id=scenario.sender.pk)
        assert state["can_edit"] is False
        assert _permitted_actions(request, deadline_passed=False)["can_edit_boost"] is False
        assert _permitted_actions(request, deadline_passed=False)["can_cancel"] is True
        with self.assertRaises(BoostError) as caught:
            set_boost_intent(
                delivery_request_id=request.pk,
                actor_id=scenario.sender.pk,
                sender_cost_eur_cents=500,
            )
        assert caught.exception.code == "boost_request_not_active"

        pay_posting_in_full(request)
        request.refresh_from_db()
        assert (
            boost_state(
                delivery_request=request, viewer_id=scenario.sender.pk
            )["can_edit"]
            is True
        )
        assert _permitted_actions(request, deadline_passed=False)["can_edit_boost"] is True
        assert _permitted_actions(request, deadline_passed=False)["can_cancel"] is True
        pay_boost(
            delivery_request_id=request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=500,
        )
        assert boost_reward(scenario) == 500

    def test_setting_the_same_amount_writes_nothing(self):
        scenario = build_scenario(prefix="bi2")
        for _ in range(3):
            set_boost_intent(
                delivery_request_id=scenario.delivery_request.pk,
                actor_id=scenario.sender.pk,
                sender_cost_eur_cents=500,
            )
        assert BoostIntentEvent.objects.count() == 0
        assert PaymentOrder.objects.filter(purpose="boost", status="pending").count() == 1

    def test_the_configured_band_is_enforced(self):
        # The band is configured on the traveler's side (€1.00 to €500.00) and
        # met on the sender's: a 25% fee makes it €1.25 to €625.00.
        scenario = build_scenario(prefix="bi3")

        with self.assertRaises(BoostError) as caught:
            set_boost_intent(
                delivery_request_id=scenario.delivery_request.pk,
                actor_id=scenario.sender.pk,
                sender_cost_eur_cents=124,
            )
        assert caught.exception.code == "boost_amount_below_minimum"
        assert caught.exception.payload["minimum_sender_cost_eur_cents"] == 125

        with self.assertRaises(BoostError) as caught:
            set_boost_intent(
                delivery_request_id=scenario.delivery_request.pk,
                actor_id=scenario.sender.pk,
                sender_cost_eur_cents=62_501,
            )
        assert caught.exception.code == "boost_amount_above_maximum"

        # The retired package's EUR 5 floor is gone with the package; a EUR 1
        # boost is a real offer and is accepted.
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=100,
        )
        assert boost_reward(scenario) == 100

    def test_only_the_sender_may_change_their_own_requests_boost(self):
        scenario = build_scenario(prefix="bi4")
        for stranger in (scenario.traveler, scenario.outsider):
            with self.assertRaises(NotAuthorized):
                set_boost_intent(
                    delivery_request_id=scenario.delivery_request.pk,
                    actor_id=stranger.pk,
                    sender_cost_eur_cents=500,
                )

    def test_ranking_weight_is_derived_bounded_and_paired_with_the_deadline(self):
        scenario = build_scenario(prefix="bi5")
        request = scenario.delivery_request
        policy = phase4_policy()

        pay_boost(
            delivery_request_id=request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=100,
        )
        request.refresh_from_db()
        assert request.ranking_boost_weight == 1
        # Paired with the request's own deadline: the Boost lasts as long as
        # the request can be matched, which is not a Boost timer.
        assert request.ranking_boost_expires_at == request.deadline_at
        assert request.is_ranking_boost_active() is True

        pay_boost(
            delivery_request_id=request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=50_000,
        )
        request.refresh_from_db()
        assert request.ranking_boost_weight == policy.boost.ranking_weight_max

        cancel_delivery_request(request_id=request.pk, actor_id=scenario.sender.pk)
        request.refresh_from_db()
        assert request.ranking_boost_weight == 0
        assert request.ranking_boost_expires_at is None

    def test_a_boost_still_never_creates_compatibility(self):
        scenario = build_scenario(prefix="bi6")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=50_000,
        )
        scenario.delivery_request.refresh_from_db()
        policy = Phase2Policy.from_settings(scenario.policy.settings_version)
        compat = evaluate_compatibility(
            delivery_request=scenario.delivery_request,
            journey=scenario.journey,
            policy=policy,
            route_provider=UnavailableRouteProvider(),
        )
        ranked = rank_compatible_candidate(
            compatibility=compat,
            delivery_request=scenario.delivery_request,
            policy=policy,
        )
        assert ranked["boost"]["compatibility_override"] is False
        assert ranked["boost"]["points"] <= policy.max_boost_points
        assert ranked["score"] == ranked["base_score"] + ranked["boost"]["points"]


# --- the commitment boundary --------------------------------------------------


class BoostFreezeTests(TestCase):
    def test_acceptance_freezes_the_amount_the_rate_and_the_sender_total(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bf1")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()
        terms = deal.terms

        assert terms.boost_economics_version == "additive_commission_v2"
        assert terms.boost_amount_minor == 800
        assert terms.boost_commission_rate_bps == 2_500
        assert terms.boost_traveler_bonus_minor == 800
        assert terms.boost_platform_fee_minor == 200
        # base 2000 + base fee 500 + boost 800 + boost fee 200
        assert terms.sender_total_with_boost_minor == 3_500
        assert terms.traveler_total_minor == 2_800
        assert terms.platform_total_minor == 700
        assert scenario.balance_order().amount_eur_cents == 3_500

        assert BoostIntentEvent.objects.filter(
            delivery_request_id=scenario.delivery_request.pk,
            reason=BoostIntentEvent.Reason.FROZEN_INTO_DEAL,
            deal_id=deal.pk,
        ).exists()

    def test_a_later_admin_rate_change_cannot_move_an_existing_deal(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bf2")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()

        set_boost_commission(9_000)

        deal.refresh_from_db()
        assert deal.terms.boost_commission_rate_bps == 2_500
        assert deal.terms.boost_platform_fee_minor == 200
        assert scenario.balance_order().amount_eur_cents == 3_500

    def test_the_boost_is_immutable_once_the_request_is_matched(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bf3")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        scenario.accept()

        for attempt in (0, 100, 5_000):
            with self.assertRaises(BoostError) as caught:
                set_boost_intent(
                    delivery_request_id=scenario.delivery_request.pk,
                    actor_id=scenario.sender.pk,
                    sender_cost_eur_cents=attempt,
                )
            assert caught.exception.code == "boost_request_not_active"

    def test_the_new_rate_applies_to_the_next_commitment(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bf4")
        set_boost_commission(1_000)
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()
        assert deal.terms.boost_commission_rate_bps == 1_000
        assert deal.terms.boost_platform_fee_minor == 80
        assert scenario.balance_order().amount_eur_cents == 3_380


# --- funding, release and rematch --------------------------------------------


class BoostLifetimeTests(TestCase):
    def test_funding_consumes_the_boost_so_it_can_never_revive(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bl1")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()
        assert scenario.balance_order().outstanding_eur_cents == 0

        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.boost_eur_cents == 0
        assert BoostIntentEvent.objects.filter(
            delivery_request_id=scenario.delivery_request.pk,
            reason=BoostIntentEvent.Reason.CONSUMED_BY_FUNDING,
        ).exists()
        # The Deal keeps the authoritative copy.
        deal.refresh_from_db()
        assert deal.terms.boost_amount_minor == 800

    def test_an_unfunded_reservation_release_revives_the_boost_with_the_request(
        self,
    ):
        enable_mock_rail()
        scenario = build_scenario(prefix="bl2")
        request = scenario.delivery_request
        pay_boost(
            delivery_request_id=request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept_with_balance_due()
        request.refresh_from_db()
        assert not request.is_ranking_boost_active()

        release_pending_deal_reservation(
            deal_id=deal.pk, reason="payment_grace_expired"
        )

        request.refresh_from_db()
        assert request.status == ParcelRequest.Status.OPEN
        # The funded Boost remains on the reopened request.
        assert request.boost_eur_cents == 800
        assert request.ranking_boost_weight > 0
        assert request.ranking_boost_expires_at == request.deadline_at
        assert BoostIntentEvent.objects.filter(
            delivery_request_id=request.pk,
            reason=BoostIntentEvent.Reason.RELEASED_WITH_RESERVATION,
        ).exists()

        # And it is editable again.
        assert (
            pay_boost(
                delivery_request_id=request.pk,
                actor_id=scenario.sender.pk,
                amount_eur_cents=1_500,
            )["boost_eur_cents"]
            == 1_500
        )

    def test_an_unfunded_deal_cancellation_also_returns_the_boost(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bl3")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept_with_balance_due()
        cancel_pending_deal(deal_id=deal.pk, actor_id=scenario.sender.pk)

        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.status == ParcelRequest.Status.OPEN
        assert scenario.delivery_request.boost_eur_cents == 800

    def test_cancelling_the_request_ends_its_boost_with_it(self):
        scenario = build_scenario(prefix="bl4")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        cancel_delivery_request(
            request_id=scenario.delivery_request.pk, actor_id=scenario.sender.pk
        )

        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.boost_eur_cents == 0
        assert scenario.delivery_request.ranking_boost_weight == 0
        assert BoostIntentEvent.objects.filter(
            delivery_request_id=scenario.delivery_request.pk,
            reason=BoostIntentEvent.Reason.REQUEST_CLOSED,
        ).exists()

    def test_the_boost_survives_the_whole_unmatched_life_of_the_request(self):
        """No timer means no decay: only an explicit event may change it."""

        scenario = build_scenario(prefix="bl5")
        request = scenario.delivery_request
        pay_boost(
            delivery_request_id=request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        # There is no Boost expiry job, so nothing exists that could retire it.
        from apps.finance.jobs import HANDLERS
        from apps.finance.models import ScheduledJob

        assert not ScheduledJob.objects.filter(
            kind="boost_expiry"
        ).exists()
        assert "boost_expiry" not in HANDLERS

        request.refresh_from_db()
        assert request.boost_eur_cents == 800
        assert request.is_ranking_boost_active(
            at=request.deadline_at - timedelta(seconds=1)
        )


# --- accounting ---------------------------------------------------------------


class BoostAccountingTests(TestCase):
    def test_funding_recognises_the_boost_separately_and_balances_the_subledger(
        self,
    ):
        enable_mock_rail()
        scenario = build_scenario(prefix="bac1")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()
        assert scenario.balance_order().outstanding_eur_cents == 0

        # The Traveler is owed the reward plus the whole Boost.
        assert Payout.objects.get(deal=deal).amount_eur_cents == 2_800

        allocation = LedgerTransaction.objects.get(
            key=f"deal_boost_allocation:deal:{deal.pk}"
        )
        assert allocation.kind == LedgerTransaction.Kind.BOOST_ALLOCATION
        assert sum(entry.amount_eur_cents for entry in allocation.entries.all()) == 0
        # Base delivery commission and Boost commission are separable, which is
        # what H5 needs to tell them apart.
        assert (
            allocation.entries.get(
                account=LedgerAccount.PLATFORM_COMMISSION
            ).amount_eur_cents
            == -200
        )
        funding = LedgerTransaction.objects.get(key=f"deal_funding:deal:{deal.pk}")
        assert (
            funding.entries.get(
                account=LedgerAccount.PLATFORM_COMMISSION
            ).amount_eur_cents
            == -500
        )
        # No money left unassigned: the pooled deal liability is fully released.
        assert ledger.deal_balance(deal.pk, LedgerAccount.DEAL_FUNDS) == 0
        assert assert_deal_reconciles(deal.pk)["net"] == 0
        # The paid order backs this deal.
        assert PaymentOrder.objects.filter(
            deal_id=deal.pk, purpose=PaymentOrder.Purpose.BOOST
        ).exists()

    def test_a_funded_cancellation_refunds_the_boost_with_the_reward(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bac2")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()
        assert scenario.balance_order().outstanding_eur_cents == 0
        money = read_deal_money(deal)
        assert money.collected_eur_cents == 3_500

        quote = cancel_funded_deal(deal_id=deal.pk, actor_id=scenario.traveler.pk)

        refunded = sum(
            PaymentRefund.objects.filter(
                order__delivery_request_id=deal.delivery_request_id
            )
            .exclude(status=PaymentRefund.Status.FAILED)
            .values_list("amount_eur_cents", flat=True)
        )
        assert quote.sender_refund_eur_cents == 3_500
        assert refunded == 3_500
        assert assert_deal_reconciles(deal.pk)["net"] == 0
        assert Payout.objects.get(deal=deal).status == Payout.Status.CANCELLED
        # The request is terminal, so a consumed Boost has nowhere to revive to.
        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.boost_eur_cents == 0

    def test_a_zero_boost_creates_no_allocation_and_changes_no_total(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bac3")
        deal = scenario.accept()

        assert deal.terms.boost_amount_minor == 0
        assert scenario.balance_order().amount_eur_cents == 2_500
        assert not LedgerTransaction.objects.filter(
            key=f"deal_boost_allocation:deal:{deal.pk}"
        ).exists()
        assert Payout.objects.get(deal=deal).amount_eur_cents == 2_000
        assert assert_deal_reconciles(deal.pk)["net"] == 0


# --- concurrency and idempotency ---------------------------------------------


class BoostConcurrencyTests(TestCase):
    def test_an_edit_racing_an_acceptance_loses_and_the_frozen_terms_win(self):
        """The request row serialises the two writers.

        Acceptance takes the request FOR NO KEY UPDATE and leaves it `matched`.
        An edit that lands afterwards reads that committed state and is refused,
        which is exactly what the Deal's frozen terms depend on.
        """

        enable_mock_rail()
        scenario = build_scenario(prefix="bcc1")
        pay_boost(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=800,
        )
        deal = scenario.accept()

        with self.assertRaises(BoostError):
            set_boost_intent(
                delivery_request_id=scenario.delivery_request.pk,
                actor_id=scenario.sender.pk,
                sender_cost_eur_cents=5_000,
            )
        deal.refresh_from_db()
        assert deal.terms.boost_amount_minor == 800

    def test_a_replayed_funding_webhook_recognises_the_boost_once(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="bcc2")
        order = boost_order(scenario.delivery_request.pk, scenario.sender.pk, 800)
        attempt = pay_order_with_mock(self.client, order)
        deal = scenario.accept()

        from apps.finance.tests.factories import deliver_mock_webhook, succeed_attempt

        assert deliver_mock_webhook(self.client, succeed_attempt(attempt)).status_code == 200
        assert deliver_mock_webhook(self.client, succeed_attempt(attempt)).status_code == 200

        assert (
            LedgerTransaction.objects.filter(
                key=f"deal_boost_allocation:deal:{deal.pk}"
            ).count()
            == 1
        )
        assert Payout.objects.filter(deal=deal).count() == 1
        assert Payout.objects.get(deal=deal).amount_eur_cents == 2_800
        assert assert_deal_reconciles(deal.pk)["net"] == 0


# --- API ----------------------------------------------------------------------


class BoostApiTests(TestCase):
    def test_policy_read_edit_and_authorization(self):
        scenario = build_scenario(prefix="bapi1")
        sender = client_for(scenario.sender)
        outsider = client_for(scenario.outsider)
        url = reverse("boosts-intent", args=[scenario.delivery_request.pk])

        assert APIClient().get(reverse("boosts-policy")).status_code == 401

        policy_res = sender.get(reverse("boosts-policy"))
        assert policy_res.status_code == 200, policy_res.data
        assert policy_res.data["has_expiry"] is False
        assert policy_res.data["affects_compatibility"] is False
        assert policy_res.data["minimum_sender_cost_eur_cents"] == 125
        assert policy_res.data["maximum_sender_cost_eur_cents"] == 62_500

        # Nobody else may read or write it.
        assert outsider.get(url).status_code in (403, 404)
        assert (
            outsider.put(url, {"boost_sender_cost_eur_cents": 500}, format="json").status_code
            in (403, 404)
        )

        res = sender.put(url, {"boost_sender_cost_eur_cents": 1_000}, format="json")
        assert res.status_code == 200, res.data
        assert res.data["boost_sender_cost_eur_cents"] == 0
        pending = res.data["pending_payment"]
        assert pending["amount_eur_cents"] == 1_000
        assert pending["boost_sender_cost_eur_cents"] == 1_000
        assert sender.get(url).data["pending_payment"] == pending
        pay_boost(scenario.delivery_request.pk, scenario.sender.pk, 800)
        assert res.data["can_edit"] is True

        read = sender.get(url)
        assert read.status_code == 200, read.data
        assert read.data["boost_sender_cost_eur_cents"] == 1_000
        assert read.data["pending_payment"] is None
        assert boost_reward(scenario) == 800
        assert [row["reason"] for row in read.data["history"]] == ["sender_set"]

        # A negative amount is refused by the contract, not by the service.
        assert (
            sender.put(url, {"boost_sender_cost_eur_cents": -1}, format="json").status_code == 400
        )

    def test_the_request_pricing_contract_states_what_the_boost_cost(self):
        scenario = build_scenario(prefix="bapi2")
        sender = client_for(scenario.sender)
        sender.put(
            reverse("boosts-intent", args=[scenario.delivery_request.pk]),
            {"boost_sender_cost_eur_cents": 1_000},
            format="json",
        )
        pay_boost(scenario.delivery_request.pk, scenario.sender.pk, 800)
        res = sender.get(
            reverse("parcels-pricing", args=[scenario.delivery_request.pk])
        )
        assert res.status_code == 200, res.data
        assert res.data["payment"]["paid_eur_cents"] == 3500
        boost = res.data["boost"]
        assert set(boost) == {"currency", "boost_sender_cost_eur_cents", "policy"}
        assert boost["boost_sender_cost_eur_cents"] == 1_000
        assert res.data["actions"]["can_edit_boost"] is True

    def test_boost_is_refused_neutrally_while_hidden_by_staff(self):
        from django.utils import timezone

        from apps.boosts.services import boost_payment_source
        from apps.parcels.models import DeliveryRequest

        scenario = build_scenario(prefix="bhid")
        req = scenario.delivery_request
        sender = client_for(scenario.sender)

        # Quote an order while visible, then hide the parcel like staff moderation does.
        pending = boost_order(req.pk, scenario.sender.pk, 500)
        DeliveryRequest.objects.filter(pk=req.pk).update(hidden_at=timezone.now())
        req.refresh_from_db()

        res = sender.put(
            reverse("boosts-intent", args=[req.pk]),
            {"boost_sender_cost_eur_cents": 1_000},
            format="json",
        )
        assert res.status_code == 409
        assert res.data["code"] == "boost_request_not_active"
        assert "hidden" not in str(res.data).lower()
        assert "request_status" not in res.data

        assert sender.get(reverse("boosts-intent", args=[req.pk])).data["can_edit"] is False
        assert (
            sender.get(reverse("parcels-pricing", args=[req.pk])).data["actions"][
                "can_edit_boost"
            ]
            is False
        )
        with self.assertRaises(BoostError) as caught:
            boost_payment_source(pending, req)
        assert caught.exception.code == "boost_request_not_active"
        assert "hidden" not in str(caught.exception).lower()

    def test_dead_boost_intent_reasons_removed(self):
        values = set(BoostIntentEvent.Reason.values)
        assert "sender_decreased" not in values
        assert "sender_removed" not in values

