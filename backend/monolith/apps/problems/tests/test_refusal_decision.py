"""A refusal at pickup: the reason, and the staff decision that ends the delivery.

The owner's rule of 2026-12-24: once staff see in the photo that the parcel was
not the one posted, the money settles like a late sender cancellation.
"""

from __future__ import annotations

import json
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from unittest.mock import patch

import pytest
from django.core.exceptions import PermissionDenied
from django.db import IntegrityError, transaction
from django.test import TestCase, TransactionTestCase, override_settings
from django.urls import reverse
from django.utils import timezone, translation
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.admin_display import format_eur
from apps.deals.cancellation import CancellationError, cancel_funded_deal
from apps.deals.models import Deal, DealEvent, DealLegAllocation
from apps.deals.tests.phase4_factories import (
    confirm_pickup,
    fund_scenario,
    record_recipient,
)
from apps.discovery.tests.support import STATIC_STORES
from apps.disputes.services import open_dispute
from apps.finance.models import PaymentRefund, Payout
from apps.finance.settlement import assert_deal_reconciles, read_deal_money
from apps.finance.tests.test_f1_setup_freeze import in_own_connection
from apps.finance.tests.test_phase8fh3_concurrency import _seed_settings
from apps.handover.models import DealHandoverCode, PickupDifference
from apps.notifications.models import Notification, OutboundMessage
from apps.notifications.outbox import build_document
from apps.problems.models import ShipmentProblem
from apps.problems.services import ProblemError, close_problem, prove_refusal, report_problem

pytestmark = pytest.mark.usefixtures("simulated_stripe")

Reason = ShipmentProblem.RefusalReason


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


class RefusalWorld:
    def build(self, prefix: str, reward: int = 2_000) -> None:
        self.scenario = record_recipient(
            fund_scenario(APIClient(), prefix=prefix, reward_eur_cents=reward)
        )
        self.deal = self.scenario.deal
        self.sender = client_for(self.scenario.sender)
        self.traveler = client_for(self.scenario.traveler)
        self.trust = self.staff(f"{prefix}-trust", AdminRole.TRUST)

    def staff(self, name: str, role: str):
        user = User.objects.create_user(username=name, email=f"{name}@example.test", password="x")
        user.is_staff = True
        user.save(update_fields=["is_staff"])
        assign_admin_roles(user, [role])
        return user

    def post(self, client=None, **body):
        return (client or self.traveler).post(
            reverse("deal-problems", args=(self.deal.pk,)),
            {"kind": "pickup_refused", **body}, format="json",
        )

    def view(self, client):
        return client.get(reverse("deal-problems", args=(self.deal.pk,))).json()

    def refuse(self, *, photo: bool = True) -> ShipmentProblem:
        problem = report_problem(
            deal_id=self.deal.pk, actor=self.scenario.traveler,
            kind=ShipmentProblem.Kind.PICKUP_REFUSED, refusal_reason=Reason.ANOTHER_ITEM,
        ).problem
        if photo:
            problem.photo_key = f"problems/{problem.pk}/private.jpg"
            problem.photo_bucket = "private"
            problem.photo_sha256 = "a" * 64
            problem.photo_attached_at = timezone.now()
            problem.save(update_fields=["photo_key", "photo_bucket", "photo_sha256", "photo_attached_at"])
        return problem

    def difference(self, status="waiting"):
        return PickupDifference.objects.create(
            deal=self.deal, packaging_changed=True, status=status, photo_bucket="b", photo_key="k",
            photo_sha256="s", agreement_version="v",
            closed_at=None if status == "waiting" else timezone.now(),
        )


