"""S4: stored ID, ticket and dispute media is deleted after its retention period.

Owner decision of 2026-12-03: the files go 90 days after the decision on them,
the decision rows stay, and a deleted account's files go at the next purge.
Storage is mocked in every test here; the rule being checked is which rows are
due, which are held, and what is stamped afterwards.
"""

from __future__ import annotations

from datetime import timedelta
from unittest.mock import Mock, patch
from uuid import uuid4

import pytest
from botocore.exceptions import ClientError

from django.contrib.sessions.models import Session
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.deletion import delete_account
from apps.accounts.models import EmailChallenge, EmailVerificationCode, PasswordResetCode, User
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.models import RetentionHold
from apps.core.retention import MEDIA_BACKLOG_KEY, MEDIA_RETENTION_DAYS, purge_expired_media
from apps.core.retention_policy import InvalidRetentionPolicy
from apps.deals.models import Deal
from apps.disputes.models import Dispute, DisputeEvidence
from apps.finance.models import PaymentAttempt, PaymentOrder, Payout
from apps.finance import jobs
from apps.finance.tests.factories import build_scenario, two_cities
from apps.kyc.models import KycSubmission
from apps.parcels.models import ParcelMedia
from apps.trips.models import Journey, JourneyLeg, JourneyLegProof

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PASSWORD = "Sup3rStrong!42"
NOW = timezone.now()
PAST = NOW - timedelta(days=MEDIA_RETENTION_DAYS + 1)
PAID = NOW - timedelta(days=200)


def _user(email: str, **fields) -> User:
    fields.setdefault("is_email_verified", True)
    return User.objects.create_user(
        username=email, email=email, password=PASSWORD, **fields
    )


def _kyc(user: User, **fields) -> KycSubmission:
    fields.setdefault("document_type", KycSubmission.DocumentType.PASSPORT)
    fields.setdefault("idempotency_key", uuid4().hex)
    fields.setdefault("front_image_key", f"kyc/{uuid4().hex}-front.jpg")
    return KycSubmission.objects.create(user=user, **fields)


class MediaStoresMixin:
    """Replace the retention module's two storage entry points with mocks."""

    def setUp(self):
        super().setUp()
        self.kyc_store = Mock()
        self.proof_store = Mock()
        self.dispute_store = Mock()

        def store_for_bucket(bucket="", *, default="media"):
            return self.dispute_store if default == "dispute" else self.proof_store

        for patcher in (
            patch("apps.core.retention.storage_for", return_value=self.kyc_store),
            patch("apps.core.retention.store_for_bucket", side_effect=store_for_bucket),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)


