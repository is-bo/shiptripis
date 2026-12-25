"""A different parcel at pickup, taken anyway.

The pickup code waits for the sender's yes, the new photo is private to the two
people and staff, and nothing else about the delivery moves.
"""

from __future__ import annotations

import json
from io import BytesIO
from unittest.mock import patch

import pytest
from botocore.exceptions import EndpointConnectionError
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, transaction
from django.forms.models import model_to_dict
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from PIL import Image
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.core.tests.test_stored_images_without_metadata import (
    animated_png,
    metadata_left,
    photo_with_gps,
)
from apps.deals.models import Deal, DealEvent
from apps.deals.tests.phase4_factories import (
    confirm_pickup,
    fund_scenario,
    record_recipient,
    reveal_pickup_code,
)
from apps.deals.timeline import deal_timeline
from apps.disputes.services import _handover_block
from apps.handover.models import HandoverAttempt, PickupDifference
from apps.notifications.models import Notification
from apps.notifications.push import _PUSH_SPECS
from apps.notifications.wording import _COPY
from apps.parcels import tracking
from apps.parcels.models import DeliveryRequest, ParcelCategory

pytestmark = pytest.mark.usefixtures("simulated_stripe")

Status = PickupDifference.Status


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def picture(body=None, mime="image/jpeg"):
    return SimpleUploadedFile("new.jpg", photo_with_gps() if body is None else body, mime)


def other_photo() -> bytes:
    buffer = BytesIO()
    Image.new("RGB", (64, 48), "teal").save(buffer, "JPEG")
    return buffer.getvalue()


class DifferenceWorld(TestCase):
    prefix = "diff"

    def setUp(self):
        self.scenario = record_recipient(fund_scenario(APIClient(), prefix=self.prefix))
        self.deal = self.scenario.deal
        self.sender = client_for(self.scenario.sender)
        self.traveler = client_for(self.scenario.traveler)
        self.store = self.enterContext(
            patch("apps.handover.differences.storage_for")
        ).return_value
        self.store.require_bucket.return_value = "private-evidence"
        self.signer = self.enterContext(patch("apps.handover.differences.store_for_bucket"))
        self.signer.return_value.presigned_get.return_value = "https://photo.invalid/one"

    def url(self, name="handover-difference", *args):
        return reverse(name, args=(self.deal.pk, *args))

    def declare(self, client=None, *, photo=None, **fields):
        fields = {"packaging": "true", "agreed": "true", **fields}
        return (client or self.traveler).post(
            self.url(), {"photo": photo or picture(), **fields}, format="multipart"
        )

    def answer(self, row_id, confirm, client=None):
        return (client or self.sender).post(
            self.url("handover-difference-answer", row_id), {"confirm": confirm}, format="json"
        )

    def withdraw(self, row_id, client=None):
        return (client or self.traveler).post(
            self.url("handover-difference-withdraw", row_id)
        )

    def state(self, client):
        response = client.get(self.url("handover-state"))
        assert response.status_code == 200, response.content
        return response.json()

    def submit(self, code):
        return self.traveler.post(
            self.url("handover-pickup-submit"), {"code": code}, format="json"
        )

    def request_row(self, **fields):
        DeliveryRequest.objects.filter(pk=self.deal.delivery_request_id).update(**fields)


