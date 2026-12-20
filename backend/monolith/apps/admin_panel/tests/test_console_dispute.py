from unittest.mock import patch

import pytest

from django.contrib.auth import get_user_model
from django.test import TestCase
from django.urls import reverse

from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.admin_panel.tests.test_phase8d_console import ConsoleHttpMixin, UNHASHED_STATIC
from apps.deals.tests.phase4_factories import delivered_scenario
from apps.disputes.models import Dispute, DisputeEvidence
from apps.disputes.services import open_dispute, preview_dispute_resolution
from apps.finance.models import PaymentRefund

pytestmark = pytest.mark.usefixtures("simulated_stripe")


@UNHASHED_STATIC
class DisputeDetailTests(ConsoleHttpMixin, TestCase):
    def setUp(self):
        self.owner = get_user_model().objects.create_superuser(
            username="dispute-owner@example.com", email="dispute-owner@example.com",
            password="Sup3rStrong!",
        )
        self.scenario = delivered_scenario(self.client, prefix="dispute-detail")
        self.dispute = open_dispute(
            deal_id=self.scenario.deal.pk, actor_id=self.scenario.sender.pk,
            category=Dispute.Category.DAMAGED, reason_text="Private claim for review.",
        )
        self.evidence = DisputeEvidence.objects.create(
            dispute=self.dispute, submitted_by=self.scenario.sender,
            kind=DisputeEvidence.Kind.PHOTO, storage_key="synthetic/private-file",
        )
        self.url = reverse("admin_console:dispute-detail", args=(self.dispute.pk,))

    def test_claim_links_and_evidence_are_scoped(self):
        body = self.dispatch(self.url + "?q=parcel&page=2").content.decode()
        assert "Private claim for review." in body
        assert "q=parcel&amp;page=2" in body
        for name, pk in (
            ("deal-detail", self.scenario.deal.pk),
            ("journey-detail", self.scenario.deal.journey_id),
            ("request-detail", self.scenario.deal.delivery_request_id),
        ):
            assert f'href="{reverse("admin_console:" + name, args=(pk,))}"' in body
        evidence_url = reverse("admin_console:dispute-evidence", args=(self.dispute.pk, self.evidence.pk))
        assert f'href="{evidence_url}"' in body
        assert "synthetic/private-file" not in body
        with patch("apps.core.case_retention.delivery_media_expired", return_value=True):
            expired = self.dispatch(self.url).content.decode()
        assert f'href="{evidence_url}"' not in expired
        assert "File unavailable after retention" in expired
        support = self.staff_user(AdminRole.SUPPORT)
        restricted = self.dispatch(self.url, user=support).content.decode()
        assert "Private claim for review." not in restricted
        assert f'href="{evidence_url}"' not in restricted
        assert "Preview consequence" not in restricted
        assert self.dispatch(self.url, "post", {"action": "preview-resolution",
            "resolution": "full_sender_refund"}, support).status_code == 403

    def test_preview_and_recorded_outcome_show_actual_execution(self):
        plan = preview_dispute_resolution(dispute_id=self.dispute.pk, resolution="full_sender_refund")
        data = {"action": "preview-resolution", "resolution": "full_sender_refund"}
        before = PaymentRefund.objects.count()
        response = self.dispatch(self.url, "post", data)
        assert response.status_code == 200
        assert response.context["resolution_preview"].sender_refund_eur_cents == plan.sender_refund_eur_cents
        assert PaymentRefund.objects.count() == before
        response = self.dispatch(self.url, "post", {
            **data, "action": "confirm-resolution", "confirm_resolution": "yes",
        })
        assert response.status_code == 302
        self.dispute.refresh_from_db()
        assert self.dispute.status == Dispute.Status.RESOLVED
        refunds = list(PaymentRefund.objects.filter(
            idempotency_key__startswith=f"settlement:dispute_resolution:{self.dispute.pk}:attempt:"
        ))
        assert refunds
        body = self.dispatch(self.url).content.decode()
        assert "Recorded sender refund" in body
        for refund in refunds:
            assert f'href="{reverse("admin_console:refund-detail", args=(refund.pk,))}"' in body
            assert refund.get_status_display() in body
        payout = self.scenario.deal.payout
        assert f'href="{reverse("admin_console:payout-detail", args=(payout.pk,))}"' in body
        support = self.staff_user(AdminRole.SUPPORT)
        restricted = self.dispatch(self.url, user=support).content.decode()
        assert "Recorded sender refund" in restricted
        for refund in refunds:
            assert reverse("admin_console:refund-detail", args=(refund.pk,)) not in restricted
        assert reverse("admin_console:payout-detail", args=(payout.pk,)) not in restricted

    def test_own_case_cannot_be_decided_or_open_private_evidence(self):
        sender = self.scenario.sender
        sender.is_staff = True
        sender.save(update_fields=["is_staff"])
        assign_admin_roles(sender, [AdminRole.FINANCE])
        staff_login(self.client, sender)
        body = self.client.get(self.url).content.decode()
        assert "Private claim for review." not in body
        assert "Preview consequence" not in body
        assert self.client.post(self.url, {"action": "preview-resolution",
            "resolution": "full_sender_refund"}).status_code == 403
        evidence_url = reverse("admin_console:dispute-evidence", args=(self.dispute.pk, self.evidence.pk))
        assert evidence_url not in body
