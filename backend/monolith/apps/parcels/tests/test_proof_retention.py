"""Private product proofs: staged TTL, closed cases, holds and delete retries."""

from __future__ import annotations

from datetime import timedelta
from unittest.mock import Mock, patch
from uuid import uuid4

import pytest
from django.core.cache import cache
from django.test import TestCase
from django.utils import timezone

from apps.accounts.models import User
from apps.core.models import RetentionHold
from apps.core.retention import MEDIA_BACKLOG_KEY, purge_expired_media
from apps.core.retention_policy import InvalidRetentionPolicy
from apps.finance.models import PaymentAttempt, PaymentOrder, PaymentRefund
from apps.finance.tests.factories import refundable_deposit
from apps.parcels.models import ParcelProof, ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

ATTACHED_AGE_HOURS = 24 * 91


def _user(label: str) -> User:
    email = f"proof-retention-{label}-{uuid4().hex}@example.com"
    return User.objects.create_user(
        username=email, email=email, password="Sup3rStrong!42", is_email_verified=True
    )


class ProofRetentionTests(TestCase):
    def setUp(self):
        super().setUp()
        self.now = timezone.now()
        self.proof_store = Mock()
        self.bucket = Mock(return_value=self.proof_store)
        for patcher in (
            patch("apps.core.retention.storage_for", Mock()),
            patch("apps.core.retention.store_for_bucket", self.bucket),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def tearDown(self):
        cache.delete(MEDIA_BACKLOG_KEY)
        super().tearDown()

    def _proof(self, *, owner=None, parcel=None, age_hours=0, **fields):
        owner = owner or _user("owner")
        if parcel is not None:
            fields.setdefault("line_index", 0)
        proof = ParcelProof.objects.create(
            owner=owner,
            parcel=parcel,
            bucket="shiptrip-parcel-test",
            object_key=f"parcel-proofs/{uuid4().hex}.jpg",
            mime_type="image/jpeg",
            **fields,
        )
        if age_hours:
            ParcelProof.objects.filter(pk=proof.pk).update(
                created_at=self.now - timedelta(hours=age_hours)
            )
            proof.refresh_from_db()
        return proof

    def _closed_request(self, prefix):
        capture = refundable_deposit(prefix)
        request = ParcelRequest.objects.get(pk=capture.order.delivery_request_id)
        old = self.now - timedelta(days=400)
        ParcelRequest.objects.filter(pk=request.pk).update(
            status=ParcelRequest.Status.CANCELLED, updated_at=old
        )
        PaymentOrder.objects.filter(delivery_request_id=request.pk).update(updated_at=old)
        PaymentAttempt.objects.filter(order__delivery_request_id=request.pk).update(
            updated_at=old, succeeded_at=old
        )
        request.refresh_from_db()
        return request, capture

    def test_staged_proof_expires_after_ttl_and_fresh_stays(self):
        expired = self._proof(age_hours=49)
        fresh = self._proof(age_hours=1)

        assert purge_expired_media(now=self.now) == 1

        assert not ParcelProof.objects.filter(pk=expired.pk).exists()
        assert ParcelProof.objects.filter(pk=fresh.pk).exists()
        self.proof_store.delete.assert_called_once_with(expired.object_key)
        self.bucket.assert_called_once_with("shiptrip-parcel-test", default="proof")

    def test_deleted_owner_proof_is_purged_before_ttl_unless_held(self):
        deleted = _user("deleted")
        proof = self._proof(owner=deleted, age_hours=1)
        User.objects.filter(pk=deleted.pk).update(deleted_at=self.now)

        assert purge_expired_media(now=self.now) == 1
        assert not ParcelProof.objects.filter(pk=proof.pk).exists()

        held_owner = _user("deleted-held")
        held = self._proof(owner=held_owner, age_hours=1)
        User.objects.filter(pk=held_owner.pk).update(deleted_at=self.now)
        RetentionHold.objects.create(user=held_owner, reference="proof-deleted-hold")

        assert purge_expired_media(now=self.now) == 0
        assert ParcelProof.objects.filter(pk=held.pk).exists()

    def test_staged_hold_keeps_proof_until_release(self):
        owner = _user("held")
        proof = self._proof(owner=owner, age_hours=49)
        hold = RetentionHold.objects.create(user=owner, reference="proof-hold")

        assert purge_expired_media(now=self.now) == 0
        assert ParcelProof.objects.filter(pk=proof.pk).exists()
        self.proof_store.delete.assert_not_called()

        hold.released_at = self.now
        hold.save(update_fields=["released_at"])
        assert purge_expired_media(now=self.now) == 1
        assert not ParcelProof.objects.filter(pk=proof.pk).exists()

    def test_attached_proof_waits_for_closed_parcel_past_cutoff(self):
        open_request, _ = self._closed_request("proof-open")
        ParcelRequest.objects.filter(pk=open_request.pk).update(
            status=ParcelRequest.Status.OPEN
        )
        recent_request, _ = self._closed_request("proof-recent")
        ParcelRequest.objects.filter(pk=recent_request.pk).update(updated_at=self.now)
        closed_request, _ = self._closed_request("proof-closed")

        pending = self._proof(
            owner=open_request.sender,
            parcel=open_request,
            age_hours=ATTACHED_AGE_HOURS,
        )
        recent = self._proof(
            owner=recent_request.sender,
            parcel=recent_request,
            age_hours=ATTACHED_AGE_HOURS,
        )
        closed = self._proof(
            owner=closed_request.sender,
            parcel=closed_request,
            age_hours=ATTACHED_AGE_HOURS,
        )

        assert purge_expired_media(now=self.now) == 1

        assert ParcelProof.objects.filter(pk=pending.pk).exists()
        assert ParcelProof.objects.filter(pk=recent.pk).exists()
        assert not ParcelProof.objects.filter(pk=closed.pk).exists()
        self.proof_store.delete.assert_called_once_with(closed.object_key)
        self.bucket.assert_called_once_with(closed.bucket, default="proof")

    def test_attached_proof_respects_sender_hold_until_release(self):
        request, _ = self._closed_request("proof-attached-hold")
        proof = self._proof(
            owner=request.sender, parcel=request, age_hours=ATTACHED_AGE_HOURS
        )
        hold = RetentionHold.objects.create(
            user=request.sender, reference="proof-sender-hold"
        )

        assert purge_expired_media(now=self.now) == 0
        assert ParcelProof.objects.filter(pk=proof.pk).exists()
        self.proof_store.delete.assert_not_called()

        hold.released_at = self.now
        hold.save(update_fields=["released_at"])
        assert purge_expired_media(now=self.now) == 1
        assert not ParcelProof.objects.filter(pk=proof.pk).exists()

    def test_pending_refund_keeps_closed_attached_proof_until_settled(self):
        request, capture = self._closed_request("proof-refund")
        proof = self._proof(
            owner=request.sender, parcel=request, age_hours=ATTACHED_AGE_HOURS
        )
        refund = PaymentRefund.objects.create(
            order=capture.order,
            attempt=capture,
            amount_eur_cents=1,
            provider_amount_minor=1,
            provider="stripe",
            reason="admin",
            idempotency_key=f"proof-refund-{uuid4().hex}",
        )

        assert purge_expired_media(now=self.now) == 0
        assert ParcelProof.objects.filter(pk=proof.pk).exists()

        PaymentRefund.objects.filter(pk=refund.pk).update(
            status=PaymentRefund.Status.SUCCEEDED,
            succeeded_at=self.now - timedelta(days=91),
        )
        assert purge_expired_media(now=self.now) == 1
        assert not ParcelProof.objects.filter(pk=proof.pk).exists()

    def test_recent_card_capture_keeps_closed_attached_proof_until_window_passes(self):
        capture = refundable_deposit("proof-card")
        request = ParcelRequest.objects.get(pk=capture.order.delivery_request_id)
        paid = self.now - timedelta(days=100)
        ParcelRequest.objects.filter(pk=request.pk).update(
            status=ParcelRequest.Status.CANCELLED, updated_at=paid
        )
        PaymentOrder.objects.filter(delivery_request_id=request.pk).update(updated_at=paid)
        PaymentAttempt.objects.filter(order__delivery_request_id=request.pk).update(
            updated_at=paid, succeeded_at=paid
        )
        request.refresh_from_db()
        proof = self._proof(
            owner=request.sender, parcel=request, age_hours=ATTACHED_AGE_HOURS
        )

        assert purge_expired_media(now=self.now) == 0
        assert ParcelProof.objects.filter(pk=proof.pk).exists()

        assert purge_expired_media(now=self.now + timedelta(days=81)) == 1
        assert not ParcelProof.objects.filter(pk=proof.pk).exists()

    def test_failed_delete_keeps_row_and_retries_same_object(self):
        proof = self._proof(age_hours=49)
        self.proof_store.delete.side_effect = [OSError("store down"), None]

        with self.assertLogs("apps.core.retention", level="WARNING") as logs:
            assert purge_expired_media(now=self.now) == 0

        assert ParcelProof.objects.filter(pk=proof.pk).exists()
        assert cache.get(MEDIA_BACKLOG_KEY)
        assert proof.object_key not in "\n".join(logs.output)

        assert purge_expired_media(now=self.now) == 1
        assert not ParcelProof.objects.filter(pk=proof.pk).exists()
        assert not cache.get(MEDIA_BACKLOG_KEY)
        assert [call.args[0] for call in self.proof_store.delete.call_args_list] == [
            proof.object_key,
            proof.object_key,
        ]

    def test_invalid_policy_still_purges_staged_but_not_attached(self):
        staged = self._proof(age_hours=49)
        request, _ = self._closed_request("proof-policy")
        attached = self._proof(
            owner=request.sender, parcel=request, age_hours=ATTACHED_AGE_HOURS
        )

        with patch("apps.core.retention.retention_days", side_effect=InvalidRetentionPolicy):
            with self.assertLogs("apps.core.retention", level="ERROR"):
                assert purge_expired_media(now=self.now) == 1

        assert not ParcelProof.objects.filter(pk=staged.pk).exists()
        assert ParcelProof.objects.filter(pk=attached.pk).exists()