class KycRetentionTests(MediaStoresMixin, TestCase):
    def test_decided_long_ago_is_purged_and_stamped_with_keys_kept(self):
        user = _user("retention-kyc-due@example.com")
        approved = _kyc(
            user,
            status=KycSubmission.Status.APPROVED,
            reviewed_at=PAST,
            back_image_key=f"kyc/{uuid4().hex}-back.jpg",
            selfie_image_key=f"kyc/{uuid4().hex}-selfie.jpg",
        )
        rejected = _kyc(
            user,
            status=KycSubmission.Status.REJECTED,
            reviewed_at=PAST,
            rejection_reason="Unreadable",
        )

        self.assertEqual(purge_expired_media(now=NOW), 2)

        for row in (approved, rejected):
            row.refresh_from_db()
            self.assertEqual(row.media_deleted_at, NOW)
        self.assertTrue(approved.front_image_key)
        self.assertTrue(approved.back_image_key)
        self.assertTrue(approved.selfie_image_key)
        self.assertEqual(
            sorted(call.args[0] for call in self.kyc_store.delete.call_args_list),
            sorted(
                (
                    approved.front_image_key,
                    approved.back_image_key,
                    approved.selfie_image_key,
                    rejected.front_image_key,
                )
            ),
        )

    def test_recent_pending_and_recently_expired_are_kept(self):
        user = _user("retention-kyc-fresh@example.com")
        recent = _kyc(
            user,
            status=KycSubmission.Status.APPROVED,
            reviewed_at=NOW - timedelta(days=MEDIA_RETENTION_DAYS - 1),
        )
        pending = _kyc(user, status=KycSubmission.Status.PENDING)
        expired = _kyc(user, status=KycSubmission.Status.EXPIRED)

        self.assertEqual(purge_expired_media(now=NOW), 0)
        self.kyc_store.delete.assert_not_called()
        for row in (recent, pending, expired):
            row.refresh_from_db()
            self.assertIsNone(row.media_deleted_at)

    def test_expired_long_ago_is_purged(self):
        user = _user("retention-kyc-expired@example.com")
        expired = _kyc(user, status=KycSubmission.Status.EXPIRED)
        KycSubmission.objects.filter(pk=expired.pk).update(updated_at=PAST)

        self.assertEqual(purge_expired_media(now=NOW), 1)
        expired.refresh_from_db()
        self.assertEqual(expired.media_deleted_at, NOW)

    def test_deleted_account_media_is_purged_whatever_its_age(self):
        user = _user("retention-kyc-deleted@example.com")
        pending = _kyc(user, status=KycSubmission.Status.PENDING)
        User.objects.filter(pk=user.pk).update(
            is_active=False, deleted_at=NOW
        )

        self.assertEqual(purge_expired_media(now=NOW), 1)
        pending.refresh_from_db()
        self.assertEqual(pending.media_deleted_at, NOW)

    def test_disabled_account_keeps_its_media(self):
        # Disabling an account can be undone; only deletion purges early.
        user = _user("retention-kyc-disabled@example.com")
        approved = _kyc(
            user,
            status=KycSubmission.Status.APPROVED,
            reviewed_at=NOW - timedelta(days=1),
        )
        User.objects.filter(pk=user.pk).update(is_active=False)

        self.assertEqual(purge_expired_media(now=NOW), 0)
        self.kyc_store.delete.assert_not_called()
        approved.refresh_from_db()
        self.assertIsNone(approved.media_deleted_at)

    def test_storage_error_leaves_row_unstamped_and_next_row_processed(self):
        failing = _kyc(
            _user("retention-kyc-failure@example.com"),
            status=KycSubmission.Status.APPROVED,
            reviewed_at=PAST,
        )
        following = _kyc(
            _user("retention-kyc-following@example.com"),
            status=KycSubmission.Status.APPROVED,
            reviewed_at=PAST,
        )
        failed = {"once": False}

        def delete(key):
            if not failed["once"]:
                failed["once"] = True
                raise RuntimeError("store down")

        self.kyc_store.delete.side_effect = delete

        with self.assertLogs("apps.core.retention", level="WARNING") as logs:
            purged = purge_expired_media(now=NOW)

        self.assertEqual(purged, 1)
        failing.refresh_from_db()
        following.refresh_from_db()
        self.assertIsNone(failing.media_deleted_at)
        self.assertEqual(following.media_deleted_at, NOW)
        self.assertIn(f"row={failing.pk}", "\n".join(logs.output))
        self.assertNotIn(failing.front_image_key, "\n".join(logs.output))

    def test_missing_object_counts_as_deleted(self):
        user = _user("retention-kyc-missing@example.com")
        row = _kyc(user, status=KycSubmission.Status.APPROVED, reviewed_at=PAST)
        self.kyc_store.delete.side_effect = ClientError(
            {"Error": {"Code": "NoSuchKey"}}, "DeleteObject"
        )

        self.assertEqual(purge_expired_media(now=NOW), 1)
        row.refresh_from_db()
        self.assertEqual(row.media_deleted_at, NOW)

    def test_limit_bounds_one_run(self):
        rows = [
            _kyc(
                _user(f"retention-kyc-limit-{index}@example.com"),
                status=KycSubmission.Status.APPROVED,
                reviewed_at=PAST,
            )
            for index in range(3)
        ]

        self.assertEqual(purge_expired_media(now=NOW, limit=2), 2)
        stamped = [
            row.media_deleted_at
            for row in KycSubmission.objects.filter(pk__in=[r.pk for r in rows])
        ]
        self.assertEqual(sum(1 for value in stamped if value is not None), 2)


