"""L2A Listings tier: `GET /api/discovery/trips` and `GET /api/discovery/requests`."""

from __future__ import annotations

import json
from datetime import timedelta
from decimal import Decimal

from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient

from apps.kyc.models import KycSubmission
from apps.matching.v1_services import accept_offer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.trips.models import Journey, JourneyLeg

from .support import DiscoveryWorld, activate_marketplace, client_for

TRIPS = "discovery-trips"
REQUESTS = "discovery-requests"


class TripsListingTests(DiscoveryWorld, TestCase):
    def setUp(self):
        self.build_discovery_world()

    def trips(self, viewer=None, **query):
        response = client_for(viewer or self.sender).get(reverse(TRIPS), query)
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    def card_for(self, journey):
        cards = {row["journey_id"]: row for row in self.trips()["results"]}
        return cards[journey.pk]

    def ids(self, viewer=None, **query):
        return [row["journey_id"] for row in self.trips(viewer, **query)["results"]]

    def test_a_published_proven_journey_is_listed_with_its_card(self):
        payload = self.trips()

        self.assertEqual(payload["state"], "results")
        self.assertIsNone(payload["next_offset"])
        card = payload["results"][0]
        self.assertEqual(card["journey_id"], self.journey.pk)
        self.assertEqual(card["traveler"]["display_name"], "Yacine")
        self.assertTrue(card["traveler"]["identity_verified"])
        self.assertEqual(
            [stop["label"] for stop in card["stops"]], ["Paris", "Algiers", "Jijel"]
        )
        self.assertEqual([leg["mode"] for leg in card["legs"]], ["FLIGHT", "DRIVE"])
        self.assertEqual(card["free_weight_kg"], 8)
        self.assertEqual(card["departs_at"], self.flight_leg.depart_at.isoformat())

    def test_a_stop_is_a_city_with_its_clock_and_nothing_else(self):
        stops = self.card_for(self.journey)["stops"]
        for stop in stops:
            self.assertEqual(set(stop), {"place_id", "label", "country_code", "time_zone"})
        # The app shows each leg's times on the clock of the city it leaves or reaches.
        self.assertEqual(
            [stop["time_zone"] for stop in stops],
            ["Europe/Paris", "Africa/Algiers", "Africa/Algiers"],
        )

    def test_the_caller_never_sees_their_own_journey(self):
        self.assertEqual(self.ids(self.traveler), [])

    def test_an_unproven_flight_keeps_a_journey_off_the_list(self):
        other = self.new_traveler("l2a-unproven@example.com")
        self.unproven_flight_journey(other)

        self.assertEqual(self.ids(), [self.journey.pk])

    def test_expired_identity_check_unlists_the_journey(self):
        KycSubmission.objects.filter(user=self.traveler).update(
            status=KycSubmission.Status.EXPIRED
        )
        self.assertEqual(self.trips()["state"], "empty")

    def test_a_banned_or_deactivated_traveler_is_not_listed(self):
        self.traveler.is_banned = True
        self.traveler.save(update_fields=["is_banned"])
        self.assertEqual(self.ids(), [])
        self.traveler.is_banned = False
        self.traveler.is_active = False
        self.traveler.save(update_fields=["is_banned", "is_active"])
        self.assertEqual(self.ids(), [])

    def test_a_cancelled_or_draft_journey_is_not_listed(self):
        Journey.objects.filter(pk=self.journey.pk).update(status=Journey.Status.CANCELLED)
        self.assertEqual(self.ids(), [])
        Journey.objects.filter(pk=self.journey.pk).update(status=Journey.Status.DRAFT)
        self.assertEqual(self.ids(), [])

    def test_a_journey_with_a_full_leg_ahead_is_not_listed(self):
        accept_offer(pending_offer=self.propose(), actor=self.traveler)
        self.assertEqual(self.trips()["results"][0]["free_weight_kg"], 6)

        # The accepted deal reserves 2 kg on the drive leg; shrink it to that.
        JourneyLeg.objects.filter(pk=self.drive_leg.pk).update(capacity_kg=Decimal("2.00"))
        self.assertEqual(self.ids(), [])

    def test_the_free_weight_is_the_smallest_whole_kilo_ahead(self):
        own = self.new_traveler("l2a-kilos@example.com")
        self.drive_journey(own, capacity="30.00")
        cards = {row["journey_id"]: row for row in self.trips()["results"]}
        self.assertEqual(sorted(card["free_weight_kg"] for card in cards.values()), [8, 30])

        # The smaller of the two legs ahead decides, and a fraction rounds down.
        JourneyLeg.objects.filter(pk=self.flight_leg.pk).update(capacity_kg=Decimal("12.00"))
        JourneyLeg.objects.filter(pk=self.drive_leg.pk).update(capacity_kg=Decimal("7.99"))
        self.assertEqual(self.card_for(self.journey)["free_weight_kg"], 7)

        # A leg that has already left no longer counts.
        JourneyLeg.objects.filter(pk=self.flight_leg.pk).update(
            capacity_kg=Decimal("3.00"), depart_at=self.now - timedelta(hours=1)
        )
        self.assertEqual(self.card_for(self.journey)["free_weight_kg"], 7)

    def test_under_one_kilo_free_is_published_as_zero(self):
        JourneyLeg.objects.filter(pk=self.drive_leg.pk).update(capacity_kg=Decimal("0.60"))
        self.assertEqual(self.card_for(self.journey)["free_weight_kg"], 0)

    def test_soonest_departure_first_and_server_paging(self):
        later = self.drive_journey(self.new_traveler("l2a-later@example.com"), days=6)
        sooner = self.drive_journey(self.new_traveler("l2a-sooner@example.com"), days=1)

        first = self.trips(limit=2)
        self.assertEqual(
            [row["journey_id"] for row in first["results"]], [sooner.pk, self.journey.pk]
        )
        self.assertEqual(first["next_offset"], 2)
        second = self.trips(limit=2, offset=2)
        self.assertEqual([row["journey_id"] for row in second["results"]], [later.pk])
        self.assertIsNone(second["next_offset"])

    def test_place_filters_match_the_city_behind_an_airport_and_respect_direction(self):
        # Paris → Jijel, given by the Paris airport, matches the CDG start.
        self.assertEqual(
            self.ids(origin_place_id=self.cdg.pk, destination_place_id=self.jijel.pk),
            [self.journey.pk],
        )
        # A stop in the middle is a pickup too.
        self.assertEqual(
            self.ids(origin_place_id=self.algiers.pk, destination_place_id=self.jijel.pk),
            [self.journey.pk],
        )
        # The journey never goes Jijel → Paris.
        self.assertEqual(
            self.ids(origin_place_id=self.jijel.pk, destination_place_id=self.paris.pk), []
        )
        # A distinct canonical Paris a few metres away is a different city.
        self.assertEqual(self.ids(origin_place_id=self.paris_twin.pk), [])

    def test_country_filters(self):
        self.assertEqual(
            self.ids(origin_country="FR", destination_country="DZ"), [self.journey.pk]
        )
        self.assertEqual(self.ids(origin_country="DZ", destination_country="FR"), [])

    def test_an_unknown_place_is_refused(self):
        response = client_for(self.sender).get(reverse(TRIPS), {"origin_place_id": 999_999})
        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.data["code"], "place_not_found")

    def test_departing_after_skips_trips_leaving_earlier(self):
        after = (self.depart + timedelta(days=1)).isoformat()
        self.assertEqual(self.ids(departing_after=after), [])
        later = self.drive_journey(self.new_traveler("l2a-after@example.com"), days=5)
        self.assertEqual(self.ids(departing_after=after), [later.pk])

    def test_switching_listings_off_answers_disabled(self):
        activate_marketplace({"discovery": {"listings_enabled": False}})
        self.assertEqual(
            self.trips(), {"state": "disabled", "results": [], "next_offset": None}
        )

    def test_a_guest_reads_the_listing_too(self):
        # Plan EGS, decision 10: the listing is public (it was member-only).
        response = APIClient().get(reverse(TRIPS))
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(
            [row["journey_id"] for row in response.data["results"]], [self.journey.pk]
        )


