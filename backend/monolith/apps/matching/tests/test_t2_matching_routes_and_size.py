"""T2 in matching: a refused route refuses exactly that pair, and the trip's
biggest accepted parcel refuses only parcels known to be bigger.

A trip that refuses Algiers -> Sétif still carries Algiers -> Constantine (it
rides that segment) and Sétif -> Constantine. Partial-match alternatives skip
a refused pair. The size class comes from the parcel's dimensions taken
longest side first; a documents envelope is always small, and a parcel with
no dimensions has an unknown size and is never refused for it.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

import pytest
from django.test import SimpleTestCase, TestCase

from apps.matching.tests.test_l3a_matching import MatchingWorld
from apps.matching.tests.test_route_alternatives import RouteAlternativeFixture
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.services import parcel_size_class
from apps.trips.models import Journey, JourneyLeg
from apps.trips.tests.sea_world import DRIVE

pytestmark = pytest.mark.usefixtures("simulated_stripe")

BOX = ParcelRequest.ItemType.SMALL_BOX
DOCUMENTS = ParcelRequest.ItemType.DOCUMENTS


class ParcelSizeClassTests(SimpleTestCase):
    def size(self, category, dimensions) -> str | None:
        length, width, height = dimensions or (None, None, None)
        return parcel_size_class(
            DeliveryRequest(
                category=category,
                item_type=category,
                length_cm=Decimal(length) if length else None,
                width_cm=Decimal(width) if width else None,
                height_cm=Decimal(height) if height else None,
            )
        )

    def test_the_card_boundaries(self):
        assert self.size(BOX, ("30", "20", "15")) == "small"
        assert self.size(BOX, ("31", "20", "15")) == "medium"
        assert self.size(BOX, ("40", "30", "20")) == "medium"
        assert self.size(BOX, ("40", "30", "21")) == "large"

    def test_the_longest_side_comes_first(self):
        assert self.size(BOX, ("15", "30", "20")) == "small"
        assert self.size(BOX, ("20", "40", "30")) == "medium"
        assert self.size(BOX, ("21", "31", "40")) == "large"

    def test_documents_are_small_and_an_unmeasured_parcel_is_unknown(self):
        assert self.size(DOCUMENTS, None) == "small"
        assert self.size(DOCUMENTS, ("100", "100", "100")) == "small"
        assert self.size(BOX, None) is None
        assert self.size(BOX, ("30", None, "15")) is None


class RefusedRouteMatchingTests(MatchingWorld, TestCase):
    def setUp(self):
        self.build_matching_world()
        self.journey = self.make_journey(
            self.traveler,
            [
                (DRIVE, self.algiers, self.setif),
                (DRIVE, self.setif, self.constantine),
            ],
        )
        self.legs = list(self.journey.legs.order_by("position"))

    def refuse(self, *pairs):
        Journey.objects.filter(pk=self.journey.pk).update(
            excluded_routes=[list(pair) for pair in pairs]
        )

    def handover_check(self, delivery_request) -> dict:
        return next(
            row
            for row in self.evaluate(delivery_request, self.journey).checks
            if row["code"] == "stop_services_allow_handover"
        )

    def test_a_refused_pair_is_refused_and_the_other_pairs_still_match(self):
        self.refuse((0, 1))

        short = self.request_over(self.sender, self.journey, 0, 0)
        whole = self.request_over(self.sender, self.journey, 0, 1)
        later = self.request_over(self.sender, self.journey, 1, 1)

        check = self.handover_check(short)
        assert check["passed"] is False
        assert check["details"] == {"pickup_stop": 0, "dropoff_stop": 1}
        assert "stop_services_allow_handover" in self.evaluate(
            short, self.journey
        ).rejection_codes
        assert self.candidate(short, self.journey) is None

        for delivery_request in (whole, later):
            with self.subTest(stops=(delivery_request.pickup_place_id,
                                     delivery_request.delivery_place_id)):
                assert self.evaluate(delivery_request, self.journey).compatible
                assert self.candidate(delivery_request, self.journey) is not None

    def test_the_whole_trip_still_rides_the_refused_segments_leg(self):
        self.refuse((0, 1))
        whole = self.request_over(self.sender, self.journey, 0, 1)

        enough = self.evaluate(whole, self.journey)
        assert enough.compatible
        assert [leg.pk for leg in enough.covered_legs] == [leg.pk for leg in self.legs]
        assert {row["journey_leg_id"] for row in enough.capacity_remaining_by_leg} == {
            leg.pk for leg in self.legs
        }

        # The parcel's weight still counts on the refused pair's leg.
        JourneyLeg.objects.filter(pk=self.legs[0].pk).update(
            capacity_kg=Decimal("1.00")
        )
        too_heavy = self.evaluate(whole, self.journey)
        assert "capacity_available_on_every_leg" in too_heavy.rejection_codes
        # The later pair never rides that leg, so it is unaffected.
        assert self.evaluate(
            self.request_over(self.sender, self.journey, 1, 1), self.journey
        ).compatible


class ParcelSizeMatchingTests(MatchingWorld, TestCase):
    CASES = {
        "small": {"dimensions": ("30.00", "20.00", "15.00"), "category": BOX},
        "rotated": {"dimensions": ("15.00", "30.00", "20.00"), "category": BOX},
        "medium": {"dimensions": ("40.00", "30.00", "20.00"), "category": BOX},
        "large": {"dimensions": ("40.00", "30.00", "21.00"), "category": BOX},
        "documents": {"dimensions": None, "category": DOCUMENTS},
        "documents_large": {
            "dimensions": ("100.00", "100.00", "100.00"),
            "category": DOCUMENTS,
        },
        "unknown": {"dimensions": None, "category": BOX},
    }
    ACCEPTED = {
        "small": {"small", "rotated", "documents", "documents_large", "unknown"},
        "medium": {
            "small",
            "rotated",
            "medium",
            "documents",
            "documents_large",
            "unknown",
        },
        "": set(CASES),
    }

    def setUp(self):
        self.build_matching_world()
        self.journey = self.make_journey(
            self.traveler, [(DRIVE, self.algiers, self.setif)]
        )

    def test_the_size_table(self):
        for maximum, accepted in self.ACCEPTED.items():
            Journey.objects.filter(pk=self.journey.pk).update(max_parcel_size=maximum)
            for name, fields in self.CASES.items():
                with self.subTest(maximum=maximum, parcel=name):
                    result = self.evaluate(
                        self.request_over(self.sender, self.journey, 0, 0, **fields),
                        self.journey,
                    )
                    check = next(
                        row
                        for row in result.checks
                        if row["code"] == "item_accepted_by_traveler"
                    )
                    if name in accepted:
                        assert result.compatible, result.rejection_codes
                        assert check["details"]["size_accepted"] is True
                    else:
                        assert "item_accepted_by_traveler" in result.rejection_codes
                        assert check["details"]["size_accepted"] is False


class RefusedRouteAlternativeTests(RouteAlternativeFixture, TestCase):
    """Lyon -> Paris -> Constantine, and a Paris -> Jijel parcel."""

    def setUp(self):
        super().setUp()
        self.trip, _ = self.journey_over(
            self.other,
            [
                (
                    self.lyon,
                    DRIVE,
                    self.depart - timedelta(hours=10),
                    self.depart - timedelta(hours=6),
                ),
                (
                    self.paris,
                    DRIVE,
                    self.depart,
                    self.depart + timedelta(hours=4),
                ),
                self.constantine,
            ],
        )
        self.parcel = self.request_between(
            self.paris, self.jijel, **self.window(self.depart)
        )

    def exclude(self, *pairs):
        Journey.objects.filter(pk=self.trip.pk).update(
            excluded_routes=[list(pair) for pair in pairs]
        )

    def test_an_excluded_pair_is_skipped_for_the_next_alternative(self):
        offered = self.evaluated(self.parcel, self.trip).compatibility
        assert offered.discoverable
        assert offered.route_difference.pickup_place is None
        assert offered.route_difference.delivery_place == self.constantine

        self.exclude((1, 2))

        skipped = self.evaluated(self.parcel, self.trip).compatibility
        assert skipped.discoverable
        assert skipped.route_difference.pickup_place == self.lyon
        assert skipped.route_difference.delivery_place == self.constantine

    def test_no_alternative_is_offered_when_every_pair_is_excluded(self):
        self.exclude((0, 2), (1, 2))

        compatibility = self.evaluated(self.parcel, self.trip).compatibility

        assert not compatibility.discoverable
        assert compatibility.route_difference is None
