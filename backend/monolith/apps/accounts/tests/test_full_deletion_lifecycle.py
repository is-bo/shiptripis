"""Full account deletion: blockers, auto-closing, sweep, completion email, Apple, bans, holds and ID retention."""

from __future__ import annotations

import base64
import json
from datetime import timedelta
from html import escape
from unittest.mock import Mock, patch
from uuid import uuid4

import pytest
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.accounts import apple_revoke, deletion
from apps.accounts.deletion import (
    BLOCKER_DELIVERIES,
    BLOCKER_DISPUTES,
    BLOCKER_JOURNEYS,
    BLOCKER_PAYMENTS,
    BLOCKER_PAYOUTS,
    BLOCKER_PRESERVATION,
    BLOCKER_PROBLEMS,
    BLOCKER_REFUNDS,
    BLOCKER_REQUESTS,
    BLOCKERS,
    DELETED_EMAIL_DOMAIN,
    blockers_for,
    confirm_leaving,
    sweep_leaving_accounts,
)
from apps.accounts.models import (
    AccountDeletionRequest,
    OAuthIdentity,
    ProfilePhoto,
    User,
)
from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder, png, upload
from apps.accounts.tests.test_store_account_deletion import (
    APPLE_SETTINGS,
    PASSWORD,
    apple_answers,
    apple_id_token,
)
from apps.admin_helper.tests.world import make_staff
from apps.admin_panel import staff_actions
from apps.admin_panel.permissions import AdminRole
from apps.chat.models import ChatMessage, ChatMessageReport
from apps.core.models import RetentionHold
from apps.core.retention import MEDIA_RETENTION_DAYS, purge_expired_access, purge_expired_media
from apps.core.tests.l10_world import DRIVE, AcceptanceWorld, api
from apps.deals.models import Deal
from apps.discovery.models import ListingReport, PublicProfile, RouteAlert
from apps.discovery.tests.support import STATIC_STORES
from apps.disputes.models import Dispute
from apps.finance import jobs
from apps.finance.models import (
    LedgerEntry,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
    Payout,
    PayoutAttempt,
    PayoutProviderOperation,
    ProviderDispute,
    StripeDisbursement,
    StripeDisbursementAllocation,
)
from apps.finance.tests.factories import (
    build_scenario,
    pending_test_capture,
    reconcile_test_capture,
    request_like,
)
from apps.kyc.models import KycSubmission
from apps.matching.models import Match, Offer
from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import dispatch_message, render_parts
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.problems.models import ShipmentProblem
from apps.ratings.models import Rating, RatingReport
from apps.trips.models import Journey, JourneyLeg

pytestmark = pytest.mark.usefixtures("simulated_stripe")

DELETION_URL = reverse("me-deletion")
ME_URL = reverse("me")

PAYOUT_KEYS = {
    "PAYOUT_DATA_KEYRING": json.dumps({"k1": base64.b64encode(b"e" * 32).decode()}),
    "PAYOUT_DATA_ACTIVE_KEY_ID": "k1",
    "PAYOUT_ACCOUNT_FINGERPRINT_KEY": base64.b64encode(b"f" * 32).decode(),
}


def _make_member(email: str, *, full_name: str = "Nadia Test", language: str = "en", **extra) -> User:
    extra.setdefault("is_email_verified", True)
    return User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name=full_name,
        preferred_language=language,
        **extra,
    )