class TicketProofRetentionTests(MediaStoresMixin, TestCase):
    def _proof(self, traveler, **fields):
        origin, destination = two_cities()
        journey = Journey.objects.create(
            traveler=traveler, start_place=origin, destination_place=destination
        )
        leg = JourneyLeg.objects.create(
            journey=journey,
            position=0,
            mode=JourneyLeg.Mode.DRIVE,
            origin_place=origin,
            destination_place=destination,
            depart_at=NOW + timedelta(days=2),
            capacity_kg=10,
        )
        fields.setdefault("bucket", "proof-bucket")
        fields.setdefault("object_key", f"proofs/{uuid4().hex}.jpg")
        return JourneyLegProof.objects.create(leg=leg, **fields)

    def test_invalid_case_settings_do_not_stop_id_or_ticket_deletion(self):
        user = _user("fixed-rule@example.com")
        kyc = _kyc(user, status="approved", reviewed_at=PAST)
        ticket = self._proof(
            user, reviewer=_user("reviewer@example.com"), status="approved", reviewed_at=PAST
        )
        with patch("apps.core.retention.retention_days", side_effect=InvalidRetentionPolicy), self.assertLogs(
            "apps.core.retention", level="ERROR"
        ):
            assert purge_expired_media(now=NOW) == 2
        self.kyc_store.delete.assert_called_once_with(kyc.front_image_key)
        self.proof_store.delete.assert_called_once_with(ticket.object_key)
        assert cache.get(MEDIA_BACKLOG_KEY)
        assert purge_expired_media(now=NOW) == 0
        assert not cache.get(MEDIA_BACKLOG_KEY)

    def test_tiny_budget_rotates_even_while_one_store_fails(self):
        user = _user("tiny@example.com")
        _kyc(user, status="approved", reviewed_at=PAST)
        ticket = self._proof(
            user, reviewer=_user("tiny-reviewer@example.com"), status="approved", reviewed_at=PAST
        )
        self.kyc_store.delete.side_effect = OSError()
        with self.assertLogs("apps.core.retention", level="ERROR"):
            assert sum(purge_expired_media(now=NOW, limit=1) for _ in range(2)) == 1
        self.proof_store.delete.assert_called_once_with(ticket.object_key)
        assert self.kyc_store.delete.call_count == 1
        assert cache.get(MEDIA_BACKLOG_KEY)
        self.kyc_store.delete.side_effect = None
        assert purge_expired_media(now=NOW) == 1
        assert not cache.get(MEDIA_BACKLOG_KEY)

    def test_decided_long_ago_is_purged_and_pending_is_kept(self):
        traveler = _user("retention-proof@example.com")
        reviewer = _user("retention-proof-reviewer@example.com")
        decided = self._proof(
            traveler,
            status=JourneyLegProof.Status.APPROVED,
            reviewer=reviewer,
            reviewed_at=PAST,
        )
        pending = self._proof(traveler)

        self.assertEqual(purge_expired_media(now=NOW), 1)

        decided.refresh_from_db()
        pending.refresh_from_db()
        self.assertEqual(decided.media_deleted_at, NOW)
        self.assertIsNone(pending.media_deleted_at)
        self.proof_store.delete.assert_called_once_with(decided.object_key)

    def test_deleted_traveler_media_is_purged_whatever_its_age(self):
        traveler = _user("retention-proof-deleted@example.com")
        undecided = self._proof(traveler)
        decided = self._proof(
            traveler, status="approved", reviewer=_user("retention-proof-decider@example.com"),
            reviewed_at=NOW,
        )
        User.objects.filter(pk=traveler.pk).update(is_active=False, deleted_at=NOW)

        self.assertEqual(purge_expired_media(now=NOW), 2)
        decided.refresh_from_db()
        self.assertEqual(decided.media_deleted_at, NOW)
        # Nothing was decided, so nothing stays in the staff queue.
        self.assertFalse(JourneyLegProof.objects.filter(pk=undecided.pk).exists())

    def test_a_ticket_nobody_reviewed_goes_90_days_after_departure(self):
        traveler = _user("retention-proof-undecided@example.com")
        old, recent = self._proof(traveler), self._proof(traveler)
        JourneyLeg.objects.filter(pk=old.leg_id).update(depart_at=PAST)
        JourneyLeg.objects.filter(pk=recent.leg_id).update(depart_at=PAST + timedelta(days=2))

        self.proof_store.delete.side_effect = TimeoutError()
        self.assertEqual(purge_expired_media(now=NOW), 0)
        self.assertTrue(JourneyLegProof.objects.filter(pk=old.pk).exists())

        self.proof_store.delete.side_effect = None
        self.assertEqual(purge_expired_media(now=NOW), 1)
        self.proof_store.delete.assert_called_with(old.object_key)
        self.assertEqual(list(JourneyLegProof.objects.all()), [recent])


