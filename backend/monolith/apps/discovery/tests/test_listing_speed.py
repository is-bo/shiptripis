"""The faster reads answer exactly what the plain ones do."""

from __future__ import annotations

from dataclasses import asdict
from datetime import timedelta
from itertools import product

from django.db import connection
from django.test import TestCase
from django.test.utils import CaptureQueriesContext, override_settings
from rest_framework.test import APIClient

from apps.deals.models import Deal
from apps.discovery.listings import (
    RouteFilter,
    journey_route_exists,
    listable_journeys,
    soonest_departures,
)
from apps.discovery.places import place_ids_for_locality
from apps.locations.models import AirportLocalityMapping
from apps.matching.discovery import (
    compatible_requests_for_journey,
    phase2_policy,
)
from apps.matching.v1_services import accept_offer
from apps.trips.lifecycle import discoverable, with_lifecycle
from apps.trips.models import Journey

from .support import DiscoveryWorld, client_for

CATALOGUE_CACHE = {
    "default": {"BACKEND": "django.core.cache.backends.dummy.DummyCache"},
    "routing": {"BACKEND": "django.core.cache.backends.dummy.DummyCache"},
    "catalogue": {
        "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
        "LOCATION": "test-listing-speed",
    },
}


class SoonestDeparturesTests(DiscoveryWorld, TestCase):
    def setUp(self):
        self.build_discovery_world()

    def trip(self, *departures, stops=None):
        """A drive with one leg per departure, in days from now."""

        stops = stops or [self.algiers, self.jijel] * len(departures)
        journey = self.drive_journey(
            self.new_traveler(f"walk-{Journey.objects.count()}@example.com"),
            origin=stops[0],
            destination=stops[1],
            days=departures[0],
        )
        for position, days in enumerate(departures[1:], start=1):
            leg = journey.legs.get(position=0)
            leg.pk = None
            leg.position = position
            leg.origin_place, leg.destination_place = stops[position], stops[position + 1]
            leg.depart_at = self.now + timedelta(days=days)
            leg.arrive_at = leg.depart_at + timedelta(hours=2)
            leg.save()
        return journey

    def test_the_walk_lists_the_same_trips_in_the_same_order_as_sorting_them(self):
        self.trip(5)
        self.trip(3)
        self.trip(3)  # same instant: the older trip first
        self.trip(-1, 4)  # already left once, still sells its second leg
        self.trip(-2)  # nothing ahead
        self.trip(1, 6, stops=[self.jijel, self.algiers, self.jijel])
        self.trip(2, 3, stops=[self.paris, self.algiers, self.jijel])
        self.trip(4, 6, stops=[self.paris, self.algiers, self.jijel])
        at = self.now
        journeys = listable_journeys(at=at, sea_legs_enabled=False)
        algiers = place_ids_for_locality(self.algiers.pk)
        jijel = place_ids_for_locality(self.jijel.pk)
        routes = (
            RouteFilter(),
            RouteFilter(origin_place_ids=algiers),
            RouteFilter(destination_place_ids=algiers),
            RouteFilter(origin_place_ids=algiers, destination_place_ids=jijel),
            RouteFilter(origin_country=["FR"], destination_country=["DZ"]),
        )
        for route, after in product(routes, (at, at + timedelta(days=3))):
            with self.subTest(route=route, after=after):
                sorted_trips = journeys.filter(
                    journey_route_exists(route, departing_after=after)
                )
                if not route.has_origin:
                    sorted_trips = sorted_trips.filter(next_departure__gte=after)
                expected = list(
                    sorted_trips.order_by("next_departure", "pk").values_list(
                        "pk", flat=True
                    )
                )
                self.assertTrue(expected)
                self.assertEqual(
                    list(
                        soonest_departures(
                            at=at,
                            departing_after=after,
                            sea_legs_enabled=False,
                            viewer_id=None,
                            **asdict(route),
                        )
                    ),
                    expected,
                )

    def test_paging_repeats_and_skips_nothing(self):
        for days in (4, 2, 3, 2, 5):
            self.trip(days)
        client, offset, seen = client_for(self.sender), 0, []
        while offset is not None:
            page = client.get("/api/discovery/trips", {"limit": 2, "offset": offset}).data
            seen += [row["journey_id"] for row in page["results"]]
            offset = page["next_offset"]
        self.assertEqual(len(seen), 6)
        self.assertEqual(
            seen, [row["journey_id"] for row in client.get("/api/discovery/trips").data["results"]]
        )


