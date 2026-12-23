from unittest.mock import patch

import pytest

from django.contrib.auth import get_user_model
from django.contrib.messages import get_messages
from django.test import TestCase
from django.urls import reverse

from apps.admin_panel import staff_actions
from apps.admin_panel.models import AdminAuditLog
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
        assert 'value="preview-resolution"' not in restricted
        assert self.dispatch(self.url, "post", {"action": "preview-resolution",
            "resolution": "full_sender_refund", "note": "Checked."}, support).status_code == 403

    def test_preview_and_recorded_outcome_show_actual_execution(self):
        plan = preview_dispute_resolution(dispute_id=self.dispute.pk, resolution="full_sender_refund")
        data = {
            "action": "preview-resolution",
            "resolution": "full_sender_refund",
            "note": "Evidence confirms damage.",
        }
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
        assert 'value="preview-resolution"' not in body
        assert self.client.post(self.url, {"action": "preview-resolution",
            "resolution": "full_sender_refund", "note": "Own case."}).status_code == 403
        evidence_url = reverse("admin_console:dispute-evidence", args=(self.dispute.pk, self.evidence.pk))
        assert evidence_url not in body

    def test_dispute_requires_reason_and_refuses_conflicting_second_decision(self):
        ops_a = self.staff_user(AdminRole.OPS, prefix="ops-a")
        ops_b = self.staff_user(AdminRole.OPS, prefix="ops-b")
        finance_a = self.staff_user(AdminRole.FINANCE, prefix="fin-a")
        finance_b = self.staff_user(AdminRole.FINANCE, prefix="fin-b")
        for empty in ("", "   "):
            r_status = self.dispatch(
                self.url, "post",
                {"action": "status", "status": "under_review", "note": empty},
                ops_a,
            )
            assert r_status.status_code == 200
            assert "This field is required." in r_status.content.decode()
            r_resolve = self.dispatch(
                self.url, "post",
                {"action": "confirm-resolution", "confirm_resolution": "yes",
                 "resolution": "full_sender_refund", "note": empty},
                finance_a,
            )
            assert r_resolve.status_code == 200
            assert "This field is required." in r_resolve.content.decode()
            with pytest.raises(staff_actions.StaffActionError) as exc:
                staff_actions.change_dispute_status(
                    actor=ops_a, dispute_id=self.dispute.pk,
                    status="under_review", note=empty,
                )
            assert exc.value.code == "reason_required"
            with pytest.raises(staff_actions.StaffActionError) as exc:
                staff_actions.resolve_dispute(
                    actor=finance_a, dispute_id=self.dispute.pk,
                    resolution="full_sender_refund",
                    sender_refund_eur_cents=None, traveler_payout_eur_cents=None,
                    note=empty,
                )
            assert exc.value.code == "reason_required"

        # Status change repeated writes only one audit row and no misleading message.
        first_status = self.dispatch(
            self.url, "post",
            {"action": "status", "status": "under_review", "note": "Reviewing photos."},
            ops_a,
        )
        assert first_status.status_code == 302
        repeat_status = self.dispatch(
            self.url, "post",
            {"action": "status", "status": "under_review", "note": "Same state."},
            ops_b,
        )
        assert repeat_status.status_code == 302
        assert "already in that review state" in " ".join(
            str(m) for m in get_messages(repeat_status.wsgi_request)
        )
        assert AdminAuditLog.objects.filter(action="dispute.status_changed").count() == 1

        # A decides full refund; B submits opposite decision and is refused; exact repeat is quiet.
        decided = self.dispatch(
            self.url, "post",
            {"action": "confirm-resolution", "confirm_resolution": "yes",
             "resolution": "full_sender_refund", "note": "A refunds."},
            finance_a,
        )
        assert decided.status_code == 302
        opposite = self.dispatch(
            self.url, "post",
            {"action": "confirm-resolution", "confirm_resolution": "yes",
             "resolution": "full_traveler_payout", "note": "B pays traveler."},
            finance_b,
        )
        assert opposite.status_code == 200
        assert "dispute_already_finished" in " ".join(
            str(m) for m in get_messages(opposite.wsgi_request)
        )
        repeat = self.dispatch(
            self.url, "post",
            {"action": "confirm-resolution", "confirm_resolution": "yes",
             "resolution": "full_sender_refund", "note": "B repeats A."},
            finance_b,
        )
        assert repeat.status_code == 302
        assert "already resolved with the same decision" in " ".join(
            str(m) for m in get_messages(repeat.wsgi_request)
        )
        self.dispute.refresh_from_db()
        assert self.dispute.resolution == Dispute.Resolution.FULL_SENDER_REFUND
        logs = list(AdminAuditLog.objects.filter(action="dispute.resolved"))
        assert len(logs) == 1
        assert logs[0].actor_id == finance_a.pk
        assert logs[0].reason == "A refunds."

    def test_the_list_opens_exactly_the_tab_it_counts(self):
        deal, sender = self.scenario.deal, self.scenario.sender
        Dispute.objects.bulk_create(
            Dispute(
                deal=deal, opened_by=sender, opened_by_role=Dispute.OpenedByRole.SENDER,
                status=Dispute.Status.CLOSED, category=Dispute.Category.OTHER,
                reason_text=f"Old case {index}",
            )
            for index in range(2)
        )
        listing = reverse("admin_console:disputes")
        for query in ("", f"?user_id={sender.pk}", f"?q={sender.email}", "?q=nobody"):
            tabs = self.dispatch(listing + query).context["tabs"]
            assert [tab["label"] for tab in tabs] == ["All", "Open", "Decided"]
            assert tabs[0]["count"] == tabs[1]["count"] + tabs[2]["count"]
            for tab in tabs:
                page = self.dispatch(listing + tab["url"])
                rows = [row for section in page.context["sections"] for row in section["table"]["rows"]]
                assert len(rows) == tab["count"], (query, tab["label"])
        assert [tab["count"] for tab in self.dispatch(listing).context["tabs"]] == [3, 1, 2]
        sections = self.dispatch(listing).context["sections"]
        assert [section["title"] for section in sections] == ["Open", "Decided"]
        assert sections[0]["note"].startswith("Oldest ")
        only_closed = self.dispatch(listing + "?attention=0&status=closed").context["sections"]
        assert [section["title"] for section in only_closed] == ["Decided"]

    def test_sides_keep_each_persons_words_apart_and_only_for_evidence_staff(self):
        DisputeEvidence.objects.create(
            dispute=self.dispute, submitted_by=self.scenario.traveler,
            kind=DisputeEvidence.Kind.TEXT, text="It was dented at pickup.",
        )
        page = self.dispatch(self.url)
        sender, traveler = page.context["sides"]
        assert sender["role"] == "Sender" and sender["statements"] == ["Private claim for review."]
        assert [file["kind"] for file in sender["files"]] == ["Photo"]
        assert traveler["statements"] == ["It was dented at pickup."] and not traveler["files"]
        assert "Both have answered" in page.content.decode()
        ops = self.dispatch(self.url, user=self.staff_user(AdminRole.OPS))
        assert ops.context["sides"] == []
        assert "It was dented at pickup." not in ops.content.decode()

    def test_the_result_is_shown_before_it_is_decided_and_after(self):
        data = {"action": "preview-resolution", "resolution": "partial_split",
                "sender_refund_eur": "1.00", "note": "Shared fault."}
        body = self.dispatch(self.url, "post", data).content.decode()
        assert "If you confirm" in body and "Change it" in body
        assert 'name="sender_refund_eur" value="1.00"' in body
        assert 'name="note" value="Shared fault."' in body
        finance = self.staff_user(AdminRole.FINANCE)
        self.dispatch(self.url, "post", {
            **data, "action": "confirm-resolution", "confirm_resolution": "yes",
        }, finance)
        self.dispute.refresh_from_db()
        body = self.dispatch(self.url).content.decode()
        assert "The money was split today" in body and "This is final." in body
        assert "What both people read" in body and "Shared fault." in body
        assert 'value="preview-resolution"' not in body and 'value="status"' not in body
        assert "Access has ended" in body
        assert reverse("admin_console:dispute-chat", args=(self.dispute.pk,)) not in body
