"""The sender cannot accept a lower payout on the traveler's behalf."""

from unittest.mock import patch

import pytest
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.core import channels
from apps.core.business_settings import calculate_offer_economics
from apps.core.models import BusinessSettingsVersion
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


def traveler_offer(scenario, original, *, reward=2_400, seen_total=3_200):
    """A pending traveler proposal, the shape counters used to create."""
    active = BusinessSettingsVersion.objects.get(status="active")
    row = Offer.objects.get(pk=original["id"])
    row.status = Offer.Status.WITHDRAWN
    row.responded_at = timezone.now()
    row.save(update_fields=["status", "responded_at", "updated_at"])
    return Offer.objects.create(
        match=row.match,
        proposed_by=Offer.ProposedBy.TRAVELER,
        proposer=scenario.traveler,
        economics_version=row.economics_version,
        currency=row.currency,
        pricing_version=row.pricing_version,
        business_settings_version=row.business_settings_version,
        terms_snapshot=row.terms_snapshot,
        status=Offer.Status.PENDING,
        expires_at=row.expires_at,
        traveler_seen_total_minor=seen_total,
        **calculate_offer_economics(reward, active),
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
        # Paid boosts only increase: start at zero and raise the paid boost to
        # build each lower, unchanged and higher total below the seen total.
        self.original = propose(scenario)
        self.offer = traveler_offer(scenario, self.original)
        self.offer_id = self.offer.pk
        assert self.offer.traveler_seen_total_minor == 3200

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

    def test_only_the_latest_lower_total_is_actionable_and_a_higher_total_resolves_it(self):
        scenario = self.scenario
        for amount in (300, 500):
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

    def test_invalid_policy_keeps_frozen_totals_and_confirmation_required(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        assert self.sender_accepts().status_code == 409
        with patch("apps.core.phase4_policy.phase4_policy", side_effect=InvalidPhase4Policy):
            assert not resolved_notifications(scenario.traveler).get(
                payload__kind="offer_total_changed"
            ).resolved
            shown = latest_offer(scenario.traveler, self.original["match"])
            assert shown["traveler_total_minor"] == 2900
            assert shown["boost_amount_minor"] == 500
            assert "confirm_total" in shown["allowed_actions"]
            refused = self.sender_accepts()
            assert refused.status_code == 409
            assert refused.data["code"] == "traveler_confirmation_required"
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

    def test_a_stale_confirmation_is_refused_after_an_increase(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        assert self.sender_accepts().status_code == 409
        assert confirm(scenario.traveler, self.offer_id, 2900).status_code == 200
        set_boost(scenario, 700)
        stale = confirm(scenario.traveler, self.offer_id, 2900)
        assert stale.status_code == 409
        assert stale.data["code"] == "offer_economics_changed"
        assert stale.data["current_economics"]["traveler_total_minor"] == 3100
        assert Offer.objects.get(pk=self.offer_id).traveler_seen_total_minor == 2900
        assert not Deal.objects.exists()
        assert self.sender_accepts().status_code == 201
        assert Deal.objects.get().terms.traveler_total_minor == 3100

    def test_unchanged_total_needs_no_confirmation(self):
        set_boost(self.scenario, 800)
        assert self.sender_accepts().status_code == 201
        assert Deal.objects.get().terms.traveler_total_minor == 3200

    def test_higher_total_needs_no_confirmation(self):
        set_boost(self.scenario, 1000)
        assert self.sender_accepts().status_code == 201
        assert Deal.objects.get().terms.traveler_total_minor == 3400

    def test_only_a_traveler_can_confirm_their_own_pending_counter(self):
        scenario = self.scenario
        unrelated = make_user("other@example.com", is_email_verified=True)
        assert confirm(unrelated, self.offer_id, 2400).status_code == 404
        assert confirm(scenario.sender, self.offer_id, 2400).status_code == 403
        assert confirm(scenario.traveler, self.original["id"], 2400).status_code == 403
        assert not Deal.objects.exists()
        assert confirm(scenario.traveler, self.offer_id, 2400).status_code == 200
        assert self.sender_accepts().status_code == 201
        assert confirm(scenario.traveler, self.offer_id, 2400).status_code == 409

    def test_a_lower_total_exposes_only_confirm_total_and_withdraw(self):
        scenario = self.scenario
        set_boost(scenario, 500)
        shown = latest_offer(scenario.traveler, self.original["match"])
        assert shown["allowed_actions"] == ["confirm_total", "withdraw"]
        assert shown["awaiting_user_id"] == scenario.traveler.pk