class StagedPhotoRetentionTests(MediaStoresMixin, TestCase):
    def test_a_deleted_or_held_members_unposted_photo(self):
        gone, held = _user("staged-gone@example.com"), _user("staged-held@example.com")
        old = NOW - timedelta(days=30)
        photos = [
            ParcelMedia.objects.create(uploaded_by=user, bucket="b", object_key=f"{user.pk}.jpg")
            for user in (gone, held)
        ]
        ParcelMedia.objects.filter(uploaded_by=held).update(created_at=old)
        RetentionHold.objects.create(user=held, reference="ORDER-1")
        User.objects.filter(pk=gone.pk).update(is_active=False, deleted_at=NOW)

        # The settings cannot be read: the short grace period needs none.
        with patch("apps.core.retention.retention_days", side_effect=InvalidRetentionPolicy):
            self.assertEqual(purge_expired_media(now=NOW), 1)
        self.assertEqual(list(ParcelMedia.objects.all()), [photos[1]])
        RetentionHold.objects.update(released_at=NOW)
        self.assertEqual(purge_expired_media(now=NOW), 1)
        self.assertFalse(ParcelMedia.objects.exists())


class DealScenarioMixin:
    prefix = "s4"

    def setUp(self):
        super().setUp()
        self.scenario = build_scenario(prefix=self.prefix)
        self.deal = self.scenario.accept()

    def _dispute(self, **fields):
        defaults = {
            "deal": self.deal,
            "opened_by": self.scenario.sender,
            "opened_by_role": Dispute.OpenedByRole.SENDER,
            "category": Dispute.Category.OTHER,
            "reason_text": "Something went wrong with the parcel.",
        }
        defaults.update(fields)
        return Dispute.objects.create(**defaults)

    def _evidence(self, dispute, **fields):
        defaults = {
            "dispute": dispute,
            "submitted_by": self.scenario.sender,
            "kind": DisputeEvidence.Kind.PHOTO,
            "storage_bucket": "dispute-bucket",
            "storage_key": f"disputes/{uuid4().hex}.jpg",
            "content_type": "image/jpeg",
        }
        defaults.update(fields)
        return DisputeEvidence.objects.create(**defaults)

    def _age_payments(self, deal):
        """Close and age every money row of a funded deal past both windows."""

        PaymentOrder.objects.filter(
            delivery_request_id=deal.delivery_request_id
        ).update(
            status=PaymentOrder.Status.CANCELLED,
            cancelled_at=PAST,
            updated_at=PAID,
        )
        PaymentAttempt.objects.filter(
            order__delivery_request_id=deal.delivery_request_id
        ).update(updated_at=PAID, succeeded_at=PAID)
        Payout.objects.filter(deal=deal).update(
            status=Payout.Status.CANCELLED, updated_at=PAID
        )


