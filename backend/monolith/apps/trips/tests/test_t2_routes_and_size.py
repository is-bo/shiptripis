"""T2: refused routes and the biggest accepted parcel on a journey.

The write contract stores only the refused pickup -> drop-off pairs, sorted,
and the biggest accepted parcel with "" meaning any size. The read payload
publishes every pair with its enabled flag, which folds in the stop options
and the exclusions. Leaving either key out of a whole-route edit restores its
default, exactly as the stop options and item rules do. The matching rules
that read both live in `apps/matching/tests`.
"""

from __future__ import annotations

from django.db import IntegrityError, transaction
from django.test import SimpleTestCase
from django.urls import reverse
from rest_framework import serializers
from rest_framework.test import APITestCase

from apps.trips.models import Journey
from apps.trips.stops import validate_excluded_routes

from .sea_world import DRIVE
from .test_l3a_routes import RouteApiMixin


class ExcludedRouteRuleTests(SimpleTestCase):
    """The validator alone, including the guard the serializer field covers."""

    def refused(self, routes, *, last: int = 2, stops=()) -> dict:
        with self.assertRaises(serializers.ValidationError) as caught:
            validate_excluded_routes(routes, [{}] * last, list(stops))
        return caught.exception.detail

    def test_the_refusals_come_back_sorted(self):
        assert validate_excluded_routes(
            [{"pickup": 1, "dropoff": 2}, {"pickup": 0, "dropoff": 1}],
            [{}] * 2,
            [],
        ) == [[0, 1], [1, 2]]

    def test_a_negative_position_is_unknown(self):
        for pair in ({"pickup": -1, "dropoff": 1}, {"pickup": 0, "dropoff": -1}):
            with self.subTest(pair=pair):
                assert self.refused([pair])["reason"] == "route_position_unknown"

    def test_one_leg_leaves_no_route_once_it_is_refused(self):
        assert self.refused([{"pickup": 0, "dropoff": 1}], last=1)["reason"] == (
            "no_route_left"
        )


