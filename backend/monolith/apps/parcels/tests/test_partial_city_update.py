"""A parcel can move to another city in the same country after posting (Ismail, 2026-12-17).

Partial matching stays: a trip leaving from or arriving in another city of the
parcel's countries is a valid partial match. The sender makes it a direct fit
by updating the parcel, at the price locked when they paid at posting -- no
extra charge and no refund of any difference. A place may never move to
another country.
"""

from __future__ import annotations

import copy
from datetime import timedelta

import pytest

from django.test import TestCase
from django.urls import reverse

from apps.core.business_settings import activate_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.finance.models import PaymentOrder, PaymentRefund
from apps.finance.services import posting_payment_economics, posting_settings_version
from apps.finance.tests.factories import pay_posting_in_full
from apps.matching.models import Match, MatchEvent, Offer
from apps.matching.posting_pricing import quote_posting_price
from apps.matching.tests.test_phase_j7b_route_matching import client_for
from apps.matching.tests.test_route_alternatives import RouteAlternativeFixture
from apps.parcels.models import DeliveryRequest
from apps.parcels.tests.test_parcels import (
    _auth_client,
    _current_delivery,
    _make_user,
)
from apps.parcels.tests.test_parcel_update import _place, _url

FIND = "matches-find-travelers-v1"

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class PartialCityUpdateApiTests(TestCase):
    """Moving one end to another city of its country, at the paid price."""

    def setUp(self):
        self.sender = _make_user("partial-city@example.com")
        self.client = _auth_client(self.sender)
        self.parcel = _current_delivery(self.sender)
        self.order = pay_posting_in_full(self.parcel)
        self.parcel.refresh_from_db()
        self.reward = self.parcel.traveler_reward_eur_cents
        self.economics = posting_payment_economics(self.parcel)

    def patch(self, body: dict):
        return self.client.patch(_url(self.parcel), body, format="json")

    def assert_money_untouched(self, order_before: dict) -> None:
        self.parcel.refresh_from_db()
        self.assertEqual(self.parcel.traveler_reward_eur_cents, self.reward)
        self.assertEqual(posting_payment_economics(self.parcel), self.economics)
        self.assertEqual(
            PaymentOrder.objects.filter(pk=self.order.pk).values().get(),
            order_before,
        )
        self.assertEqual(
            PaymentOrder.objects.filter(
                delivery_request_id=self.parcel.pk,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            ).count(),
            1,
        )
        self.assertFalse(
            PaymentRefund.objects.filter(order_id=self.order.pk).exists()
        )

    def test_moving_pickup_to_another_city_in_the_same_country_keeps_the_price(self):
        lyon = _place(self.sender, city="Lyon", country_code="FR")
        delivery_place_id = self.parcel.delivery_place_id
        delivery_location_id = self.parcel.delivery_location_id
        DeliveryRequest.objects.filter(pk=self.parcel.pk).update(
            boost_eur_cents=500,
            ranking_boost_weight=5,
            ranking_boost_expires_at=self.parcel.deadline_at,
        )
        order_before = (
            PaymentOrder.objects.filter(pk=self.order.pk).values().get()
        )

        response = self.patch({"pickup_place_id": lyon.pk})

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["pickup_place"]["id"], lyon.pk)
        self.assertIsNone(response.data["pickup_location"])
        self.assertEqual(response.data["delivery_place"]["id"], delivery_place_id)
        self.assertIsNotNone(response.data["delivery_location"])
        self.parcel.refresh_from_db()
        self.assertEqual(self.parcel.pickup_place_id, lyon.pk)
        self.assertIsNone(self.parcel.pickup_location_id)
        self.assertEqual(self.parcel.delivery_place_id, delivery_place_id)
        self.assertEqual(self.parcel.delivery_location_id, delivery_location_id)
        self.assertEqual(self.parcel.boost_eur_cents, 500)
        self.assert_money_untouched(order_before)

    def test_moving_delivery_to_another_city_in_the_same_country_keeps_the_price(self):
        oran = _place(self.sender, city="Oran", country_code="DZ")
        pickup_place_id = self.parcel.pickup_place_id
        pickup_location_id = self.parcel.pickup_location_id
        order_before = (
            PaymentOrder.objects.filter(pk=self.order.pk).values().get()
        )

        response = self.patch({"delivery_place_id": oran.pk})

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["delivery_place"]["id"], oran.pk)
        self.assertIsNone(response.data["delivery_location"])
        self.assertEqual(response.data["pickup_place"]["id"], pickup_place_id)
        self.assertIsNotNone(response.data["pickup_location"])
        self.parcel.refresh_from_db()
        self.assertEqual(self.parcel.delivery_place_id, oran.pk)
        self.assertIsNone(self.parcel.delivery_location_id)
        self.assertEqual(self.parcel.pickup_place_id, pickup_place_id)
        self.assertEqual(self.parcel.pickup_location_id, pickup_location_id)
        self.assert_money_untouched(order_before)

    def test_moving_pickup_to_another_country_is_refused_and_changes_nothing(self):
        oran = _place(self.sender, city="Oran", country_code="DZ")
        before = DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get()
        order_before = (
            PaymentOrder.objects.filter(pk=self.order.pk).values().get()
        )

        response = self.patch({"pickup_place_id": oran.pk})

        self.assertEqual(response.status_code, 400, response.data)
        self.assertEqual(response.data["code"], "route_country_changed")
        self.assertEqual(
            DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get(),
            before,
        )
        self.assertEqual(
            PaymentOrder.objects.filter(pk=self.order.pk).values().get(),
            order_before,
        )

    def test_moving_delivery_to_another_country_is_refused_and_changes_nothing(self):
        lyon = _place(self.sender, city="Lyon", country_code="FR")
        before = DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get()
        order_before = (
            PaymentOrder.objects.filter(pk=self.order.pk).values().get()
        )

        response = self.patch({"delivery_place_id": lyon.pk})

        self.assertEqual(response.status_code, 400, response.data)
        self.assertEqual(response.data["code"], "route_country_changed")
        self.assertEqual(
            DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get(),
            before,
        )
        self.assertEqual(
            PaymentOrder.objects.filter(pk=self.order.pk).values().get(),
            order_before,
        )