class DisputeEvidenceRetentionTests(DealScenarioMixin, MediaStoresMixin, TestCase):
    prefix = "s4-ev"

    def test_held_dispute_batch_cannot_starve_problem_and_parcel_photos(self):
        from apps.handover.models import PickupDifference
        from apps.parcels.models import ParcelMedia, ParcelRequest
        from apps.problems.models import ShipmentProblem

        dispute = self._dispute(status=Dispute.Status.CLOSED, closed_at=PAST)
        held = [self._evidence(dispute) for _ in range(4)]
        other = build_scenario(prefix="another-closed")
        deal = other.accept()
        Deal.objects.filter(pk=deal.pk).update(status="cancelled", cancelled_at=PAST)
        self._age_payments(deal)
        ParcelRequest.objects.filter(pk=deal.delivery_request_id).update(status="cancelled", updated_at=PAST)
        photo = ParcelMedia.objects.create(
            parcel_id=deal.delivery_request_id, uploaded_by=other.sender,
            object_key="parcel/test.jpg", bucket="parcel",
        )
        ParcelMedia.objects.filter(pk=photo.pk).update(created_at=PAST)
        problem = ShipmentProblem.objects.create(
            deal=deal, reported_by=other.sender, reporter_role="sender", kind="parcel_damaged",
            stage="in_transit", status="closed", closed_at=PAST, closed_by=other.admin,
            closed_reason="Checked", photo_bucket="private", photo_key="problems/test.jpg",
            photo_attached_at=PAST, photo_sha256="a" * 64,
        )
        pickup = {
            entry: PickupDifference.objects.create(
                deal=entry, packaging_changed=True, status="confirmed", closed_at=PAST,
                photo_bucket="private", photo_key="handover/test.jpg", photo_sha256="a" * 64,
                agreement_version="v1",
            )
            for entry in (deal, dispute.deal)
        }
        PickupDifference.objects.update(created_at=PAST)
        assert purge_expired_media(now=NOW, limit=3) == 3
        problem.refresh_from_db()
        assert problem.photo_deleted_at == NOW
        # The new photo of a different parcel leaves with its delivery's case.
        for entry, gone in ((deal, NOW), (dispute.deal, None)):
            pickup[entry].refresh_from_db()
            assert pickup[entry].photo_deleted_at == gone
        assert not ParcelMedia.objects.filter(pk=photo.pk).exists()
        assert DisputeEvidence.objects.filter(
            dispute=dispute, media_deleted_at__isnull=True
        ).count() == len(held)

    def test_resolved_and_closed_evidence_is_purged_and_active_is_kept(self):
        resolved = self._dispute(
            status=Dispute.Status.RESOLVED,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
            resolved_at=PAST,
            resolved_by=self.scenario.admin,
        )
        closed = self._dispute(status=Dispute.Status.CLOSED, closed_at=PAST)
        active_deal = build_scenario(prefix="s4-active").accept()
        active = self._dispute(deal=active_deal, status=Dispute.Status.OPEN)
        resolved_evidence = self._evidence(resolved)
        closed_evidence = self._evidence(closed)
        active_evidence = self._evidence(active)

        # Deciding one dispute cannot dispose of evidence from a live deal.
        self.assertEqual(purge_expired_media(now=NOW), 0)
        self.dispute_store.delete.assert_not_called()
        Deal.objects.filter(pk=self.deal.pk).update(
            status=Deal.Status.CANCELLED, cancelled_at=PAST, updated_at=PAST
        )
        self._age_payments(self.deal)
        linked = self._dispute(status=Dispute.Status.OPEN)
        self.assertEqual(purge_expired_media(now=NOW), 0)
        self.dispute_store.delete.assert_not_called()
        Dispute.objects.filter(pk=linked.pk).update(status=Dispute.Status.CLOSED, closed_at=PAST)
        self.assertEqual(purge_expired_media(now=NOW), 2)

        for row in (resolved_evidence, closed_evidence):
            row.refresh_from_db()
            self.assertEqual(row.media_deleted_at, NOW)
        active_evidence.refresh_from_db()
        self.assertIsNone(active_evidence.media_deleted_at)
        self.assertEqual(
            sorted(call.args[0] for call in self.dispute_store.delete.call_args_list),
            sorted((resolved_evidence.storage_key, closed_evidence.storage_key)),
        )

    def test_evidence_of_a_recently_decided_dispute_is_kept(self):
        resolved = self._dispute(
            status=Dispute.Status.RESOLVED,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
            resolved_at=NOW - timedelta(days=MEDIA_RETENTION_DAYS - 1),
            resolved_by=self.scenario.admin,
        )
        evidence = self._evidence(resolved)

        self.assertEqual(purge_expired_media(now=NOW), 0)
        evidence.refresh_from_db()
        self.assertIsNone(evidence.media_deleted_at)

    def test_text_evidence_is_never_a_purge_candidate(self):
        resolved = self._dispute(
            status=Dispute.Status.RESOLVED,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
            resolved_at=PAST,
            resolved_by=self.scenario.admin,
        )
        statement = self._evidence(
            resolved,
            kind=DisputeEvidence.Kind.TEXT,
            text="The box was already open.",
            storage_bucket="",
            storage_key="",
            content_type="",
        )

        self.assertEqual(purge_expired_media(now=NOW), 0)
        statement.refresh_from_db()
        self.assertIsNone(statement.media_deleted_at)

    def test_deleted_evidence_url_answers_410_evidence_deleted(self):
        dispute = self._dispute(status=Dispute.Status.OPEN)
        evidence = self._evidence(dispute)
        DisputeEvidence.objects.filter(pk=evidence.pk).update(media_deleted_at=NOW)
        client = APIClient()
        client.force_authenticate(self.scenario.sender)

        response = client.get(
            reverse("disputes-evidence-url", args=(dispute.pk, evidence.pk))
        )

        self.assertEqual(response.status_code, 410)
        self.assertEqual(response.data["code"], "evidence_deleted")
        self.assertEqual(
            response.data["detail"],
            "This file was deleted after the retention period.",
        )


