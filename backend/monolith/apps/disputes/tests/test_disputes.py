"""Disputes: the window, the freeze, the evidence and the money.

Three things are being defended here.

**A dispute stops a payout.** Not eventually, not once a worker notices — the
freeze and the dispute row commit together, and the payout gate reads the same
committed state through the same lock.

**A resolution reconciles exactly.** Every cent the platform collected is
returned, paid out, or kept. The arithmetic is asserted against the ledger
rather than against the numbers the resolution reported about itself.

**A resolution happens once.** Two administrators, a retried request and a
resolution followed by a second attempt all converge on one economic outcome.
"""

from __future__ import annotations

from datetime import timedelta
from unittest.mock import patch

import pytest

from django.contrib.auth.models import Group
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db.models import Sum
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.deals.models import Deal, DealEvent
from apps.deals.tests.phase4_factories import (
    confirm_pickup,
    delivered_scenario,
    freeze_at,
    fund_scenario,
    record_recipient,
    rewind_deal,
)
from apps.disputes.models import Dispute, DisputeEvent, DisputeEvidence
from apps.disputes.services import (
    DisputeError,
    NotAuthorized,
    open_dispute,
    resolve_dispute,
    set_dispute_status,
)
from apps.finance.models import LedgerEntry, PaymentOrder, PaymentRefund, Payout
from apps.finance.payout_release import evaluate_payout_release
from apps.finance.settlement import assert_deal_reconciles, read_deal_money


pytestmark = pytest.mark.usefixtures("simulated_stripe")

UNHASHED_STATIC = override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {
            "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
        },
    }
)


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def staff_client_for(user) -> APIClient:
    """A staff API client: a console session past the second step (L14)."""

    client = APIClient()
    staff_login(client, user)
    return client


def refunded_cents(deal_id: int) -> int:
    # The deal's posting payment is refunded through its own order (no deal
    # column), found via the deposit-credit ledger row.
    order_ids = set(
        PaymentOrder.objects.filter(deal_id=deal_id).values_list("pk", flat=True)
    ) | set(
        LedgerEntry.objects.filter(deal_id=deal_id, order_id__isnull=False)
        .values_list("order_id", flat=True)
    )
    return int(
        PaymentRefund.objects.filter(order_id__in=order_ids)
        .exclude(status=PaymentRefund.Status.FAILED)
        .aggregate(total=Sum("amount_eur_cents"))["total"]
        or 0
    )


def grant(user, group_name: str):
    user.is_staff = True
    user.save(update_fields=["is_staff"])
    user.groups.add(Group.objects.get(name=group_name))
    return user


# --- opening ------------------------------------------------------------------


class DisputeWindowTests(TestCase):
    def test_a_party_cannot_dispute_before_the_parcel_is_picked_up(self):
        scenario = fund_scenario(self.client, prefix="dw1")
        record_recipient(scenario)
        with self.assertRaises(DisputeError) as caught:
            open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=Dispute.Category.OTHER,
                reason_text="Nothing has happened yet.",
            )
        assert caught.exception.code == "dispute_not_available"

    def test_a_party_may_dispute_while_the_parcel_is_in_carriage(self):
        """After pickup there is no unilateral cancellation, so this is the door."""

        scenario = fund_scenario(self.client, prefix="dw2")
        record_recipient(scenario)
        confirm_pickup(scenario)
        dispute = open_dispute(
            deal_id=scenario.deal.pk,
            actor_id=scenario.sender.pk,
            category=Dispute.Category.NOT_DELIVERED,
            reason_text="The traveler has stopped responding.",
        )
        assert dispute.status == Dispute.Status.OPEN
        assert scenario.deal.status == Deal.Status.DISPUTED

    def test_a_party_may_dispute_inside_the_protection_window(self):
        scenario = delivered_scenario(self.client, prefix="dw3")
        with freeze_at(scenario.deal.protection_ends_at - timedelta(seconds=1)):
            dispute = open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=Dispute.Category.DAMAGED,
                reason_text="The parcel arrived crushed.",
            )
        assert dispute.status == Dispute.Status.OPEN

    def test_a_party_cannot_dispute_once_the_protection_window_has_closed(self):
        scenario = delivered_scenario(self.client, prefix="dw4")
        with freeze_at(scenario.deal.protection_ends_at + timedelta(seconds=1)):
            with self.assertRaises(DisputeError) as caught:
                open_dispute(
                    deal_id=scenario.deal.pk,
                    actor_id=scenario.sender.pk,
                    category=Dispute.Category.DAMAGED,
                    reason_text="Too late.",
                )
        assert caught.exception.code == "dispute_window_closed"
        assert not Dispute.objects.filter(deal_id=scenario.deal.pk).exists()

    def test_only_a_party_may_open_one(self):
        scenario = delivered_scenario(self.client, prefix="dw5")
        with self.assertRaises(NotAuthorized):
            open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.outsider.pk,
                category=Dispute.Category.OTHER,
                reason_text="Not mine.",
            )

    def test_a_category_or_reason_that_is_missing_is_refused(self):
        scenario = delivered_scenario(self.client, prefix="dw7")
        with self.assertRaises(DisputeError) as caught:
            open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category="chargeback",
                reason_text="x",
            )
        assert caught.exception.code == "dispute_category_invalid"
        with self.assertRaises(DisputeError) as caught:
            open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=Dispute.Category.OTHER,
                reason_text="   ",
            )
        assert caught.exception.code == "dispute_reason_required"

    def test_the_traveler_can_open_with_each_traveler_reason(self):
        for category in (
            Dispute.Category.NO_SHOW,
            Dispute.Category.NOT_AS_DESCRIBED,
            Dispute.Category.PAYMENT,
            Dispute.Category.OTHER,
        ):
            scenario = delivered_scenario(self.client, prefix=f"dw-rt-{category}")
            dispute = open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.traveler.pk,
                category=category,
                reason_text="The traveler's account.",
            )
            assert dispute.opened_by_role == Dispute.OpenedByRole.TRAVELER
            assert dispute.category == category

    def test_the_traveler_cannot_use_a_sender_only_reason(self):
        for category in (
            Dispute.Category.NOT_DELIVERED,
            Dispute.Category.DAMAGED,
            Dispute.Category.WRONG_ITEM,
            Dispute.Category.LATE,
        ):
            scenario = delivered_scenario(self.client, prefix=f"dw-rs-{category}")
            with self.assertRaises(DisputeError) as caught:
                open_dispute(
                    deal_id=scenario.deal.pk,
                    actor_id=scenario.traveler.pk,
                    category=category,
                    reason_text="Not the sender's claim.",
                )
            assert caught.exception.code == "dispute_category_not_allowed"
            assert not Dispute.objects.filter(deal_id=scenario.deal.pk).exists()

    def test_the_sender_cannot_use_a_traveler_only_reason(self):
        scenario = delivered_scenario(self.client, prefix="dw-st")
        with self.assertRaises(DisputeError) as caught:
            open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=Dispute.Category.NOT_AS_DESCRIBED,
                reason_text="Not the sender's claim.",
            )
        assert caught.exception.code == "dispute_category_not_allowed"
        assert not Dispute.objects.filter(deal_id=scenario.deal.pk).exists()

    def test_the_sender_keeps_every_existing_reason(self):
        for category in (
            Dispute.Category.NOT_DELIVERED,
            Dispute.Category.DAMAGED,
            Dispute.Category.WRONG_ITEM,
            Dispute.Category.LATE,
            Dispute.Category.NO_SHOW,
            Dispute.Category.PAYMENT,
            Dispute.Category.OTHER,
        ):
            scenario = delivered_scenario(self.client, prefix=f"dw-sa-{category}")
            dispute = open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=category,
                reason_text="The sender's account.",
            )
            assert dispute.opened_by_role == Dispute.OpenedByRole.SENDER
            assert dispute.category == category