class CityChangeLimitTests(RouteAlternativeFixture, TestCase):
    """A city may move as far as the paid price reasonably covers (Ismail, 2026-12-23)."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        self.client = client_for(self.sender)
        self.nice = self._locality("FR", "Nice", "43.7102", "7.2620")
        self.brest = self._locality("FR", "Brest", "48.3904", "-4.4861")
        self.lille = self._locality("FR", "Lille", "50.6292", "3.0573")
        self.annaba = self._locality("DZ", "Annaba", "36.9000", "7.7667")
        self.tamanrasset = self._locality("DZ", "Tamanrasset", "22.7850", "5.5228")

    def post_and_pay(self, pickup, delivery, weight="1.00"):
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            pickup_place=pickup,
            delivery_place=delivery,
            actual_weight_kg=weight,
            deadline_at=self.request.ready_window_end + timedelta(days=30),
        )
        self.request.refresh_from_db()
        settings = posting_settings_version(self.request)
        price = quote_posting_price(delivery_request=self.request, settings_version=settings)
        DeliveryRequest.objects.filter(pk=self.request.pk).update(
            traveler_reward_eur_cents=price.traveler_reward_eur_cents
        )
        self.request.refresh_from_db()

    def move(self, **places):
        response = self.client.patch(
            _url(self.request),
            {f"{side}_place_id": place.pk for side, place in places.items()},
            format="json",
        )
        return response.status_code, response.data.get("code")

    def test_within_a_country_a_much_longer_route_is_refused(self):
        self.post_and_pay(self.paris, self.lille)
        before = DeliveryRequest.objects.filter(pk=self.request.pk).values().get()
        self.assertEqual(self.move(delivery=self.nice), (400, "route_too_far"))
        self.assertEqual(
            DeliveryRequest.objects.filter(pk=self.request.pk).values().get(), before
        )

    def test_within_a_country_a_similar_route_is_allowed(self):
        self.post_and_pay(self.paris, self.lyon)
        self.assertEqual(self.move(delivery=self.brest), (200, None))

    def test_small_moves_are_measured_against_the_price_paid_not_the_last_route(self):
        self.post_and_pay(self.lille, self.paris)
        DeliveryRequest.objects.filter(pk=self.request.pk).update(traveler_reward_eur_cents=1200)
        self.assertEqual(self.move(delivery=self.lyon), (200, None))
        self.assertEqual(self.move(delivery=self.nice), (400, "route_too_far"))

    def test_between_countries_an_ordinary_city_change_is_allowed(self):
        self.post_and_pay(self.nice, self.annaba)
        self.assertEqual(self.move(pickup=self.lille, delivery=self.oran), (200, None))

    def test_between_countries_an_extreme_city_change_is_refused(self):
        self.post_and_pay(self.barcelona, self.algiers, weight="0.50")
        self.assertEqual(self.move(delivery=self.tamanrasset), (400, "route_too_far"))

    def test_new_dates_alone_and_a_later_price_rise_never_count(self):
        self.post_and_pay(self.paris, self.lyon)
        paid_under = posting_settings_version(self.request)
        dearer = copy.deepcopy(paid_under.policy)
        for band in dearer["pricing"]["distance_bands"]:
            band["base_cents"] *= 3
        activate_business_settings(
            BusinessSettingsVersion.objects.create(
                version=paid_under.version + 1,
                commission_rate_bps=paid_under.commission_rate_bps,
                pricing_version=paid_under.pricing_version,
                policy=dearer,
            )
        )
        self.assertEqual(posting_settings_version(self.request), paid_under)
        self.assertEqual(self.move(delivery=self.brest), (200, None))
        soon = self.request.ready_window_end + timedelta(hours=1)
        response = self.client.patch(
            _url(self.request), {"deadline_at": soon.isoformat()}, format="json"
        )
        self.assertEqual(response.status_code, 200, response.data)

    def test_a_trip_that_would_need_too_far_a_move_offers_no_update(self):
        self.post_and_pay(self.paris, self.algiers)
        DeliveryRequest.objects.filter(pk=self.request.pk).update(traveler_reward_eur_cents=800)
        journey, _ = self.trip(self.lyon, self.constantine)
        payload = self.client.get(reverse(FIND), {"parcel_id": self.request.pk}).data
        row = next(row for row in payload["results"] if row["journey_id"] == journey.pk)
        self.assertIsNone(row["parcel_update"])
        actions = {action["code"]: action for action in row["actions"]}
        self.assertEqual(
            actions["update_parcel"],
            {"code": "update_parcel", "available": False, "reason": "no_update_available"},
        )


class PartialCityEndToEndTests(RouteAlternativeFixture, TestCase):
    """The partial row becomes a direct fit, and the offer keeps the paid price."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        self.client = client_for(self.sender)

    def rows(self) -> dict:
        response = self.client.get(reverse(FIND), {"parcel_id": self.request.pk})
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    @staticmethod
    def row_for(payload: dict, journey) -> dict:
        return next(
            row for row in payload["results"] if row["journey_id"] == journey.pk
        )

    def test_a_partial_journey_becomes_direct_and_proposes_at_the_paid_price(self):
        journey, _ = self.trip(self.lyon, self.constantine)
        paid_economics = posting_payment_economics(self.request)
        order_before = (
            PaymentOrder.objects.filter(
                delivery_request_id=self.request.pk,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            )
            .values()
            .get()
        )

        row = self.row_for(self.rows(), journey)
        self.assertIn("pickup_city_differs", row["differences"])
        self.assertIn("delivery_city_differs", row["differences"])
        self.assertEqual(
            row["parcel_update"],
            {
                "pickup_place_id": self.lyon.pk,
                "delivery_place_id": self.constantine.pk,
            },
        )
        actions = {action["code"]: action for action in row["actions"]}
        self.assertTrue(actions["update_parcel"]["available"])
        self.assertFalse(actions["propose_offer"]["available"])
        self.assertIsNone(row["proposal"])

        updated = self.client.patch(
            _url(self.request), row["parcel_update"], format="json"
        )
        self.assertEqual(updated.status_code, 200, updated.data)
        self.assertEqual(updated.data["withdrawn_proposals"], 0)

        direct = self.row_for(self.rows(), journey)
        self.assertEqual(direct["differences"], [])
        self.assertIsNone(direct["parcel_update"])
        actions = {action["code"]: action for action in direct["actions"]}
        self.assertTrue(actions["propose_offer"]["available"])
        self.assertIsNotNone(direct["proposal"])

        proposed = self.client.post(
            reverse("matches-propose-v1"),
            {"parcel_id": self.request.pk, **direct["proposal"]},
            format="json",
        )
        self.assertEqual(proposed.status_code, 201, proposed.data)
        offer = Offer.objects.get(pk=proposed.data["id"])
        self.assertEqual(
            offer.traveler_reward_minor, paid_economics["traveler_reward_minor"]
        )
        self.assertEqual(
            offer.commission_rate_bps, paid_economics["commission_rate_bps"]
        )
        self.assertEqual(offer.platform_fee_minor, paid_economics["platform_fee_minor"])
        self.assertEqual(
            offer.sender_total_minor, paid_economics["sender_total_minor"]
        )
        self.request.refresh_from_db()
        self.assertEqual(posting_payment_economics(self.request), paid_economics)
        self.assertEqual(
            PaymentOrder.objects.filter(
                delivery_request_id=self.request.pk,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            )
            .values()
            .get(),
            order_before,
        )


class PartialCityWithdrawalTests(RouteAlternativeFixture, TestCase):
    """A pending proposal on the old route is withdrawn by a city change."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        self.client = client_for(self.sender)

    def test_a_city_change_withdraws_the_senders_pending_proposal(self):
        offer = self.propose()
        match = offer.match

        response = self.client.patch(
            _url(self.request),
            {"pickup_place_id": self.lyon.pk},
            format="json",
        )

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["withdrawn_proposals"], 1)
        match.refresh_from_db()
        offer.refresh_from_db()
        self.assertEqual(match.status, Match.Status.CANCELLED)
        self.assertEqual(offer.status, Offer.Status.WITHDRAWN)
        event = MatchEvent.objects.get(
            match=match, kind=MatchEvent.Kind.MATCH_CANCELLED
        )
        self.assertEqual(
            event.payload,
            {"reason": "parcel_updated", "changed": ["pickup_place"]},
        )