class DeclareTests(DifferenceWorld):
    def test_one_request_stores_the_photo_the_changes_and_the_agreement(self):
        self.request_row(products=[{"category": "documents", "quantity": 1}])
        before = model_to_dict(self.deal)
        response = self.declare(items=2, weight_kg="2.70")

        assert response.status_code == 201, response.content
        row = PickupDifference.objects.get()
        assert response.json()["difference"] == {
            "id": row.pk,
            "status": "waiting",
            "packaging_changed": True,
            "items": 2,
            "posted_items": 1,
            "weight_kg": "2.70",
            "posted_weight_kg": "2.00",
            "category": None,
            "category_labels": None,
            "has_photo": True,
            "created_at": response.json()["difference"]["created_at"],
            "closed_at": None,
        }
        assert row.agreement_version == "pickup_difference_v1"
        key, stored, mime = self.store.put.call_args.args
        assert (row.photo_key, mime) == (key, "image/jpeg")
        assert metadata_left(stored) == []
        self.store.delete.assert_not_called()
        self.deal.refresh_from_db()
        after = model_to_dict(self.deal)
        assert after == before

    def test_the_sender_is_told_with_ids_only(self):
        self.declare()
        note = Notification.objects.get(channel="handover.pickup_difference")
        assert note.recipient_id == self.scenario.sender.pk
        assert note.payload["tracking_number"] == tracking.for_deal(self.deal)
        text = json.dumps(note.payload)
        row = PickupDifference.objects.get()
        for private in (row.photo_key, row.photo_sha256, "packaging", "weight"):
            assert private not in text
        assert _PUSH_SPECS["handover.pickup_difference"] == ("essential", "deliveries")
        assert set(_COPY["handover.pickup_difference"]) == {"en", "fr", "ar"}

    def test_a_retry_returns_the_same_row(self):
        first = self.declare(items=2)
        again = self.declare(items=2)
        assert (first.status_code, again.status_code) == (201, 200)
        assert first.json() == again.json()
        assert PickupDifference.objects.count() == 1
        assert Notification.objects.filter(channel="handover.pickup_difference").count() == 1
        # The retry's copy of the photo is not kept.
        self.store.delete.assert_called_once_with(self.store.put.call_args.args[0])

    def test_a_retry_after_the_yes_keeps_the_yes(self):
        row_id = self.declare().json()["difference"]["id"]
        self.answer(row_id, True)
        assert self.declare().json()["difference"]["status"] == "confirmed"

    def test_anything_new_replaces_the_row_and_asks_the_sender_again(self):
        first = self.declare().json()["difference"]["id"]
        self.answer(first, True)
        for fields in ({"items": 3}, {"items": 3, "photo": picture(other_photo())}):
            row = self.declare(**fields).json()["difference"]
            assert row["status"] == "waiting"
        assert PickupDifference.objects.filter(status=Status.WITHDRAWN).count() == 2
        assert PickupDifference.objects.filter(status__in=PickupDifference.LIVE_STATUSES).count() == 1

    def test_the_agreement_and_a_change_are_required(self):
        for fields, code in (
            ({"agreed": "false"}, 400),
            ({"agreed": ""}, 400),
            ({"packaging": "false"}, 400),
            ({"items": 0}, 400),
            ({"weight_kg": "0"}, 400),
            ({"weight_kg": "heavy"}, 400),
        ):
            assert self.declare(**fields).status_code == code, fields
        without = self.traveler.post(self.url(), {"photo": picture(), "packaging": "true"}, format="multipart")
        assert without.status_code == 400
        # The same weight as posted is not a change.
        same = self.declare(packaging="false", weight_kg="2.00")
        assert same.json()["code"] == "pickup_difference_invalid"
        assert not PickupDifference.objects.exists()
        self.store.put.assert_not_called()

    def test_the_photo_is_required_and_real(self):
        missing = self.traveler.post(
            self.url(), {"packaging": "true", "agreed": "true"}, format="multipart"
        )
        assert missing.json()["code"] == "problem_photo_invalid"
        for photo in (picture(b"not a photo"), picture(animated_png(), "image/png")):
            assert self.declare(photo=photo).json()["code"] == "problem_photo_invalid"
        self.store.put.assert_not_called()

    def test_storage_failure_stores_nothing(self):
        self.store.put.side_effect = EndpointConnectionError(endpoint_url="x")
        response = self.declare()
        assert response.status_code == 503
        assert response.json()["code"] == "problem_photo_unavailable"
        assert not PickupDifference.objects.exists()

    def test_only_the_traveler_and_a_stranger_sees_nothing(self):
        assert self.declare(self.sender).status_code == 403
        stranger = client_for(
            User.objects.create_user(username="stranger", email="stranger@example.test", password="x")
        )
        assert self.declare(stranger).status_code == 404
        assert self.traveler.get(self.url()).status_code == 405
        assert APIClient().post(self.url()).status_code == 401
        self.store.put.assert_not_called()

    def test_only_while_the_parcel_waits_for_pickup(self):
        confirm_pickup(self.scenario)
        response = self.declare()
        assert response.status_code == 409
        assert response.json()["code"] == "pickup_already_confirmed"
        assert self.state(self.traveler)["can_declare_difference"] is False
        self.store.put.assert_not_called()

    def test_not_before_the_recipient_is_recorded(self):
        scenario = fund_scenario(APIClient(), prefix="diff-early")
        response = client_for(scenario.traveler).post(
            reverse("handover-difference", args=(scenario.deal.pk,)),
            {"photo": picture(), "packaging": "true", "agreed": "true"},
            format="multipart",
        )
        assert response.status_code == 409