class DisputeOpeningEffectTests(TestCase):
    def setUp(self):
        self.scenario = delivered_scenario(self.client, prefix="dopen")
        self.dispute = open_dispute(
            deal_id=self.scenario.deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Arrived damaged.",
        )

    def test_opening_freezes_the_payout(self):
        payout = Payout.objects.get(deal_id=self.scenario.deal.pk)
        assert payout.status == Payout.Status.FROZEN
        assert self.dispute.payout_frozen is True
        assert self.dispute.payout_already_settled is False

    def test_opening_moves_the_deal_and_writes_both_timelines(self):
        assert self.scenario.deal.status == Deal.Status.DISPUTED
        assert DealEvent.objects.filter(
            deal_id=self.scenario.deal.pk, kind=DealEvent.Kind.DISPUTE_OPENED
        ).exists()
        kinds = set(
            DisputeEvent.objects.filter(dispute=self.dispute).values_list(
                "kind", flat=True
            )
        )
        assert DisputeEvent.Kind.OPENED in kinds
        assert DisputeEvent.Kind.BUNDLE_CAPTURED in kinds
        assert DisputeEvent.Kind.PAYOUT_FROZEN in kinds

    def test_opening_twice_returns_the_same_row_and_freezes_once(self):
        again = open_dispute(
            deal_id=self.scenario.deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.LATE,
            reason_text="A retry of the same complaint.",
        )
        assert again.pk == self.dispute.pk
        assert Dispute.objects.filter(deal_id=self.scenario.deal.pk).count() == 1
        assert (
            DisputeEvent.objects.filter(
                dispute=self.dispute, kind=DisputeEvent.Kind.OPENED
            ).count()
            == 1
        )

    def test_the_counterparty_can_also_open_and_gets_the_same_active_row(self):
        again = open_dispute(
            deal_id=self.scenario.deal.pk,
            actor_id=self.scenario.traveler.pk,
            category=Dispute.Category.OTHER,
            reason_text="I dispute the sender's account.",
        )
        assert again.pk == self.dispute.pk

    def test_the_evidence_bundle_indexes_the_record_without_copying_secrets(self):
        bundle = self.dispute.evidence_bundle
        assert bundle["bundle_version"] >= 1
        assert bundle["captured_at"]
        for section in ("deal", "timeline", "payments", "handover"):
            assert section in bundle, section

        text = str(bundle)
        assert self.scenario.delivery_code not in text
        assert self.scenario.pickup_code not in text
        assert "recipient@example.invalid" not in text
        assert "Recipient Example" not in text

    def test_the_frozen_payout_cannot_be_released_by_the_timer(self):
        rewind_deal(self.scenario.deal, timedelta(hours=49))
        assert evaluate_payout_release(deal_id=self.scenario.deal.pk) == (
            "frozen_by_dispute"
        )
        assert Payout.objects.get(deal_id=self.scenario.deal.pk).status == (
            Payout.Status.FROZEN
        )