def _delete(user: User, **body):
    return api(user).post(DELETION_URL, body, format="json")


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class BlockerMatrixTests(AcceptanceWorld, TestCase):
    """Every blocker alone, non-blockers, and exact contract ordering."""

    def setUp(self):
        cache.clear()
        self.build_acceptance_world()
        self.sender.set_password(PASSWORD)
        self.sender.save(update_fields=("password",))
        self.traveler.set_password(PASSWORD)
        self.traveler.save(update_fields=("password",))

    def _funded_deal(self) -> tuple[Journey, DeliveryRequest, Deal]:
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
        return journey, parcel, deal

    def _close_deal_trip_and_parcel(self, journey: Journey, parcel: DeliveryRequest, deal: Deal):
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
        ParcelRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.COMPLETED)
        JourneyLeg.objects.filter(journey=journey).update(
            depart_at=self.now - timedelta(days=2), arrive_at=None
        )
        Payout.objects.filter(deal=deal).update(status=Payout.Status.CANCELLED)

    def test_open_problems_only_escalated_and_acknowledged_block_both_parties(self):
        journey, parcel, deal = self._funded_deal()
        self._close_deal_trip_and_parcel(journey, parcel, deal)
        assert blockers_for(self.sender) == ()
        assert blockers_for(self.traveler) == ()

        problem = ShipmentProblem.objects.create(
            deal=deal,
            reported_by=self.sender,
            reporter_role=ShipmentProblem.Role.SENDER,
            kind=ShipmentProblem.Kind.OTHER,
            status=ShipmentProblem.Status.OPEN,
        )
        # Plain OPEN is not closed by staff and must never block forever.
        assert blockers_for(self.sender) == ()
        assert blockers_for(self.traveler) == ()

        now = timezone.now()
        ShipmentProblem.objects.filter(pk=problem.pk).update(
            status=ShipmentProblem.Status.ESCALATED, escalated_at=now
        )
        assert blockers_for(self.sender) == (BLOCKER_PROBLEMS,)
        assert blockers_for(self.traveler) == (BLOCKER_PROBLEMS,)

        ShipmentProblem.objects.filter(pk=problem.pk).update(
            status=ShipmentProblem.Status.ACKNOWLEDGED,
            acknowledged_by=self.trust,
            acknowledged_at=now,
            acknowledged_reason="Staff reviewing",
        )
        assert blockers_for(self.sender) == (BLOCKER_PROBLEMS,)
        assert blockers_for(self.traveler) == (BLOCKER_PROBLEMS,)

        ShipmentProblem.objects.filter(pk=problem.pk).update(
            status=ShipmentProblem.Status.CLOSED,
            closed_by=self.trust,
            closed_at=now,
            closed_reason="Handled",
        )
        assert blockers_for(self.sender) == ()
        assert blockers_for(self.traveler) == ()

    def test_each_remaining_blocker_blocks_alone_and_clears_when_closed(self):
        journey, parcel, deal = self._funded_deal()
        self._close_deal_trip_and_parcel(journey, parcel, deal)
        assert blockers_for(self.sender) == ()
        assert blockers_for(self.traveler) == ()

        # open_deliveries alone (both sender and traveler).
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.IN_TRANSIT)
        assert blockers_for(self.sender) == (BLOCKER_DELIVERIES,)
        assert blockers_for(self.traveler) == (BLOCKER_DELIVERIES,)
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
        assert blockers_for(self.sender) == ()

        # open_disputes alone (both sender and traveler).
        dispute = Dispute.objects.create(
            deal=deal,
            opened_by=self.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            status=Dispute.Status.OPEN,
            category=Dispute.Category.OTHER,
            reason_text="Single blocker test",
        )
        assert blockers_for(self.sender) == (BLOCKER_DISPUTES,)
        assert blockers_for(self.traveler) == (BLOCKER_DISPUTES,)
        Dispute.objects.filter(pk=dispute.pk).update(
            status=Dispute.Status.CLOSED, closed_at=timezone.now()
        )
        assert blockers_for(self.sender) == ()

        # pending_refunds alone (pending, processing, and requires_manual_action).
        attempt = PaymentAttempt.objects.filter(
            order__owner=self.sender, status=PaymentAttempt.Status.SUCCEEDED
        ).first()
        assert attempt is not None
        order = attempt.order
        refund = PaymentRefund.objects.create(
            order=order,
            attempt=attempt,
            amount_eur_cents=100,
            provider_amount_minor=100,
            provider="stripe",
            reason=PaymentRefund.Reason.DISPUTE_RESOLUTION,
            status=PaymentRefund.Status.PENDING,
            idempotency_key="single-blk-ref",
        )
        assert blockers_for(self.sender) == (BLOCKER_REFUNDS,)
        PaymentRefund.objects.filter(pk=refund.pk).update(
            status=PaymentRefund.Status.FAILED, requires_manual_action=True
        )
        assert blockers_for(self.sender) == (BLOCKER_REFUNDS,)
        PaymentRefund.objects.filter(pk=refund.pk).update(
            status=PaymentRefund.Status.SUCCEEDED,
            requires_manual_action=False,
            succeeded_at=timezone.now(),
        )
        assert blockers_for(self.sender) == ()

        # open_requests alone.
        ParcelRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.OPEN)
        assert blockers_for(self.sender) == (BLOCKER_REQUESTS,)
        ParcelRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.COMPLETED)
        assert blockers_for(self.sender) == ()

        # active_journeys alone (future departure blocks, past does not).
        JourneyLeg.objects.filter(journey=journey).update(
            depart_at=self.now + timedelta(hours=5)
        )
        assert blockers_for(self.traveler) == (BLOCKER_JOURNEYS,)
        JourneyLeg.objects.filter(journey=journey).update(
            depart_at=self.now - timedelta(days=2)
        )
        assert blockers_for(self.traveler) == ()

        # preservation_order alone.
        hold = RetentionHold.objects.create(user=self.sender, reference="HOLD-ONE")
        assert blockers_for(self.sender) == (BLOCKER_PRESERVATION,)
        RetentionHold.objects.filter(pk=hold.pk).update(released_at=timezone.now())
        assert blockers_for(self.sender) == ()

    def test_a_paid_payout_blocks_until_the_bank_confirms_it(self):
        journey, parcel, deal = self._funded_deal()
        self._close_deal_trip_and_parcel(journey, parcel, deal)
        payout = Payout.objects.get(deal=deal)

        disbursement = _bank_transfer(payout, settled=False)
        assert blockers_for(self.traveler) == (BLOCKER_PAYOUTS,)

        StripeDisbursement.objects.filter(pk=disbursement.pk).update(
            status=StripeDisbursement.Status.PAID, paid_at=timezone.now()
        )
        PayoutProviderOperation.objects.filter(disbursement=disbursement).update(
            provider_object_status="paid"
        )
        assert blockers_for(self.traveler) == ()

    def test_pending_payments_covers_non_terminal_attention_and_open_provider_disputes(self):
        world = build_scenario(prefix="blocker-pay")
        deal = world.accept_with_balance_due()
        order = world.balance_order()
        # (a) Non-terminal payment attempt on an open order.
        attempt = pending_test_capture(order, provider="stripe")
        # Close deal, parcel, payout & any refunds so only pending_payments remains.
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
        ParcelRequest.objects.filter(pk=deal.delivery_request_id).update(
            status=ParcelRequest.Status.COMPLETED
        )
        Payout.objects.filter(deal=deal).update(status=Payout.Status.CANCELLED)
        PaymentRefund.objects.filter(order__owner=world.sender).update(
            status=PaymentRefund.Status.SUCCEEDED, succeeded_at=timezone.now()
        )
        assert blockers_for(world.sender) == (BLOCKER_PAYMENTS,)

        # Once captured cleanly (on an active deal), stops blocking.
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.PAYMENT_REQUIRED)
        assert reconcile_test_capture(attempt) == "applied"
        Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
        Payout.objects.filter(deal=deal).update(status=Payout.Status.CANCELLED)
        attempt.refresh_from_db()
        PaymentAttempt.objects.filter(pk=attempt.pk).update(provider_charge_id="ch_del_1")
        assert blockers_for(world.sender) == ()

        # (b) Payment attention item (unapplied capture without settled refund).
        PaymentAttempt.objects.filter(pk=attempt.pk).update(is_unapplied=True)
        assert blockers_for(world.sender) == (BLOCKER_PAYMENTS,)
        PaymentAttempt.objects.filter(pk=attempt.pk).update(is_unapplied=False)
        assert blockers_for(world.sender) == ()

        # (c1) Open provider dispute linked via source_attempt.
        dp1 = ProviderDispute.objects.create(
            provider=attempt.provider,
            provider_mode=attempt.provider_mode,
            provider_object_id="dp_fk_1",
            source_attempt=attempt,
            amount_minor=attempt.provider_amount_minor,
            currency="eur",
            status="needs_response",
        )
        assert blockers_for(world.sender) == (BLOCKER_PAYMENTS,)
        ProviderDispute.objects.filter(pk=dp1.pk).update(status="won")
        assert blockers_for(world.sender) == ()

        # (c2) Open provider dispute matched only via source_charge_id (FK null).
        dp2 = ProviderDispute.objects.create(
            provider=attempt.provider,
            provider_mode=attempt.provider_mode,
            provider_object_id="dp_chg_1",
            source_charge_id="ch_del_1",
            amount_minor=attempt.provider_amount_minor,
            currency="eur",
            status="under_review",
        )
        assert blockers_for(world.sender) == (BLOCKER_PAYMENTS,)
        ProviderDispute.objects.filter(pk=dp2.pk).update(status="lost")
        assert blockers_for(world.sender) == ()

    def test_undecided_chat_listing_and_rating_reports_do_not_block(self):
        journey, parcel, deal = self._funded_deal()
        self._close_deal_trip_and_parcel(journey, parcel, deal)
        message = ChatMessage.objects.create(
            match_id=deal.match_id, sender=self.sender, body="Hello"
        )
        ChatMessageReport.objects.create(
            message=message,
            reporter=self.traveler,
            reason=ChatMessageReport.Reason.OTHER,
            status=ChatMessageReport.Status.OPEN,
        )
        profile = PublicProfile.objects.create(user=self.sender)
        ListingReport.objects.create(
            kind=ListingReport.Kind.PROFILE,
            target_id=profile.pk,
            subject=self.sender,
            reporter=self.traveler,
            reason=ListingReport.Reason.OTHER,
            status=ListingReport.Status.OPEN,
        )
        rating = Rating.objects.create(
            deal=deal,
            rater=self.sender,
            ratee=self.traveler,
            rater_role=Rating.RaterRole.SENDER,
            score=5,
            comment="Great",
            review_window_ends_at=self.now + timedelta(days=7),
        )
        RatingReport.objects.create(
            rating=rating,
            reporter=self.traveler,
            reason=RatingReport.Reason.OTHER,
            status=RatingReport.Status.OPEN,
        )
        assert blockers_for(self.sender) == ()
        assert blockers_for(self.traveler) == ()

    def test_all_nine_blockers_return_in_exact_contract_order(self):
        journey, parcel, deal = self._funded_deal()
        # Traveler already has open_deliveries, pending_payouts, and active_journeys;
        # add the remaining six blockers on traveler so all 9 stand at once.
        Dispute.objects.create(
            deal=deal,
            opened_by=self.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            status=Dispute.Status.OPEN,
            category=Dispute.Category.OTHER,
            reason_text="Dispute",
        )
        ShipmentProblem.objects.create(
            deal=deal,
            reported_by=self.sender,
            reporter_role=ShipmentProblem.Role.SENDER,
            kind=ShipmentProblem.Kind.PARCEL_LOST,
            status=ShipmentProblem.Status.ESCALATED,
            escalated_at=timezone.now(),
        )
        trav_parcel = request_like(
            parcel, sender=self.traveler, status=ParcelRequest.Status.OPEN
        )
        trav_order = PaymentOrder.objects.create(
            owner=self.traveler,
            delivery_request=trav_parcel,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            amount_eur_cents=1000,
            status=PaymentOrder.Status.PENDING,
        )
        trav_attempt = PaymentAttempt.objects.create(
            order=trav_order,
            payer=self.traveler,
            provider="stripe",
            amount_eur_cents=1000,
            provider_amount_minor=1000,
            payment_currency="EUR",
            status=PaymentAttempt.Status.SUCCEEDED,
            succeeded_at=timezone.now(),
            idempotency_key="all9-att-1",
        )
        PaymentRefund.objects.create(
            order=trav_order,
            attempt=trav_attempt,
            amount_eur_cents=100,
            provider_amount_minor=100,
            provider="stripe",
            reason=PaymentRefund.Reason.DISPUTE_RESOLUTION,
            status=PaymentRefund.Status.PENDING,
            idempotency_key="ord-ref-1",
        )
        pending_test_capture(trav_order, provider="stripe")
        RetentionHold.objects.create(user=self.traveler, reference="HOLD-ALL")

        assert blockers_for(self.traveler) == BLOCKERS
        assert BLOCKERS == (
            BLOCKER_DELIVERIES,
            BLOCKER_DISPUTES,
            BLOCKER_PROBLEMS,
            BLOCKER_PAYOUTS,
            BLOCKER_REFUNDS,
            BLOCKER_PAYMENTS,
            BLOCKER_REQUESTS,
            BLOCKER_JOURNEYS,
            BLOCKER_PRESERVATION,
        )