class JourneyRoutesAndSizeApiTests(RouteApiMixin, APITestCase):
    def three_stop_route(self, **extra) -> dict:
        return self.route(
            (DRIVE, self.algiers, self.setif),
            (DRIVE, self.setif, self.constantine),
            **extra,
        )

    def edit(self, journey: Journey, **extra):
        payload = self.three_stop_route(**extra)
        for leg, existing in zip(
            payload["legs"], journey.legs.order_by("position"), strict=True
        ):
            leg["id"] = existing.pk
        return self.client.patch(
            reverse("journeys-detail", args=(journey.pk,)), payload, format="json"
        )

    # -- persistence ----------------------------------------------------------

    def test_create_stores_the_refused_routes_sorted_and_the_biggest_size(self):
        journey = self.created(
            self.three_stop_route(
                excluded_routes=[
                    {"pickup": 1, "dropoff": 2},
                    {"pickup": 0, "dropoff": 1},
                ],
                max_parcel_size="medium",
            )
        )
        journey.refresh_from_db()

        assert journey.excluded_routes == [[0, 1], [1, 2]]
        assert journey.max_parcel_size == "medium"
        data = self.detail(journey).data
        assert data["max_parcel_size"] == "medium"
        assert data["routes"] == [
            {"pickup": 0, "dropoff": 1, "enabled": False},
            {"pickup": 0, "dropoff": 2, "enabled": True},
            {"pickup": 1, "dropoff": 2, "enabled": False},
        ]

    def test_an_edit_replaces_both_keys(self):
        journey = self.created(self.three_stop_route())

        response = self.edit(
            journey,
            excluded_routes=[{"pickup": 0, "dropoff": 2}],
            max_parcel_size="small",
        )

        assert response.status_code == 200, response.data
        journey.refresh_from_db()
        assert journey.excluded_routes == [[0, 2]]
        assert journey.max_parcel_size == "small"
        assert response.data["max_parcel_size"] == "small"
        assert response.data["routes"][1]["enabled"] is False

    def test_leaving_the_keys_out_of_an_edit_restores_their_defaults(self):
        journey = self.created(
            self.three_stop_route(
                excluded_routes=[{"pickup": 0, "dropoff": 1}],
                max_parcel_size="small",
            )
        )

        response = self.edit(journey)

        assert response.status_code == 200, response.data
        journey.refresh_from_db()
        assert journey.excluded_routes == []
        assert journey.max_parcel_size == ""
        data = self.detail(journey).data
        assert data["max_parcel_size"] is None
        assert all(route["enabled"] for route in data["routes"])

    # -- refusals -------------------------------------------------------------

    def test_each_route_refusal_carries_its_code_and_reason(self):
        cases = {
            "route_position_unknown": [
                [{"pickup": 0, "dropoff": 3}],
                [{"pickup": 3, "dropoff": 4}],
            ],
            "route_order_invalid": [
                [{"pickup": 1, "dropoff": 1}],
                [{"pickup": 2, "dropoff": 1}],
            ],
            "route_duplicated": [
                [{"pickup": 0, "dropoff": 1}, {"pickup": 0, "dropoff": 1}],
            ],
        }
        for reason, variants in cases.items():
            for routes in variants:
                with self.subTest(reason=reason, routes=routes):
                    response = self.create(
                        self.three_stop_route(excluded_routes=routes)
                    )
                    assert response.status_code == 400, response.data
                    assert response.data["code"] == ["journey_routes_invalid"]
                    assert response.data["reason"] == [reason]
                    assert "excluded_routes" in response.data
        assert Journey.objects.count() == 0

    def test_refusing_every_route_is_refused(self):
        response = self.create(
            self.three_stop_route(
                excluded_routes=[
                    {"pickup": 0, "dropoff": 1},
                    {"pickup": 0, "dropoff": 2},
                    {"pickup": 1, "dropoff": 2},
                ]
            )
        )

        assert response.status_code == 400, response.data
        assert response.data["code"] == ["journey_routes_invalid"]
        assert response.data["reason"] == ["no_route_left"]
        assert Journey.objects.count() == 0

    def test_stop_options_and_exclusions_together_can_leave_no_route(self):
        # The middle stop serves nothing: 0 -> 1 fails the drop-off, 1 -> 2
        # the pickup, and 0 -> 2 is refused.
        response = self.create(
            self.three_stop_route(
                stops=[
                    {
                        "position": 1,
                        "accepts_pickup": False,
                        "accepts_dropoff": False,
                    }
                ],
                excluded_routes=[{"pickup": 0, "dropoff": 2}],
            )
        )

        assert response.status_code == 400, response.data
        assert response.data["reason"] == ["no_route_left"]
        assert Journey.objects.count() == 0

    # -- the read payload -----------------------------------------------------

    def test_a_two_stop_trip_has_exactly_one_route(self):
        journey = self.created(self.route((DRIVE, self.algiers, self.setif)))

        assert self.detail(journey).data["routes"] == [
            {"pickup": 0, "dropoff": 1, "enabled": True}
        ]

        single = self.route((DRIVE, self.algiers, self.setif))
        response = self.create(
            {**single, "excluded_routes": [{"pickup": 0, "dropoff": 1}]}
        )
        assert response.status_code == 400, response.data
        assert response.data["reason"] == ["no_route_left"]

    def test_the_routes_payload_reflects_stop_options_and_exclusions(self):
        journey = self.created(
            self.three_stop_route(
                stops=[{"position": 1, "accepts_dropoff": False}],
                excluded_routes=[{"pickup": 1, "dropoff": 2}],
            )
        )

        routes = self.detail(journey).data["routes"]

        assert [(row["pickup"], row["dropoff"], row["enabled"]) for row in routes] == [
            (0, 1, False),
            (0, 2, True),
            (1, 2, False),
        ]

    def test_a_public_viewer_sees_the_routes_and_the_biggest_size(self):
        journey = self.created(
            self.three_stop_route(
                excluded_routes=[{"pickup": 0, "dropoff": 1}],
                max_parcel_size="medium",
            )
        )
        assert self.publish(journey).status_code == 200
        stranger = self.person("t2-stranger@example.com")

        response = self.detail(journey, user=stranger)

        assert response.status_code == 200, response.data
        assert response.data["max_parcel_size"] == "medium"
        assert response.data["routes"][0] == {
            "pickup": 0,
            "dropoff": 1,
            "enabled": False,
        }

    # -- the biggest parcel size ----------------------------------------------

    def test_the_biggest_size_round_trips_and_null_means_any(self):
        for value, expected in ((None, None), ("small", "small"), ("medium", "medium")):
            with self.subTest(value=value):
                journey = self.created(self.three_stop_route(max_parcel_size=value))
                journey.refresh_from_db()
                assert journey.max_parcel_size == (value or "")
                assert self.detail(journey).data["max_parcel_size"] == expected

    def test_an_unknown_size_is_refused(self):
        response = self.create(self.three_stop_route(max_parcel_size="large"))

        assert response.status_code == 400, response.data
        assert "max_parcel_size" in response.data
        assert Journey.objects.count() == 0


class JourneyParcelSizeConstraintTests(RouteApiMixin, APITestCase):
    def test_the_database_refuses_a_size_outside_the_two_cards(self):
        journey = self.created(self.route((DRIVE, self.algiers, self.setif)))

        with self.assertRaises(IntegrityError), transaction.atomic():
            Journey.objects.filter(pk=journey.pk).update(max_parcel_size="huge")
