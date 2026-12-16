"""Incident decisions and private evidence on the staff problem page."""

from unittest.mock import patch

import pytest
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.admin_display import format_eur
from apps.core.financial_locks import lock_deal_lifecycle
from apps.deals.lifecycle import apply_pickup_confirmed
from apps.discovery.tests.support import STATIC_STORES
from apps.finance.models import PaymentRefund
from apps.problems.models import ShipmentProblem
from apps.problems.services import report_problem
from apps.problems.tests.test_l9a_problems import ProblemWorld, deal_row


pytestmark = pytest.mark.usefixtures("simulated_stripe")


@override_settings(STORAGES=STATIC_STORES)
class IncidentConsoleTests(ProblemWorld, TestCase):
    def setUp(self):
        self.build_problem_world()
        self.trust = self.staff_user("incident-trust@example.test", AdminRole.TRUST)
        apply_pickup_confirmed(lock_deal_lifecycle(self.deal.pk), actor_id=self.traveler.pk)
        self.problem = report_problem(
            deal_id=self.deal.pk,
            actor=self.sender,
            kind=ShipmentProblem.Kind.PARCEL_STOLEN,
            note="The parcel went missing at the station.",
            claim_eur_cents=12_345,
        ).problem
        self.url = reverse("admin_console:problem-detail", args=(self.problem.pk,))
        self.problem.photo_key = f"problems/{self.problem.pk}/private.jpg"
        self.problem.photo_bucket = "private"
        self.problem.photo_sha256 = "a" * 64
        self.problem.photo_attached_at = timezone.now()
        self.problem.save(update_fields=["photo_key", "photo_bucket", "photo_sha256", "photo_attached_at"])

    def test_claim_decision_requires_an_outcome_and_a_reason_and_leaves_the_delivery_alone(self):
        staff_login(self.client, self.staff_user("incident-ops@example.test", AdminRole.OPS))
        before = deal_row(self.deal)
        page = self.client.get(self.url)
        for text in ("In transit", "Parcel stolen", "Pending review", format_eur(12_345)):
            self.assertContains(page, text)
        decision = {"action": "close", "close-reason": "Reviewed with both people."}
        for value in ("", "pending", "approve"):
            response = self.client.post(self.url, {**decision, "close-claim_outcome": value})
            assert "claim_outcome" in response.context["close_form"].errors
        decision["close-claim_outcome"] = "recorded"
        missing = self.client.post(self.url, {**decision, "close-reason": " "})
        assert "reason" in missing.context["close_form"].errors
        self.problem.refresh_from_db()
        assert self.problem.claim_outcome == "pending"
        response = self.client.post(self.url, decision)
        assert response.status_code == 302
        self.problem.refresh_from_db()
        assert self.problem.status == "closed"
        assert self.problem.claim_outcome == "recorded"
        assert deal_row(self.deal) == before
        assert not PaymentRefund.objects.filter(order__deal=self.deal).exists()
        audit = AdminAuditLog.objects.get(action="problem.closed", target_id=str(self.problem.pk))
        assert audit.after["claim_outcome"] == "recorded"
        assert audit.after["claim_eur_cents"] == 12_345
        self.assertNotContains(self.client.get(self.url), "close-claim_outcome")

    @patch("apps.problems.photos.store_for_bucket")
    def test_only_an_explicit_staff_post_reveals_the_photo_and_records_access(self, store):
        client = Client(enforce_csrf_checks=True)
        staff_login(client, self.trust)
        url = "https://evidence.invalid/one-time-link"
        store.return_value.presigned_get.return_value = url
        page = client.get(self.url, {"action": "view_photo"})
        self.assertContains(page, "View private photo")
        self.assertNotContains(page, self.problem.photo_key)
        self.assertNotContains(page, url)
        assert client.post(self.url, {"action": "view_photo"}).status_code == 403
        store.assert_not_called()
        response = client.post(
            self.url, {"action": "view_photo", "csrfmiddlewaretoken": page.context["csrf_token"]}
        )
        assert response.status_code == 302
        assert response["Location"] == url
        assert "no-store" in response["Cache-Control"]
        assert response["Referrer-Policy"] == "no-referrer"
        audit = AdminAuditLog.objects.get(action="problem.photo_viewed", target_id=str(self.problem.pk))
        assert audit.actor_id == self.trust.pk
        assert url not in str(audit.metadata)

    @patch("apps.problems.photos.store_for_bucket")
    def test_a_deleted_photo_cannot_be_opened_from_a_stale_page(self, store):
        staff_login(self.client, self.trust)
        self.assertContains(self.client.get(self.url), "View private photo")
        ShipmentProblem.objects.filter(pk=self.problem.pk).update(photo_deleted_at=timezone.now())
        response = self.client.post(self.url, {"action": "view_photo"})
        self.assertRedirects(response, self.url)
        self.assertNotContains(self.client.get(self.url), "View private photo")
        store.assert_not_called()
        assert not AdminAuditLog.objects.filter(action="problem.photo_viewed").exists()

    @patch("apps.problems.photos.store_for_bucket")
    def test_private_photo_and_disposition_cannot_be_forged_on_an_own_case(self, store):
        for actor in (self.sender, self.traveler):
            actor.is_staff = True
            actor.save(update_fields=["is_staff"])
            assign_admin_roles(actor, [AdminRole.TRUST])
            staff_login(self.client, actor)
            page = self.client.get(self.url)
            self.assertNotContains(page, "View private photo")
            self.assertNotContains(page, "close-claim_outcome")
            for action in ("view_photo", "close", "acknowledge"):
                response = self.client.post(self.url, {
                    "action": action, "close-claim_outcome": "declined",
                    "close-reason": "Own case", "acknowledge-reason": "Own case",
                })
                assert response.status_code == 403
        store.assert_not_called()
        self.problem.refresh_from_db()
        assert self.problem.status == "escalated"
        assert self.problem.claim_outcome == "pending"

    @patch("apps.problems.photos.store_for_bucket")
    def test_ordinary_review_permissions_do_not_reveal_the_photo(self, store):
        for role in (AdminRole.SUPPORT, AdminRole.OPS):
            staff_login(self.client, self.staff_user(f"incident-{role}@example.test", role))
            page = self.client.get(self.url)
            self.assertNotContains(page, "View private photo")
            self.assertNotContains(page, self.problem.photo_key)
            assert self.client.post(self.url, {"action": "view_photo"}).status_code == 403
        store.assert_not_called()
