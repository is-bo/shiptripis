"""T2: refused routes and the biggest accepted parcel on a journey.

The write contract stores only the refused pickup -> drop-off pairs, sorted,
and the biggest accepted parcel with "" meaning any size. The read payload
publishes every pair with its enabled flag, which folds in the stop options
and the exclusions. Leaving either key out of a whole-route edit restores its
default, exactly as the stop options and item rules do. The matching rules
that read both live in `apps/matching/tests`.
"""

from __future__ import annotations

import json

from django.db import IntegrityError, transaction
from django.test import Client, SimpleTestCase, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework import serializers
from rest_framework.test import APITestCase

from apps.accounts.models import User
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.discovery.tests.support import STATIC_STORES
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


@override_settings(STORAGES=STATIC_STORES)
class JourneyRouteChoicesInAdminTests(RouteApiMixin, TestCase):
    """The technical admin shows the route choices but cannot save them."""

    def setUp(self):
        super().setUp()
        self.admin = User.objects.create_superuser(
            username="t2-admin@example.com",
            email="t2-admin@example.com",
            password="Sup3rStrongPass!",
        )
        assign_admin_roles(self.admin, ["super_admin"])
        self.console = Client()
        staff_login(self.console, self.admin)
        self.journey = self.created(
            self.route(
                (DRIVE, self.algiers, self.setif),
                (DRIVE, self.setif, self.constantine),
                excluded_routes=[{"pickup": 0, "dropoff": 1}],
                max_parcel_size="small",
            )
        )

    def change_url(self) -> str:
        return reverse("admin:trips_journey_change", args=(self.journey.pk,))

    def admin_post_data(self) -> dict:
        journey = self.journey

        def value(item) -> str:
            return "" if item is None else str(item.pk)

        def moment(item) -> tuple[str, str]:
            if item is None:
                return "", ""
            local = timezone.localtime(item)
            return local.strftime("%Y-%m-%d"), local.strftime("%H:%M:%S")

        data = {
            "traveler": str(journey.traveler_id),
            "start_place": value(journey.start_place),
            "destination_place": value(journey.destination_place),
            "start_location": value(journey.start_location),
            "destination_location": value(journey.destination_location),
            "notes": journey.notes,
            "refused_categories": json.dumps(journey.refused_categories),
            "accepts_fragile": "on" if journey.accepts_fragile else "",
            # The values an attacker would try; the form must ignore them.
            "excluded_routes": json.dumps([[2, 0]]),
            "max_parcel_size": "medium",
            "_save": "Save",
            "legs-TOTAL_FORMS": str(journey.legs.count()),
            "legs-INITIAL_FORMS": str(journey.legs.count()),
            "legs-MIN_NUM_FORMS": "0",
            "legs-MAX_NUM_FORMS": "1000",
            "price_changes-TOTAL_FORMS": "0",
            "price_changes-INITIAL_FORMS": "0",
            "price_changes-MIN_NUM_FORMS": "0",
            "price_changes-MAX_NUM_FORMS": "0",
        }
        for index, leg in enumerate(journey.legs.order_by("position")):
            prefix = f"legs-{index}"
            for name, field_value in (
                ("id", leg.pk),
                ("origin_place", value(leg.origin_place)),
                ("destination_place", value(leg.destination_place)),
                ("position", leg.position),
                ("mode", leg.mode),
                ("origin", value(leg.origin)),
                ("destination", value(leg.destination)),
                ("capacity_kg", leg.capacity_kg),
                ("capacity_volume_l", leg.capacity_volume_l),
                ("capacity_parcels", leg.capacity_parcels),
                ("distance_meters", leg.distance_meters),
                ("route_duration_seconds", leg.route_duration_seconds),
                ("route_polyline", leg.route_polyline),
                ("route_provider", leg.route_provider),
                ("route_profile", leg.route_profile),
                ("allowed_detour_meters", leg.allowed_detour_meters),
                ("route_metadata", json.dumps(leg.route_metadata or {})),
                ("flight_number", leg.flight_number),
                ("departure_airport_metadata", json.dumps(leg.departure_airport_metadata or {})),
                ("arrival_airport_metadata", json.dumps(leg.arrival_airport_metadata or {})),
            ):
                data[f"{prefix}-{name}"] = "" if field_value is None else str(field_value)
            # The admin's date-time widget posts one date and one clock field.
            for name, field_value in (
                ("depart_at", leg.depart_at),
                ("arrive_at", leg.arrive_at),
                ("route_captured_at", leg.route_captured_at),
            ):
                data[f"{prefix}-{name}_0"], data[f"{prefix}-{name}_1"] = moment(field_value)
        return data

    def test_the_change_form_lists_both_fields_as_read_only(self):
        response = self.console.get(self.change_url())

        assert response.status_code == 200
        body = response.content.decode()
        assert "Excluded routes" in body
        assert "Max parcel size" in body

    def test_a_post_cannot_change_them(self):
        response = self.console.post(self.change_url(), self.admin_post_data())

        assert response.status_code == 302, (
            response.context["adminform"].form.errors,
            [
                (inline.formset.errors, inline.formset.non_form_errors())
                for inline in response.context["inline_admin_formsets"]
            ],
        )
        self.journey.refresh_from_db()
        assert self.journey.excluded_routes == [[0, 1]]
        assert self.journey.max_parcel_size == "small"

    def test_the_console_journey_page_survives_bad_stored_pairs(self):
        Journey.objects.filter(pk=self.journey.pk).update(
            excluded_routes=[[0, 9], ["x"], [2, 1]]
        )

        response = self.console.get(
            reverse("admin_console:journey-detail", args=(self.journey.pk,))
        )

        assert response.status_code == 200
        body = response.content.decode()
        assert "[0, 9]" in body
        assert "&#x27;x&#x27;" in body
        assert "[2, 1]" in body