class DisputeVersusProtectionExpiryTests(TestCase):
    """The two writers that compete for the same money.

    Serialized here, both orderings; the genuinely concurrent version lives in
    the PostgreSQL suite. What matters is that no interleaving exists in which
    an active dispute coexists with a payout in a releasable state.
    """

    def test_a_dispute_one_second_before_expiry_keeps_the_money_frozen(self):
        scenario = delivered_scenario(self.client, prefix="race-a")
        deadline = scenario.deal.protection_ends_at

        with freeze_at(deadline - timedelta(seconds=1)):
            open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=Dispute.Category.NOT_DELIVERED,
                reason_text="It never arrived.",
            )
        with freeze_at(deadline):
            assert evaluate_payout_release(deal_id=scenario.deal.pk) == (
                "frozen_by_dispute"
            )
        assert Payout.objects.get(deal_id=scenario.deal.pk).status == (
            Payout.Status.FROZEN
        )

    def test_a_payout_released_first_is_pulled_back_by_a_party_dispute(self):
        """The lock race: the release job wins the Deal row at the deadline.

        A party's call stamped one second before the deadline then waits on the
        Deal lock and runs after the release has committed. Its window check
        uses the instant it started, so it goes through and must pull the
        released payout back. The clock is moved backwards to replay that.
        """

        scenario = delivered_scenario(self.client, prefix="race-b")
        deadline = scenario.deal.protection_ends_at
        with freeze_at(deadline):
            assert evaluate_payout_release(deal_id=scenario.deal.pk) == "payout_eligible"
        assert Payout.objects.get(deal_id=scenario.deal.pk).status == (
            Payout.Status.ELIGIBLE
        )

        with freeze_at(deadline - timedelta(seconds=1)):
            dispute = open_dispute(
                deal_id=scenario.deal.pk,
                actor_id=scenario.sender.pk,
                category=Dispute.Category.DAMAGED,
                reason_text="Sent just before the deadline.",
            )
        payout = Payout.objects.get(deal_id=scenario.deal.pk)
        assert payout.status == Payout.Status.FROZEN
        assert dispute.payout_frozen is True

    def test_a_party_dispute_after_release_is_refused_and_the_payout_stands(self):
        scenario = delivered_scenario(self.client, prefix="race-c")
        deadline = scenario.deal.protection_ends_at
        with freeze_at(deadline):
            assert evaluate_payout_release(deal_id=scenario.deal.pk) == "payout_eligible"
        with freeze_at(deadline + timedelta(minutes=5)):
            with self.assertRaises(DisputeError) as caught:
                open_dispute(
                    deal_id=scenario.deal.pk,
                    actor_id=scenario.traveler.pk,
                    category=Dispute.Category.OTHER,
                    reason_text="Too late.",
                )
        assert caught.exception.code == "dispute_window_closed"
        assert not Dispute.objects.filter(deal_id=scenario.deal.pk).exists()
        assert Payout.objects.get(deal_id=scenario.deal.pk).status == (
            Payout.Status.ELIGIBLE
        )

    def test_no_active_dispute_ever_coexists_with_a_releasable_payout(self):
        """The invariant, stated directly and checked over both orderings."""

        for prefix, dispute_first in (("inv-a", True), ("inv-b", False)):
            scenario = delivered_scenario(self.client, prefix=prefix)
            deadline = scenario.deal.protection_ends_at
            if dispute_first:
                with freeze_at(deadline - timedelta(seconds=1)):
                    open_dispute(
                        deal_id=scenario.deal.pk,
                        actor_id=scenario.sender.pk,
                        category=Dispute.Category.OTHER,
                        reason_text="First.",
                    )
                with freeze_at(deadline):
                    evaluate_payout_release(deal_id=scenario.deal.pk)
            else:
                # The release wins the Deal lock; the party's call, stamped
                # before the deadline, runs after it (the lock race above).
                with freeze_at(deadline):
                    evaluate_payout_release(deal_id=scenario.deal.pk)
                with freeze_at(deadline - timedelta(seconds=1)):
                    open_dispute(
                        deal_id=scenario.deal.pk,
                        actor_id=scenario.sender.pk,
                        category=Dispute.Category.OTHER,
                        reason_text="Second.",
                    )

            active = Dispute.objects.filter(
                deal_id=scenario.deal.pk, status__in=Dispute.ACTIVE_STATUSES
            ).exists()
            payout = Payout.objects.get(deal_id=scenario.deal.pk)
            assert active, prefix
            assert payout.status not in (
                Payout.Status.ELIGIBLE,
                Payout.Status.SCHEDULED,
                Payout.Status.PROCESSING,
                Payout.Status.PAID,
            ), (prefix, payout.status)


# --- resolution ---------------------------------------------------------------