class ReasonTests(RefusalWorld, TestCase):
    def setUp(self):
        self.build("refuse-reason")

    def test_a_reason_is_enough_and_both_people_read_it(self):
        response = self.post(refusal_reason="cannot_inspect")
        assert response.status_code == 201, response.content
        assert response.json()["problem"]["refusal_reason"] == "cannot_inspect"
        assert self.view(self.sender)["results"][0]["refusal_reason"] == "cannot_inspect"
        assert self.post(refusal_reason="cannot_inspect").status_code == 200
        conflict = self.post(refusal_reason="too_big")
        assert (conflict.status_code, conflict.json()["code"]) == (409, "problem_report_conflict")

    def test_other_and_no_reason_need_a_note(self):
        for body in ({"refusal_reason": "other"}, {}):
            response = self.post(**body)
            assert (response.status_code, response.json()["code"]) == (400, "reason_required")
        assert self.post(note="The box is wet").json()["problem"]["refusal_reason"] == "other"

    def test_an_unknown_or_misplaced_reason_is_refused(self):
        for body in (
            {"refusal_reason": "ugly"},
            {"kind": "other", "refusal_reason": "forbidden"},
        ):
            response = self.post(**body)
            assert (response.status_code, response.json()["code"]) == (400, "problem_refusal_reason_invalid")
        assert self.post(refusal_reason=3).status_code == 400

    def test_the_sender_cannot_refuse(self):
        assert self.post(self.sender, refusal_reason="forbidden").status_code == 403

    def test_the_database_keeps_the_same_rule(self):
        common = dict(deal=self.deal, reported_by=self.scenario.traveler, reporter_role="traveler",
                      stage="before_pickup")
        for fields in (
            {"kind": "pickup_refused", "refusal_reason": "other"},
            {"kind": "pickup_refused"},
            {"kind": "other", "refusal_reason": "forbidden"},
        ):
            with pytest.raises(IntegrityError), transaction.atomic():
                ShipmentProblem.objects.create(**common, **fields)
        # What the release before this one still writes.
        ShipmentProblem.objects.create(**common, kind="pickup_refused", note="Wrong box")

    def test_the_money_preview_is_there_only_while_staff_may_decide(self):
        assert self.view(self.sender)["refusal_settlement"] is None
        self.refuse()
        money = read_deal_money(self.deal)
        assert self.view(self.sender)["refusal_settlement"] == {
            "collected_eur_cents": money.collected_eur_cents,
            "traveler_compensation_eur_cents": 500,
            "platform_fee_eur_cents": money.base_platform_fee_eur_cents,
            "sender_refund_eur_cents": (
                money.collected_eur_cents - 500 - money.base_platform_fee_eur_cents
            ),
        }
        # The traveler reads their own part, never what the sender paid.
        assert self.view(self.traveler)["refusal_settlement"] == {"traveler_compensation_eur_cents": 500}
        confirm_pickup(self.scenario)
        assert self.view(self.sender)["refusal_settlement"] is None


