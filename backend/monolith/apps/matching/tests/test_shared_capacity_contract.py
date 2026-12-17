"""Shared capacity contract: one capacity per leg, counted on every leg.

The app will soon let a traveler type their capacity once for the whole trip
and send the same number as the capacity of every leg. The server already
counts a parcel's weight on every leg it covers, so the same number on every
leg is exactly one shared pool per leg: a parcel boarding before a stop and a
parcel boarding after it use different legs' space, and the space blocked by
the first parcel is reused after the stop.

These tests drive the real negotiation services (`create_sender_offer` and
`accept_offer` in `apps.matching.v1_services`) and the compatibility engine
against a Jijel -drive-> Algiers -flight-> Paris trip. Unless a case says
otherwise each leg carries 10 kg.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

import pytest
from django.test import TestCase
from django.utils import timezone

from apps.core.models import BusinessSettingsVersion
from apps.matching.discovery import evaluate_candidate
from apps.matching.policy import Phase2Policy
from apps.matching.tests.test_phase8dr_offer_locks import (
    REWARD_EUR_CENTS,
    CanonicalOfferFixture,
)
from apps.matching.v1_services import CapacityExceeded, accept_offer, create_sender_offer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof, JourneyStopDetail


pytestmark = pytest.mark.usefixtures("simulated_stripe")


class SharedCapacityFixture(CanonicalOfferFixture):
    """The canonical world, plus the Jijel -> Algiers -> Paris trip."""

    def setUp(self):
        self.build_world()
        self.policy = Phase2Policy.from_settings(
            BusinessSettingsVersion.objects.get(
                status=BusinessSettingsVersion.Status.ACTIVE
            )
        )
        self.journey, self.drive_leg, self.flight_leg = self.trip("10.00", "10.00")

    def trip(self, drive_kg: str, flight_kg: str):
        """Jijel -drive-> Algiers -flight-> Paris, one capacity per leg."""

        journey = Journey.objects.create(
            traveler=self.traveler,
            start_place=self.jijel,
            destination_place=self.cdg,
            status=Journey.Status.ACTIVE,
            published_at=self.now,
        )
        drive = JourneyLeg.objects.create(
            journey=journey,
            position=0,
            mode=JourneyLeg.Mode.DRIVE,
            origin_place=self.jijel,
            destination_place=self.algiers,
            depart_at=self.depart,
            arrive_at=self.depart + timedelta(hours=4),
            capacity_kg=Decimal(drive_kg),
            distance_meters=320_000,
            route_provider="catalogue_snapshot",
        )
        flight = JourneyLeg.objects.create(
            journey=journey,
            position=1,
            mode=JourneyLeg.Mode.FLIGHT,
            origin_place=self.alg,
            destination_place=self.cdg,
            depart_at=self.depart + timedelta(hours=6),
            arrive_at=self.depart + timedelta(hours=9),
            capacity_kg=Decimal(flight_kg),
            flight_number="AH1008",
        )
        JourneyLegProof.objects.create(
            leg=flight,
            bucket="private",
            object_key=f"shared-capacity/{journey.pk}.jpg",
            status=JourneyLegProof.Status.APPROVED,
            reviewer=self.sender,
            reviewed_at=self.now,
        )
        return journey, drive, flight

    def parcel(
        self,
        origin,
        destination,
        *,
        weight: str,
        ready_start=None,
        ready_end=None,
        deadline=None,
    ) -> DeliveryRequest:
        request = DeliveryRequest.objects.create(
            sender=self.sender,
            kind=ParcelRequest.Kind.DELIVERY,
            status=ParcelRequest.Status.AWAITING_DEPOSIT,
            pickup_place=origin,
            delivery_place=destination,
            ready_window_start=ready_start or self.depart - timedelta(hours=12),
            ready_window_end=ready_end or self.depart + timedelta(hours=12),
            deadline_at=deadline or self.depart + timedelta(days=2),
            actual_weight_kg=Decimal(weight),
            declared_value_eur_cents=10_000,
            traveler_reward_eur_cents=REWARD_EUR_CENTS,
            title="Shared capacity",
            description="Sealed documents",
            category=ParcelRequest.ItemType.DOCUMENTS,
            item_type=ParcelRequest.ItemType.DOCUMENTS,
            description_is_accurate=True,
            item_is_legal=True,
            no_prohibited_goods=True,
            declared_value_is_accurate=True,
            customs_responsibilities_understood=True,
        )
        from apps.finance.tests.factories import pay_posting_deposit

        pay_posting_deposit(request)
        request.refresh_from_db()
        return request

    def evaluation(self, delivery_request):
        return evaluate_candidate(
            delivery_request=delivery_request,
            journey=self.journey,
            policy=self.policy,
            at=timezone.now(),
        )

    def book(self, delivery_request):
        """Create and accept the offer for a compatible parcel."""

        evaluation = self.evaluation(delivery_request)
        compatibility = evaluation.compatibility
        self.assertTrue(compatibility.compatible, compatibility.rejection_codes)
        covered = compatibility.covered_legs
        offer = create_sender_offer(
            sender=self.sender,
            delivery_request=delivery_request,
            journey=self.journey,
            start_leg_id=covered[0].pk,
            end_leg_id=covered[-1].pk,
        )
        return accept_offer(pending_offer=offer, actor=self.traveler)

    def assert_refused_for_capacity(self, delivery_request):
        """The engine and the service both refuse it, and only for capacity."""

        compatibility = self.evaluation(delivery_request).compatibility
        self.assertEqual(
            compatibility.rejection_codes, ("capacity_available_on_every_leg",)
        )
        covered = compatibility.covered_legs
        with self.assertRaises(CapacityExceeded):
            create_sender_offer(
                sender=self.sender,
                delivery_request=delivery_request,
                journey=self.journey,
                start_leg_id=covered[0].pk,
                end_leg_id=covered[-1].pk,
            )


class SharedCapacityContractTests(SharedCapacityFixture, TestCase):
    def test_one_capacity_per_leg_is_counted_on_every_covered_leg(self):
        # a. A 6 kg parcel over both legs fills 6 of each leg's 10 kg.
        self.book(self.parcel(self.jijel, self.paris, weight="6.00"))

        self.assert_refused_for_capacity(
            self.parcel(self.algiers, self.paris, weight="5.00")
        )
        self.book(self.parcel(self.algiers, self.paris, weight="4.00"))

    def test_the_boarding_leg_keeps_its_own_space(self):
        # b. The same shared pool is what a Jijel -> Algiers parcel sees.
        self.book(self.parcel(self.jijel, self.paris, weight="6.00"))

        self.book(self.parcel(self.jijel, self.algiers, weight="4.00"))
        self.assert_refused_for_capacity(
            self.parcel(self.jijel, self.algiers, weight="5.00")
        )

    def test_space_is_reused_after_the_stop(self):
        # c. The legs do not overlap, so both 10 kg parcels ride the trip.
        self.book(self.parcel(self.jijel, self.algiers, weight="10.00"))
        self.book(self.parcel(self.algiers, self.paris, weight="10.00"))

    def test_each_leg_enforces_its_own_capacity(self):
        # d. A small driving leg and a hold-capacity flight.
        self.journey, self.drive_leg, self.flight_leg = self.trip("5.00", "20.00")

        self.assert_refused_for_capacity(
            self.parcel(self.jijel, self.paris, weight="6.00")
        )
        self.book(self.parcel(self.algiers, self.paris, weight="6.00"))

    def test_a_stop_with_no_pickup_window_still_matches_the_departure(self):
        # e. The traveler set no window on the first stop: nothing is refused.
        window = {
            "ready_start": self.depart - timedelta(hours=1),
            "ready_end": self.depart + timedelta(hours=1),
            "deadline": self.depart + timedelta(hours=6),
        }
        no_row = self.parcel(self.jijel, self.algiers, weight="2.00", **window)
        self.assertTrue(
            self.evaluation(no_row).compatibility.compatible,
            self.evaluation(no_row).compatibility.rejection_codes,
        )
        self.book(no_row)

        JourneyStopDetail.objects.create(journey=self.journey, position=0)
        no_window = self.parcel(self.jijel, self.algiers, weight="2.00", **window)
        self.assertTrue(
            self.evaluation(no_window).compatibility.compatible,
            self.evaluation(no_window).compatibility.rejection_codes,
        )
        self.book(no_window)
