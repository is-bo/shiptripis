"""UX phase 1: chat thread rows carry the viewer's side, parcel and cities.

The new fields are read from the rows the inbox already joins, so one more
thread never costs one more query; the privacy sweep checks they add no contact
detail, full surname or exact address.
"""

from __future__ import annotations

import json

import pytest

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import UserBlock
from apps.deals.recipient import set_recipient
from apps.discovery.models import PublicProfile
from apps.discovery.tests.support import activate_marketplace
from apps.finance.tests.factories import make_locality
from apps.parcels.models import DeliveryRequest

from .test_chat import _client, _funded_thread

pytestmark = pytest.mark.usefixtures("simulated_stripe")

RECIPIENT = {
    "full_name": "Amina Recipient",
    "email": "ux1-chat-recipient@example.invalid",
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


def _walk_keys(value):
    if isinstance(value, dict):
        for key, child in value.items():
            yield key
            yield from _walk_keys(child)
    elif isinstance(value, list):
        for item in value:
            yield from _walk_keys(item)


class ChatThreadProjectionTests(TestCase):
    def setUp(self):
        self.scenario, self.match = _funded_thread(self.client, "ux1chat")
        self.sender, self.traveler = self.scenario.sender, self.scenario.traveler
        self.sender.full_name = "Samira Haddad"
        self.sender.phone = "+213555000101"
        self.sender.save(update_fields=["full_name", "phone"])
        self.traveler.full_name = "Yacine Bensalah"
        self.traveler.phone = "+213555000202"
        self.traveler.save(update_fields=["full_name", "phone"])

        self.paris = make_locality("Paris", "48.8566", "2.3522", country_code="FR")
        self.lyon = make_locality("Lyon", "45.7640", "4.8357", country_code="FR")
        DeliveryRequest.objects.filter(
            pk=self.scenario.delivery_request.pk
        ).update(
            pickup_place=self.paris,
            delivery_place=self.lyon,
            title="Karim's clothes",
            category="clothing",
        )
        set_recipient(
            deal_id=self.scenario.deal.pk,
            actor_id=self.sender.pk,
            **RECIPIENT,
        )
        request = self.scenario.delivery_request
        pickup = request.pickup_location
        pickup.private_label = "12 Rue Privée"
        pickup.public_label = "12 Rue Publique"
        pickup.normalized_label = "normalized secret street"
        pickup.save(
            update_fields=["private_label", "public_label", "normalized_label"]
        )

    def rows_for(self, viewer) -> list[dict]:
        response = _client(viewer).get(reverse("chat-threads"))
        assert response.status_code == 200, response.data
        return response.data["results"]

    def row_for(self, viewer) -> dict:
        return next(
            row for row in self.rows_for(viewer) if row["match_id"] == self.match.pk
        )

    def test_each_party_gets_their_role_the_parcel_and_the_cities(self):
        sender_row = self.row_for(self.sender)
        self.assertEqual(sender_row["viewer_role"], "sender")
        self.assertEqual(
            sender_row["parcel"],
            {"title": "Karim's clothes", "category": "clothing"},
        )
        self.assertEqual(sender_row["pickup_city"], "Paris")
        self.assertEqual(sender_row["delivery_city"], "Lyon")

        traveler_row = self.row_for(self.traveler)
        self.assertEqual(traveler_row["viewer_role"], "traveler")
        self.assertEqual(traveler_row["parcel"], sender_row["parcel"])
        self.assertEqual(traveler_row["pickup_city"], "Paris")
        self.assertEqual(traveler_row["delivery_city"], "Lyon")

    def test_thread_rows_carry_no_private_detail_on_either_side(self):
        sender_row = self.row_for(self.sender)
        traveler_row = self.row_for(self.traveler)
        self.assertEqual(sender_row["counterparty_name"], "Yacine")
        self.assertEqual(traveler_row["counterparty_name"], "Samira")

        rows = [sender_row, traveler_row]
        for row in rows:
            self.assertFalse(FORBIDDEN_KEYS & set(_walk_keys(row)))

        text = json.dumps(rows).lower()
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
        ]
        for value in forbidden_values:
            self.assertNotIn(value.lower(), text)

    def test_the_profile_link_is_returned_only_while_the_profile_is_visible(self):
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])
        profile = PublicProfile.objects.create(
            user=self.traveler,
            is_discoverable=True,
            consented_at=timezone.now(),
        )
        self.assertEqual(
            self.row_for(self.sender)["counterparty_profile_id"],
            str(profile.public_id),
        )
        # The sender has no public profile, so the traveler gets no link.
        self.assertIsNone(self.row_for(self.traveler)["counterparty_profile_id"])
        activate_marketplace({"discovery": {"profiles_enabled": False}})
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])

    def test_the_profile_link_is_null_when_hidden_or_blocked(self):
        profile = PublicProfile.objects.create(
            user=self.traveler,
            is_discoverable=True,
            consented_at=timezone.now(),
        )
        PublicProfile.objects.filter(pk=profile.pk).update(
            hidden_at=timezone.now(), hidden_reason="test"
        )
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])
        PublicProfile.objects.filter(pk=profile.pk).update(
            hidden_at=None, is_discoverable=False
        )
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])
        PublicProfile.objects.filter(pk=profile.pk).update(is_discoverable=True)
        UserBlock.objects.create(blocker=self.traveler, blocked=self.sender)
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])
        self.assertIsNone(self.row_for(self.traveler)["counterparty_profile_id"])
        UserBlock.objects.all().delete()
        type(self.traveler).objects.filter(pk=self.traveler.pk).update(
            is_banned=True
        )
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])
        type(self.traveler).objects.filter(pk=self.traveler.pk).update(
            is_banned=False, deleted_at=timezone.now()
        )
        self.assertIsNone(self.row_for(self.sender)["counterparty_profile_id"])