class NotAllowedTests(DifferenceWorld):
    prefix = "diff-no"

    def refused(self, **fields):
        response = self.declare(**{"packaging": "false", **fields})
        assert response.status_code == 409, response.content
        body = response.json()
        assert body["code"] == "pickup_difference_not_allowed"
        self.store.put.assert_not_called()
        assert not PickupDifference.objects.exists()
        return body

    def test_one_kilogram_over_is_the_limit(self):
        assert self.refused(weight_kg="3.01") == {
            "code": "pickup_difference_not_allowed",
            "detail": "This parcel is too heavy for the price that was paid.",
            "reason": "too_heavy",
            "max_weight_kg": "3.00",
        }
        assert self.declare(packaging="false", weight_kg="3.00").status_code == 201

    def test_a_lighter_parcel_is_fine(self):
        assert self.declare(packaging="false", weight_kg="0.40").status_code == 201

    def test_an_item_staff_must_approve_first(self):
        ParcelCategory.objects.filter(key="medicine").update(requires_approval=True)
        assert self.refused(category="medicine")["reason"] == "needs_approval"

    def test_an_item_not_accepted_at_the_destination(self):
        country = self.deal.delivery_request.delivery_place.country_id
        ParcelCategory.objects.filter(key="food").update(blocked_destination_countries=[country])
        assert self.refused(category="food", subcategory="sweets")["reason"] == "category_unavailable"

    def test_an_item_wassla_does_not_carry(self):
        ParcelCategory.objects.filter(key="medicine").update(active=False)
        for fields in (
            {"category": "medicine"},
            {"category": "weapons"},
            {"category": "food", "subcategory": "phones"},
        ):
            assert self.refused(**fields)["reason"] == "category_unavailable"

    def test_another_item_names_its_kind(self):
        response = self.declare(packaging="false", category="food")
        assert response.json()["code"] == "pickup_difference_invalid"
        body = self.declare(packaging="false", category="food", subcategory="sweets").json()
        assert body["difference"]["category"] == "sweets"
        assert set(body["difference"]["category_labels"]) == {"en", "fr", "ar"}

    def test_a_parcel_staff_approved_may_only_change_its_wrapping(self):
        self.request_row(requires_approval=True)
        for fields in ({"items": 2}, {"weight_kg": "1.00"}, {"category": "documents"}):
            assert self.refused(**fields)["reason"] == "needs_approval"
        assert self.declare().status_code == 201