class ProvenRefusalTests(RefusalWorld, TestCase):
    def setUp(self):
        self.build("refuse-proven")

    def prove(self, problem, actor=None, reason="Another box in the photo"):
        return prove_refusal(problem_id=problem.pk, actor=actor or self.trust, reason=reason)

    def test_it_settles_like_a_late_cancellation_however_early(self):
        Deal.objects.filter(pk=self.deal.pk).update(agreed_pickup_at=timezone.now() + timedelta(days=9))
        problem = self.refuse()
        money = read_deal_money(self.deal)
        fee = money.base_platform_fee_eur_cents
        result = self.prove(problem)

        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.PARTIALLY_REFUNDED
        assert self.deal.cancellation_reason == "refused_different_parcel"
        assert self.deal.cancelled_by_id == self.trust.pk
        assert result == {
            "deal_id": self.deal.pk,
            "status": "partially_refunded",
            "collected_eur_cents": money.collected_eur_cents,
            "sender_refund_eur_cents": money.collected_eur_cents - 500 - fee,
            "traveler_payout_eur_cents": 500,
            "platform_fee_eur_cents": fee,
        }
        refunds = PaymentRefund.objects.filter(reason=PaymentRefund.Reason.PARCEL_REFUSED)
        assert sum(row.amount_eur_cents for row in refunds) == result["sender_refund_eur_cents"]
        assert Payout.objects.get(deal=self.deal).amount_eur_cents == 500
        assert_deal_reconciles(self.deal.pk)
        assert not DealLegAllocation.objects.active().filter(deal=self.deal).exists()
        assert not DealHandoverCode.objects.filter(
            deal=self.deal, status__in=DealHandoverCode.LIVE_STATUSES
        ).exists()

        audit = AdminAuditLog.objects.get(action="deal.refusal_proven")
        assert (audit.actor_id, audit.target_id) == (self.trust.pk, str(self.deal.pk))
        assert audit.reason == "Another box in the photo"
        assert audit.before == {"status": "pickup_ready"}
        assert audit.after["traveler_payout_eur_cents"] == 500
        problem.refresh_from_db()
        assert (problem.status, problem.closed_by_audit_id) == ("closed", audit.pk)

    def test_the_compensation_stops_at_fifteen_euros(self):
        self.build("refuse-cap", reward=10_000)
        assert self.prove(self.refuse())["traveler_payout_eur_cents"] == 1_500
        assert_deal_reconciles(self.deal.pk)

    def test_both_people_are_told_why(self):
        self.prove(self.refuse())
        emails = OutboundMessage.objects.filter(kind=OutboundMessage.Kind.DEAL_CANCELLED)
        assert {row.recipient_user_id for row in emails} == {
            self.scenario.sender.pk, self.scenario.traveler.pk
        }
        words = {}
        for language in ("en", "fr", "ar"):
            with translation.override(language):
                document = build_document(emails[0])
                words[language] = str(document.facts)
        assert "not the one posted" in words["en"]
        assert len(set(words.values())) == 3
        assert Notification.objects.filter(channel="deal.cancelled").count() == 2
        # The staff member's own words stay internal.
        assert "Another box" not in json.dumps(self.view(self.traveler))
        assert not DealEvent.objects.filter(payload__icontains="Another box").exists()

    def test_a_second_press_moves_nothing(self):
        problem = self.refuse()
        self.prove(problem)
        refunds = PaymentRefund.objects.count()
        with pytest.raises(ProblemError) as again:
            self.prove(problem)
        assert again.value.code == "problem_already_closed"
        assert PaymentRefund.objects.count() == refunds
        assert AdminAuditLog.objects.filter(action="deal.refusal_proven").count() == 1

    def assert_untouched(self, problem, code, **options):
        with pytest.raises((ProblemError, CancellationError)) as refused:
            self.prove(problem, **options)
        assert refused.value.code == code
        assert not PaymentRefund.objects.filter(reason="parcel_refused").exists()
        assert not AdminAuditLog.objects.filter(action="deal.refusal_proven").exists()

    def test_it_needs_the_photo(self):
        self.assert_untouched(self.refuse(photo=False), "refusal_photo_missing")

    def test_it_needs_a_refusal_and_a_reason(self):
        problem = self.refuse()
        self.assert_untouched(problem, "reason_required", reason="  ")
        other = report_problem(deal_id=self.deal.pk, actor=self.scenario.sender, kind="other").problem
        self.assert_untouched(other, "not_a_refusal")

    def test_not_once_the_parcel_was_collected(self):
        problem = self.refuse()
        confirm_pickup(self.scenario)
        self.assert_untouched(problem, "refusal_delivery_moved_on")

    def test_not_once_the_delivery_ended(self):
        problem = self.refuse()
        cancel_funded_deal(deal_id=self.deal.pk, actor_id=self.scenario.traveler.pk)
        self.assert_untouched(problem, "refusal_delivery_moved_on")

    def test_not_after_the_traveler_took_the_parcel_after_all(self):
        problem = self.refuse()
        for status in ("waiting", "confirmed"):
            row = self.difference(status)
            self.assert_untouched(problem, "refusal_taken_back")
            row.delete()
        self.difference("declined")
        assert self.prove(problem)["traveler_payout_eur_cents"] == 500

    def test_the_roles(self):
        problem = self.refuse()
        # Ops handle reports but cannot open the photo, so they cannot decide on it.
        for role in (AdminRole.OPS, AdminRole.SUPPORT, AdminRole.FINANCE):
            self.assert_untouched(problem, "not_permitted", actor=self.staff(f"no-{role}", role))
        own = self.scenario.sender
        own.is_staff = True
        own.save(update_fields=["is_staff"])
        assign_admin_roles(own, [AdminRole.TRUST])
        with pytest.raises(PermissionDenied):
            self.prove(problem, actor=own)