class DisputeResolutionTests(TestCase):
    def setUp(self):
        self.scenario = delivered_scenario(self.client, prefix="dres")
        self.money = read_deal_money(self.scenario.deal)
        self.dispute = open_dispute(
            deal_id=self.scenario.deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Damaged in transit.",
        )

    def test_full_sender_refund_returns_everything_and_reconciles(self):
        resolved = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
            note="Photos show the damage.",
        )

        assert resolved.status == Dispute.Status.RESOLVED
        assert resolved.sender_refund_eur_cents == self.money.collected_eur_cents
        assert resolved.traveler_payout_eur_cents == 0
        assert resolved.platform_fee_eur_cents == 0
        assert resolved.collected_total_eur_cents == self.money.collected_eur_cents
        assert refunded_cents(self.scenario.deal.pk) == self.money.collected_eur_cents
        assert self.scenario.deal.status == Deal.Status.REFUNDED
        assert assert_deal_reconciles(self.scenario.deal.pk)["net"] == 0

    def test_full_traveler_payout_refunds_nothing_and_completes_the_deal(self):
        resolved = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
        )

        assert resolved.sender_refund_eur_cents == 0
        assert (
            resolved.traveler_payout_eur_cents + resolved.platform_fee_eur_cents
            == self.money.collected_eur_cents
        )
        assert refunded_cents(self.scenario.deal.pk) == 0
        assert self.scenario.deal.status == Deal.Status.COMPLETED
        assert assert_deal_reconciles(self.scenario.deal.pk)["net"] == 0

    def test_a_partial_split_divides_the_money_exactly(self):
        half = self.money.collected_eur_cents // 2
        resolved = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.PARTIAL_SPLIT,
            sender_refund_eur_cents=half,
            note="Shared responsibility.",
        )

        assert (
            resolved.sender_refund_eur_cents
            + resolved.traveler_payout_eur_cents
            + resolved.platform_fee_eur_cents
            == self.money.collected_eur_cents
        )
        assert resolved.sender_refund_eur_cents == half
        assert resolved.traveler_payout_eur_cents > 0
        assert refunded_cents(self.scenario.deal.pk) == half
        assert self.scenario.deal.status == Deal.Status.PARTIALLY_REFUNDED
        assert assert_deal_reconciles(self.scenario.deal.pk)["net"] == 0

    def test_an_explicit_traveler_amount_leaves_the_remainder_with_the_platform(self):
        total = self.money.collected_eur_cents
        resolved = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.PARTIAL_SPLIT,
            sender_refund_eur_cents=1_000,
            traveler_payout_eur_cents=500,
        )
        assert resolved.sender_refund_eur_cents == 1_000
        assert resolved.traveler_payout_eur_cents == 500
        assert resolved.platform_fee_eur_cents == total - 1_500

    def test_a_partial_split_that_is_not_partial_is_refused(self):
        for amount in (0, self.money.collected_eur_cents):
            with self.assertRaises(DisputeError) as caught:
                resolve_dispute(
                    dispute_id=self.dispute.pk,
                    admin_actor_id=self.scenario.admin.pk,
                    resolution=Dispute.Resolution.PARTIAL_SPLIT,
                    sender_refund_eur_cents=amount,
                )
            assert caught.exception.code == "dispute_partial_split_not_partial"

    def test_a_split_larger_than_what_was_collected_is_refused(self):
        from apps.finance.settlement import SettlementError

        with self.assertRaises(SettlementError) as caught:
            resolve_dispute(
                dispute_id=self.dispute.pk,
                admin_actor_id=self.scenario.admin.pk,
                resolution=Dispute.Resolution.PARTIAL_SPLIT,
                sender_refund_eur_cents=self.money.collected_eur_cents + 1,
            )
        assert caught.exception.code == "settlement_refund_out_of_range"
        assert refunded_cents(self.scenario.deal.pk) == 0

    def test_resolving_twice_allows_exact_repeat_and_refuses_different_decision(self):
        resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
        )
        refunded = refunded_cents(self.scenario.deal.pk)
        resolved_at = Dispute.objects.get(pk=self.dispute.pk).resolved_at

        repeat = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
        )
        assert repeat.resolution == Dispute.Resolution.FULL_SENDER_REFUND
        assert repeat.resolved_at == resolved_at
        assert refunded_cents(self.scenario.deal.pk) == refunded

        for kwargs in (
            {"resolution": Dispute.Resolution.FULL_TRAVELER_PAYOUT},
            {
                "resolution": Dispute.Resolution.FULL_SENDER_REFUND,
                "sender_refund_eur_cents": 1,
            },
            {
                "resolution": Dispute.Resolution.PARTIAL_SPLIT,
                "sender_refund_eur_cents": 1_000,
            },
        ):
            with self.assertRaises(DisputeError) as caught:
                resolve_dispute(
                    dispute_id=self.dispute.pk,
                    admin_actor_id=self.scenario.admin.pk,
                    **kwargs,
                )
            assert caught.exception.code == "dispute_already_finished"
        assert Dispute.objects.get(pk=self.dispute.pk).resolution == (
            Dispute.Resolution.FULL_SENDER_REFUND
        )
        assert Dispute.objects.get(pk=self.dispute.pk).resolved_at == resolved_at
        assert refunded_cents(self.scenario.deal.pk) == refunded

    def test_partial_split_repeat_compares_amounts_and_split(self):
        first = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.PARTIAL_SPLIT,
            sender_refund_eur_cents=1_000,
            traveler_payout_eur_cents=500,
        )
        # Exact match returns quietly (explicit or omitted when matching same split is checked).
        repeat = resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.PARTIAL_SPLIT,
            sender_refund_eur_cents=1_000,
            traveler_payout_eur_cents=500,
        )
        assert repeat.resolved_at == first.resolved_at
        for refund, payout in ((1_001, 500), (1_000, 600), (1_000, None)):
            with self.assertRaises(DisputeError) as caught:
                resolve_dispute(
                    dispute_id=self.dispute.pk,
                    admin_actor_id=self.scenario.admin.pk,
                    resolution=Dispute.Resolution.PARTIAL_SPLIT,
                    sender_refund_eur_cents=refund,
                    traveler_payout_eur_cents=payout,
                )
            assert caught.exception.code == "dispute_already_finished"

    def test_a_resolved_dispute_no_longer_freezes_the_payout(self):
        resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
        )
        assert not Dispute.objects.filter(
            deal_id=self.scenario.deal.pk, status__in=Dispute.ACTIVE_STATUSES
        ).exists()
        payout = Payout.objects.get(deal_id=self.scenario.deal.pk)
        assert payout.status != Payout.Status.FROZEN

    def test_an_unknown_resolution_is_refused_before_any_money_moves(self):
        with self.assertRaises(DisputeError) as caught:
            resolve_dispute(
                dispute_id=self.dispute.pk,
                admin_actor_id=self.scenario.admin.pk,
                resolution="split_the_difference",
            )
        assert caught.exception.code == "dispute_resolution_invalid"
        assert refunded_cents(self.scenario.deal.pk) == 0