class RequestsListingTests(DiscoveryWorld, TestCase):
    def setUp(self):
        self.build_discovery_world()

    def requests(self, viewer=None, **query):
        response = client_for(viewer or self.traveler).get(reverse(REQUESTS), query)
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    def ids(self, viewer=None, **query):
        return [row["request_id"] for row in self.requests(viewer, **query)["results"]]

    def test_an_open_request_is_listed_with_its_card(self):
        card = self.requests()["results"][0]

        self.assertEqual(card["request_id"], self.request.pk)
        self.assertEqual(card["sender"], {"display_name": "Samira", "photo": None})
        self.assertEqual(card["pickup"]["label"], "Paris")
        self.assertEqual(card["delivery"]["label"], "Jijel")
        self.assertEqual(card["weight_kg"], "2.00")
        self.assertEqual(card["title"], "Canonical request")
        self.assertEqual(card["category"], ParcelRequest.ItemType.DOCUMENTS)
        self.assertEqual(card["category_keys"], ["documents"])
        self.assertFalse(card["fragile"])
        self.assertEqual(card["total_offered_reward_eur_cents"], 3_000)
        self.assertEqual(card["currency"], "EUR")

    def test_request_card_exposes_category_keys_without_product_details(self):
        products = [
            {
                "category": "clothing",
                "subcategory": "shoes",
                "category_labels": {
                    "en": "Clothing",
                    "fr": "Habillement",
                    "ar": "الملابس",
                },
                "subcategory_labels": {
                    "en": "Shoes",
                    "fr": "Chaussures",
                    "ar": "أحذية",
                },
                "quantity": 2,
                "total_weight_kg": "1.75",
                "total_value_eur_cents": 123_456,
            },
            {
                "category": "electronics",
                "subcategory": "phones",
                "category_labels": {
                    "en": "Electronics",
                    "fr": "Électronique",
                    "ar": "إلكترونيات",
                },
                "subcategory_labels": {
                    "en": "Phones",
                    "fr": "Téléphones",
                    "ar": "هواتف",
                },
                "quantity": 1,
                "total_weight_kg": "3.25",
                "total_value_eur_cents": 999_999,
            },
            {
                "category": "clothing",
                "subcategory": "clothes",
                "category_labels": {
                    "en": "Clothing",
                    "fr": "Habillement",
                    "ar": "الملابس",
                },
                "subcategory_labels": {
                    "en": "Clothes",
                    "fr": "Vêtements",
                    "ar": "ملابس",
                },
                "quantity": 1,
                "total_weight_kg": "0.50",
                "total_value_eur_cents": 5_000,
            },
        ]
        # Whole-second times keep fractions from matching forbidden product values.
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            category="clothing",
            products=products,
            ready_window_start=self.request.ready_window_start.replace(microsecond=0),
            ready_window_end=self.request.ready_window_end.replace(microsecond=0),
            deadline_at=self.request.deadline_at.replace(microsecond=0),
        )

        card = self.requests()["results"][0]

        self.assertEqual(card["category"], "clothing")
        self.assertEqual(card["category_keys"], ["clothing", "electronics"])
        self.assertNotIn("products", card)
        body = json.dumps(card)
        for forbidden in (
            "subcategory",
            "quantity",
            "total_weight_kg",
            "total_value_eur_cents",
            "123456",
            "999999",
            "1.75",
            "3.25",
            "shoes",
            "phones",
        ):
            self.assertNotIn(forbidden, body)

    def test_the_sender_never_sees_their_own_request(self):
        self.assertEqual(self.ids(self.sender), [])

    def test_unpublished_targeted_closed_and_expired_requests_are_not_listed(self):
        for change in (
            {"status": ParcelRequest.Status.AWAITING_DEPOSIT},
            {"status": ParcelRequest.Status.MATCHED},
            {"status": ParcelRequest.Status.CANCELLED},
            {"status": ParcelRequest.Status.EXPIRED},
            {"target_traveler": self.other},
        ):
            with self.subTest(change):
                saved = {key: getattr(self.request, key) for key in change}
                type(self.request).objects.filter(pk=self.request.pk).update(**change)
                self.assertEqual(self.ids(), [])
                type(self.request).objects.filter(pk=self.request.pk).update(**saved)
        self.assertEqual(self.ids(), [self.request.pk])

    def test_a_banned_sender_is_not_listed(self):
        self.sender.is_banned = True
        self.sender.save(update_fields=["is_banned"])
        self.assertEqual(self.ids(), [])

    def test_place_and_country_filters(self):
        self.assertEqual(
            self.ids(origin_place_id=self.cdg.pk, destination_place_id=self.jijel.pk),
            [self.request.pk],
        )
        self.assertEqual(self.ids(origin_place_id=self.jijel.pk), [])
        self.assertEqual(self.ids(origin_country="FR"), [self.request.pk])
        self.assertEqual(self.ids(destination_country="FR"), [])

    def test_the_pickup_date_filter_is_inclusive_through_the_ready_window_end(self):
        end = self.request.ready_window_end
        self.assertEqual(self.ids(departing_after=end.isoformat()), [self.request.pk])
        self.assertEqual(self.ids(departing_after=(end + timedelta(minutes=1)).isoformat()), [])

    def test_an_open_request_with_a_past_pickup_window_is_still_browsed(self):
        # The sender can update the window; only the deadline ends the listing.
        type(self.request).objects.filter(pk=self.request.pk).update(
            ready_window_start=self.now - timedelta(hours=3),
            ready_window_end=self.now - timedelta(hours=2),
        )
        self.assertEqual(self.ids(), [self.request.pk])
        self.assertEqual(self.ids(departing_after=self.now.isoformat()), [])

    def test_an_open_request_past_its_deadline_is_not_listed(self):
        type(self.request).objects.filter(pk=self.request.pk).update(
            deadline_at=self.now - timedelta(hours=1)
        )
        self.assertEqual(self.ids(), [])

    def test_newest_first(self):
        newer = self._request(self.algiers, self.jijel, title="Newer")
        self.assertEqual(self.ids(), [newer.pk, self.request.pk])

    def test_category_filter_matches_any_product_line_only(self):
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            category="clothing",
            products=[
                {"category": "clothing", "subcategory": "clothes"},
                {"category": "electronics", "subcategory": "phones"},
            ],
        )

        self.assertEqual(self.ids(category="electronics"), [self.request.pk])
        self.assertEqual(self.ids(category="clothing"), [self.request.pk])
        self.assertEqual(self.ids(category="documents"), [])
        # A child key and an unknown parent key never match.
        self.assertEqual(self.ids(category="phones"), [])
        self.assertEqual(self.ids(category="unknown_cat"), [])
        invalid = client_for(self.traveler).get(
            reverse(REQUESTS), {"category": "Not A Key"}
        )
        self.assertEqual(invalid.status_code, 400)
        card_body = json.dumps(self.requests(category="electronics")["results"][0])
        self.assertNotIn("subcategory", card_body)
        self.assertNotIn("phones", card_body)

    def test_category_filter_applies_before_paging_and_matches_legacy_rows(self):
        newer = self._request(self.algiers, self.jijel, title="Newer")
        with_products = self._request(self.algiers, self.jijel, title="Electronics")
        DeliveryRequest.objects.filter(pk=with_products.pk).update(
            category="clothing",
            products=[
                {"category": "clothing", "subcategory": "clothes"},
                {"category": "electronics", "subcategory": "phones"},
            ],
        )

        filtered = self.requests(category="electronics", limit=1)
        self.assertEqual(
            [row["request_id"] for row in filtered["results"]], [with_products.pk]
        )
        self.assertIsNone(filtered["next_offset"])

        first = self.requests(category="documents", limit=1)
        self.assertEqual([row["request_id"] for row in first["results"]], [newer.pk])
        self.assertEqual(first["next_offset"], 1)
        second = self.requests(category="documents", limit=1, offset=1)
        self.assertEqual([row["request_id"] for row in second["results"]], [self.request.pk])
        self.assertIsNone(second["next_offset"])

    def test_switching_listings_off_answers_disabled(self):
        activate_marketplace({"discovery": {"listings_enabled": False}})
        self.assertEqual(self.requests()["state"], "disabled")