class ActiveDisputeHoldTests(DealScenarioMixin, MediaStoresMixin, TestCase):
    prefix = "s4-hold"

    def test_media_of_a_party_to_an_open_dispute_is_held(self):
        sender_kyc = _kyc(
            self.scenario.sender,
            status=KycSubmission.Status.APPROVED,
            reviewed_at=PAST,
        )
        proof = JourneyLegProof.objects.create(
            leg=self.scenario.leg,
            bucket="proof-bucket",
            object_key=f"proofs/{uuid4().hex}.jpg",
            status=JourneyLegProof.Status.APPROVED,
            reviewer=self.scenario.admin,
            reviewed_at=PAST,
        )
        unrelated_kyc = _kyc(
            _user("retention-hold-other@example.com"),
            status=KycSubmission.Status.APPROVED,
            reviewed_at=PAST,
        )
        held_dispute = self._dispute(status=Dispute.Status.AWAITING_EVIDENCE)

        self.assertEqual(purge_expired_media(now=NOW), 1)

        for row in (sender_kyc, proof, unrelated_kyc):
            row.refresh_from_db()
        self.assertIsNone(sender_kyc.media_deleted_at)
        self.assertIsNone(proof.media_deleted_at)
        self.assertEqual(unrelated_kyc.media_deleted_at, NOW)

        Dispute.objects.filter(pk=held_dispute.pk).update(
            status=Dispute.Status.RESOLVED,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
            resolved_at=NOW,
            resolved_by=self.scenario.admin,
        )
        self.assertEqual(purge_expired_media(now=NOW), 2)
        for row in (sender_kyc, proof):
            row.refresh_from_db()
            self.assertEqual(row.media_deleted_at, NOW)


class JobsMediaPurgeThrottleTests(TestCase):
    def test_purge_runs_at_most_once_an_hour_per_process(self):
        with (
            patch.object(jobs, "_media_purge_last_run", None),
            patch("apps.core.retention.purge_expired_media") as purge,
            patch(
                "apps.finance.jobs.time.monotonic",
                side_effect=[1000.0, 1010.0, 1000.0 + 3601.0],
            ),
        ):
            jobs._purge_expired_media()
            jobs._purge_expired_media()
            jobs._purge_expired_media()

        self.assertEqual(purge.call_count, 2)


