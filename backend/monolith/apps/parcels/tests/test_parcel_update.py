"""The sender updates their own open parcel.

Find Travelers may list a trip that fits once one parcel city or its dates are
changed; the sender resolves that by updating their own parcel in one call and
then proposes as usual. The parcel stays the single source of truth — payments,
deposits, codes and payouts are untouched — and the sender's own pending
proposals are withdrawn because the route or dates they were made on no longer
hold.
"""

from __future__ import annotations

from datetime import timedelta
from unittest.mock import patch

import pytest

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.boosts.services import set_boost_intent
from apps.core import channels
from apps.deals.services import release_pending_deal_reservation
from apps.finance.tests.factories import place_for, ready_for_test_eur
from apps.locations.models import Place
from apps.matching.models import Match, MatchEvent, Offer
from apps.matching.tests.test_phase_j7b_route_matching import client_for
from apps.matching.tests.test_route_alternatives import RouteAlternativeFixture
from apps.matching.v1_services import accept_offer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.tests.test_parcels import (
    _auth_client,
    _current_delivery,
    _make_location,
    _make_user,
)

FIND = "matches-find-travelers-v1"
PUBLISH = "apps.core.redis_bus.publish_after_commit"

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def _place(owner, *, city: str, country_code: str = "DZ") -> Place:
    return place_for(
        _make_location(owner, city=city, suffix=city, country_code=country_code)
    ).canonical_place


def _url(parcel) -> str:
    return reverse("parcels-detail", args=[parcel.pk])


class ParcelUpdateApiTests(TestCase):
    """The HTTP contract on a plain V1 parcel: one end, its window, its guards."""

    def setUp(self):
        self.sender = _make_user("update-sender@example.com")
        self.client = _auth_client(self.sender)
        self.parcel = _current_delivery(self.sender)
        self.constantine = _place(self.sender, city="Constantine")

    def patch(self, body: dict, *, client=None):
        return (client or self.client).patch(_url(self.parcel), body, format="json")

    def test_changing_the_delivery_city_is_refused(self):
        before = DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get()

        response = self.patch({"delivery_place_id": self.constantine.pk})

        self.assertEqual(response.status_code, 400, response.data)
        self.assertIn("delivery_place_id", response.data)
        self.assertEqual(
            DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get(), before
        )

    def test_the_window_and_deadline_are_stored(self):
        now = timezone.now()
        start = now + timedelta(days=1, hours=5)
        end = now + timedelta(days=1, hours=7)
        deadline = now + timedelta(days=4)

        response = self.patch(
            {
                "ready_window_start": start.isoformat(),
                "ready_window_end": end.isoformat(),
                "deadline_at": deadline.isoformat(),
            }
        )

        self.assertEqual(response.status_code, 200, response.data)
        self.parcel.refresh_from_db()
        self.assertEqual(self.parcel.ready_window_start, start)
        self.assertEqual(self.parcel.ready_window_end, end)
        self.assertEqual(self.parcel.deadline_at, deadline)

    def test_a_boost_ranking_follows_the_new_deadline(self):
        DeliveryRequest.objects.filter(pk=self.parcel.pk).update(
            boost_eur_cents=500,
            ranking_boost_weight=5,
            ranking_boost_expires_at=self.parcel.deadline_at,
        )
        deadline = self.parcel.deadline_at + timedelta(days=1)

        response = self.patch({"deadline_at": deadline.isoformat()})

        self.assertEqual(response.status_code, 200, response.data)
        self.parcel.refresh_from_db()
        self.assertEqual(self.parcel.boost_eur_cents, 500)
        self.assertGreater(self.parcel.ranking_boost_weight, 0)
        self.assertEqual(self.parcel.ranking_boost_expires_at, deadline)

    def test_the_merged_values_are_validated_like_a_create(self):
        now = timezone.now()
        current_end = self.parcel.ready_window_end
        inactive = _place(self.sender, city="Oran")
        Place.objects.filter(pk=inactive.pk).update(active=False)
        region = Place.objects.create(
            country=self.parcel.delivery_place.country,
            place_type=Place.PlaceType.ADMIN_REGION,
            source="parcel-update-test",
            source_id="region-blida",
            source_version="parcel-update-test",
            name="Blida",
        )
        cases = [
            (
                "start_after_the_current_end",
                {"ready_window_start": (current_end + timedelta(hours=1)).isoformat()},
                "ready_window_end",
            ),
            (
                "deadline_before_the_current_end",
                {"deadline_at": (current_end - timedelta(hours=1)).isoformat()},
                "deadline_at",
            ),
            (
                "deadline_in_the_past",
                {"deadline_at": (now - timedelta(hours=1)).isoformat()},
                "deadline_at",
            ),
            (
                "delivery_equals_pickup",
                {"delivery_place_id": self.parcel.pickup_place_id},
                "delivery_place_id",
            ),
            (
                "a_region_is_not_a_route_place",
                {"delivery_place_id": region.pk},
                "delivery_place_id",
            ),
            (
                "an_inactive_place",
                {"delivery_place_id": inactive.pk},
                "delivery_place_id",
            ),
        ]
        before = DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get()
        for label, body, field in cases:
            with self.subTest(label):
                response = self.patch(body)
                self.assertEqual(response.status_code, 400, response.data)
                self.assertIn(field, response.data)

        unknown = self.patch(
            {
                "traveler_reward_eur_cents": 5_000,
                "pickup_location_id": self.parcel.pickup_location_id,
            }
        )
        self.assertEqual(unknown.status_code, 400)
        self.assertIn("traveler_reward_eur_cents", unknown.data)
        self.assertIn("pickup_location_id", unknown.data)
        empty = self.patch({})
        self.assertEqual(empty.status_code, 400)
        self.assertIn("non_field_errors", empty.data)
        self.assertEqual(
            DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get(), before
        )

    def test_authentication_and_the_owner_check_precede_validation(self):
        before = DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get()

        anonymous = APIClient().patch(_url(self.parcel), {}, format="json")
        self.assertEqual(anonymous.status_code, 401)

        stranger = _make_user("update-stranger@example.com")
        refused = self.patch({}, client=_auth_client(stranger))
        self.assertEqual(refused.status_code, 403)
        self.assertEqual(refused.data["code"], "parcel_update_forbidden")
        self.assertEqual(
            DeliveryRequest.objects.filter(pk=self.parcel.pk).values().get(), before
        )

    def test_an_unverified_sender_is_refused(self):
        sender = _make_user("update-unverified@example.com")
        sender.is_email_verified = False
        sender.save(update_fields=["is_email_verified"])
        parcel = _current_delivery(sender)

        response = _auth_client(sender).patch(
            _url(parcel),
            {"deadline_at": (timezone.now() + timedelta(days=5)).isoformat()},
            format="json",
        )

        self.assertEqual(response.status_code, 403)
        self.assertEqual(response.data["code"], "email_verification_required")

    def test_404_for_an_unknown_parcel(self):
        response = self.client.patch(
            reverse("parcels-detail", args=[999_999]), {}, format="json"
        )
        self.assertEqual(response.status_code, 404)

    def test_get_still_reads_the_detail(self):
        response = self.client.get(_url(self.parcel))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.data["pickup_place"]["id"], self.parcel.pickup_place_id
        )


