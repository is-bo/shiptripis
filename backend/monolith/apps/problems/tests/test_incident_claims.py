"""Incident intake is independent of delivery, handover and financial decisions."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Event

import pytest
from django.db import transaction
from django.test import TestCase, TransactionTestCase
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.disputes.services import can_open_dispute, open_dispute, resolve_dispute
from apps.finance.models import PaymentRefund, Payout
from apps.handover.models import DealHandoverCode
from apps.notifications.models import Notification
from apps.problems.models import ShipmentProblem
from apps.problems.services import ProblemError, close_problem, report_problem

from .test_l9a_problems import ProblemWorld, deal_row

pytestmark = pytest.mark.usefixtures("simulated_stripe")
Kind = ShipmentProblem.Kind


class IncidentTests(ProblemWorld, TestCase):
    def setUp(self):
        self.build_problem_world()
        self.url = reverse("deal-problems", args=[self.deal.pk])

    def money_and_codes(self):
        return (
            deal_row(self.deal),
            list(Payout.objects.filter(deal=self.deal).values()),
            list(PaymentRefund.objects.values()),
            list(DealHandoverCode.objects.filter(deal=self.deal).values()),
            list(Dispute.objects.filter(deal=self.deal).values()),
        )

    def pickup(self):
        Deal.objects.filter(pk=self.deal.pk).update(
            status=Deal.Status.PICKED_UP, pickup_confirmed_at=timezone.now()
        )

    def claim(self, amount, *, kind=Kind.PARCEL_LOST, client=None):
        return (client or self.sender_client).post(
            self.url, {"kind": kind, "claim_eur_cents": amount}, format="json"
        )

    def test_refusal_requires_the_traveler_a_reason_and_pending_pickup(self):
        before = self.money_and_codes()
        assert (
            Kind.PICKUP_REFUSED in self.read(self.traveler_client)["reportable_kinds"]
        )
        assert (
            Kind.PICKUP_REFUSED not in self.read(self.sender_client)["reportable_kinds"]
        )
        assert (
            self.report(self.sender_client, Kind.PICKUP_REFUSED, "Issue").status_code
            == 403
        )
        assert (
            self.report(self.traveler_client, Kind.PICKUP_REFUSED, "   ").status_code
            == 400
        )
        for status in [201, 200]:
            response = self.report(
                self.traveler_client, Kind.PICKUP_REFUSED, "Contents differ"
            )
            assert response.status_code == status, response.data
            row = response.data["problem"]
            assert (
                row["stage"] == "before_pickup"
                and row["escalated"]
                and row["created_at"]
            )
        assert (
            Kind.PICKUP_REFUSED
            not in self.read(self.traveler_client)["reportable_kinds"]
        )
        assert (
            self.report(
                self.traveler_client, Kind.PICKUP_REFUSED, "Changed"
            ).status_code
            == 409
        )
        notice = Notification.objects.get(channel="deal.problem_reported")
        assert notice.recipient_id == self.sender.pk and "Contents differ" not in str(
            notice.payload
        )
        assert self.money_and_codes() == before

    def test_pickup_closes_refusal_and_opens_incident_reporting(self):
        assert self.report(self.sender_client, Kind.PARCEL_LOST).status_code == 409
        assert self.claim(50, kind=Kind.PARCEL_DAMAGED).status_code == 400
        self.pickup()
        before = self.money_and_codes()
        assert (
            self.report(
                self.traveler_client, Kind.PICKUP_REFUSED, "Too late"
            ).status_code
            == 409
        )
        for kind in ShipmentProblem.INCIDENT_KINDS:
            response = self.report(self.traveler_client, kind)
            assert response.status_code == 201, response.data
            assert response.data["problem"]["stage"] == "in_transit"
            assert response.data["problem"]["escalated"]
        assert self.money_and_codes() == before

    def test_value_is_private_audited_and_never_a_refund(self):
        self.pickup()
        before = self.money_and_codes()
        assert self.read(self.traveler_client)["claimable_kinds"] == []
        assert self.claim(3500, client=self.traveler_client).status_code == 400
        for amount in (False, 0, -1, 1.5, "150", 2**63):
            assert self.claim(amount).status_code == 400
        assert self.claim(100, kind=Kind.PARCEL_DELAYED).status_code == 400
        for state in [201, 200]:
            assert self.claim(3555).status_code == state
        assert self.claim(100).status_code == 409
        problem = ShipmentProblem.objects.get()
        assert problem.claim_outcome == "pending"
        assert self.read(self.traveler_client)["results"][0]["claim_eur_cents"] is None
        assert (
            "claim_eur_cents"
            not in Notification.objects.get(channel="deal.problem_reported").payload
        )
        ops = self.staff_user("incident-ops@example.com", "ops")
        with pytest.raises(ProblemError) as refused:
            close_problem(problem_id=problem.pk, actor=ops, reason="Missing decision")
        assert refused.value.code == "claim_outcome_required"
        close_problem(
            problem_id=problem.pk,
            actor=ops,
            reason="Statement recorded",
            claim_outcome="recorded",
        )
        entry = AdminAuditLog.objects.get(action="problem.closed")
        assert (
            entry.after["claim_eur_cents"] == 3555
            and entry.after["claim_outcome"] == "recorded"
        )
        row = self.read(self.sender_client)["results"][0]
        assert row["claim_eur_cents"] == 3555 and row["claim_outcome"] == "recorded"
        assert self.money_and_codes() == before

    def _disputed_parcel(self, *, delivered):
        self.pickup()
        if delivered:
            now = timezone.now()
            Deal.objects.filter(pk=self.deal.pk).update(
                status=Deal.Status.DELIVERY_CONFIRMED,
                delivery_code_available_at=now, delivery_code_released_at=now,
                delivery_confirmed_at=now, protection_ends_at=now + timedelta(hours=2),
            )
        dispute = open_dispute(
            deal_id=self.deal.pk, actor_id=self.sender.pk, category="damaged",
            reason_text="The parcel was damaged.",
        )
        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.DISPUTED
        return dispute

    def _assert_claim_without_settlement(self, kind):
        before = self.money_and_codes()
        assert not can_open_dispute(deal=self.deal, viewer_id=self.sender.pk)
        assert kind in self.read(self.sender_client)["claimable_kinds"]
        assert kind not in self.read(self.traveler_client)["claimable_kinds"]
        assert self.claim(1234, kind=kind).status_code == 201
        assert self.money_and_codes() == before

    def test_open_dispute_allows_delivery_incident(self):
        self._disputed_parcel(delivered=True)
        self._assert_claim_without_settlement(Kind.PARCEL_DAMAGED)

    def test_resolved_dispute_preserves_incident_deadline(self):
        dispute = self._disputed_parcel(delivered=True)
        staff = self.staff_user("decision@example.test", "finance")
        resolve_dispute(
            dispute_id=dispute.pk, admin_actor_id=staff.pk,
            resolution="full_sender_refund", note="Return the delivery fee.",
        )
        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.REFUNDED
        self._assert_claim_without_settlement(Kind.PARCEL_STOLEN)
        Deal.objects.filter(pk=self.deal.pk).update(protection_ends_at=timezone.now())
        assert self.read(self.sender_client)["claimable_kinds"] == []
        assert self.claim(200, kind=Kind.PARCEL_SEIZED).status_code == 400

    def test_dispute_during_carriage_allows_loss_claim(self):
        self._disputed_parcel(delivered=False)
        self._assert_claim_without_settlement(Kind.PARCEL_LOST)
        assert ShipmentProblem.objects.get().stage == "in_transit"

    def test_post_delivery_reports_end_at_the_existing_dispute_deadline(self):
        self.pickup()
        now = timezone.now()
        Deal.objects.filter(pk=self.deal.pk).update(
            status=Deal.Status.DELIVERY_CONFIRMED,
            delivery_code_available_at=now,
            delivery_code_released_at=now,
            delivery_confirmed_at=now,
            protection_ends_at=now + timedelta(hours=2),
        )
        assert self.claim(800, kind=Kind.PARCEL_DAMAGED).status_code == 201
        assert ShipmentProblem.objects.get().stage == "delivered"
        before = self.money_and_codes()
        assert self.report(self.sender_client, Kind.NOT_DELIVERED).status_code == 201
        assert self.money_and_codes() == before
        Deal.objects.filter(pk=self.deal.pk).update(protection_ends_at=now)
        assert self.read(self.sender_client)["claimable_kinds"] == []
        assert self.report(self.sender_client, Kind.PARCEL_SEIZED).status_code == 409


class PickupRaceTests(ProblemWorld, TransactionTestCase):
    def test_waiting_refusal_checks_pickup_again_after_lock(self):
        from apps.finance.tests.test_f1_setup_freeze import (
            in_own_connection,
            wait_for_a_lock_wait,
        )
        from apps.finance.tests.test_phase8fh3_concurrency import _seed_settings

        _seed_settings()
        self.build_problem_world()
        started = Event()

        def refuse():
            started.set()
            report_problem(
                deal_id=self.deal.pk,
                actor=self.traveler,
                kind=Kind.PICKUP_REFUSED,
                note="Refusal",
            )

        with ThreadPoolExecutor(max_workers=2) as pool:
            with transaction.atomic():
                Deal.objects.filter(pk=self.deal.pk).update(
                    status=Deal.Status.PICKED_UP, pickup_confirmed_at=timezone.now()
                )
                future = pool.submit(in_own_connection(refuse))
                assert started.wait(10)
                pool.submit(in_own_connection(wait_for_a_lock_wait)).result(timeout=35)
            with pytest.raises(ProblemError) as refused:
                future.result(timeout=10)
        assert refused.value.code == "problem_report_not_allowed"
        assert not ShipmentProblem.objects.exists()