class AccountDeletionKycTests(TestCase):
    def test_deleting_the_account_expires_a_pending_id_check(self):
        user = _user("retention-delete@example.com")
        submission = _kyc(user, status=KycSubmission.Status.PENDING)

        delete_account(user, password=PASSWORD)

        submission.refresh_from_db()
        user.refresh_from_db()
        self.assertEqual(submission.status, KycSubmission.Status.EXPIRED)
        self.assertIsNotNone(user.deleted_at)


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {
            "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
        },
    }
)
class ConsoleDeletedKycTests(TestCase):
    def setUp(self):
        self.owner = User.objects.create_superuser(
            username="retention-console@example.com",
            email="retention-console@example.com",
            password=PASSWORD,
        )
        self.member = _user("retention-console-member@example.com")
        self.submission = _kyc(
            self.member,
            status=KycSubmission.Status.APPROVED,
            reviewed_at=PAST,
            selfie_image_key=f"kyc/{uuid4().hex}-selfie.jpg",
            media_deleted_at=NOW,
        )

    @patch("apps.core.retention.storage_for")
    def test_console_warns_until_the_backlog_is_drained(self, store):
        staff_login(self.client, self.owner)
        for index in range(2):
            _kyc(_user(f"backlog{index}@example.com"), status="approved", reviewed_at=PAST)
        with self.assertLogs("apps.core.retention", level="ERROR") as logs:
            assert purge_expired_media(now=NOW, limit=1) == 1
        assert "retention.media_backlog" in str(logs.output)
        url = reverse("admin_console:overview")
        self.assertContains(self.client.get(url), "Old files are not all deleted yet")
        assert purge_expired_media(now=NOW, limit=1) == 1
        self.assertNotContains(self.client.get(url), "Old files are not all deleted yet")

    def test_the_console_says_deleted_and_signs_nothing(self):
        staff_login(self.client, self.owner)

        with patch("apps.admin_panel.console_views.storage_for") as storage_for:
            response = self.client.get(
                reverse("admin_console:kyc-detail", args=(self.submission.pk,))
            )

        self.assertEqual(response.status_code, 200)
        body = response.content.decode()
        self.assertIn("Deleted after the retention period", body)
        storage_for.assert_not_called()
        for slot in ("front", "selfie"):
            self.assertNotIn(
                reverse(
                    "admin_console:kyc-evidence", args=(self.submission.pk, slot)
                ),
                body,
            )


class ExpiredAccessPurgeTests(TestCase):
    """The hourly pass deletes codes and staff sessions a day after they expire."""

    def test_only_what_expired_more_than_a_day_ago_goes(self):
        user = _user("expired-access@example.com")
        now = timezone.now()
        old, recent, live = (
            now - timedelta(hours=25), now - timedelta(hours=23), now + timedelta(hours=1)
        )
        for expires_at in (old, recent, live):
            for model in (PasswordResetCode, EmailVerificationCode):
                model.objects.create(user=user, code_hash="x", expires_at=expires_at)
            Session.objects.create(
                session_key=uuid4().hex, session_data="", expire_date=expires_at
            )
        for purpose, expires_at in (("reset", old), ("login", live)):
            EmailChallenge.objects.create(
                user=user, purpose=purpose, code_hash="x", sent_at=old, expires_at=expires_at
            )

        with patch.object(jobs, "_media_purge_last_run", None):
            jobs._purge_expired_media()

        for model in (PasswordResetCode, EmailVerificationCode):
            assert set(model.objects.values_list("expires_at", flat=True)) == {recent, live}
        assert set(Session.objects.values_list("expire_date", flat=True)) == {recent, live}
        assert list(EmailChallenge.objects.values_list("purpose", flat=True)) == ["login"]