@override_settings(STORAGES=STATIC_STORES)
class RefusalConsoleTests(RefusalWorld, TestCase):
    def setUp(self):
        self.build("refuse-console")

    def open(self, problem):
        self.url = reverse("admin_console:problem-detail", args=(problem.pk,))
        return self.client.get(self.url)

    def test_staff_see_the_amounts_then_decide_with_a_reason_and_a_tick(self):
        staff_login(self.client, self.trust)
        page = self.open(self.refuse())
        for text in ("Was it a different parcel?", "It is another item", format_eur(500)):
            self.assertContains(page, text)
        for missing in ({"prove-reason": "Seen"}, {"prove-confirm": "on"}):
            response = self.client.post(self.url, {"action": "prove_refusal", **missing})
            assert response.status_code == 200
        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.PICKUP_READY
        response = self.client.post(
            self.url, {"action": "prove_refusal", "prove-reason": "Seen", "prove-confirm": "on"}
        )
        assert response.status_code == 302
        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.PARTIALLY_REFUNDED
        page = self.client.get(self.url)
        self.assertContains(page, "Refusal accepted, audit")
        self.assertNotContains(page, 'value="prove_refusal"')

    def test_the_panel_says_why_it_cannot_be_decided(self):
        staff_login(self.client, self.trust)
        page = self.open(self.refuse(photo=False))
        self.assertContains(page, "The traveler sent no photo to decide on.")
        self.assertNotContains(page, 'value="prove_refusal"')

    def test_a_role_without_the_right_is_not_offered_it(self):
        support = self.staff("console-support", AdminRole.SUPPORT)
        staff_login(self.client, support)
        page = self.open(self.refuse())
        self.assertNotContains(page, 'value="prove_refusal"')
        response = self.client.post(
            self.url, {"action": "prove_refusal", "prove-reason": "Seen", "prove-confirm": "on"}
        )
        assert response.status_code == 403
        self.deal.refresh_from_db()
        assert self.deal.status == Deal.Status.PICKUP_READY

    def test_the_new_photo_is_on_the_delivery_page_and_every_open_is_audited(self):
        row = self.difference("confirmed")
        staff_login(self.client, self.trust)
        url = reverse("admin_console:deal-pickup-photo", args=(self.deal.pk, row.pk))
        page = self.client.get(reverse("admin_console:deal-detail", args=(self.deal.pk,)))
        self.assertContains(page, "A different parcel at pickup")
        self.assertContains(page, url)
        assert self.client.get(url).status_code == 405
        with patch("apps.handover.differences.store_for_bucket") as store:
            store.return_value.presigned_get.return_value = "https://photo.invalid/staff"
            response = self.client.post(url)
        assert response["Location"] == "https://photo.invalid/staff"
        assert "no-store" in response["Cache-Control"]
        assert AdminAuditLog.objects.filter(
            action="handover.difference_photo_viewed", target_id=str(row.pk)
        ).count() == 1
        confirm_pickup(self.scenario)
        dispute = open_dispute(
            deal_id=self.deal.pk, actor_id=self.scenario.sender.pk,
            category="wrong_item", reason_text="Not my parcel",
        )
        self.assertContains(
            self.client.get(reverse("admin_console:dispute-detail", args=(dispute.pk,))), url
        )
        other = fund_scenario(APIClient(), prefix="refuse-elsewhere")
        wrong = reverse("admin_console:deal-pickup-photo", args=(other.deal.pk, row.pk))
        assert self.client.post(wrong).status_code == 404

    def test_a_role_without_evidence_cannot_open_the_photo(self):
        row = self.difference("confirmed")
        staff_login(self.client, self.staff("console-support-2", AdminRole.SUPPORT))
        url = reverse("admin_console:deal-pickup-photo", args=(self.deal.pk, row.pk))
        assert self.client.post(url).status_code == 403
        assert not AdminAuditLog.objects.filter(action="handover.difference_photo_viewed").exists()


class RaceTests(RefusalWorld, TransactionTestCase):
    def setUp(self):
        _seed_settings()
        self.build("refuse-race")
        # The flush between these tests also empties the staff groups.
        User.objects.filter(pk=self.trust.pk).update(is_superuser=True)
        self.trust.refresh_from_db()

    def together(self, *calls):
        def attempt(call):
            try:
                return call()
            except (ProblemError, CancellationError) as exc:
                return exc.code

        with ThreadPoolExecutor(max_workers=len(calls)) as pool:
            futures = [pool.submit(in_own_connection(lambda call=call: attempt(call))) for call in calls]
            return [future.result(timeout=60) for future in futures]

    def test_two_presses_settle_once(self):
        problem = self.refuse()
        press = lambda: prove_refusal(problem_id=problem.pk, actor=self.trust, reason="Seen")["status"]  # noqa: E731
        assert sorted(self.together(press, press)) == ["partially_refunded", "problem_already_closed"]
        assert_deal_reconciles(self.deal.pk)

    def test_a_cancellation_and_a_decision_settle_once(self):
        problem = self.refuse()
        results = self.together(
            lambda: prove_refusal(problem_id=problem.pk, actor=self.trust, reason="Seen")["status"],
            lambda: cancel_funded_deal(
                deal_id=self.deal.pk, actor_id=self.scenario.traveler.pk
            ).refusal_code or "cancelled",
        )
        assert results in (
            ["partially_refunded", "deal_not_cancellable"],
            ["refusal_delivery_moved_on", "cancelled"],
        )
        assert_deal_reconciles(self.deal.pk)

    def test_closing_the_report_and_deciding_it_do_not_block_each_other(self):
        problem = self.refuse()
        results = self.together(
            lambda: prove_refusal(problem_id=problem.pk, actor=self.trust, reason="Seen")["status"],
            lambda: close_problem(problem_id=problem.pk, actor=self.trust, reason="Same box").status,
        )
        assert results in (
            ["partially_refunded", "problem_already_closed"],
            ["problem_already_closed", "closed"],
        )
