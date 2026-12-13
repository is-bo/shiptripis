"""Encrypted payout evidence expires independently from immutable money records."""

from datetime import timedelta
from io import BytesIO
from unittest.mock import patch

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from django.urls import reverse
from django.utils import timezone
from PIL import Image

from apps.admin_helper.tests.test_l15_keys import PAGES
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.core.models import RetentionHold, RetiredObject
from apps.finance.models import LedgerEntry, PayoutEvidence
from apps.finance.payout_evidence import read_evidence, upload_evidence
from apps.finance.payout_evidence_retention import (
    EvidenceExpired,
    purge_payment_evidence,
)
from apps.finance.payout_manual import begin, confirm, prepare
from apps.finance.payout_manual_profiles import reveal_profile, review_profile
from apps.finance.payout_profiles import set_preference, submit_dzd_profile

from .test_payout_initial_setup_reconciliation import funded_placeholder, submit_initial
from .test_phase_j12_finance_route_performance import build_profile, finance_client
from .test_phase8fh4_manual import (
    CCP,
    CCP_KEY,
    RIP,
    build_manual,
    configured_h4,  # noqa: F401
    image_upload,
)

pytestmark = pytest.mark.django_db


@pytest.fixture
def store(configured_h4):  # noqa: F811
    with patch("apps.finance.payout_evidence_retention.storage_for") as private:
        private.return_value.delete.side_effect = configured_h4.pop
        yield private.return_value


def submit(profile, proof):
    return submit_dzd_profile(
        actor=profile.method.traveler,
        expected_revision=profile.method.revision,
        first_name="QA",
        last_name="Synthetic",
        ccp_number=CCP,
        ccp_key=CCP_KEY,
        rip=RIP,
        proof_reference=proof.public_reference,
    )


@pytest.mark.parametrize("fmt", ["JPEG", "PNG", "WEBP"])
def test_only_oriented_pixels_are_encrypted(configured_h4, fmt):  # noqa: F811
    scenario, _ = build_profile("image", attested=False)
    photo = Image.new("RGB", (40, 25))
    metadata = Image.Exif()
    metadata[274] = 6
    metadata[270] = "private location"
    raw = BytesIO()
    photo.save(raw, format=fmt, exif=metadata)
    mime = f"image/{fmt.lower()}"
    proof = upload_evidence(
        actor=scenario.traveler,
        upload=SimpleUploadedFile(
            f"qa.{fmt.lower()}", raw.getvalue(), content_type=mime
        ),
    )
    body, content_type = read_evidence(
        actor=scenario.admin, reference=proof.public_reference
    )
    assert content_type == mime
    assert b"private location" not in body
    with Image.open(BytesIO(body)) as result:
        assert result.size == (25, 40)
        assert not result.getexif()


def test_pending_and_approved_profiles_survive_preference_changes(store):
    scenario, profile = build_profile("active")
    future = timezone.now() + timedelta(days=365)
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    profile.method.refresh_from_db()
    set_preference(
        actor=scenario.traveler,
        currency="DZD",
        enabled=False,
        expected_revision=profile.method.revision,
    )
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0
    store.delete.assert_not_called()


def test_rejected_cheque_cannot_be_opened_or_approved_after_expiry(store):
    scenario, profile = build_profile("refused")
    review = review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=False
    )
    client = finance_client(scenario)
    url = reverse(
        "admin_console:payout-review-evidence", args=[profile.public_reference]
    )
    future = review.created_at + timedelta(days=91)
    with patch("apps.finance.payout_evidence_retention.timezone") as clock:
        clock.now.return_value = future
        assert client.get(url).status_code == 410
        with pytest.raises(EvidenceExpired):
            review_profile(
                actor=scenario.admin, reference=profile.public_reference, approve=True
            )
    assert purge_payment_evidence(now=future, days=90, limit=10) == 1
    store.delete.assert_called_once_with(profile.evidence.object_key)
    assert client.get(url).status_code == 410
    with pytest.raises(EvidenceExpired):
        reveal_profile(actor=scenario.admin, reference=profile.public_reference)


def test_unattached_uploads_respect_holds_cutoff_budget_and_retries(store):
    scenario, profile = build_profile("upload")
    proof = upload_evidence(actor=scenario.traveler, upload=image_upload())
    receipt = upload_evidence(
        actor=scenario.admin, upload=image_upload(), purpose="transfer_receipt"
    )
    future = receipt.created_at + timedelta(days=91)
    assert purge_payment_evidence(now=future, days=120, limit=10) == 0
    hold = RetentionHold.objects.create(user=scenario.traveler, reference="preserve")
    delete = store.delete.side_effect
    store.delete.side_effect = OSError("temporary failure")
    assert purge_payment_evidence(now=future, days=90, limit=10) == 1
    store.delete.assert_called_once_with(receipt.object_key)
    assert not RetiredObject.objects.filter(scope="payout").exists()
    store.delete.side_effect = delete
    assert purge_payment_evidence(now=future, days=90, limit=10) == 1
    hold.released_at = timezone.now()
    hold.save(update_fields=["released_at"])
    with patch("apps.finance.payout_evidence_retention.timezone") as clock:
        clock.now.return_value = future
        with pytest.raises(EvidenceExpired):
            submit(profile, proof)
    assert purge_payment_evidence(now=future, days=90, limit=0) == 0
    assert purge_payment_evidence(now=future, days=90, limit=10) == 1
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0
    assert set(
        RetiredObject.objects.filter(scope="payout").values_list("object_id", flat=True)
    ) == {proof.pk, receipt.pk}
    assert PayoutEvidence.objects.filter(pk=proof.pk, digest=proof.digest).exists()