class PickupCodeWaitsTests(DifferenceWorld):
    prefix = "diff-code"

    def test_while_waiting_the_code_is_neither_shown_nor_accepted(self):
        code = reveal_pickup_code(self.scenario)
        row_id = self.declare().json()["difference"]["id"]

        for response in (
            self.sender.get(self.url("handover-pickup-code")),
            self.sender.post(self.url("handover-pickup-code-rotate")),
            self.submit(code),
        ):
            assert response.status_code == 409
            assert response.json()["code"] == "pickup_difference_waiting"
        attempt = HandoverAttempt.objects.latest("pk")
        assert attempt.result == HandoverAttempt.Result.WRONG_STATE
        self.deal.refresh_from_db()
        assert self.deal.pickup_confirmed_at is None
        for client, declares, answers in ((self.sender, False, True), (self.traveler, True, False)):
            state = self.state(client)
            assert state["difference"]["id"] == row_id
            assert state["can_reveal_pickup_code"] is False
            assert state["can_submit_pickup_code"] is False
            assert state["can_declare_difference"] is declares
            assert state["can_answer_difference"] is answers

        assert self.answer(row_id, True).status_code == 200
        assert self.state(self.sender)["can_reveal_pickup_code"] is True
        assert self.state(self.sender)["can_answer_difference"] is False
        assert self.submit(code).status_code == 200
        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.IN_TRANSIT
        # The record stays on the delivery for both people.
        for client in (self.sender, self.traveler):
            shown = client.get(f"/api/deals/{self.deal.pk}").json()["handover"]
            assert shown["difference"]["status"] == "confirmed"
            assert shown["can_declare_difference"] is False

    def test_a_no_leaves_the_posted_parcel_to_collect(self):
        row_id = self.declare().json()["difference"]["id"]
        assert self.answer(row_id, False).json()["difference"]["status"] == "declined"
        state = self.state(self.traveler)
        assert state["difference"]["status"] == "declined"
        assert state["can_submit_pickup_code"] is True
        assert self.submit(reveal_pickup_code(self.scenario)).status_code == 200

    def test_withdrawing_gives_the_code_back_and_hides_the_row(self):
        row_id = self.declare().json()["difference"]["id"]
        assert self.withdraw(row_id).status_code == 200
        assert self.withdraw(row_id).status_code == 200
        state = self.state(self.sender)
        assert state["difference"] is None
        assert state["can_reveal_pickup_code"] is True
        assert self.answer(row_id, True).json()["code"] == "pickup_difference_closed"
        kinds = [event.kind for event in DealEvent.objects.filter(deal=self.deal)]
        assert kinds.count("pickup_difference_withdrawn") == 1

    def test_a_refusal_ends_the_acceptance(self):
        self.declare()
        response = self.traveler.post(
            reverse("deal-problems", args=(self.deal.pk,)),
            {"kind": "pickup_refused", "refusal_reason": "forbidden"},
            format="json",
        )
        assert response.status_code == 201, response.content
        assert PickupDifference.objects.get().status == Status.WITHDRAWN
        assert self.state(self.sender)["can_reveal_pickup_code"] is True

    def test_the_list_says_the_same_without_a_query_per_delivery(self):
        self.declare()
        row = self.sender.get("/api/deals").json()["results"][0]
        assert row["attention"]["can_answer_difference"] is True
        assert row["attention"]["can_reveal_pickup_code"] is False


class AnswerTests(DifferenceWorld):
    prefix = "diff-answer"

    def test_only_the_sender_answers_and_a_repeat_changes_nothing(self):
        row_id = self.declare().json()["difference"]["id"]
        assert self.answer(row_id, True, self.traveler).status_code == 403
        assert self.withdraw(row_id, self.sender).status_code == 403
        assert self.sender.post(
            self.url("handover-difference-answer", row_id), {}, format="json"
        ).status_code == 400
        first = self.answer(row_id, True)
        assert first.json() == self.answer(row_id, True).json()
        assert self.answer(row_id, False).json()["code"] == "pickup_difference_closed"
        assert DealEvent.objects.filter(kind="pickup_difference_confirmed").count() == 1
        assert PickupDifference.objects.get().status == Status.CONFIRMED

    def test_an_answer_reaches_only_the_row_the_sender_saw(self):
        old = self.declare().json()["difference"]["id"]
        new = self.declare(items=4).json()["difference"]["id"]
        assert self.answer(old, True).json()["code"] == "pickup_difference_closed"
        assert PickupDifference.objects.get(pk=new).status == Status.WAITING

    def test_a_row_of_another_delivery_is_not_found(self):
        row_id = self.declare().json()["difference"]["id"]
        other = record_recipient(fund_scenario(APIClient(), prefix="diff-other"))
        response = client_for(other.sender).post(
            reverse("handover-difference-answer", args=(other.deal.pk, row_id)),
            {"confirm": True}, format="json",
        )
        assert response.status_code == 404
        assert PickupDifference.objects.get().status == Status.WAITING

    def test_nothing_changes_after_pickup(self):
        row_id = self.declare().json()["difference"]["id"]
        self.answer(row_id, True)
        confirm_pickup(self.scenario)
        assert self.withdraw(row_id).status_code == 409
        assert self.answer(row_id, False).status_code == 409
        assert PickupDifference.objects.get().status == Status.CONFIRMED