class ParcelUpdateConflictTests(RouteAlternativeFixture, TestCase):
    """Status and Deal guards, on the canonical offer world."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        ready_for_test_eur(self.traveler)
        self.client = client_for(self.sender)

    def body(self) -> dict:
        return {
            "deadline_at": (self.request.deadline_at + timedelta(hours=1)).isoformat()
        }

    def test_a_request_that_is_not_open_names_its_status(self):
        for status in (
            ParcelRequest.Status.AWAITING_DEPOSIT,
            ParcelRequest.Status.CANCELLED,
        ):
            with self.subTest(status):
                ParcelRequest.objects.filter(pk=self.request.pk).update(status=status)

                response = self.client.patch(
                    _url(self.request), self.body(), format="json"
                )

                self.assertEqual(response.status_code, 409, response.data)
                self.assertEqual(response.data["code"], "parcel_not_updatable")
                self.assertEqual(response.data["parcel_status"], status)

    def test_a_parcel_with_a_deal_is_refused(self):
        offer = self.propose()
        accept_offer(pending_offer=offer, actor=self.traveler)

        response = self.client.patch(_url(self.request), self.body(), format="json")

        self.assertEqual(response.status_code, 409, response.data)
        self.assertEqual(response.data["code"], "parcel_has_deal")

    def test_a_reopened_parcel_can_be_updated(self):
        set_boost_intent(
            delivery_request_id=self.request.pk,
            actor_id=self.sender.pk,
            amount_eur_cents=500,
        )
        offer = self.propose()
        accepted = accept_offer(pending_offer=offer, actor=self.traveler)
        release_pending_deal_reservation(
            deal_id=accepted.deal.pk, reason="payment_grace_expired"
        )
        self.request.refresh_from_db()
        self.assertEqual(self.request.status, ParcelRequest.Status.OPEN)

        response = self.client.patch(_url(self.request), self.body(), format="json")

        self.assertEqual(response.status_code, 200, response.data)


class ParcelUpdateWithdrawalTests(RouteAlternativeFixture, TestCase):
    """A pending proposal on a parcel that changed is withdrawn, once."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        self.client = client_for(self.sender)

    def test_a_change_withdraws_the_senders_pending_proposal(self):
        offer = self.propose()
        match = offer.match
        new_deadline = self.request.deadline_at + timedelta(hours=1)

        with patch(PUBLISH) as publish:
            response = self.client.patch(
                _url(self.request),
                {"deadline_at": new_deadline.isoformat()},
                format="json",
            )

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["withdrawn_proposals"], 1)
        match.refresh_from_db()
        offer.refresh_from_db()
        self.assertEqual(match.status, Match.Status.CANCELLED)
        self.assertEqual(offer.status, Offer.Status.WITHDRAWN)
        self.assertIsNotNone(offer.responded_at)
        event = MatchEvent.objects.get(
            match=match, kind=MatchEvent.Kind.MATCH_CANCELLED
        )
        self.assertEqual(event.actor_id, self.sender.pk)
        self.assertEqual(
            event.payload, {"reason": "parcel_updated", "changed": ["deadline_at"]}
        )
        publish.assert_called_once()
        channel, payload = publish.call_args.args[:2]
        self.assertEqual(channel, channels.OFFER_UPDATED)
        self.assertEqual(payload["match_id"], match.pk)
        self.assertEqual(
            publish.call_args.kwargs["targets"], [match.sender_id, match.traveler_id]
        )

    def test_a_no_op_change_withdraws_nothing(self):
        offer = self.propose()

        with patch(PUBLISH) as publish:
            response = self.client.patch(
                _url(self.request),
                {"deadline_at": self.request.deadline_at.isoformat()},
                format="json",
            )

        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["withdrawn_proposals"], 0)
        offer.refresh_from_db()
        offer.match.refresh_from_db()
        self.assertEqual(offer.status, Offer.Status.PENDING)
        self.assertEqual(offer.match.status, Match.Status.PENDING)
        publish.assert_not_called()