class DisputeAdministrationTests(TestCase):
    def setUp(self):
        self.scenario = delivered_scenario(self.client, prefix="dadm")
        self.dispute = open_dispute(
            deal_id=self.scenario.deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.LATE,
            reason_text="Weeks late.",
        )

    def test_status_moves_through_the_review_states(self):
        for status in (
            Dispute.Status.AWAITING_EVIDENCE,
            Dispute.Status.UNDER_REVIEW,
        ):
            row = set_dispute_status(
                dispute_id=self.dispute.pk,
                status=status,
                admin_actor_id=self.scenario.admin.pk,
            )
            assert row.status == status
            assert row.is_active is True

    def test_a_resolved_dispute_cannot_be_moved_back_into_review(self):
        resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
        )
        with self.assertRaises(DisputeError):
            set_dispute_status(
                dispute_id=self.dispute.pk,
                status=Dispute.Status.UNDER_REVIEW,
                admin_actor_id=self.scenario.admin.pk,
            )

    def test_awaiting_evidence_emails_both_parties_once_per_transition(self):
        from apps.notifications import outbox
        from apps.notifications.models import OutboundMessage
        from apps.parcels import tracking

        secret_note = "PRIVATE STAFF NOTE 9942"
        expected_tracking = tracking.for_deal(self.scenario.deal)
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
            note=secret_note,
        )
        first_batch = list(
            OutboundMessage.objects.filter(
                kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
                deal_id=self.scenario.deal.pk,
            ).order_by("recipient_user_id")
        )
        assert len(first_batch) == 2
        assert {m.recipient_user_id for m in first_batch} == {
            self.scenario.sender.pk,
            self.scenario.traveler.pk,
        }
        for message in first_batch:
            assert message.context == {
                "tracking_number": expected_tracking,
                "dispute_reference": f"DSP-{self.dispute.pk}",
            }
            subject, text, html = outbox.render_parts(message)
            combined = f"{subject}\n{text}\n{html}"
            assert expected_tracking in combined
            assert f"DSP-{self.dispute.pk}" in combined
            assert secret_note not in combined
            assert f"deal {self.scenario.deal.pk}" not in combined.lower()

        # Repeated click on the same status sends nothing.
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
            note="Repeated click.",
        )
        assert (
            OutboundMessage.objects.filter(
                kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
                deal_id=self.scenario.deal.pk,
            ).count()
            == 2
        )

        # Moving away sends nothing; asking again later sends a second pair.
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.UNDER_REVIEW,
            admin_actor_id=self.scenario.admin.pk,
        )
        assert (
            OutboundMessage.objects.filter(
                kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
                deal_id=self.scenario.deal.pk,
            ).count()
            == 2
        )
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
        )
        all_rows = list(
            OutboundMessage.objects.filter(
                kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
                deal_id=self.scenario.deal.pk,
            )
        )
        assert len(all_rows) == 4
        assert len({m.key for m in all_rows}) == 4

    def test_awaiting_evidence_skips_deleted_and_emailless_members(self):
        from apps.accounts.models import User
        from apps.notifications.models import OutboundMessage

        User.objects.filter(pk=self.scenario.sender.pk).update(
            deleted_at=timezone.now(),
            email=f"deleted-{self.scenario.sender.pk}@deleted.invalid",
        )
        User.objects.filter(pk=self.scenario.traveler.pk).update(email="")
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
        )
        assert not OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
            deal_id=self.scenario.deal.pk,
        ).exists()

        # Restoring one party sends only to that party.
        User.objects.filter(pk=self.scenario.traveler.pk).update(
            email="traveler.restored@example.com"
        )
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.UNDER_REVIEW,
            admin_actor_id=self.scenario.admin.pk,
        )
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
        )
        rows = list(
            OutboundMessage.objects.filter(
                kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
                deal_id=self.scenario.deal.pk,
            )
        )
        assert [m.recipient_user_id for m in rows] == [self.scenario.traveler.pk]

    def test_awaiting_evidence_uses_each_recipients_language(self):
        from apps.accounts.models import User
        from apps.notifications import outbox
        from apps.notifications.models import OutboundMessage

        User.objects.filter(pk=self.scenario.sender.pk).update(preferred_language="fr")
        User.objects.filter(pk=self.scenario.traveler.pk).update(preferred_language="ar")
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
        )
        by_user = {
            m.recipient_user_id: m
            for m in OutboundMessage.objects.filter(
                kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
                deal_id=self.scenario.deal.pk,
            )
        }
        assert by_user[self.scenario.sender.pk].language == "fr"
        assert by_user[self.scenario.traveler.pk].language == "ar"

        fr_subject, fr_text, _ = outbox.render_parts(by_user[self.scenario.sender.pk])
        ar_subject, ar_text, _ = outbox.render_parts(by_user[self.scenario.traveler.pk])
        assert "justificatifs" in fr_text
        assert fr_subject != "More information is needed for your Wassla case"
        assert "الأدلة" in ar_text
        assert ar_subject != "More information is needed for your Wassla case"

        # English fallback / explicit English.
        User.objects.filter(pk=self.scenario.sender.pk).update(preferred_language="en")
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.UNDER_REVIEW,
            admin_actor_id=self.scenario.admin.pk,
        )
        set_dispute_status(
            dispute_id=self.dispute.pk,
            status=Dispute.Status.AWAITING_EVIDENCE,
            admin_actor_id=self.scenario.admin.pk,
        )
        en_msg = OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.EVIDENCE_REQUEST,
            deal_id=self.scenario.deal.pk,
            recipient_user_id=self.scenario.sender.pk,
        ).order_by("-id").first()
        assert en_msg.language == "en"
        en_subject, en_text, _ = outbox.render_parts(en_msg)
        assert en_subject == "More information is needed for your Wassla case"
        assert "additional evidence" in en_text


# --- API surface --------------------------------------------------------------


