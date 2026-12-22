"""UX phase 1: the Deal list carries the card fields without a detail fetch.

Each row names the other party, the parcel and whether anything is wrong with
the delivery. The privacy sweep on both sides holds CLAUDE.md's allowlist rule:
the new keys add no contact detail, full surname, exact address, recipient data
or handover code.
"""

from __future__ import annotations

import json
from decimal import Decimal

import pytest
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import ProfilePhoto
from apps.core.storage import make_key, storage_for
from apps.discovery.models import PublicProfile
from apps.discovery.tests.support import activate_marketplace
from apps.disputes.models import Dispute
from apps.problems.models import ShipmentProblem

from .phase4_factories import (
    confirm_pickup,
    fund_scenario,
    record_recipient,
    release_delivery_code,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")

RECIPIENT = {
    "full_name": "Amina Recipient",
    "email": "ux1-recipient@example.invalid",
    "phone": "+213555999888",
    "delivery_note": "Gate code 7788, blue door",
}

FORBIDDEN_KEYS = frozenset(
    {
        "email",
        "phone",
        "full_name",
        "recipient",
        "delivery_note",
        "pickup_location",
        "delivery_location",
        "pickup_place",
        "delivery_place",
        "private_label",
        "normalized_label",
        "latitude",
        "longitude",
        "code",
        "pickup_code",
        "delivery_code",
        "handover_code",
        "secret",
        "reason_text",
        "note",
    }
)


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user)
    return client


def rows_for(user) -> list[dict]:
    response = client_for(user).get(reverse("deals-list"))
    assert response.status_code == 200, response.data
    return response.data["results"]


def row_for(user, deal_id: int) -> dict:
    return next(row for row in rows_for(user) if row["id"] == deal_id)


def detail_for(user, deal_id: int) -> dict:
    response = client_for(user).get(reverse("deals-detail", args=[deal_id]))
    assert response.status_code == 200, response.data
    return response.data


def give_photo(user) -> ProfilePhoto:
    return ProfilePhoto.objects.create(
        user=user,
        bucket=storage_for("media").require_bucket(),
        object_key=make_key("profile-photos", "jpg"),
        bytes=1234,
        version=f"v-{user.pk}-ux1",
        uploaded_at=timezone.now(),
    )


def _walk_keys(value):
    if isinstance(value, dict):
        for key, child in value.items():
            yield key
            yield from _walk_keys(child)
    elif isinstance(value, list):
        for item in value:
            yield from _walk_keys(item)


