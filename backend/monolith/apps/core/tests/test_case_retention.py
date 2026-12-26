"""Use real case links, private message copies and signed test payments."""

import json
from datetime import timedelta
from unittest.mock import patch

import pytest
from django.test import TestCase, override_settings
from django.utils import timezone

from apps.accounts.models import TermsAcceptance
from apps.accounts.terms import accept_for_guest
from apps.chat.models import ChatMessage, ChatMessageReport
from apps.chat.moderation import ChatModerationError, available_decisions, file_report
from apps.core import channels
from apps.core.case_retention import (
    candidate_ids,
    deal_due,
    delivery_media_expired,
    request_due,
)
from apps.core.contact_retention import purge_chat, purge_contacts
from apps.core.models import RetentionHold
from apps.core.retention import purge_case_data, purge_expired_media
from apps.deals.models import Deal, DealRecipient
from apps.finance.models import (
    FinanceHold,
    LedgerEntry,
    PaymentAttempt,
    PaymentOrder,
    PaymentProviderEvent,
    ProviderDispute,
    PaymentRefund,
    Payout,
)
from apps.finance.services import create_guest_link
from apps.finance.tests.factories import (
    build_scenario,
    deliver_mock_webhook,
    deliver_stripe_dispute,
    open_mock_checkout,
    pending_test_capture,
    reconcile_test_capture,
    refundable_deposit,
    succeed_attempt,
)
from apps.notifications.models import Notification, OutboundMessage
from apps.parcels.models import ParcelMedia, ParcelRequest


pytestmark = pytest.mark.usefixtures("simulated_stripe")