class DisputeApiTests(TestCase):
    def setUp(self):
        self.scenario = delivered_scenario(self.client, prefix="dapi")
        self.deal = self.scenario.deal

    def test_a_party_opens_and_reads_a_dispute(self):
        sender = client_for(self.scenario.sender)
        created = sender.post(
            reverse("disputes-open", args=[self.deal.pk]),
            {"category": Dispute.Category.DAMAGED, "reason_text": "Crushed corner."},
            format="json",
        )
        assert created.status_code in (200, 201), created.data
        dispute_id = created.data["id"]

        listed = sender.get(reverse("disputes-list", args=[self.deal.pk]))
        assert listed.status_code == 200

        detail = sender.get(reverse("disputes-detail", args=[dispute_id]))
        assert detail.status_code == 200
        assert "evidence_bundle" not in detail.data

    def test_a_stranger_cannot_open_or_read_one(self):
        outsider = client_for(self.scenario.outsider)
        blocked = outsider.post(
            reverse("disputes-open", args=[self.deal.pk]),
            {"category": Dispute.Category.OTHER, "reason_text": "Not mine."},
            format="json",
        )
        assert blocked.status_code in (403, 404)

    def test_the_traveler_opens_with_their_own_reason_over_the_api(self):
        traveler = client_for(self.scenario.traveler)
        response = traveler.post(
            reverse("disputes-open", args=[self.deal.pk]),
            {
                "category": Dispute.Category.NOT_AS_DESCRIBED,
                "reason_text": "The box does not match the listing.",
            },
            format="json",
        )
        assert response.status_code == 201, response.data
        assert response.data["category"] == Dispute.Category.NOT_AS_DESCRIBED
        assert response.data["opened_by_role"] == Dispute.OpenedByRole.TRAVELER

    def test_the_api_refuses_a_reason_outside_the_callers_role(self):
        traveler = client_for(self.scenario.traveler)
        refused = traveler.post(
            reverse("disputes-open", args=[self.deal.pk]),
            {"category": Dispute.Category.DAMAGED, "reason_text": "Sender only."},
            format="json",
        )
        assert refused.status_code == 409
        assert refused.data["code"] == "dispute_category_not_allowed"
        assert not Dispute.objects.filter(deal_id=self.deal.pk).exists()

        sender = client_for(self.scenario.sender)
        refused = sender.post(
            reverse("disputes-open", args=[self.deal.pk]),
            {
                "category": Dispute.Category.NOT_AS_DESCRIBED,
                "reason_text": "Traveler only.",
            },
            format="json",
        )
        assert refused.status_code == 409
        assert refused.data["code"] == "dispute_category_not_allowed"
        assert not Dispute.objects.filter(deal_id=self.deal.pk).exists()

    @UNHASHED_STATIC
    def test_the_console_shows_the_new_reason_with_its_label(self):
        from django.contrib.auth import get_user_model

        dispute = open_dispute(
            deal_id=self.deal.pk,
            actor_id=self.scenario.traveler.pk,
            category=Dispute.Category.NOT_AS_DESCRIBED,
            reason_text="The parcel is not what the sender listed.",
        )
        operator = get_user_model().objects.create_superuser(
            username="dispute-label@example.com",
            email="dispute-label@example.com",
            password="Sup3rStrong!",
        )
        staff = staff_client_for(operator)
        queue = staff.get(reverse("admin_console:disputes"))
        assert queue.status_code == 200
        assert "Parcel not as described" in queue.content.decode()
        detail = staff.get(
            reverse("admin_console:dispute-detail", args=[dispute.pk])
        )
        assert detail.status_code == 200
        assert "Parcel not as described" in detail.content.decode()

    def test_the_admin_queue_requires_the_named_permission(self):
        plain = staff_client_for(self.scenario.outsider)
        assert plain.get(reverse("admin-dispute-list")).status_code in (403, 401)

        support = grant(self.scenario.outsider, "Support")
        allowed = staff_client_for(support).get(reverse("admin-dispute-list"))
        assert allowed.status_code == 200

    def test_resolving_requires_more_than_the_viewing_permission(self):
        dispute = open_dispute(
            deal_id=self.deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.OTHER,
            reason_text="Something went wrong.",
        )
        support = grant(self.scenario.outsider, "Support")
        refused = staff_client_for(support).post(
            reverse("admin-dispute-resolve", args=[dispute.pk]),
            {"resolution": Dispute.Resolution.FULL_TRAVELER_PAYOUT},
            format="json",
        )
        assert refused.status_code == 403

        from django.contrib.auth import get_user_model

        ops = get_user_model().objects.create_user(
            username="dapi-ops@example.test",
            email="dapi-ops@example.test",
            password="Sup3rStrong!",
            is_staff=True,
        )
        ops = grant(ops, "Ops")
        ops_client = staff_client_for(ops)
        assert (
            ops_client.post(
                reverse("admin-dispute-status", args=[dispute.pk]),
                {"status": Dispute.Status.UNDER_REVIEW, "note": "   "},
                format="json",
            ).status_code
            == 400
        )
        finance = grant(self.scenario.admin, "Finance")
        finance_client = staff_client_for(finance)
        assert (
            finance_client.post(
                reverse("admin-dispute-resolve", args=[dispute.pk]),
                {"resolution": Dispute.Resolution.FULL_TRAVELER_PAYOUT, "note": "   "},
                format="json",
            ).status_code
            == 400
        )
        allowed = finance_client.post(
            reverse("admin-dispute-resolve", args=[dispute.pk]),
            {
                "resolution": Dispute.Resolution.FULL_TRAVELER_PAYOUT,
                "note": "Delivery confirmed intact.",
            },
            format="json",
        )
        assert allowed.status_code == 200, allowed.data
        assert Dispute.objects.get(pk=dispute.pk).status == Dispute.Status.RESOLVED
        opposite = finance_client.post(
            reverse("admin-dispute-resolve", args=[dispute.pk]),
            {
                "resolution": Dispute.Resolution.FULL_SENDER_REFUND,
                "note": "Conflicting retry.",
            },
            format="json",
        )
        assert opposite.status_code == 409
        assert opposite.data["code"] == "dispute_already_finished"
        repeat = finance_client.post(
            reverse("admin-dispute-resolve", args=[dispute.pk]),
            {
                "resolution": Dispute.Resolution.FULL_TRAVELER_PAYOUT,
                "note": "Exact retry.",
            },
            format="json",
        )
        assert repeat.status_code == 200
        from apps.admin_panel.models import AdminAuditLog

        assert AdminAuditLog.objects.filter(action="dispute.resolved").count() == 1

    def test_the_no_show_route_requires_its_own_permission(self):
        scenario = fund_scenario(self.client, prefix="dapi-ns")
        record_recipient(scenario)
        Deal.objects.filter(pk=scenario.deal.pk).update(
            agreed_pickup_at=timezone.now() - timedelta(minutes=1)
        )
        support = grant(scenario.outsider, "Support")
        refused = staff_client_for(support).post(
            reverse("admin-deal-no-show", args=[scenario.deal.pk]),
            {"party": Deal.NoShowParty.TRAVELER, "note": "Checked with both sides"},
            format="json",
        )
        assert refused.status_code == 403

        ops = grant(scenario.admin, "Ops")
        allowed = staff_client_for(ops).post(
            reverse("admin-deal-no-show", args=[scenario.deal.pk]),
            {"party": Deal.NoShowParty.TRAVELER, "note": "Checked with both sides"},
            format="json",
        )
        assert allowed.status_code == 200, allowed.data
        scenario.deal.refresh_from_db()
        assert scenario.deal.no_show_party == Deal.NoShowParty.TRAVELER