@override_settings(**PAGES)
def test_superseded_cheque_and_receipts_wait_for_settlement_and_both_parties(store):
    scenario, payout, profile = build_manual("settled")
    replacement = upload_evidence(actor=scenario.traveler, upload=image_upload())
    profile.method.refresh_from_db()
    submit(profile, replacement)
    destination = profile.ccp_number_encrypted
    future = timezone.now() + timedelta(days=91)
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0

    actor = scenario.admin
    prepare(
        actor=actor, payout_id=payout.pk, expected_state_version=payout.state_version
    )
    begin(actor=actor, payout_id=payout.pk, sequence=1)
    receipt = upload_evidence(
        actor=actor, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=actor,
        payout_id=payout.pk,
        sequence=1,
        confirmed=True,
        evidence_reference=receipt.public_reference,
        settled=True,
    )
    balances = list(LedgerEntry.objects.order_by("pk").values())
    # A settled Chargily card payment still protects both payment images.
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0
    future = timezone.now() + timedelta(days=180)
    hold = RetentionHold.objects.create(
        user=scenario.sender, reference="hold-on-sender"
    )
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0
    hold.released_at = timezone.now()
    hold.save(update_fields=["released_at"])
    assert purge_payment_evidence(now=future, days=90, limit=10) == 2
    assert set(call.args[0] for call in store.delete.call_args_list) == {
        profile.evidence.object_key,
        receipt.object_key,
    }
    profile.refresh_from_db()
    payout.refresh_from_db()
    assert profile.ccp_number_encrypted == destination
    assert payout.status == "paid"
    assert payout.attempts.get().manual_receipts.get().evidence_id == receipt.pk
    assert list(LedgerEntry.objects.order_by("pk").values()) == balances
    with pytest.raises(EvidenceExpired):
        read_evidence(actor=actor, reference=receipt.public_reference)
    with pytest.raises(EvidenceExpired):
        read_evidence(actor=actor, reference=profile.evidence.public_reference)
    with pytest.raises(ValidationError):
        reveal_profile(actor=actor, reference=profile.public_reference, reason="   ")
    assert not AdminAuditLog.objects.filter(action="payout_profile.revealed").exists()
    client = finance_client(scenario)
    response = client.post(
        reverse("admin_console:payout-detail", args=[payout.pk]),
        {"action": "reveal", "reason": "Verify the settled transfer"},
    )
    assert response.status_code == 200 and "no-store" in response["Cache-Control"]
    assert CCP.encode() in response.content and RIP.encode() in response.content
    audit = AdminAuditLog.objects.get(action="payout_profile.revealed")
    assert audit.reason == "Verify the settled transfer" and audit.actor == actor
    assert audit.before == {"revealed": False} and audit.after == {"revealed": True}
    assert audit.target_id == str(profile.pk)
    for party in (scenario.sender, scenario.traveler):
        party.is_staff = True
        party.save(update_fields=["is_staff"])
        assign_admin_roles(party, ["finance"])
        with pytest.raises(PermissionDenied):
            reveal_profile(actor=party, reference=profile.public_reference, reason="Check transfer")
    assert list(LedgerEntry.objects.order_by("pk").values()) == balances


def test_needs_attention_cheque_is_kept_while_payout_waits_on_the_method(store):
    scenario, payout, method = funded_placeholder("waiting-cheque")
    profile = submit_initial(scenario, method)
    review_profile(actor=scenario.admin, reference=profile.public_reference, decision="needs_attention")
    payout.refresh_from_db()
    assert payout.dzd_profile_revision_id is None
    assert payout.active_instruction_version.dzd_profile_revision_id is None
    assert payout.block_reason == "payout_setup_required"
    future = timezone.now() + timedelta(days=365)
    assert purge_payment_evidence(now=future, days=90, limit=10) == 0
    store.delete.assert_not_called()
    with patch("apps.finance.payout_evidence_retention.timezone") as clock:
        clock.now.return_value = future
        body, _ = read_evidence(actor=scenario.admin, reference=profile.evidence.public_reference)
        assert body.startswith(b"\x89PNG")