class CaseRetentionTests(TestCase):
    def setUp(self):
        self.world = build_scenario(prefix="case-retention")
        with self.captureOnCommitCallbacks(execute=True):
            self.deal = self.world.accept_with_balance_due()
        self.order = self.world.balance_order()
        # The fixed price's card capture and its partial refund are old news:
        # these tests are about the 90-day case windows, not the 180-day
        # chargeback window.
        posting_age = timezone.now() - timedelta(days=400)
        PaymentAttempt.objects.filter(
            order__delivery_request_id=self.deal.delivery_request_id
        ).update(succeeded_at=posting_age, updated_at=posting_age)
        PaymentRefund.objects.filter(
            order__delivery_request_id=self.deal.delivery_request_id
        ).update(succeeded_at=posting_age, updated_at=posting_age)
        self.now = timezone.now() + timedelta(days=91)
        self.cutoff = self.now - timedelta(days=90)

    def close(self):
        at = timezone.now()
        Deal.objects.filter(pk=self.deal.pk).update(status="cancelled", cancelled_at=at)
        self.deal.refresh_from_db()
        ParcelRequest.objects.filter(pk=self.deal.delivery_request_id).update(
            status="cancelled"
        )
        PaymentOrder.objects.filter(
            pk=self.order.pk,
            status__in=(
                PaymentOrder.Status.PENDING,
                PaymentOrder.Status.PARTIALLY_PAID,
            ),
        ).update(status="cancelled", cancelled_at=at)

    def test_report_holds_chat_inbox_and_recipient_until_the_last_decision(self):
        recipient = DealRecipient.objects.create(
            deal=self.deal,
            created_by=self.world.sender,
            full_name="Receiver",
            email="recipient@example.test",
            phone="00000",
        )
        message = ChatMessage.objects.create(
            match_id=self.deal.match_id, sender=self.world.sender, body="private body"
        )
        inbox = Notification.objects.create(
            recipient=self.world.traveler,
            channel=channels.CHAT_MESSAGE_NEW,
            event_id="conversation",
            payload={"message_id": message.pk, "body": message.body},
        )
        report, _ = file_report(
            message=message,
            reporter=self.world.traveler,
            reason="other",
            note="private note",
        )
        self.close()
        for decision in (None, self.cutoff + timedelta(seconds=1), self.cutoff):
            if decision:
                ChatMessageReport.objects.filter(pk=report.pk).update(
                    status="dismissed", decided_at=decision, decision_reason="reviewed"
                )
            purge_chat(now=self.now, cutoff=self.cutoff, limit=1)
            purge_contacts(cutoff=self.cutoff, limit=5)
            message.refresh_from_db()
            inbox.refresh_from_db()
            keep = decision != self.cutoff
            assert bool(message.body) == keep
            assert ("body" in inbox.payload) == keep
            assert DealRecipient.objects.filter(pk=recipient.pk).exists() == keep
        report.refresh_from_db()
        assert message.removed_at and not report.note and not report.decision_reason
        assert not any(available_decisions(message, 0).values())
        with self.assertRaises(ChatModerationError):
            file_report(
                message=message, reporter=self.world.admin, reason="other", note=""
            )

    @override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
    def test_guest_address_expires_across_receipts_and_terms_without_changing_replay(
        self,
    ):
        from apps.deals.tests.phase4_factories import enable_mock_rail

        enable_mock_rail()
        address = "guest@example.test"
        link = create_guest_link(
            order_id=self.order.pk, actor_id=self.world.sender.pk, label="Guest"
        ).link
        accept_for_guest(link, email=address, language="en")
        attempt = open_mock_checkout(
            self.order, actor_id=None, guest_link=link, guest_email=address
        )
        event = json.loads(succeed_attempt(attempt))
        event["data"]["guest_email"] = address
        body = json.dumps(event).encode()
        assert deliver_mock_webhook(self.client, body).status_code == 200
        receipt = attempt.provider_events.get()
        assert receipt.normalized_event["guest_email"] == address
        self.close()
        Payout.objects.filter(deal=self.deal).update(status="cancelled")
        attempt.refresh_from_db()
        assert attempt.provider == "stripe"
        end = attempt.succeeded_at + timedelta(days=180)
        messages = OutboundMessage.objects.filter(to_email=address)
        assert messages.exists()
        purge_contacts(cutoff=self.cutoff, limit=10, now=end)
        attempt.refresh_from_db()
        assert attempt.guest_email == address
        OutboundMessage.objects.update(
            status="dispatched", dispatched_at=timezone.now()
        )
        ledger = list(LedgerEntry.objects.order_by("pk").values())
        refund = PaymentRefund.objects.create(
            order=self.order,
            attempt=attempt,
            amount_eur_cents=1,
            provider_amount_minor=1,
            provider="stripe",
            reason="admin",
            idempotency_key="retention-refund",
        )
        assert not deal_due(self.deal, cutoff=self.cutoff, now=end)
        PaymentRefund.objects.filter(pk=refund.pk).update(
            status="succeeded", succeeded_at=self.cutoff + timedelta(seconds=1)
        )
        assert not deal_due(self.deal, cutoff=self.cutoff, now=end)
        PaymentRefund.objects.filter(pk=refund.pk).update(succeeded_at=self.cutoff)
        assert not deal_due(self.deal, cutoff=self.cutoff, now=self.now)
        purge_contacts(cutoff=self.cutoff, limit=10, now=end - timedelta(seconds=1))
        attempt.refresh_from_db()
        assert attempt.guest_email == address
        assert deal_due(self.deal, cutoff=self.cutoff, now=end)
        purge_contacts(cutoff=self.cutoff, limit=10, now=end)
        attempt.refresh_from_db()
        receipt.refresh_from_db()
        link.refresh_from_db()
        assert not attempt.guest_email and not link.label and not link.token_seed
        assert address not in str(attempt.checkout_request)
        assert not TermsAcceptance.objects.get(guest_link=link).guest_email
        assert not messages.exists() and address not in str(receipt.normalized_event)
        assert deliver_mock_webhook(self.client, body).status_code == 200
        receipt.refresh_from_db()
        assert receipt.processing_result == "applied"
        assert receipt.last_error_code != "event_id_payload_mismatch"
        assert list(LedgerEntry.objects.order_by("pk").values()) == ledger

    def test_lost_chargeback_releases_only_its_own_evidence_protection(self):
        attempt = pending_test_capture(self.order, provider="stripe")
        assert reconcile_test_capture(attempt) == "applied"
        attempt.refresh_from_db()
        PaymentAttempt.objects.filter(pk=attempt.pk).update(provider_charge_id="ch_lost")
        message = ChatMessage.objects.create(
            match_id=self.deal.match_id, sender=self.world.sender, body="case"
        )
        self.close()
        Payout.objects.filter(deal=self.deal).update(status="cancelled")
        dispute = ProviderDispute.objects.create(
            provider=attempt.provider, provider_mode=attempt.provider_mode,
            provider_object_id="dp_lost", source_charge_id="ch_lost",
            amount_minor=attempt.provider_amount_minor, currency="eur", status="lost",
        )
        end = attempt.succeeded_at + timedelta(days=180)
        cutoff = end - timedelta(days=90)
        assert not deal_due(self.deal, now=end - timedelta(seconds=1), cutoff=cutoff)
        assert not deal_due(self.deal, now=end, cutoff=end - timedelta(days=200))
        assert deal_due(self.deal, now=end, cutoff=cutoff)

        # A second dispute on the same capture keeps the evidence available.
        other = ProviderDispute.objects.create(
            provider=attempt.provider, provider_mode=attempt.provider_mode,
            provider_object_id="dp_other", source_attempt=attempt,
            amount_minor=attempt.provider_amount_minor, currency="eur", status="under_review",
        )
        purge_case_data(now=end)
        message.refresh_from_db()
        assert message.body == "case"
        other.status = "lost"
        other.save(update_fields=["status"])
        purge_case_data(now=end)
        message.refresh_from_db()
        assert not message.body
        dispute.refresh_from_db()
        assert dispute.status == "lost"

    def _closed_chargeback_frees_the_case(self, outcome):
        attempt = pending_test_capture(self.order, provider="stripe")
        assert reconcile_test_capture(attempt) == "applied"
        attempt.refresh_from_db()
        message = ChatMessage.objects.create(
            match_id=self.deal.match_id, sender=self.world.sender, body="case"
        )
        self.close()
        Payout.objects.filter(deal=self.deal).update(status="cancelled")
        deliver_stripe_dispute(
            self.client, attempt, "dp_case", "needs_response", "charge.dispute.created"
        )
        hold = FinanceHold.objects.get(deal=self.deal, kind="provider_dispute")
        end = attempt.succeeded_at + timedelta(days=180)
        later = end + timedelta(days=365)
        assert not deal_due(self.deal, now=later, cutoff=later - timedelta(days=90))

        deliver_stripe_dispute(
            self.client, attempt, "dp_case", outcome, "charge.dispute.closed"
        )
        cutoff = end - timedelta(days=90)
        assert not deal_due(self.deal, now=end - timedelta(seconds=1), cutoff=cutoff)
        assert not deal_due(self.deal, now=end, cutoff=end - timedelta(days=200))
        assert deal_due(self.deal, now=end, cutoff=cutoff)
        purge_case_data(now=end)
        message.refresh_from_db()
        assert not message.body
        # Only a won dispute's webhook clears its hold. The others wait for Finance.
        hold.refresh_from_db()
        assert (hold.cleared_at is not None) == (outcome == "won")

    def test_lost_chargeback_hold_from_the_webhook_frees_the_case_after_its_period(self):
        self._closed_chargeback_frees_the_case("lost")

    def test_won_chargeback_frees_the_case_after_its_period(self):
        self._closed_chargeback_frees_the_case("won")

    def test_closed_inquiry_frees_the_case_after_its_period(self):
        self._closed_chargeback_frees_the_case("warning_closed")

    def _closing_chargeback_keeps_the_case_for_its_period(self, outcome):
        attempt = pending_test_capture(self.order, provider="stripe")
        assert reconcile_test_capture(attempt) == "applied"
        self.close()
        # The deal closed and the card was paid long ago: only the dispute is recent.
        long_ago = timezone.now() - timedelta(days=400)
        Deal.objects.filter(pk=self.deal.pk).update(cancelled_at=long_ago)
        self.deal.refresh_from_db()
        PaymentAttempt.objects.update(updated_at=long_ago)
        PaymentAttempt.objects.filter(pk=attempt.pk).update(succeeded_at=long_ago)
        PaymentOrder.objects.update(updated_at=long_ago)
        Payout.objects.update(status="cancelled", updated_at=long_ago)
        attempt.refresh_from_db()
        for status, event in (
            ("needs_response", "charge.dispute.created"),
            (outcome, "charge.dispute.updated"),
        ):
            deliver_stripe_dispute(self.client, attempt, "dp_late", status, event)
        now = timezone.now()
        later = now + timedelta(days=91)
        # Without its signed closing event, the dispute still keeps the case.
        assert not deal_due(self.deal, now=later, cutoff=later - timedelta(days=90))

        deliver_stripe_dispute(
            self.client, attempt, "dp_late", outcome, "charge.dispute.closed"
        )
        assert not deal_due(self.deal, now=now, cutoff=now - timedelta(days=90))
        assert deal_due(self.deal, now=later, cutoff=later - timedelta(days=90))
        # Only the closure was recent: dated back, the case is due at once.
        PaymentProviderEvent.objects.filter(event_type="charge.dispute.closed").update(
            received_at=long_ago
        )
        FinanceHold.objects.filter(cleared_at__isnull=False).update(cleared_at=long_ago)
        assert deal_due(self.deal, now=now, cutoff=now - timedelta(days=90))

    def test_lost_chargeback_keeps_the_case_until_its_closure_passes_the_cutoff(self):
        self._closing_chargeback_keeps_the_case_for_its_period("lost")

    def test_closed_inquiry_keeps_the_case_until_its_closure_passes_the_cutoff(self):
        self._closing_chargeback_keeps_the_case_for_its_period("warning_closed")

    def test_won_chargeback_keeps_the_case_until_its_closure_passes_the_cutoff(self):
        self._closing_chargeback_keeps_the_case_for_its_period("won")

    def test_after_a_lost_chargeback_other_protection_still_keeps_the_case(self):
        attempt = pending_test_capture(self.order, provider="stripe")
        assert reconcile_test_capture(attempt) == "applied"
        attempt.refresh_from_db()
        self.close()
        Payout.objects.filter(deal=self.deal).update(status="cancelled")
        for status, event in (
            ("needs_response", "charge.dispute.created"),
            ("lost", "charge.dispute.closed"),
        ):
            deliver_stripe_dispute(self.client, attempt, "dp_lost", status, event)
        end = attempt.succeeded_at + timedelta(days=180)
        cutoff = end - timedelta(days=90)
        assert deal_due(self.deal, now=end, cutoff=cutoff)

        deliver_stripe_dispute(
            self.client, attempt, "dp_open", "needs_response", "charge.dispute.created"
        )
        assert not deal_due(self.deal, now=end, cutoff=cutoff)
        deliver_stripe_dispute(self.client, attempt, "dp_open", "lost", "charge.dispute.closed")
        assert deal_due(self.deal, now=end, cutoff=cutoff)

        order = RetentionHold.objects.create(user=self.world.sender, reference="order-a4")
        assert not deal_due(self.deal, now=end, cutoff=cutoff)
        order.released_at = timezone.now()
        order.save(update_fields=["released_at"])
        assert deal_due(self.deal, now=end, cutoff=cutoff)

        FinanceHold.objects.create(
            deal=self.deal,
            kind="refund",
            reason_code="external_provider_refund",
            source_reference="stripe_refund:re_case",
        )
        assert not deal_due(self.deal, now=end, cutoff=cutoff)
        assert FinanceHold.objects.filter(
            kind="provider_dispute", cleared_at__isnull=True
        ).count() == 2

    def test_lost_chargeback_on_a_deposit_capture_frees_its_request_after_its_period(self):
        capture = refundable_deposit("case-deposit")
        request = ParcelRequest.objects.get(pk=capture.order.delivery_request_id)
        ParcelRequest.objects.filter(pk=request.pk).update(status="cancelled")
        request.refresh_from_db()
        deliver_stripe_dispute(
            self.client, capture, "dp_deposit", "needs_response", "charge.dispute.created"
        )
        hold = FinanceHold.objects.get(source_attempt=capture, kind="provider_dispute")
        end = capture.succeeded_at + timedelta(days=180)
        cutoff = end - timedelta(days=90)
        assert not request_due(request, cutoff, lock=False, now=end)
        deliver_stripe_dispute(
            self.client, capture, "dp_deposit", "lost", "charge.dispute.closed"
        )
        assert not request_due(request, cutoff, lock=False, now=end - timedelta(seconds=1))
        assert request_due(request, cutoff, lock=False, now=end)
        hold.refresh_from_db()
        assert hold.cleared_at is None

    @patch("apps.core.retention.storage_for")
    @patch("apps.core.retention.store_for_bucket")
    def test_card_window_and_unresolved_chargeback_protect_every_case_copy(self, bucket, storage):
        attempt = pending_test_capture(self.order, provider="stripe")
        assert reconcile_test_capture(attempt) == "applied"
        PaymentAttempt.objects.filter(pk=attempt.pk).update(provider_charge_id="ch_case")
        attempt.refresh_from_db()
        message = ChatMessage.objects.create(
            match_id=self.deal.match_id, sender=self.world.sender, body="case"
        )
        contact = DealRecipient.objects.create(
            deal=self.deal, created_by=self.world.sender, full_name="Receiver",
            email="receiver@example.test",
        )
        photo = ParcelMedia.objects.create(
            parcel_id=self.deal.delivery_request_id, uploaded_by=self.world.sender,
            object_key="parcels/card.jpg", bucket="parcel",
        )
        self.close()
        Payout.objects.filter(deal=self.deal).update(status="cancelled")
        end = attempt.succeeded_at + timedelta(days=180)

        def check(now, *, keep):
            purge_case_data(now=now)
            purge_expired_media(now=now)
            message.refresh_from_db()
            assert bool(message.body) == keep
            assert DealRecipient.objects.filter(pk=contact.pk).exists() == keep
            assert ParcelMedia.objects.filter(pk=photo.pk).exists() == keep

        check(end - timedelta(microseconds=1), keep=True)
        assert deal_due(self.deal, now=end, cutoff=end - timedelta(days=90))
        assert not deal_due(self.deal, now=end, cutoff=end - timedelta(days=200))
        dispute = ProviderDispute.objects.create(
            provider=attempt.provider, provider_mode=attempt.provider_mode,
            provider_object_id="dp_case", source_charge_id=attempt.provider_charge_id,
            amount_minor=attempt.provider_amount_minor, currency="eur", status="under_review",
        )
        check(end, keep=True)
        dispute.source_attempt = attempt
        dispute.source_charge_id = ""
        dispute.status = "needs_response"
        dispute.save()
        check(end + timedelta(days=365), keep=True)
        bucket.return_value.delete.assert_not_called()
        dispute.status = "won"
        dispute.save()
        check(end + timedelta(days=365), keep=False)
        bucket.return_value.delete.assert_called_once_with(photo.object_key)

    @patch("apps.core.retention.storage_for")
    @patch("apps.core.retention.store_for_bucket")
    def test_attached_parcel_respects_both_holds_and_retries_the_same_object(
        self, bucket, storage
    ):
        row = ParcelMedia.objects.create(
            parcel_id=self.deal.delivery_request_id,
            uploaded_by=self.world.sender,
            object_key="parcels/unique.jpg",
            bucket="parcel",
        )
        self.close()
        hold = RetentionHold.objects.create(
            user=self.world.traveler, reference="order-39"
        )
        purge_expired_media(now=self.now)
        bucket.return_value.delete.assert_not_called()
        hold.released_at = timezone.now()
        hold.save(update_fields=["released_at"])
        finance = FinanceHold.objects.create(
            deal=self.deal,
            kind="manual",
            reason_code="review",
            source_reference="manual-1",
        )
        purge_expired_media(now=self.now)
        bucket.return_value.delete.assert_not_called()
        FinanceHold.objects.filter(pk=finance.pk).update(cleared_at=timezone.now())
        bucket.return_value.delete.side_effect = [OSError(), None]
        purge_expired_media(now=self.now)
        assert ParcelMedia.objects.filter(pk=row.pk).exists()
        with patch("apps.core.case_retention.timezone.now", return_value=self.now):
            assert delivery_media_expired(parcel=row.parcel)
            assert delivery_media_expired(deal=self.deal)
        purge_expired_media(now=self.now)
        assert not ParcelMedia.objects.filter(pk=row.pk).exists()
        assert [call.args[0] for call in bucket.return_value.delete.call_args_list] == [
            row.object_key
        ] * 2

    @patch("apps.core.retention.storage_for")
    @patch("apps.core.retention.store_for_bucket")
    def test_incident_file_waits_for_closure_and_keeps_claim_history(
        self, bucket, storage
    ):
        from apps.problems.models import ShipmentProblem

        self.close()
        problem = ShipmentProblem.objects.create(
            deal=self.deal,
            reported_by=self.world.sender,
            reporter_role="sender",
            status="escalated",
            escalated_at=timezone.now(),
            stage="in_transit",
            kind="parcel_lost",
            claim_eur_cents=500,
            claim_outcome="pending",
            photo_bucket="private",
            photo_key="problems/1/private.jpg",
            photo_attached_at=timezone.now(),
            photo_sha256="1" * 64,
        )
        purge_expired_media(now=self.now)
        bucket.return_value.delete.assert_not_called()
        ShipmentProblem.objects.filter(pk=problem.pk).update(
            status="closed",
            closed_by=self.world.admin,
            closed_at=self.cutoff,
            closed_reason="Reviewed",
            claim_outcome="recorded",
        )
        purge_expired_media(now=self.now)
        purge_expired_media(now=self.now)
        bucket.return_value.delete.assert_called_once_with(problem.photo_key)
        problem.refresh_from_db()
        assert problem.photo_deleted_at == self.now and not problem.has_photo
        assert (problem.claim_eur_cents, problem.claim_outcome) == (500, "recorded")

    def test_bounded_cursor_rotates_past_a_permanent_hold(self):
        rows = Deal.objects.filter(pk=self.deal.pk)
        assert not candidate_ids("test-case", rows, 0)
        assert candidate_ids("test-case", rows, 1) == [self.deal.pk]
        another = build_scenario(prefix="case-second").accept()
        assert candidate_ids("test-case", Deal.objects.all(), 1) == [another.pk]
        assert candidate_ids("test-case", Deal.objects.all(), 1) == [self.deal.pk]

    @patch(
        "apps.core.retention.retention_days",
        return_value={
            "chat": 2,
            "contacts": 7,
            "payment_evidence": 11,
            "delivery_media": 14,
        },
    )
    @patch("apps.finance.payout_evidence_retention.purge_payment_evidence")
    def test_each_class_uses_its_period(self, purge_payout, policy):
        self.close()
        contact = DealRecipient.objects.create(
            deal=self.deal,
            created_by=self.world.sender,
            full_name="Receiver",
            email="guest@example.test",
        )
        message = ChatMessage.objects.create(
            match_id=self.deal.match_id, sender=self.world.sender, body="private"
        )
        now = timezone.now() + timedelta(days=3)
        purge_case_data(now=now, limit=2)
        purge_payout.assert_called_once_with(now=now, days=11, limit=2)
        message.refresh_from_db()
        assert not message.body
        assert DealRecipient.objects.filter(pk=contact.pk).exists()
        purge_case_data(now=now + timedelta(days=5), limit=2)
        assert not DealRecipient.objects.filter(pk=contact.pk).exists()