class DisputeEvidenceTests(TestCase):
    """Evidence submissions and the authorization around downloads."""

    def setUp(self):
        self.scenario = delivered_scenario(self.client, prefix="dev")
        self.dispute = open_dispute(
            deal_id=self.scenario.deal.pk,
            actor_id=self.scenario.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Damaged.",
        )

    def test_video_never_reaches_storage_even_when_allowed_in_settings(self):
        from apps.core.phase4_policy import phase4_policy
        from apps.disputes.services import add_evidence

        assert "video/mp4" in phase4_policy().disputes.allowed_evidence_content_types
        path = reverse("disputes-evidence", args=[self.dispute.pk])
        client = client_for(self.scenario.sender)
        body = b"\x00\x00\x00\x18ftypisom" + b"location metadata"
        with patch("apps.disputes.services.put_object") as put:
            with self.assertRaises(DisputeError) as refused:
                add_evidence(
                    dispute_id=self.dispute.pk,
                    actor_id=self.scenario.sender.pk,
                    kind="video",
                    upload=SimpleUploadedFile("proof.mp4", body, content_type="video/mp4"),
                )
            assert refused.exception.code == "dispute_evidence_kind_invalid"
            for kind, mime, status in (
                ("video", "video/mp4", 400),
                ("photo", "video/mp4", 409),
                ("photo", "image/jpeg", 409),
            ):
                upload = SimpleUploadedFile("proof.jpg", body, content_type=mime)
                response = client.post(path, {"kind": kind, "file": upload}, format="multipart")
                assert response.status_code == status
                if kind == "photo" and mime == "video/mp4":
                    assert all(
                        ct.startswith("image/") for ct in response.data["allowed_content_types"]
                    )
            put.assert_not_called()
        assert not self.dispute.evidence.exists()

    def test_existing_video_keeps_the_same_private_download_boundary(self):
        evidence = DisputeEvidence.objects.create(
            dispute=self.dispute, submitted_by=self.scenario.sender,
            kind=DisputeEvidence.Kind.VIDEO, content_type="video/mp4",
            storage_bucket="evidence", storage_key="disputes/evidence.mp4",
        )
        path = reverse("disputes-evidence-url", args=[self.dispute.pk, evidence.pk])
        with patch("apps.disputes.services.store_for_bucket") as store:
            store.return_value.presigned_get.return_value = "https://storage.invalid/signed"
            assert client_for(self.scenario.outsider).get(path).status_code == 403
            store.assert_not_called()
            response = client_for(self.scenario.traveler).get(path)
        assert response.status_code == 200
        assert response.data["url"] == "https://storage.invalid/signed"
        assert response["Cache-Control"] == "no-store"

    def test_only_a_party_can_get_a_non_cacheable_evidence_link(self):
        evidence = DisputeEvidence.objects.create(
            dispute=self.dispute, submitted_by=self.scenario.sender,
            kind=DisputeEvidence.Kind.PHOTO, content_type="image/jpeg",
            storage_bucket="evidence", storage_key="disputes/evidence.jpg",
        )
        path = reverse("disputes-evidence-url", args=[self.dispute.pk, evidence.pk])
        with patch("apps.disputes.services.store_for_bucket") as store:
            store.return_value.presigned_get.return_value = "https://storage.invalid/signed"
            assert client_for(self.scenario.outsider).get(path).status_code == 403
            store.assert_not_called()
            response = client_for(self.scenario.traveler).get(path)
        assert response.status_code == 200
        assert response.data["url"] == "https://storage.invalid/signed"
        assert response["Cache-Control"] == "no-store"
        assert response["Referrer-Policy"] == "no-referrer"

    @patch("apps.disputes.services.store_for_bucket")
    def test_broken_settings_hide_member_links_but_preserve_authorized_review(self, store):
        from django.utils import timezone

        from apps.admin_helper.tests.world import make_staff
        from apps.admin_panel.permissions import AdminRole
        from apps.core.business_settings import NoActiveBusinessSettings
        from apps.disputes.services import EvidenceDeleted, evidence_download_url

        evidence = DisputeEvidence.objects.create(
            dispute=self.dispute, submitted_by=self.scenario.sender,
            kind=DisputeEvidence.Kind.PHOTO, content_type="image/jpeg",
            storage_bucket="evidence", storage_key="disputes/evidence.jpg",
        )
        Deal.objects.filter(pk=self.scenario.deal.pk).update(status="cancelled", cancelled_at=timezone.now())
        staff = make_staff("review@example.test", AdminRole.TRUST)
        store.return_value.presigned_get.return_value = "https://signed.invalid/private"

        def link(actor, *, review):
            return evidence_download_url(evidence_id=evidence.pk, actor_id=actor.pk, is_staff=review)

        with patch("apps.core.case_retention.retention_days", side_effect=NoActiveBusinessSettings):
            with self.assertRaises(EvidenceDeleted):
                link(self.scenario.sender, review=False)
            with self.assertRaises(NotAuthorized):
                link(self.scenario.outsider, review=True)
            assert link(staff, review=True) == "https://signed.invalid/private"
            DisputeEvidence.objects.filter(pk=evidence.pk).update(media_deleted_at=timezone.now())
            with self.assertRaises(EvidenceDeleted):
                link(staff, review=True)
        store.assert_called_once()

    def test_a_party_may_add_text_evidence(self):
        from apps.disputes.services import add_evidence

        row = add_evidence(
            dispute_id=self.dispute.pk,
            actor_id=self.scenario.sender.pk,
            kind="text",
            text="The box was open when it arrived.",
        )
        assert row.pk
        assert DisputeEvent.objects.filter(
            dispute=self.dispute, kind=DisputeEvent.Kind.EVIDENCE_ADDED
        ).exists()
        assert DealEvent.objects.filter(
            deal_id=self.scenario.deal.pk,
            kind=DealEvent.Kind.DISPUTE_EVIDENCE_ADDED,
        ).exists()

    def test_the_counterparty_may_also_add_evidence(self):
        from apps.disputes.services import add_evidence

        row = add_evidence(
            dispute_id=self.dispute.pk,
            actor_id=self.scenario.traveler.pk,
            kind="text",
            text="It was sealed when I handed it over.",
        )
        assert row.pk

    def test_a_stranger_cannot_add_evidence(self):
        from apps.disputes.services import add_evidence

        with self.assertRaises(NotAuthorized):
            add_evidence(
                dispute_id=self.dispute.pk,
                actor_id=self.scenario.outsider.pk,
                kind="text",
                text="Let me in.",
            )

    def test_empty_text_evidence_is_refused(self):
        from apps.disputes.services import add_evidence

        with self.assertRaises(DisputeError):
            add_evidence(
                dispute_id=self.dispute.pk,
                actor_id=self.scenario.sender.pk,
                kind="text",
                text="   ",
            )

    def test_resolution_during_upload_rejects_and_removes_the_photo(self):
        from apps.disputes.services import _StoredFile, add_evidence

        def upload_then_resolve(**kwargs):
            resolve_dispute(
                dispute_id=self.dispute.pk,
                admin_actor_id=self.scenario.admin.pk,
                resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
            )
            return _StoredFile("private", "disputes/new.jpg", "image/jpeg", 42, "a" * 64)

        with (
            patch("apps.disputes.services._store_evidence_photo", side_effect=upload_then_resolve),
            patch("apps.disputes.services.store_for_bucket") as store,
            self.assertRaises(DisputeError) as refused,
        ):
            add_evidence(
                dispute_id=self.dispute.pk,
                actor_id=self.scenario.sender.pk,
                kind=DisputeEvidence.Kind.PHOTO,
                upload=object(),
            )
        assert refused.exception.code == "dispute_not_active"
        store.return_value.delete.assert_called_once_with("disputes/new.jpg")
        self.dispute.refresh_from_db()
        assert self.dispute.status == Dispute.Status.RESOLVED
        assert not self.dispute.evidence.exists()
        assert not DisputeEvent.objects.filter(
            dispute=self.dispute, kind=DisputeEvent.Kind.EVIDENCE_ADDED
        ).exists()
        assert not DealEvent.objects.filter(
            deal=self.scenario.deal, kind=DealEvent.Kind.DISPUTE_EVIDENCE_ADDED
        ).exists()

    def test_evidence_is_refused_once_the_dispute_is_resolved(self):
        from apps.disputes.services import add_evidence

        resolve_dispute(
            dispute_id=self.dispute.pk,
            admin_actor_id=self.scenario.admin.pk,
            resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
        )
        with self.assertRaises(DisputeError):
            add_evidence(
                dispute_id=self.dispute.pk,
                actor_id=self.scenario.sender.pk,
                kind="text",
                text="One more thing.",
            )

    def test_a_serialized_evidence_row_never_exposes_its_storage_location(self):
        from apps.disputes.serializers import DisputeEvidenceSerializer
        from apps.disputes.services import add_evidence

        row = add_evidence(
            dispute_id=self.dispute.pk,
            actor_id=self.scenario.sender.pk,
            kind="text",
            text="Evidence.",
        )
        data = DisputeEvidenceSerializer(row).data
        assert "storage_key" not in data
        assert "storage_bucket" not in data


