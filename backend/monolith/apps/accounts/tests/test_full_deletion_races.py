"""Full account deletion: real-thread concurrency races (TransactionTestCase)."""

from __future__ import annotations

import base64
import json
import threading
from datetime import timedelta
from unittest.mock import patch

import pytest
from django.core.cache import cache, caches
from django.db import connection
from django.test import TransactionTestCase, override_settings
from django.urls import reverse
from rest_framework.exceptions import PermissionDenied

from apps.accounts import deletion
from apps.accounts.deletion import (
    BLOCKER_DISPUTES,
    advance_leaving,
    confirm_leaving,
    delete_account,
)
from apps.accounts.models import AccountDeletionRequest, User
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.l10_world import DRIVE, AcceptanceWorld, api
from apps.deals.models import Deal
from apps.discovery.tests.support import STATIC_STORES
from apps.disputes.models import Dispute
from apps.matching import v1_services
from apps.matching.models import Offer
from apps.notifications.models import OutboundMessage
from apps.parcels.models import DeliveryRequest, ParcelCategory, ParcelRequest
from apps.trips.models import Journey
from apps.trips.services import publish_journey

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PASSWORD = "Correct-horse-42"

PAYOUT_KEYS = {
    "PAYOUT_DATA_KEYRING": json.dumps({"k1": base64.b64encode(b"e" * 32).decode()}),
    "PAYOUT_DATA_ACTIVE_KEY_ID": "k1",
    "PAYOUT_ACCOUNT_FINGERPRINT_KEY": base64.b64encode(b"f" * 32).decode(),
}


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class DeletionRaceTests(AcceptanceWorld, TransactionTestCase):
    """Real multi-threaded races against PostgreSQL row locks."""

    def setUp(self):
        cache.clear()
        if "catalogue" in caches:
            caches["catalogue"].clear()
        root, _ = ParcelCategory.objects.get_or_create(
            key="electronics",
            defaults={
                "active": True,
                "label_en": "Electronics",
                "label_fr": "Électronique",
                "label_ar": "إلكترونيات",
            },
        )
        ParcelCategory.objects.get_or_create(
            key="phones",
            defaults={
                "parent": root,
                "active": True,
                "label_en": "Phones",
                "label_fr": "Téléphones",
                "label_ar": "هواتف",
            },
        )
        seed_business_settings()
        self.build_acceptance_world()
        self.sender.set_password(PASSWORD)
        self.sender.save(update_fields=("password",))
        self.traveler.set_password(PASSWORD)
        self.traveler.save(update_fields=("password",))

    def test_race_confirm_against_posting_a_parcel(self):
        depart = self.now + timedelta(hours=6)
        payload = self.parcel_payload(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        barrier = threading.Barrier(2)
        results: dict[str, object] = {}

        def do_confirm():
            try:
                user = User.objects.get(pk=self.sender.pk)
                barrier.wait(10)
                results["confirm"] = delete_account(
                    user, password=PASSWORD, finish_open=True
                )
            except Exception as exc:  # noqa: BLE001
                results["confirm"] = exc
            finally:
                connection.close()

        def do_post():
            try:
                user = User.objects.get(pk=self.sender.pk)
                barrier.wait(10)
                resp = api(user).post(
                    reverse("parcels-delivery-v1-create"), payload, format="json"
                )
                results["post"] = (resp.status_code, resp.data)
            except Exception as exc:  # noqa: BLE001
                results["post"] = exc
            finally:
                connection.close()

        t1 = threading.Thread(target=do_confirm)
        t2 = threading.Thread(target=do_post)
        t1.start()
        t2.start()
        t1.join(30)
        t2.join(30)

        assert isinstance(results["confirm"], bool), results
        status_code, _body = results["post"]
        assert status_code in (201, 403), results
        self.sender.refresh_from_db()
        # Invariant: a deleted account NEVER leaves an open/unpaid parcel behind.
        if self.sender.deleted_at is not None:
            assert not ParcelRequest.objects.filter(sender=self.sender).exclude(
                status__in=("completed", "cancelled", "expired", "rejected")
            ).exists()

    def test_race_confirm_against_publishing_a_journey(self):
        depart = self.now + timedelta(hours=6)
        draft = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        barrier = threading.Barrier(2)
        results: dict[str, object] = {}

        def do_confirm():
            try:
                user = User.objects.get(pk=self.traveler.pk)
                barrier.wait(10)
                results["confirm"] = delete_account(
                    user, password=PASSWORD, finish_open=True
                )
            except Exception as exc:  # noqa: BLE001
                results["confirm"] = exc
            finally:
                connection.close()

        def do_publish():
            try:
                user = User.objects.get(pk=self.traveler.pk)
                trip = Journey.objects.get(pk=draft.pk)
                barrier.wait(10)
                publish_journey(journey=trip, actor=user)
                results["publish"] = "published"
            except Exception as exc:  # noqa: BLE001
                results["publish"] = exc
            finally:
                connection.close()

        t1 = threading.Thread(target=do_confirm)
        t2 = threading.Thread(target=do_publish)
        t1.start()
        t2.start()
        t1.join(30)
        t2.join(30)

        assert isinstance(results["confirm"], bool), results
        pub = results["publish"]
        assert pub == "published" or isinstance(pub, PermissionDenied) or getattr(pub, "code", "") == "account_inactive", results
        self.traveler.refresh_from_db()
        # Invariant: a deleted traveler NEVER leaves an active published trip behind.
        if self.traveler.deleted_at is not None:
            assert not Journey.objects.filter(
                traveler=self.traveler, status__in=("pending_verification", "active", "in_progress")
            ).exists()

    def test_race_confirm_against_accepting_an_offer(self):
        depart = self.now + timedelta(hours=6)
        journey = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        self.publish(journey)
        leg = journey.legs.get()
        parcel = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        self.pay_deposit(parcel)
        offer_id = self.propose(parcel, journey, leg, leg)["id"]

        barrier = threading.Barrier(2)
        results: dict[str, object] = {}

        def do_confirm():
            try:
                user = User.objects.get(pk=self.traveler.pk)
                barrier.wait(10)
                results["confirm"] = delete_account(
                    user, password=PASSWORD, finish_open=True
                )
            except Exception as exc:  # noqa: BLE001
                results["confirm"] = exc
            finally:
                connection.close()

        def do_accept():
            try:
                user = User.objects.get(pk=self.traveler.pk)
                offer = Offer.objects.get(pk=offer_id)
                barrier.wait(10)
                accepted = v1_services.accept_offer(pending_offer=offer, actor=user)
                results["accept"] = ("accepted", accepted.deal.pk)
            except Exception as exc:  # noqa: BLE001
                results["accept"] = exc
            finally:
                connection.close()

        t1 = threading.Thread(target=do_confirm)
        t2 = threading.Thread(target=do_accept)
        t1.start()
        t2.start()
        t1.join(30)
        t2.join(30)

        assert isinstance(results["confirm"], bool), results
        self.traveler.refresh_from_db()
        open_deals = Deal.objects.filter(traveler=self.traveler).exclude(
            status__in=("completed", "cancelled", "expired", "refunded", "partially_refunded", "payment_failed")
        )
        # Invariant: either acceptance won and the traveler stayed limited (not erased),
        # or deletion won and no open deal exists on the erased traveler.
        if open_deals.exists():
            assert self.traveler.deleted_at is None
            assert self.traveler.deletion_confirmed_at is not None
        else:
            assert self.traveler.deleted_at is not None

    def test_race_two_advances_at_once_erase_once_with_one_completion_email(self):
        member = User.objects.create_user(
            username="race-adv@example.com",
            email="race-adv@example.com",
            password=PASSWORD,
            full_name="Race Advance",
            preferred_language="en",
        )
        confirm_leaving(member, blockers=())
        req = AccountDeletionRequest.objects.get(user=member)

        barrier = threading.Barrier(2)
        answers: list[object] = []

        def run():
            try:
                barrier.wait(10)
                answers.append(advance_leaving(member.pk, notify_completion=True))
            except Exception as exc:  # noqa: BLE001
                answers.append(exc)
            finally:
                connection.close()

        threads = [threading.Thread(target=run) for _ in range(2)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(30)

        assert answers == [True, True], answers
        member.refresh_from_db()
        assert member.deleted_at is not None
        assert AccountDeletionRequest.objects.filter(user=member).count() == 1
        assert (
            AccountDeletionRequest.objects.get(user=member).status
            == AccountDeletionRequest.Status.COMPLETED
        )
        assert (
            OutboundMessage.objects.filter(key=f"account_deleted:{req.reference}").count()
            == 1
        )

    def test_race_new_dispute_between_blocker_read_and_erase_lock_aborts_erasure(self):
        depart = self.now + timedelta(hours=6)
        journey = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        self.publish(journey)
        leg = journey.legs.get()
        parcel = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        self.pay_deposit(parcel)
        deal = self.accept(self.propose(parcel, journey, leg, leg))
        self.pay_balance(deal)
        # Close deal & parcel so blockers_for(sender) is empty at the first read.
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
        ParcelRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.COMPLETED)
        DeliveryRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.COMPLETED)

        confirm_leaving(self.sender, blockers=())
        real_blockers_for = deletion.blockers_for
        first_read_done = threading.Event()
        dispute_committed = threading.Event()
        calls = {"n": 0}

        def hooked_blockers_for(user):
            res = real_blockers_for(user)
            calls["n"] += 1
            if calls["n"] == 1:
                first_read_done.set()
                assert dispute_committed.wait(10)
            return res

        result: dict[str, object] = {}

        def do_advance():
            try:
                with patch.object(deletion, "blockers_for", side_effect=hooked_blockers_for):
                    result["erased"] = advance_leaving(self.sender.pk, notify_completion=True)
            except Exception as exc:  # noqa: BLE001
                result["erased"] = exc
            finally:
                connection.close()

        def open_dispute():
            try:
                assert first_read_done.wait(10)
                Dispute.objects.create(
                    deal_id=deal.pk,
                    opened_by_id=self.traveler.pk,
                    opened_by_role=Dispute.OpenedByRole.TRAVELER,
                    status=Dispute.Status.OPEN,
                    category=Dispute.Category.OTHER,
                    reason_text="Opened right before erase lock",
                )
            finally:
                dispute_committed.set()
                connection.close()

        t1 = threading.Thread(target=do_advance)
        t2 = threading.Thread(target=open_dispute)
        t1.start()
        t2.start()
        t1.join(30)
        t2.join(30)

        assert result["erased"] is False, result
        assert calls["n"] == 2
        self.sender.refresh_from_db()
        assert self.sender.deleted_at is None
        req = AccountDeletionRequest.objects.get(user=self.sender)
        assert req.status == AccountDeletionRequest.Status.OPEN
        assert req.blockers == [BLOCKER_DISPUTES]
        assert not OutboundMessage.objects.filter(context__event="account_deleted").exists()
