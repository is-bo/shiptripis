"""The sender cannot accept a lower payout on the traveler's behalf."""

from unittest.mock import patch

import pytest
from django.test import TestCase
from django.urls import reverse

from apps.core import channels
from apps.core.phase4_policy import InvalidPhase4Policy
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.tests.factories import build_scenario, make_user
from apps.matching.models import Offer
from apps.notifications.models import Notification
from apps.notifications.resolution import resolved_notifications

from .test_phase_j61_offer_boost_projection import (
    accept, client_for, confirmed, latest_offer, propose, set_boost,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def counter(user, offer_id, reward, **shown):
    return client_for(user).post(
        reverse("offers-counter-v1", args=[offer_id]),
        {"traveler_reward_eur_cents": reward, **shown},
        format="json",
    )


def confirm(user, offer_id, total):
    return client_for(user).post(
        reverse("offers-confirm-total", args=[offer_id]),
        {"traveler_total_minor": total},
        format="json",
    )


class TravelerConsentTests(TestCase):
    def setUp(self):
        enable_mock_rail()
        self.scenario = scenario = build_scenario(prefix="r4g")
        set_boost(scenario, 800)
        self.original = propose(scenario)
        response = counter(scenario.traveler, self.original["id"], 2400)
        assert response.status_code == 201, response.data
        self.offer_id = response.data["id"]
        assert response.data["traveler_seen_total_minor"] == 3200

    def sender_accepts(self):
        sender = self.scenario.sender
        shown = latest_offer(sender, self.original["match"])
        return accept(sender, self.offer_id, **confirmed(shown))

    def test_a_lower_total_waits_for_the_traveler_and_notifies_once(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        for _ in range(2):
            refused = self.sender_accepts()
            assert refused.status_code == 409, refused.data
            assert refused.data["code"] == "traveler_confirmation_required"
            assert not Deal.objects.exists()
        notice = Notification.objects.get(
            recipient=scenario.traveler, payload__kind="offer_total_changed"
        )
        assert notice.payload["match_id"] == self.original["match"]
        assert notice.payload["offer_id"] == self.offer_id
        assert "traveler_total_minor" not in notice.payload
        assert not resolved_notifications(scenario.traveler).get(pk=notice.pk).resolved
        approved = confirm(scenario.traveler, self.offer_id, 2900)
        assert approved.status_code == 200, approved.data
        assert approved.data["traveler_seen_total_minor"] == 2900
        assert "confirm_total" not in approved.data["allowed_actions"]
        assert approved.data["awaiting_user_id"] == scenario.sender.pk
        assert resolved_notifications(scenario.traveler).get(pk=notice.pk).resolved
        assert self.sender_accepts().status_code == 201
        assert Deal.objects.get().terms.traveler_total_minor == 2900

    def test_only_the_latest_cut_is_actionable_and_restoring_resolves_it(self):
        scenario = self.scenario
        for amount in (500, 0):
            set_boost(scenario, amount)
            assert self.sender_accepts().status_code == 409
        notices = resolved_notifications(scenario.traveler).filter(
            payload__kind="offer_total_changed"
        )
        assert list(notices.order_by("pk").values_list("resolved", flat=True)) == [True, False]
        set_boost(scenario, 800)
        assert not resolved_notifications(scenario.traveler).filter(
            payload__kind="offer_total_changed", resolved=False
        ).exists()

    def test_invalid_policy_never_offers_an_unverifiable_total(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        assert self.sender_accepts().status_code == 409
        with patch("apps.core.phase4_policy.phase4_policy", side_effect=InvalidPhase4Policy):
            assert resolved_notifications(scenario.traveler).get(
                payload__kind="offer_total_changed"
            ).resolved
            shown = latest_offer(scenario.traveler, self.original["match"])
            assert shown["traveler_total_minor"] is None
            assert "confirm_total" not in shown["allowed_actions"]
        assert not resolved_notifications(scenario.traveler).get(
            payload__kind="offer_total_changed"
        ).resolved

    def test_confirmation_only_hints_the_sender_once(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        with patch("apps.core.redis_bus.publish_after_commit") as publish:
            for _ in range(2):
                response = confirm(scenario.traveler, self.offer_id, 2900)
                assert response.status_code == 200, response.data
            publish.assert_called_once_with(
                channels.OFFER_ECONOMICS_CHANGED,
                {"match_id": self.original["match"], "offer_id": self.offer_id},
                targets=[scenario.sender.pk],
                actor_id=scenario.traveler.pk,
            )
        assert not Deal.objects.exists()

    def test_a_removed_boost_needs_the_traveler_again(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        assert confirm(scenario.traveler, self.offer_id, 2900).status_code == 200
        set_boost(scenario, 0)
        refused = self.sender_accepts()
        assert refused.data["code"] == "traveler_confirmation_required"
        stale = confirm(scenario.traveler, self.offer_id, 2900)
        assert stale.status_code == 409
        assert stale.data["code"] == "offer_economics_changed"
        assert stale.data["current_economics"]["traveler_total_minor"] == 2400
        assert Offer.objects.get(pk=self.offer_id).traveler_seen_total_minor == 2900
        assert not Deal.objects.exists()

    def test_unchanged_total_needs_no_confirmation(self):
        assert self.sender_accepts().status_code == 201
        assert Deal.objects.get().terms.traveler_total_minor == 3200

    def test_higher_total_needs_no_confirmation(self):
        set_boost(self.scenario, 1000)
        assert self.sender_accepts().status_code == 201
        assert Deal.objects.get().terms.traveler_total_minor == 3400

    def test_only_a_traveler_can_confirm_their_own_pending_counter(self):
        scenario = self.scenario
        set_boost(scenario, 0)
        unrelated = make_user("other@example.com", is_email_verified=True)
        assert confirm(unrelated, self.offer_id, 2400).status_code == 404
        assert confirm(scenario.sender, self.offer_id, 2400).status_code == 403
        assert confirm(scenario.traveler, self.original["id"], 2400).status_code == 403
        assert not Deal.objects.exists()
        assert confirm(scenario.traveler, self.offer_id, 2400).status_code == 200
        assert self.sender_accepts().status_code == 201
        assert confirm(scenario.traveler, self.offer_id, 2400).status_code == 409

    def test_counter_cannot_silently_agree_to_a_boost_cut_while_typing(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        failed = counter(
            scenario.traveler, self.offer_id, 2600, shown_traveler_total_minor=3200
        )
        assert failed.status_code == 409, failed.data
        assert failed.data["code"] == "offer_economics_changed"
        assert failed.data["current_economics"]["traveler_total_minor"] == 2900
        assert Offer.objects.get(pk=self.offer_id).status == Offer.Status.PENDING
        fresh = counter(
            scenario.traveler, self.offer_id, 2600, shown_traveler_total_minor=2900
        )
        assert fresh.status_code == 201
        assert fresh.data["traveler_seen_total_minor"] == 3100

    def test_only_a_cut_allows_one_replacement_at_a_different_price(self):
        scenario = self.scenario
        assert counter(scenario.traveler, self.offer_id, 2600).status_code == 403
        set_boost(scenario, 500)
        shown = latest_offer(scenario.traveler, self.original["match"])
        assert shown["allowed_actions"] == ["confirm_total", "counter", "withdraw"]
        assert shown["awaiting_user_id"] == scenario.traveler.pk
        assert counter(scenario.traveler, self.offer_id, 2400).status_code == 403
        replacement = counter(scenario.traveler, self.offer_id, 2600)
        assert replacement.status_code == 201, replacement.data
        assert replacement.data["traveler_seen_total_minor"] == 3100
        assert counter(scenario.traveler, replacement.data["id"], 2800).status_code == 403