class DisputeTimelineProjectionTests(TestCase):
    def test_a_party_timeline_carries_no_unexpected_payload_keys(self):
        scenario = delivered_scenario(self.client, prefix="dproj")
        open_dispute(
            deal_id=scenario.deal.pk,
            actor_id=scenario.sender.pk,
            category=Dispute.Category.OTHER,
            reason_text="Something.",
        )
        response = client_for(scenario.traveler).get(
            reverse("deals-detail", args=[scenario.deal.pk])
        )
        assert response.status_code == 200

        from apps.deals.timeline import PARTY_VISIBLE_PAYLOAD_KEYS

        for entry in response.data["timeline"]:
            unexpected = set(entry["payload"]) - PARTY_VISIBLE_PAYLOAD_KEYS
            assert not unexpected, (entry["kind"], unexpected)

    def test_the_deal_payload_reports_the_active_dispute_to_both_parties(self):
        scenario = delivered_scenario(self.client, prefix="dproj2")
        open_dispute(
            deal_id=scenario.deal.pk,
            actor_id=scenario.sender.pk,
            category=Dispute.Category.OTHER,
            reason_text="Something.",
        )
        for user in (scenario.sender, scenario.traveler):
            response = client_for(user).get(
                reverse("deals-detail", args=[scenario.deal.pk])
            )
            assert response.data["dispute"]["is_active"] is True
            assert response.data["protection"]["payout"]["status"] == (
                Payout.Status.FROZEN
            )