class DiscoverableTests(DiscoveryWorld, TestCase):
    def test_the_stored_status_agrees_with_the_lifecycle_while_a_departure_is_ahead(self):
        self.build_discovery_world()
        accept_offer(pending_offer=self.propose(), actor=self.traveler)
        deal = Deal.objects.get(journey=self.journey)
        hours = {"past": -30, "today": -1, "ahead": 30}
        made = []
        for status, first, second, arrives in product(
            Journey.Status.values, hours, [None, *hours], (True, False)
        ):
            journey = self.drive_journey(self.traveler)
            leg = journey.legs.get()
            departures = [hours[key] for key in (first, second) if key]
            for position, hour in enumerate(departures):
                leg.pk = leg.pk if position == 0 else None
                leg.position = position
                leg.depart_at = self.now + timedelta(hours=hour)
                leg.arrive_at = leg.depart_at + timedelta(hours=5) if arrives else None
                leg.save()
            Journey.objects.filter(pk=journey.pk).update(status=status)
            made.append(journey.pk)

        def agree():
            rows = Journey.objects.filter(pk__in=[*made, self.journey.pk])
            slow = with_lifecycle(rows, at=self.now).filter(
                lifecycle_status__in=[Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS],
                remaining_inventory=True,
                paused_at__isnull=True,
            )
            fast = set(discoverable(rows, at=self.now).values_list("pk", flat=True))
            self.assertEqual(fast, set(slow.values_list("pk", flat=True)))
            return fast

        self.assertIn(self.journey.pk, agree())
        # A parcel picked up makes an active trip read as in progress.
        Deal.objects.filter(pk=deal.pk).update(
            funded_at=self.now, pickup_confirmed_at=self.now
        )
        self.assertIn(self.journey.pk, agree())
        self.assertTrue(set(made) - agree())


class CompatibleRequestsTests(DiscoveryWorld, TestCase):
    def test_an_airport_mapped_to_two_cities_lists_its_parcel_once(self):
        self.build_discovery_world()
        AirportLocalityMapping.objects.create(
            airport=self.cdg,
            locality=self.paris_twin,
            relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
            is_primary=False,
            source="speed-test",
            source_id="mapping-CDG-twin",
            source_version="1",
        )
        request = self._request(self.cdg, self.alg)
        rows = compatible_requests_for_journey(
            journey=self.journey, policy=phase2_policy(), at=self.now
        )
        ids = [row.delivery_request.pk for row in rows]
        self.assertEqual(ids.count(request.pk), 1)


class CatalogueCacheTests(DiscoveryWorld, TestCase):
    @override_settings(CACHES=CATALOGUE_CACHE)
    def test_a_repeated_place_search_reads_nothing_and_never_mixes_answers(self):
        self.build_discovery_world()
        type(self.paris).objects.filter(pk=self.paris.pk).update(name_ar="باريس")
        client = APIClient()

        def search(language="en", **query):
            with CaptureQueriesContext(connection) as captured:
                response = client.get(
                    "/api/geography/places",
                    {"country": "FR", "q": "par", **query},
                    headers={"accept-language": language},
                )
            return response, len(captured)

        first, reads = search()
        again, repeated = search()
        self.assertGreater(reads, 0)
        self.assertEqual(repeated, 0)
        self.assertEqual(again.json(), first.json())
        self.assertGreater(len(first.json()["results"]), 0)

        arabic, reads = search("ar")
        self.assertGreater(reads, 0)
        self.assertNotEqual(arabic.json(), first.json())
        self.assertNotEqual(search(country="DZ")[0].json(), first.json())
        # A refusal is not kept.
        for _ in range(2):
            self.assertEqual(search(place_type="moon")[0].status_code, 400)
        self.assertEqual(search()[1], 0)