class DealListProjectionTests(TestCase):
    def setUp(self):
        self.scenario = fund_scenario(APIClient(), prefix="ux1deal")
        self.sender = self.scenario.sender
        self.traveler = self.scenario.traveler
        self.deal = self.scenario.deal
        self.sender.full_name = "Samira Haddad"
        self.sender.phone = "+213555000101"
        self.sender.save(update_fields=["full_name", "phone"])
        self.traveler.full_name = "Yacine Bensalah"
        self.traveler.phone = "+213555000202"
        self.traveler.save(update_fields=["full_name", "phone"])
        self.sender_photo = give_photo(self.sender)
        self.traveler_photo = give_photo(self.traveler)
        self.request = self.scenario.delivery_request
        self.request.title = "Karim's clothes"
        self.request.category = "clothing"
        self.request.actual_weight_kg = Decimal("3.00")
        self.request.save(
            update_fields=["title", "category", "actual_weight_kg"]
        )

    def test_each_party_gets_the_other_party_and_the_parcel_card(self):
        sender_row = row_for(self.sender, self.deal.pk)
        self.assertEqual(sender_row["counterparty"]["id"], self.traveler.pk)
        self.assertEqual(sender_row["counterparty"]["name"], "Yacine")
        self.assertEqual(
            sender_row["counterparty"]["photo"]["version"],
            self.traveler_photo.version,
        )
        parcel = {
            "title": "Karim's clothes",
            "category": "clothing",
            "weight_kg": "3.00",
        }
        list_parcel = {**parcel, "item_photo_media_id": None}
        self.assertEqual(sender_row["parcel"], list_parcel)
        self.assertIs(sender_row["open_issue"], False)

        traveler_row = row_for(self.traveler, self.deal.pk)
        self.assertEqual(traveler_row["counterparty"]["id"], self.sender.pk)
        self.assertEqual(traveler_row["counterparty"]["name"], "Samira")
        self.assertEqual(
            traveler_row["counterparty"]["photo"]["version"],
            self.sender_photo.version,
        )
        self.assertEqual(traveler_row["parcel"], list_parcel)
        self.assertIs(traveler_row["open_issue"], False)

        sender_detail = detail_for(self.sender, self.deal.pk)
        self.assertEqual(sender_detail["counterparty"]["id"], self.traveler.pk)
        self.assertEqual(sender_detail["counterparty"]["name"], "Yacine")
        self.assertEqual(
            sender_detail["counterparty"]["photo"]["version"],
            self.traveler_photo.version,
        )
        self.assertEqual(sender_detail["parcel"], {**parcel, "products": []})
        self.assertIs(sender_detail["open_issue"], False)
        self.assertEqual(sender_detail["pickup_city"], sender_row["pickup_city"])
        self.assertEqual(sender_detail["delivery_city"], sender_row["delivery_city"])

        traveler_detail = detail_for(self.traveler, self.deal.pk)
        self.assertEqual(traveler_detail["counterparty"]["id"], self.sender.pk)
        self.assertEqual(traveler_detail["counterparty"]["name"], "Samira")
        self.assertEqual(
            traveler_detail["counterparty"]["photo"]["version"],
            self.sender_photo.version,
        )
        self.assertEqual(traveler_detail["parcel"], {**parcel, "products": []})
        self.assertIs(traveler_detail["open_issue"], False)

    def test_public_profile_id_is_published_only_while_visible(self):
        self.assertIsNone(detail_for(self.sender, self.deal.pk)["counterparty"]["public_profile_id"])
        profile = PublicProfile.objects.create(
            user=self.traveler,
            is_discoverable=True,
            consented_at=timezone.now(),
            consent_version="ux2",
        )
        self.assertEqual(
            detail_for(self.sender, self.deal.pk)["counterparty"]["public_profile_id"],
            str(profile.public_id),
        )
        activate_marketplace({"discovery": {"profiles_enabled": False}})
        self.assertIsNone(detail_for(self.sender, self.deal.pk)["counterparty"]["public_profile_id"])
        activate_marketplace({"discovery": {"profiles_enabled": True}})
        profile.is_discoverable = False
        profile.save(update_fields=["is_discoverable"])
        self.assertIsNone(detail_for(self.sender, self.deal.pk)["counterparty"]["public_profile_id"])

    def test_open_issue_follows_a_live_problem_and_back_when_closed(self):
        problem = ShipmentProblem.objects.create(
            deal=self.deal,
            reported_by=self.sender,
            reporter_role=ShipmentProblem.Role.SENDER,
            kind=ShipmentProblem.Kind.PARCEL_DELAYED,
            status=ShipmentProblem.Status.OPEN,
        )
        self.assertIs(row_for(self.sender, self.deal.pk)["open_issue"], True)
        self.assertIs(row_for(self.traveler, self.deal.pk)["open_issue"], True)
        self.assertIs(detail_for(self.sender, self.deal.pk)["open_issue"], True)
        self.assertIs(detail_for(self.traveler, self.deal.pk)["open_issue"], True)

        ShipmentProblem.objects.filter(pk=problem.pk).update(
            status=ShipmentProblem.Status.CLOSED,
            closed_by=self.scenario.admin,
            closed_at=timezone.now(),
            closed_reason="Reviewed by staff.",
        )
        self.assertIs(row_for(self.sender, self.deal.pk)["open_issue"], False)
        self.assertIs(detail_for(self.sender, self.deal.pk)["open_issue"], False)

    def test_open_issue_follows_an_active_dispute_and_back_when_resolved(self):
        dispute = Dispute.objects.create(
            deal=self.deal,
            opened_by=self.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            category=Dispute.Category.OTHER,
            reason_text="Something went wrong.",
        )
        self.assertIs(row_for(self.traveler, self.deal.pk)["open_issue"], True)
        self.assertIs(detail_for(self.traveler, self.deal.pk)["open_issue"], True)

        Dispute.objects.filter(pk=dispute.pk).update(
            status=Dispute.Status.UNDER_REVIEW
        )
        self.assertIs(row_for(self.sender, self.deal.pk)["open_issue"], True)
        self.assertIs(detail_for(self.sender, self.deal.pk)["open_issue"], True)

        Dispute.objects.filter(pk=dispute.pk).update(
            status=Dispute.Status.RESOLVED,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
            resolved_by=self.scenario.admin,
            resolved_at=timezone.now(),
        )
        self.assertIs(row_for(self.sender, self.deal.pk)["open_issue"], False)
        self.assertIs(detail_for(self.traveler, self.deal.pk)["open_issue"], False)

    def test_list_rows_carry_no_private_detail_on_either_side(self):
        record_recipient(self.scenario, **RECIPIENT)
        confirm_pickup(self.scenario)
        delivery_code = release_delivery_code(self.scenario)
        pickup_code = self.scenario.pickup_code
        self.assertTrue(pickup_code)

        pickup = self.request.pickup_location
        pickup.private_label = "12 Rue Privée"
        pickup.public_label = "12 Rue Publique"
        pickup.normalized_label = "normalized secret street"
        pickup.save(
            update_fields=["private_label", "public_label", "normalized_label"]
        )
        dropoff = self.request.delivery_location
        dropoff.private_label = "45 Avenue Secrète"
        dropoff.save(update_fields=["private_label"])

        ShipmentProblem.objects.create(
            deal=self.deal,
            reported_by=self.traveler,
            reporter_role=ShipmentProblem.Role.TRAVELER,
            kind=ShipmentProblem.Kind.PARCEL_DELAYED,
            note="Private problem prose 9911",
        )
        Dispute.objects.create(
            deal=self.deal,
            opened_by=self.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            category=Dispute.Category.OTHER,
            reason_text="Private dispute prose 9922",
        )

        sender_row = row_for(self.sender, self.deal.pk)
        traveler_row = row_for(self.traveler, self.deal.pk)
        sender_detail = detail_for(self.sender, self.deal.pk)
        traveler_detail = detail_for(self.traveler, self.deal.pk)
        self.assertEqual(sender_row["counterparty"]["id"], self.traveler.pk)
        self.assertEqual(sender_row["counterparty"]["name"], "Yacine")
        self.assertEqual(traveler_row["counterparty"]["id"], self.sender.pk)
        self.assertEqual(traveler_row["counterparty"]["name"], "Samira")
        self.assertEqual(sender_detail["counterparty"]["id"], self.traveler.pk)
        self.assertEqual(sender_detail["counterparty"]["name"], "Yacine")
        self.assertEqual(traveler_detail["counterparty"]["id"], self.sender.pk)
        self.assertEqual(traveler_detail["counterparty"]["name"], "Samira")
        self.assertIs(sender_row["open_issue"], True)
        self.assertIs(traveler_row["open_issue"], True)
        self.assertIs(sender_detail["open_issue"], True)
        self.assertIs(traveler_detail["open_issue"], True)

        rows = [sender_row, traveler_row]
        for row in rows:
            # `legs` comes straight from `funded_route(deal, viewer)["legs"]`,
            # which carries city-precision catalogue Place coords (never user Location coords).
            row_without_legs = {k: v for k, v in row.items() if k != "legs"}
            self.assertFalse(FORBIDDEN_KEYS & set(_walk_keys(row_without_legs)))
            for leg in row["legs"]:
                for end in (leg["origin"], leg["destination"]):
                    if end is not None and end["kind"] != "place":
                        self.assertFalse(
                            {"latitude", "longitude"} & set(end.keys())
                        )

        # The detail carries the recipient block on purpose; the sweep here is
        # the detail's new list-shaped keys, which must add nothing private.
        detail_projections = [
            {
                key: detail[key]
                for key in (
                    "pickup_city",
                    "delivery_city",
                    "counterparty",
                    "parcel",
                    "open_issue",
                )
            }
            for detail in (sender_detail, traveler_detail)
        ]
        for projection in detail_projections:
            self.assertFalse(FORBIDDEN_KEYS & set(_walk_keys(projection)))

        text = json.dumps(rows + detail_projections, default=str).lower()
        forbidden_values = [
            self.sender.email,
            self.traveler.email,
            self.sender.phone,
            self.traveler.phone,
            "Haddad",
            "Bensalah",
            RECIPIENT["full_name"],
            RECIPIENT["email"],
            RECIPIENT["phone"],
            RECIPIENT["delivery_note"],
            "12 Rue Privée",
            "12 Rue Publique",
            "normalized secret street",
            "45 Avenue Secrète",
            pickup_code,
            delivery_code,
            "Private problem prose 9911",
            "Private dispute prose 9922",
        ]
        for value in forbidden_values:
            self.assertNotIn(value.lower(), text)

    def test_list_row_countries_legs_photo_and_counterparty_trust(self):
        from datetime import datetime, timedelta

        from django.db import connection
        from django.test.utils import CaptureQueriesContext

        from apps.deals.models import Deal
        from apps.kyc.models import KycSubmission
        from apps.parcels.models import ParcelMedia
        from apps.ratings.models import Rating, RatingModeration
        from apps.trips.models import JourneyLeg

        media = ParcelMedia.objects.create(
            parcel=self.request,
            uploaded_by=self.sender,
            purpose=ParcelMedia.Purpose.ITEM_PHOTO,
            bucket="b",
            object_key=f"parcels/{self.request.pk}/item.jpg",
            content_type="image/jpeg",
            bytes=10,
        )
        leg = JourneyLeg.objects.get(journey_id=self.deal.journey_id)
        planned_depart = leg.depart_at
        new_depart = leg.depart_at + timedelta(hours=2)
        est_depart = leg.depart_at + timedelta(hours=3)
        JourneyLeg.objects.filter(pk=leg.pk).update(
            depart_at=new_depart, expected_depart_at=est_depart
        )

        # Unrevealed rating stays hidden; revealing both sides exposes it.
        other = fund_scenario(APIClient(), prefix="ux1rat")
        Deal.objects.filter(pk=other.deal.pk).update(
            status=Deal.Status.COMPLETED,
            rating_window_ends_at=timezone.now() + timedelta(days=7),
        )
        Deal.objects.filter(pk=other.deal.pk).update(traveler=self.traveler)
        r1 = Rating.objects.create(
            deal=other.deal,
            rater=other.sender,
            ratee=self.traveler,
            rater_role=Rating.RaterRole.SENDER,
            score=5,
            review_window_ends_at=timezone.now() + timedelta(days=7),
        )
        row = next(
            item
            for item in client_for(self.sender).get(reverse("deals-list")).json()["results"]
            if item["id"] == self.deal.pk
        )
        detail = client_for(self.sender).get(
            reverse("deals-detail", args=[self.deal.pk])
        ).json()
        self.assertEqual(row["pickup_country_code"], self.request.pickup_place.country_id)
        self.assertEqual(
            row["delivery_country_code"], self.request.delivery_place.country_id
        )
        self.assertEqual(row["parcel"]["item_photo_media_id"], media.pk)
        self.assertEqual(row["counterparty"]["completed_deliveries"], 1)
        self.assertEqual(row["counterparty"]["rating"]["state"], "new")
        self.assertIsNone(row["counterparty"]["rating"]["average"])
        self.assertTrue(row["counterparty"]["identity_verified"])
        [summary_leg] = row["legs"]
        [detail_leg] = detail["route"]["legs"]
        self.assertEqual(set(summary_leg.keys()), set(detail_leg.keys()))
        self.assertTrue(summary_leg["carries_parcel"])
        self.assertEqual(datetime.fromisoformat(summary_leg["depart_at"]), est_depart)
        self.assertEqual(datetime.fromisoformat(detail_leg["depart_at"]), planned_depart)

        # Without an expected estimate, depart_at falls back to the leg's current time.
        JourneyLeg.objects.filter(pk=leg.pk).update(expected_depart_at=None)
        summary_leg = next(
            item
            for item in client_for(self.sender).get(reverse("deals-list")).json()["results"]
            if item["id"] == self.deal.pk
        )["legs"][0]
        self.assertEqual(datetime.fromisoformat(summary_leg["depart_at"]), new_depart)
        JourneyLeg.objects.filter(pk=leg.pk).update(expected_depart_at=est_depart)

        # Both sides rated reveals the score; staff removal hides it again.
        Rating.objects.create(
            deal=other.deal,
            rater=self.traveler,
            ratee=other.sender,
            rater_role=Rating.RaterRole.TRAVELER,
            score=4,
            review_window_ends_at=timezone.now() + timedelta(days=7),
        )
        row = row_for(self.sender, self.deal.pk)
        self.assertEqual(row["counterparty"]["rating"], {"state": "rated", "average": 5.0, "count": 1})
        self.assertTrue(row["counterparty"]["identity_verified"])

        RatingModeration.objects.create(
            rating=r1,
            state=RatingModeration.State.REMOVED,
            decided_by=self.scenario.admin,
            decided_at=timezone.now(),
            reason="Removed",
        )
        row = row_for(self.sender, self.deal.pk)
        self.assertEqual(row["counterparty"]["rating"]["state"], "new")

        # Expired KYC flips verified off.
        KycSubmission.objects.filter(user=self.traveler).update(
            expires_at=timezone.now() - timedelta(days=1)
        )
        self.assertFalse(row_for(self.sender, self.deal.pk)["counterparty"]["identity_verified"])

        # Hidden parcel omits photo id; unfunded deal hides legs just like detail route.
        self.request.hidden_at = timezone.now()
        self.request.save(update_fields=["hidden_at"])
        hidden_row = row_for(self.sender, self.deal.pk)
        self.assertIsNone(hidden_row["parcel"]["item_photo_media_id"])
        saved_funded_at = self.deal.funded_at
        saved_floor = self.deal.funded_scheduled_arrival_floor_at
        Deal.objects.filter(pk=self.deal.pk).update(
            funded_at=None, funded_scheduled_arrival_floor_at=None
        )
        self.assertIsNone(detail_for(self.sender, self.deal.pk)["route"])
        self.assertIsNone(row_for(self.sender, self.deal.pk)["legs"])
        Deal.objects.filter(pk=self.deal.pk).update(
            funded_at=saved_funded_at,
            funded_scheduled_arrival_floor_at=saved_floor,
        )

        # Deleted account hides trust completely.
        self.traveler.is_active = False
        self.traveler.deleted_at = timezone.now()
        self.traveler.save(update_fields=["is_active", "deleted_at"])
        deleted = row_for(self.sender, self.deal.pk)
        self.assertIsNone(deleted["counterparty"]["rating"])
        self.assertEqual(deleted["counterparty"]["completed_deliveries"], 0)
        self.assertFalse(deleted["counterparty"]["identity_verified"])

        # Restore active traveler so both 1-row and 5-row checks run the trust/KYC batch queries.
        self.traveler.is_active = True
        self.traveler.deleted_at = None
        self.traveler.save(update_fields=["is_active", "deleted_at"])

        # Constant query count for 1 vs 5 rows.
        def measure():
            client = client_for(self.sender)
            client.get(reverse("deals-list"))
            with CaptureQueriesContext(connection) as captured:
                res = client.get(reverse("deals-list"))
            self.assertEqual(res.status_code, 200)
            return len(captured.captured_queries)

        one = measure()
        for idx in range(4):
            extra = fund_scenario(APIClient(), prefix=f"ux1q{idx}")
            Deal.objects.filter(pk=extra.deal.pk).update(sender=self.sender)
        self.assertEqual(measure(), one)