class ParcelUpdateFindTravelersTests(RouteAlternativeFixture, TestCase):
    """End to end: the row Find Travelers labels, then the direct row after it."""

    def setUp(self):
        super().setUp()
        self.sender.is_email_verified = True
        self.sender.save(update_fields=["is_email_verified"])
        self.client = client_for(self.sender)

    def rows(self, parcel) -> dict:
        response = self.client.get(reverse(FIND), {"parcel_id": parcel.pk})
        self.assertEqual(response.status_code, 200, response.data)
        return response.data

    @staticmethod
    def row_for(payload: dict, journey) -> dict:
        return next(
            row for row in payload["results"] if row["journey_id"] == journey.pk
        )

    def apply_update(self, parcel, update: dict) -> None:
        response = self.client.patch(_url(parcel), update, format="json")
        self.assertEqual(response.status_code, 200, response.data)

    def assert_direct_fit(self, row: dict) -> None:
        self.assertEqual(row["differences"], [])
        self.assertIsNone(row["route_difference"])
        self.assertIsNone(row["parcel_update"])
        self.assertEqual(row["proposal"]["journey_id"], row["journey_id"])
        actions = {action["code"]: action["available"] for action in row["actions"]}
        self.assertTrue(actions["propose_offer"])

    def test_a_nearby_drop_off_city_stays_a_route_difference(self):
        journey, _ = self.trip(self.paris, self.constantine)

        row = self.row_for(self.rows(self.request), journey)
        self.assertIn("delivery_city_differs", row["differences"])
        self.assertIsNone(row["proposal"])

        # The route priced the fixed amount paid at posting (FP): it cannot
        # be changed to turn this trip into a direct fit.
        response = self.client.patch(
            _url(self.request),
            {"delivery_place_id": self.constantine.pk},
            format="json",
        )
        self.assertEqual(response.status_code, 400, response.data)
        self.assertIn("delivery_place_id", response.data)

        still = self.row_for(self.rows(self.request), journey)
        self.assertIn("delivery_city_differs", still["differences"])
        self.assertIsNone(still["proposal"])

    def test_pickup_dates_that_miss_the_trip_become_a_direct_fit(self):
        self.request.ready_window_start = self.depart + timedelta(hours=1)
        self.request.ready_window_end = self.depart + timedelta(hours=3)
        self.request.save(update_fields=["ready_window_start", "ready_window_end"])

        row = self.row_for(self.rows(self.request), self.journey)
        self.assertIn("pickup_within_ready_window", row["differences"])
        self.assertTrue(
            set(row["parcel_update"]) <= {"ready_window_start", "ready_window_end"}
        )
        self.assertIsNone(row["proposal"])

        self.apply_update(self.request, row["parcel_update"])

        self.assert_direct_fit(self.row_for(self.rows(self.request), self.journey))