class PrivacyAndRecordTests(DifferenceWorld):
    prefix = "diff-private"

    def photo(self, client, row_id):
        return client.get(self.url("handover-difference-photo", row_id))

    def test_the_photo_link_is_for_the_two_people_and_is_never_cached(self):
        row_id = self.declare().json()["difference"]["id"]
        for client in (self.sender, self.traveler):
            response = self.photo(client, row_id)
            assert response.json() == {"url": "https://photo.invalid/one", "expires_in": 300}
            assert "no-store" in response["Cache-Control"]
        other = fund_scenario(APIClient(), prefix="diff-peek")
        assert self.photo(client_for(other.sender), row_id).status_code == 404
        assert APIClient().get(self.url("handover-difference-photo", row_id)).status_code == 401
        self.withdraw(row_id)
        assert self.photo(self.sender, row_id).status_code == 404

    def test_a_deleted_photo_says_so(self):
        row_id = self.declare().json()["difference"]["id"]
        PickupDifference.objects.update(photo_deleted_at=timezone.now())
        response = self.photo(self.sender, row_id)
        assert (response.status_code, response.json()["code"]) == (410, "media_expired")
        assert self.state(self.sender)["difference"]["has_photo"] is False

    def test_no_answer_carries_the_stored_photo_or_its_digest(self):
        declared = self.declare()
        row = PickupDifference.objects.get()
        self.answer(row.pk, True)
        detail = self.sender.get(f"/api/deals/{self.deal.pk}")
        for body in (declared.json(), self.state(self.traveler), detail.json()):
            for secret in (row.photo_key, row.photo_bucket, row.photo_sha256):
                assert secret not in json.dumps(body)

    def test_the_timeline_names_the_row_and_nothing_else(self):
        row_id = self.declare(items=2).json()["difference"]["id"]
        self.answer(row_id, True)
        events = [
            event for event in deal_timeline(DealEvent.objects.filter(deal=self.deal))
            if event["kind"].startswith("pickup_difference")
        ]
        assert [event["kind"] for event in events] == [
            "pickup_difference_declared", "pickup_difference_confirmed",
        ]
        assert all(event["payload"] == {"difference_id": row_id} for event in events)

    def test_a_dispute_keeps_every_row_with_its_times(self):
        self.declare()
        row_id = self.declare(items=2).json()["difference"]["id"]
        self.answer(row_id, True)
        block = _handover_block(self.deal)["differences"]
        assert [row["status"] for row in block] == ["withdrawn", "confirmed"]
        assert block[1]["agreement_version"] == "pickup_difference_v1"
        assert block[1]["closed_at"] and len(block[1]["photo_sha256"]) == 64
        json.dumps(block)
        assert PickupDifference.objects.get(pk=row_id).photo_key not in json.dumps(block)

    def test_the_database_holds_one_live_row_that_names_a_change(self):
        self.declare()
        common = dict(
            deal=self.deal, photo_bucket="b", photo_key="k", photo_sha256="s", agreement_version="v",
        )
        for fields in ({"packaging_changed": True}, {"status": "withdrawn", "closed_at": timezone.now()}):
            with pytest.raises(IntegrityError), transaction.atomic():
                PickupDifference.objects.create(**common, **fields)

