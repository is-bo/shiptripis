"""A finished delivery leaves nothing that keeps either person from leaving."""

from __future__ import annotations

from datetime import timedelta

import pytest
from django.test import TestCase
from django.utils import timezone

from apps.accounts.deletion import BLOCKER_JOURNEYS, BLOCKER_PAYOUTS, blockers_for
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import delivered_scenario, past_protection
from apps.finance.payout_release import evaluate_payout_release
from apps.trips.models import Journey, JourneyLeg

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class AfterDeliveryTests(TestCase):
    def test_a_past_trip_stops_blocking_and_only_the_unpaid_payout_is_left(self):
        scenario = past_protection(delivered_scenario(self.client, prefix="leave"))
        deal = scenario.deal
        Deal.objects.filter(pk=deal.pk).update(
            funded_scheduled_arrival_floor_at=timezone.now() - timedelta(minutes=5)
        )
        evaluate_payout_release(deal_id=deal.pk)
        assert blockers_for(deal.sender) == ()
        assert blockers_for(deal.traveler) == (BLOCKER_PAYOUTS, BLOCKER_JOURNEYS)

        JourneyLeg.objects.filter(journey=deal.journey).update(
            depart_at=timezone.now() - timedelta(days=2), arrive_at=None
        )
        # The stored status never moves on by itself; the departure decides.
        assert deal.journey.status in (
            Journey.Status.ACTIVE,
            Journey.Status.IN_PROGRESS,
        )
        assert blockers_for(deal.traveler) == (BLOCKER_PAYOUTS,)