def _bank_transfer(payout: Payout, *, settled: bool) -> StripeDisbursement:
    """The payout is paid out by Stripe; ``settled`` says whether the bank confirmed it."""

    now = timezone.now()
    status = StripeDisbursement.Status
    reference = f"po_test_{payout.pk}"
    Payout.objects.filter(pk=payout.pk).update(
        status=Payout.Status.PAID,
        eligible_at=now,
        paid_at=now,
        block_reason="",
        provider_payout_id=reference,
    )
    attempt = PayoutAttempt.objects.create(
        payout=payout,
        sequence=1,
        instruction_version=payout.method_version,
        amount_eur_cents=payout.amount_eur_cents,
        currency=payout.payout_currency,
        rail=payout.method,
        provider_mode=payout.provider_mode,
        status=PayoutAttempt.Status.ACCEPTED,
        idempotency_key=f"attempt-{payout.pk}",
        request_fingerprint="a" * 64,
    )
    disbursement = StripeDisbursement.objects.create(
        account=payout.stripe_account,
        provider_mode=payout.provider_mode,
        provider_payout_id=reference,
        amount_minor=payout.amount_eur_cents,
        currency="EUR",
        status=status.PAID if settled else status.PENDING,
        paid_at=now if settled else None,
    )
    StripeDisbursementAllocation.objects.create(
        disbursement=disbursement,
        payout=payout,
        attempt=attempt,
        amount_eur_cents=payout.amount_eur_cents,
        active=True,
    )
    PayoutProviderOperation.objects.create(
        attempt=attempt,
        disbursement=disbursement,
        kind="bank_payout_create",
        provider_mode=payout.provider_mode,
        sequence=1,
        status="accepted",
        provider_object_status="paid" if settled else "pending",
        idempotency_key=f"bank-{payout.pk}",
        request_fingerprint="b" * 64,
    )
    return disbursement


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class CombinedBlockersOrderTests(TestCase):
    """Delivery + dispute + refund + payout combined, closed in different orders."""

    def _build_combined(self, prefix: str):
        world = build_scenario(prefix=prefix)
        deal = world.accept()
        traveler = world.traveler
        traveler.set_password(PASSWORD)
        traveler.preferred_language = "fr"
        traveler.save(update_fields=("password", "preferred_language"))

        # Make the trip departed so only delivery + dispute + refund + payout stand on traveler.
        JourneyLeg.objects.filter(journey=deal.journey).update(
            depart_at=timezone.now() - timedelta(days=2), arrive_at=None
        )
        dispute = Dispute.objects.create(
            deal=deal,
            opened_by=world.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            status=Dispute.Status.OPEN,
            category=Dispute.Category.OTHER,
            reason_text="Combined case",
        )
        trav_parcel = request_like(
            world.delivery_request, sender=traveler, status=ParcelRequest.Status.COMPLETED
        )
        trav_order = PaymentOrder.objects.create(
            owner=traveler,
            delivery_request=trav_parcel,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            amount_eur_cents=500,
            status=PaymentOrder.Status.PAID,
            paid_eur_cents=500,
            paid_at=timezone.now(),
        )
        trav_attempt = PaymentAttempt.objects.create(
            order=trav_order,
            payer=traveler,
            provider="stripe",
            amount_eur_cents=500,
            provider_amount_minor=500,
            payment_currency="EUR",
            status=PaymentAttempt.Status.SUCCEEDED,
            succeeded_at=timezone.now(),
            idempotency_key=f"comb-att-{prefix}",
        )
        refund = PaymentRefund.objects.create(
            order=trav_order,
            attempt=trav_attempt,
            amount_eur_cents=200,
            provider_amount_minor=200,
            provider="stripe",
            reason=PaymentRefund.Reason.DISPUTE_RESOLUTION,
            status=PaymentRefund.Status.PENDING,
            idempotency_key=f"comb-ref-{prefix}",
        )
        payout = Payout.objects.get(deal=deal)
        return traveler, deal, dispute, refund, payout

    def _close_step(self, kind: str, *, deal, dispute, refund, payout):
        now = timezone.now()
        if kind == "delivery":
            Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
        elif kind == "dispute":
            Dispute.objects.filter(pk=dispute.pk).update(
                status=Dispute.Status.CLOSED, closed_at=now
            )
        elif kind == "refund":
            PaymentRefund.objects.filter(pk=refund.pk).update(
                status=PaymentRefund.Status.SUCCEEDED, succeeded_at=now
            )
        elif kind == "payout":
            _bank_transfer(payout, settled=True)

    def test_combined_blockers_erase_only_when_the_last_closes_in_any_order(self):
        orders = (
            ("delivery", "dispute", "refund", "payout"),
            ("payout", "refund", "dispute", "delivery"),
            ("dispute", "payout", "delivery", "refund"),
        )
        for index, sequence in enumerate(orders):
            with self.subTest(order=sequence):
                sender, deal, dispute, refund, payout = self._build_combined(f"comb-{index}")
                original_email = sender.email
                resp = _delete(sender, password=PASSWORD, finish_open=True)
                assert resp.status_code == 202
                ref = resp.data["request"]["reference"]
                assert resp.data["blockers"] == [
                    BLOCKER_DELIVERIES,
                    BLOCKER_DISPUTES,
                    BLOCKER_PAYOUTS,
                    BLOCKER_REFUNDS,
                ]
                assert api(sender).get(ME_URL).data["deletion_confirmed_at"] is not None

                for step in sequence[:-1]:
                    self._close_step(step, deal=deal, dispute=dispute, refund=refund, payout=payout)
                    assert sweep_leaving_accounts() == 0
                    sender.refresh_from_db()
                    assert sender.deleted_at is None
                    assert not OutboundMessage.objects.filter(
                        key=f"account_deleted:{ref}"
                    ).exists()

                self._close_step(sequence[-1], deal=deal, dispute=dispute, refund=refund, payout=payout)
                # Capture money snapshot before final sweep.
                money_before = (
                    list(Deal.objects.filter(pk=deal.pk).values_list("pk", "status")),
                    list(PaymentOrder.objects.filter(owner=sender).order_by("pk").values_list("pk", "status", "paid_eur_cents")),
                    list(PaymentAttempt.objects.filter(order__owner=sender).order_by("pk").values_list("pk", "status", "amount_eur_cents")),
                    list(PaymentRefund.objects.filter(pk=refund.pk).values_list("pk", "status", "amount_eur_cents")),
                    list(Payout.objects.filter(pk=payout.pk).values_list("pk", "status", "amount_eur_cents")),
                    LedgerEntry.objects.count(),
                )

                assert sweep_leaving_accounts() == 1
                # Second sweep is a no-op.
                assert sweep_leaving_accounts() == 0

                sender.refresh_from_db()
                assert sender.deleted_at is not None
                assert not sender.is_active
                req = AccountDeletionRequest.objects.get(user=sender)
                assert req.reference == ref and req.status == AccountDeletionRequest.Status.COMPLETED

                # Exactly one completion email, in the member's language, with reference only.
                msgs = list(OutboundMessage.objects.filter(key=f"account_deleted:{ref}"))
                assert len(msgs) == 1
                msg = msgs[0]
                assert msg.recipient_user_id is None
                assert msg.to_email == original_email
                assert msg.language == "fr"
                assert msg.kind == OutboundMessage.Kind.SECURITY_EVENT
                assert msg.context == {"event": "account_deleted", "reference": ref}

                # Money rows completely untouched by erasure.
                money_after = (
                    list(Deal.objects.filter(pk=deal.pk).values_list("pk", "status")),
                    list(PaymentOrder.objects.filter(owner=sender).order_by("pk").values_list("pk", "status", "paid_eur_cents")),
                    list(PaymentAttempt.objects.filter(order__owner=sender).order_by("pk").values_list("pk", "status", "amount_eur_cents")),
                    list(PaymentRefund.objects.filter(pk=refund.pk).values_list("pk", "status", "amount_eur_cents")),
                    list(Payout.objects.filter(pk=payout.pk).values_list("pk", "status", "amount_eur_cents")),
                    LedgerEntry.objects.count(),
                )
                assert money_after == money_before


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class ConfirmAutoCloseTests(AcceptanceWorld, TestCase):
    """Confirm hides the member and auto-closes uncommitted parcels, trips and offers."""

    def setUp(self):
        cache.clear()
        self.build_acceptance_world()
        self.sender.set_password(PASSWORD)
        self.sender.save(update_fields=("password",))
        self.traveler.set_password(PASSWORD)
        self.traveler.save(update_fields=("password",))

    def _future_trip(self) -> tuple[Journey, JourneyLeg]:
        depart = self.now + timedelta(hours=6)
        journey = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        self.publish(journey)
        return journey, journey.legs.get()

    def _parcel(self, depart=None) -> DeliveryRequest:
        depart = depart or (self.now + timedelta(hours=6))
        return self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )

    def test_confirm_cancels_unpaid_parcel_and_erases_immediately(self):
        parcel = self._parcel()
        assert parcel.status == ParcelRequest.Status.AWAITING_DEPOSIT
        assert _delete(self.sender, password=PASSWORD).status_code == 409

        resp = _delete(self.sender, password=PASSWORD, finish_open=True)

        assert resp.status_code == 204
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.CANCELLED
        self.sender.refresh_from_db()
        assert self.sender.deleted_at is not None
        # Immediate deletion sends no completion email.
        assert not OutboundMessage.objects.filter(context__event="account_deleted").exists()

    def test_confirm_cancels_paid_parcel_without_traveler_refunds_in_full_and_waits_for_refund(self):
        parcel = self._parcel()
        self.pay_deposit(parcel)
        order = PaymentOrder.objects.get(
            delivery_request=parcel, purpose=PaymentOrder.Purpose.POSTING_DEPOSIT
        )
        paid_cents = int(order.paid_eur_cents)
        assert paid_cents > 0

        resp = _delete(self.sender, password=PASSWORD, finish_open=True)

        assert resp.status_code == 202
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.CANCELLED
        refund = PaymentRefund.objects.get(order=order)
        assert refund.amount_eur_cents == paid_cents
        assert refund.status in (PaymentRefund.Status.PENDING, PaymentRefund.Status.PROCESSING)
        assert resp.data["blockers"] == [BLOCKER_REFUNDS]
        self.sender.refresh_from_db()
        assert self.sender.deleted_at is None

        # Sweep does nothing until the refund succeeds.
        assert sweep_leaving_accounts() == 0
        PaymentRefund.objects.filter(pk=refund.pk).update(
            status=PaymentRefund.Status.SUCCEEDED, succeeded_at=timezone.now()
        )
        assert sweep_leaving_accounts() == 1
        self.sender.refresh_from_db()
        assert self.sender.deleted_at is not None

    def test_confirm_cancels_trip_without_deals_and_erases_immediately(self):
        journey, _leg = self._future_trip()

        resp = _delete(self.traveler, password=PASSWORD, finish_open=True)

        assert resp.status_code == 204
        journey.refresh_from_db()
        assert journey.status == Journey.Status.CANCELLED
        self.traveler.refresh_from_db()
        assert self.traveler.deleted_at is not None

    def test_confirm_leaves_trip_with_funded_deal_untouched(self):
        journey, leg = self._future_trip()
        parcel = self._parcel(leg.depart_at)
        self.pay_deposit(parcel)
        deal = self.accept(self.propose(parcel, journey, leg, leg))
        self.pay_balance(deal)

        resp = _delete(self.traveler, password=PASSWORD, finish_open=True)

        assert resp.status_code == 202
        journey.refresh_from_db()
        deal.refresh_from_db()
        assert journey.status == Journey.Status.ACTIVE
        assert deal.status == Deal.Status.FUNDED
        assert BLOCKER_DELIVERIES in resp.data["blockers"]
        self.traveler.refresh_from_db()
        assert self.traveler.deleted_at is None

    def test_confirm_closes_pending_offers_in_both_directions(self):
        # Direction 1: traveler confirms while an incoming sender offer waits for them.
        journey, leg = self._future_trip()
        parcel = self._parcel(leg.depart_at)
        self.pay_deposit(parcel)
        offer_data = self.propose(parcel, journey, leg, leg)
        offer = Offer.objects.get(pk=offer_data["id"])
        assert offer.status == Offer.Status.PENDING

        resp = _delete(self.traveler, password=PASSWORD, finish_open=True)

        assert resp.status_code == 204
        offer.refresh_from_db()
        assert offer.status == Offer.Status.DECLINED
        assert offer.match.status == Match.Status.CANCELLED
        # Sender's parcel stays open and untouched.
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.OPEN

        # Direction 2: sender confirms while their outgoing offer waits for a traveler.
        traveler2 = self.person("traveler2@example.com")
        self.traveler = traveler2
        journey2, leg2 = self._future_trip()
        offer2_data = self.propose(parcel, journey2, leg2, leg2)
        offer2 = Offer.objects.get(pk=offer2_data["id"])

        resp2 = _delete(self.sender, password=PASSWORD, finish_open=True)

        assert resp2.status_code == 202  # Paid parcel refunded -> pending_refunds
        offer2.refresh_from_db()
        assert offer2.status == Offer.Status.WITHDRAWN
        assert offer2.match.status == Match.Status.CANCELLED
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.CANCELLED

    def test_confirm_hides_profile_photo_and_route_alerts_unless_preservation_hold(self):
        store = StoreRecorder()
        with store.patch():
            PublicProfile.objects.create(user=self.traveler)
            own_alert = RouteAlert.objects.create(
                user=self.traveler,
                watches=RouteAlert.Watches.REQUESTS,
                origin_locality=self.algiers,
                destination_locality=self.setif,
            )
            follower_alert = RouteAlert.objects.create(
                user=self.sender,
                watches=RouteAlert.Watches.TRIPS,
                origin_locality=self.algiers,
                destination_locality=self.setif,
                subject_user=self.traveler,
            )
            api(self.traveler).put(
                reverse("me-photo"),
                {"photo": upload(png(), content_type="image/png", name="me.png")},
                format="multipart",
            )
            assert ProfilePhoto.objects.filter(
                user=self.traveler, state=ProfilePhoto.State.ACTIVE
            ).exists()

            # Block erasure with an open delivery so confirm stops at 202.
            journey, leg = self._future_trip()
            parcel = self._parcel(leg.depart_at)
            self.pay_deposit(parcel)
            deal = self.accept(self.propose(parcel, journey, leg, leg))
            self.pay_balance(deal)

            resp = _delete(self.traveler, password=PASSWORD, finish_open=True)
            assert resp.status_code == 202
            assert not PublicProfile.objects.filter(user=self.traveler).exists()
            assert not RouteAlert.objects.filter(pk=own_alert.pk).exists()
            follower_alert.refresh_from_db()
            assert not follower_alert.is_active
            assert follower_alert.deactivated_at is not None
            assert not ProfilePhoto.objects.filter(
                user=self.traveler, state=ProfilePhoto.State.ACTIVE
            ).exists()

        # Under a preservation order, confirm keeps profile & photo rows until erasure.
        preserved = _make_member("preserved-hide@example.com")
        PublicProfile.objects.create(user=preserved)
        RetentionHold.objects.create(user=preserved, reference="HOLD-KEEP")
        with store.patch():
            api(preserved).put(
                reverse("me-photo"),
                {"photo": upload(png(), content_type="image/png", name="p.png")},
                format="multipart",
            )
            assert _delete(preserved, password=PASSWORD, finish_open=True).status_code == 202
            assert PublicProfile.objects.filter(user=preserved).exists()
            assert ProfilePhoto.objects.filter(
                user=preserved, state=ProfilePhoto.State.ACTIVE
            ).exists()


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class CompletionEmailAndScrubbingTests(TestCase):
    """Completion email wording in EN/FR/AR, no case details, and address scrubbing."""

    def test_completion_email_renders_in_en_fr_ar_with_reference_only(self):
        expected = {
            "en": ("Your Wassla account is deleted", "contact support"),
            "fr": ("Votre compte Wassla a été supprimé", "contactez l'assistance"),
            "ar": ("تم حذف حسابك في Wassla", "اتصل بالدعم"),
        }
        for lang, (subject_part, body_part) in expected.items():
            with self.subTest(language=lang):
                msg = OutboundMessage(
                    kind=OutboundMessage.Kind.SECURITY_EVENT,
                    key=f"account_deleted:DEL-{lang.upper()}1234",
                    to_email=f"{lang}@example.com",
                    recipient_user=None,
                    language=lang,
                    context={"event": "account_deleted", "reference": f"DEL-{lang.upper()}1234"},
                )
                subject, text, html = render_parts(msg)
                assert subject_part in subject
                assert body_part in text and escape(body_part) in html
                assert f"DEL-{lang.upper()}1234" in text
                for forbidden in ("open_deliveries", "preservation_order", "blocker"):
                    assert forbidden not in text and forbidden not in html

    @override_settings(
        TRANSACTIONAL_EMAIL_ENABLED=True,
        EMAIL_ACTIVATION_NOT_BEFORE="",
        EMAIL_BACKEND="django.core.mail.backends.locmem.EmailBackend",
    )
    def test_completion_email_address_is_scrubbed_on_dispatch_and_kept_for_retries(self):
        member = _make_member("scrub-me@example.com", language="en")
        hold = RetentionHold.objects.create(user=member, reference="H-EMAIL")
        assert _delete(member, password=PASSWORD, finish_open=True).status_code == 202
        RetentionHold.objects.filter(pk=hold.pk).update(released_at=timezone.now())
        assert sweep_leaving_accounts() == 1

        req = AccountDeletionRequest.objects.get(user=member)
        msg = OutboundMessage.objects.get(key=f"account_deleted:{req.reference}")
        assert msg.to_email == "scrub-me@example.com"
        assert msg.recipient_user_id is None

        # Retryable transport error MUST keep the address so retries can deliver.
        with patch("apps.notifications.outbox._xadd_email", side_effect=OSError("redis down")):
            with self.assertRaises(Exception):
                dispatch_message(message_id=msg.pk)
        msg.refresh_from_db()
        assert msg.status == OutboundMessage.Status.PENDING
        assert msg.to_email == "scrub-me@example.com"

        # Once dispatched (terminal), the address must be replaced by the deleted address.
        OutboundMessage.objects.filter(pk=msg.pk).update(
            status=OutboundMessage.Status.DISPATCHED, dispatched_at=timezone.now()
        )
        purge_expired_access(now=timezone.now())
        msg.refresh_from_db()
        assert msg.to_email.endswith(f"@{DELETED_EMAIL_DOMAIN}")
        assert "scrub-me@example.com" not in msg.to_email


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS, **APPLE_SETTINGS)
class AppleStagedDeletionTests(TestCase):
    """Apple token exchange at confirm, sealed storage, retry on revoke 503, wipe on erase."""

    def setUp(self):
        cache.clear()
        self.member = _make_member("apple-staged@example.com")
        OAuthIdentity.objects.create(
            user=self.member, provider=OAuthIdentity.Provider.APPLE, subject="a-staged"
        )
        PublicProfile.objects.create(user=self.member)

    def test_exchange_refused_or_unavailable_at_confirm_changes_nothing(self):
        RetentionHold.objects.create(user=self.member, reference="HOLD-A1")
        for response, expected_status, expected_code in (
            ((400, {"error": "invalid_grant"}), 400, "apple_authorization_refused"),
            ((200, {"refresh_token": "tok", "id_token": apple_id_token("wrong-sub")}), 400, "apple_authorization_refused"),
            ((400, {"error": "invalid_client"}), 503, "apple_revoke_unavailable"),
            ((500, {}), 503, "apple_revoke_unavailable"),
        ):
            with self.subTest(code=expected_code, response=response), apple_answers(response):
                res = _delete(
                    self.member,
                    password=PASSWORD,
                    apple_authorization_code="code-bad",
                    finish_open=True,
                )
                assert res.status_code == expected_status
                assert res.data["code"] == expected_code
                self.member.refresh_from_db()
                assert self.member.deletion_confirmed_at is None
                assert not AccountDeletionRequest.objects.exists()
                assert PublicProfile.objects.filter(user=self.member).exists()

    def test_apple_token_sealed_until_erasure_and_retried_when_revoke_unavailable(self):
        hold = RetentionHold.objects.create(user=self.member, reference="HOLD-A2")
        with apple_answers(
            (
                200,
                {
                    "refresh_token": "secret-apple-refresh-tok",
                    "id_token": apple_id_token("a-staged"),
                },
            ),
        ) as post:
            res = _delete(
                self.member,
                password=PASSWORD,
                apple_authorization_code="code-ok",
                finish_open=True,
            )
        assert res.status_code == 202
        assert post.call_count == 1  # Only exchanged; revoke waits until blockers clear.

        req = AccountDeletionRequest.objects.get(user=self.member)
        assert req.apple_token_sealed != ""
        assert "secret-apple-refresh-tok" not in req.apple_token_sealed

        # Lift hold, then Apple revoke is unavailable (503) -> stays limited, not erased.
        RetentionHold.objects.filter(pk=hold.pk).update(released_at=timezone.now())
        with apple_answers((503, {})), self.assertLogs("apps.accounts.deletion", level="WARNING") as logs:
            assert sweep_leaving_accounts() == 0
        assert any("accounts.deletion_apple_revoke_unavailable" in line for line in logs.output)
        assert "secret-apple-refresh-tok" not in "\n".join(logs.output)
        self.member.refresh_from_db()
        assert self.member.deleted_at is None
        req.refresh_from_db()
        assert req.apple_token_sealed != ""

        # Next pass: Apple revoke succeeds -> erased and sealed token cleared.
        with apple_answers((200, {})) as post2:
            assert sweep_leaving_accounts() == 1
        assert post2.call_count == 1
        assert post2.call_args.args[0] == apple_revoke.REVOKE_URL
        assert post2.call_args.kwargs["data"]["token"] == "secret-apple-refresh-tok"
        assert post2.call_args.kwargs["data"]["token_type_hint"] == "refresh_token"
        self.member.refresh_from_db()
        assert self.member.deleted_at is not None
        req.refresh_from_db()
        assert req.status == AccountDeletionRequest.Status.COMPLETED
        assert req.apple_token_sealed == ""
        assert not OAuthIdentity.objects.filter(user=self.member).exists()


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class BanHoldAndSweepTests(TestCase):
    """Ban while leaving, restore, preservation placed/lifted while leaving, sweep resilience."""

    def setUp(self):
        cache.clear()
        self.owner = make_staff("sweep-owner@example.test", AdminRole.SUPER_ADMIN)

    def test_ban_while_leaving_continues_deletion_and_restore_clears_ban_hash(self):
        # Case 1: banned while leaving -> deletion proceeds once blocker clears, keeps is_banned & hash.
        m1 = _make_member("ban-leaving@example.com")
        hold1 = RetentionHold.objects.create(user=m1, reference="H-BL1")
        assert _delete(m1, password=PASSWORD, finish_open=True).status_code == 202
        staff_actions.set_account_ban(actor=self.owner, user_id=m1.pk, banned=True, reason="Abuse")
        RetentionHold.objects.filter(pk=hold1.pk).update(released_at=timezone.now())

        assert sweep_leaving_accounts() == 1
        m1.refresh_from_db()
        assert m1.deleted_at is not None
        assert m1.is_banned is True
        assert AccountDeletionRequest.objects.get(user=m1).banned_email_hash != ""

        # Case 2: banned while leaving, then restored before erasure -> erased without ban hash.
        m2 = _make_member("ban-restore-leaving@example.com")
        hold2 = RetentionHold.objects.create(user=m2, reference="H-BL2")
        assert _delete(m2, password=PASSWORD, finish_open=True).status_code == 202
        staff_actions.set_account_ban(actor=self.owner, user_id=m2.pk, banned=True, reason="Mistake")
        staff_actions.set_account_ban(actor=self.owner, user_id=m2.pk, banned=False, reason="Restored")
        RetentionHold.objects.filter(pk=hold2.pk).update(released_at=timezone.now())

        assert sweep_leaving_accounts() == 1
        m2.refresh_from_db()
        assert m2.deleted_at is not None
        assert m2.is_banned is False
        assert AccountDeletionRequest.objects.get(user=m2).banned_email_hash == ""

    def test_preservation_order_placed_and_lifted_while_leaving(self):
        member = _make_member("hold-mid@example.com")
        parcel = ParcelRequest.objects.create(
            sender=member, kind=ParcelRequest.Kind.DELIVERY, status=ParcelRequest.Status.OPEN
        )
        assert _delete(member, password=PASSWORD, finish_open=True).status_code == 202

        hold = RetentionHold.objects.create(user=member, reference="H-MID")
        ParcelRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.CANCELLED)

        assert sweep_leaving_accounts() == 0
        member.refresh_from_db()
        assert member.deleted_at is None
        assert AccountDeletionRequest.objects.get(user=member).blockers == [BLOCKER_PRESERVATION]

        RetentionHold.objects.filter(pk=hold.pk).update(released_at=timezone.now())
        assert sweep_leaving_accounts() == 1
        member.refresh_from_db()
        assert member.deleted_at is not None

    def test_sweep_is_bounded_oldest_first_survives_member_error_and_worker_crash(self):
        now = timezone.now()
        members = [_make_member(f"sweep-{i}@example.com") for i in range(3)]
        for i, m in enumerate(members):
            confirm_leaving(m, blockers=())
            AccountDeletionRequest.objects.filter(user=m).update(
                updated_at=now - timedelta(hours=10 - i)
            )

        # Bounded: limit=2 erases the 2 oldest-checked first.
        assert sweep_leaving_accounts(limit=2) == 2
        for m in members[:2]:
            m.refresh_from_db()
            assert m.deleted_at is not None
        members[2].refresh_from_db()
        assert members[2].deleted_at is None

        # Error on one member never stops the next.
        m_fail = _make_member("sweep-fail@example.com")
        confirm_leaving(m_fail, blockers=())
        AccountDeletionRequest.objects.filter(user=m_fail).update(
            updated_at=now - timedelta(hours=20)
        )
        real_advance = deletion.advance_leaving

        def flaky(uid, **kwargs):
            if uid == m_fail.pk:
                raise RuntimeError("boom")
            return real_advance(uid, **kwargs)

        with patch.object(deletion, "advance_leaving", side_effect=flaky), self.assertLogs(
            "apps.accounts.deletion", level="ERROR"
        ):
            assert sweep_leaving_accounts(limit=10) == 1
        m_fail.refresh_from_db()
        members[2].refresh_from_db()
        assert m_fail.deleted_at is None
        assert members[2].deleted_at is not None

    def test_worker_crash_between_confirm_and_erase_is_finished_by_hourly_sweep(self):
        member = _make_member("crash-mid@example.com")
        with patch.object(deletion, "advance_leaving", side_effect=RuntimeError("worker died")), self.assertLogs(
            "apps.accounts.deletion", level="ERROR"
        ):
            resp = _delete(member, password=PASSWORD)
        assert resp.status_code == 202
        member.refresh_from_db()
        assert member.deletion_confirmed_at is not None
        assert member.deleted_at is None

        # Hourly pass runs sweep_leaving_accounts and finishes it.
        with patch("apps.core.retention.purge_expired_media"), patch(
            "apps.core.retention.purge_case_data"
        ), patch("apps.core.retention.purge_expired_access"), patch(
            "apps.finance.jobs.expire_unpaid_requests"
        ):
            jobs._purge_expired_media()
        member.refresh_from_db()
        assert member.deleted_at is not None


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class IdPhotoProblemHoldTests(TestCase):
    """_held_users protects ID photos of both deal parties during ESCALATED/ACKNOWLEDGED problems."""

    def test_escalated_and_acknowledged_problems_hold_both_parties_id_photos(self):
        world = build_scenario(prefix="id-prob-hold")
        deal = world.accept()
        now = timezone.now()
        past = now - timedelta(days=MEDIA_RETENTION_DAYS + 1)

        sender_kyc = KycSubmission.objects.create(
            user=world.sender,
            document_type=KycSubmission.DocumentType.PASSPORT,
            idempotency_key=uuid4().hex,
            front_image_key=f"kyc/{uuid4().hex}-s.jpg",
            status=KycSubmission.Status.APPROVED,
            reviewed_at=past,
        )
        traveler_kyc = KycSubmission.objects.filter(user=world.traveler).first()
        if traveler_kyc is None:
            traveler_kyc = KycSubmission.objects.create(
                user=world.traveler,
                document_type=KycSubmission.DocumentType.PASSPORT,
                idempotency_key=uuid4().hex,
                front_image_key=f"kyc/{uuid4().hex}-t.jpg",
                status=KycSubmission.Status.APPROVED,
                reviewed_at=past,
            )
        else:
            KycSubmission.objects.filter(pk=traveler_kyc.pk).update(
                status=KycSubmission.Status.APPROVED,
                reviewed_at=past,
                media_deleted_at=None,
            )
            traveler_kyc.refresh_from_db()
        problem = ShipmentProblem.objects.create(
            deal=deal,
            reported_by=world.sender,
            reporter_role=ShipmentProblem.Role.SENDER,
            kind=ShipmentProblem.Kind.PARCEL_LOST,
            status=ShipmentProblem.Status.ESCALATED,
            escalated_at=now,
        )
        staff = make_staff("id-hold-staff@example.test", AdminRole.TRUST)

        store = Mock()
        with patch("apps.core.retention.storage_for", return_value=store), patch(
            "apps.core.retention.store_for_bucket", return_value=store
        ):
            assert purge_expired_media(now=now) == 0
            store.delete.assert_not_called()

            ShipmentProblem.objects.filter(pk=problem.pk).update(
                status=ShipmentProblem.Status.ACKNOWLEDGED,
                acknowledged_by=staff,
                acknowledged_at=now,
                acknowledged_reason="Reviewing",
            )
            assert purge_expired_media(now=now) == 0
            store.delete.assert_not_called()

            # CLOSED does not hold -> both parties' expired ID photos purge.
            ShipmentProblem.objects.filter(pk=problem.pk).update(
                status=ShipmentProblem.Status.CLOSED,
                closed_by=staff,
                closed_at=now,
                closed_reason="Resolved",
            )
            assert purge_expired_media(now=now) == 2
            sender_kyc.refresh_from_db()
            traveler_kyc.refresh_from_db()
            assert sender_kyc.media_deleted_at == now
            assert traveler_kyc.media_deleted_at == now
