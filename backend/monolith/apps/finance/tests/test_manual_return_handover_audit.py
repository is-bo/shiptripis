"""Bank returns, operator handovers, and full audit logging for manual payouts."""

from __future__ import annotations

from datetime import timedelta
from io import BytesIO
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.contrib.auth.models import Group, Permission
from django.core.exceptions import PermissionDenied, ValidationError
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import DatabaseError, connection
from django.db.models import F, Sum
from django.test import override_settings
from django.utils import timezone
from pypdf import PdfWriter
from rest_framework.test import APIClient

from apps.admin_panel import exports
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.models import RetiredObject
from apps.disputes.models import Dispute
from apps.finance import payout_manual
from apps.finance.models import (
    LedgerEntry,
    LedgerTransaction,
    Payout,
    PayoutAttempt,
    PayoutEvidence,
    PayoutEvent,
    PayoutFundingRelease,
)
from apps.finance.payout_domain import (
    amend_instruction,
    clear_hold,
    confirm_instruction,
    open_hold,
)
from apps.finance.payout_evidence import read_evidence, upload_evidence
from apps.finance.payout_evidence_retention import (
    EvidenceExpired,
    purge_payment_evidence,
)
from apps.finance.payout_manual import (
    begin,
    cancel_unsent,
    confirm,
    details_after_return,
    prepare,
    record_returned,
    release,
    take_over,
    use_new_details,
)
from apps.finance.payout_manual_profiles import review_profile
from apps.finance.payout_profiles import submit_eur_manual_profile
from apps.finance.settlement import assert_deal_reconciles
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_manual_cancel import _drive, _request
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    deliver_and_release,
    make_bic,
    make_iban,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
    image_upload,
)
from apps.notifications import outbox, wording
from apps.notifications.models import OutboundMessage

pytestmark = pytest.mark.django_db

RETURN_REASON = "MT103 return notice confirms the bank returned the full amount."
HANDOVER_REASON = "Original operator left Finance; taking over the open claim."
RELEASE_REASON = "Handing claim back to queue for another operator."


def _pdf_upload(name="bank-return.pdf"):
    writer = PdfWriter()
    writer.add_blank_page(100, 100)
    buf = BytesIO()
    writer.write(buf)
    return SimpleUploadedFile(name, buf.getvalue(), content_type="application/pdf")


def _return_doc(actor, *, pdf=False):
    return upload_evidence(
        actor=actor,
        upload=_pdf_upload() if pdf else image_upload(),
        purpose="return_evidence",
    )


def _make_finance_staff(prefix):
    user = make_user(f"{prefix}@example.invalid", is_staff=True, is_email_verified=True)
    assign_admin_roles(user, ["finance"])
    return type(user).objects.get(pk=user.pk)


def _assert_zero_net(payout, *, expected_payable):
    money = assert_deal_reconciles(payout.deal_id)
    assert money["net"] == 0
    assert money["traveler_payable"] == expected_payable


def _assert_audit_shape(audit, *, before_status, after_status, reason):
    for side in (audit.before, audit.after):
        assert {"status", "state_version", "attempt_sequence", "attempt_status", "operator_id"} <= set(side)
    assert audit.before["status"] == before_status
    assert audit.after["status"] == after_status
    assert audit.after["event"]
    assert PayoutEvent.objects.filter(
        payout_id=int(audit.target_id), event_uuid=audit.after["event"]
    ).exists()
    assert audit.reason == reason


def _build_eur_ready(prefix):
    scenario, payout, *_ = build_funded_manual_eur(prefix)
    payout = deliver_and_release(scenario, payout)
    return scenario, payout


# ---------------------------------------------------------------------------
# Item 5: Bank sent the money back (`record_returned`)
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("rail", ["eur", "dzd"])
@pytest.mark.parametrize("use_pdf", [False, True])
def test_record_returned_from_sent_releases_funding_and_notifies_traveler(
    configured_h4, rail, use_pdf  # noqa: F811
):
    if rail == "eur":
        s, payout = _build_eur_ready(f"ret-sent-{rail}-{int(use_pdf)}")
    else:
        s, payout, _ = build_manual(prefix=f"ret-sent-{rail}-{int(use_pdf)}")
    payout = _drive(payout, s.admin, "sent")
    version = payout.state_version
    evidence = _return_doc(s.admin, pdf=use_pdf)
    before_messages = OutboundMessage.objects.filter(
        kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
    ).count()

    result = record_returned(
        request=_request(s.admin),
        payout_id=payout.pk,
        expected_state_version=version,
        sequence=1,
        reason=f"  {RETURN_REASON}  ",
        evidence_reference=evidence.public_reference,
        returned=True,
    )

    payout.refresh_from_db()
    assert result.pk == payout.pk
    assert payout.status == "eligible"
    assert payout.state_version == version + 2
    assert payout.sent_at is None and payout.paid_at is None
    attempt = payout.attempts.get(sequence=1)
    assert attempt.status == "returned"
    assert attempt.result_at is not None
    allocations = list(payout.funding_allocations.filter(attempt=attempt))
    assert allocations
    releases = PayoutFundingRelease.objects.filter(allocation__in=allocations)
    assert releases.count() == len(allocations)
    assert all(r.reason_code == "manual_transfer_returned" for r in releases)
    events = list(payout.events.filter(sequence__gt=version).order_by("sequence"))
    assert [(e.previous_state, e.new_state, e.reason_code) for e in events] == [
        ("sent", "failed", "manual_transfer_returned"),
        ("failed", "eligible", "manual_payout_requeued"),
    ]
    assert events[0].evidence_id == evidence.pk
    assert events[0].ledger_transaction_id is None
    audit = AdminAuditLog.objects.get(
        action="payout.manual_transfer_returned", target_id=str(payout.pk)
    )
    _assert_audit_shape(audit, before_status="sent", after_status="eligible", reason=RETURN_REASON)
    assert audit.after["returned"] is True
    assert audit.after["evidence_reference"] == str(evidence.public_reference)
    assert audit.after["attempt_status"] == "returned"
    _assert_zero_net(payout, expected_payable=-payout.amount_eur_cents)

    # Traveler receives a plain returned notice.
    assert (
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
        ).count()
        == before_messages + 1
    )
    msg = (
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
        )
        .order_by("-pk")
        .first()
    )
    assert msg.key == f"payout_event:{payout.public_reference}:{version + 2}:returned"
    assert msg.context["payout_event"] == "returned"

    # Stored return evidence can be read back cleanly.
    body, mime = read_evidence(actor=s.admin, reference=evidence.public_reference)
    if use_pdf:
        assert mime == "application/pdf" and body.startswith(b"%PDF-")
    else:
        assert mime == "image/png" and body.startswith(b"\x89PNG")


def test_record_returned_from_paid_reverses_exports_and_repays(
    configured_h4,  # noqa: F811
):
    s, payout = _build_eur_ready("ret-paid-eur")
    owed = payout.amount_eur_cents
    payout = _drive(payout, s.admin, "paid")
    _assert_zero_net(payout, expected_payable=0)
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    version = payout.state_version
    evidence = _return_doc(s.admin, pdf=True)

    record_returned(
        request=_request(s.admin),
        payout_id=payout.pk,
        expected_state_version=version,
        sequence=1,
        reason=RETURN_REASON,
        evidence_reference=evidence.public_reference,
        returned=True,
    )

    payout.refresh_from_db()
    assert payout.status == "eligible"
    assert payout.state_version == version + 2
    assert payout.paid_at is None and payout.settled_at is None and payout.reference == ""
    assert payout.attempts.get(sequence=1).status == "returned"
    reversal = LedgerTransaction.objects.get(reverses_id=original.pk)
    assert reversal.kind == LedgerTransaction.Kind.CORRECTION
    assert "returned" in reversal.note.lower()
    _assert_zero_net(payout, expected_payable=-owed)

    today = timezone.now().date()
    spec = exports.ExportRequest(
        kind=exports.PAYOUTS,
        mode="test",
        start=today - timedelta(days=1),
        end=today,
        as_of=timezone.now() + timedelta(seconds=1),
    )
    exported = [dict(zip(exports.COLUMNS[exports.PAYOUTS], row)) for row in exports.lines(spec)]
    row = next(r for r in exported if r["Payout reference"] == str(payout.public_reference))
    assert row["Status"] == "eligible" and row["Paid date (UTC)"] == ""

    # Claim again and settle attempt 2.
    payout = _drive(payout, s.admin, "paid", sequence=2)
    assert payout.status == "paid"
    assert payout.attempts.get(sequence=1).status == "returned"
    assert payout.attempts.get(sequence=2).status == "succeeded"
    _assert_zero_net(payout, expected_payable=0)
    assert (
        LedgerTransaction.objects.filter(
            kind=LedgerTransaction.Kind.PAYOUT, entries__payout_id=payout.pk
        )
        .distinct()
        .count()
        == 2
    )

    spec_after = exports.ExportRequest(
        kind=exports.PAYOUTS,
        mode="test",
        start=today - timedelta(days=1),
        end=today,
        as_of=timezone.now() + timedelta(seconds=1),
    )
    exported_after = [
        dict(zip(exports.COLUMNS[exports.PAYOUTS], r)) for r in exports.lines(spec_after)
    ]
    row_after = next(
        r for r in exported_after if r["Payout reference"] == str(payout.public_reference)
    )
    assert row_after["Status"] == "paid" and row_after["Paid date (UTC)"] != ""


def test_record_returned_replay_and_conflicts(configured_h4):  # noqa: F811
    s, payout = _build_eur_ready("ret-replay")
    payout = _drive(payout, s.admin, "paid")
    version = payout.state_version
    ev1 = _return_doc(s.admin)
    ev2 = _return_doc(s.admin)

    record_returned(
        request=_request(s.admin),
        payout_id=payout.pk,
        expected_state_version=version,
        sequence=1,
        reason=RETURN_REASON,
        evidence_reference=ev1.public_reference,
        returned=True,
    )
    counts = (
        payout.events.count(),
        LedgerTransaction.objects.count(),
        AdminAuditLog.objects.filter(action="payout.manual_transfer_returned").count(),
        OutboundMessage.objects.filter(kind=OutboundMessage.Kind.PAYOUT_STATUS).count(),
    )

    # Exact replay returns payout with zero side effects.
    replayed = record_returned(
        request=_request(s.admin),
        payout_id=payout.pk,
        expected_state_version=version,
        sequence=1,
        reason=f" {RETURN_REASON} ",
        evidence_reference=ev1.public_reference,
        returned=True,
    )
    assert replayed.pk == payout.pk
    assert (
        payout.events.count(),
        LedgerTransaction.objects.count(),
        AdminAuditLog.objects.filter(action="payout.manual_transfer_returned").count(),
        OutboundMessage.objects.filter(kind=OutboundMessage.Kind.PAYOUT_STATUS).count(),
    ) == counts

    # Conflicting reason refuses.
    with pytest.raises(ValidationError, match="recorded reason"):
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason="Different return reason",
            evidence_reference=ev1.public_reference,
            returned=True,
        )

    # Conflicting evidence refuses.
    with pytest.raises(ValidationError, match="recorded evidence"):
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=ev2.public_reference,
            returned=True,
        )

    # Different actor replay refuses.
    other = _make_finance_staff("ret-replay-other")
    with pytest.raises(ValidationError, match="revision conflict"):
        record_returned(
            request=_request(other),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=ev1.public_reference,
            returned=True,
        )


def test_record_returned_evidence_checks_and_cross_payout_reuse(
    configured_h4,  # noqa: F811
):
    s1, p1 = _build_eur_ready("ret-ev-1")
    s2, p2 = _build_eur_ready("ret-ev-2")
    p1 = _drive(p1, s1.admin, "sent")
    p2 = _drive(p2, s1.admin, "sent")
    other = _make_finance_staff("ret-ev-other")

    # Missing / malformed / unknown evidence references.
    for bad_ref in (None, "", "not-a-uuid", uuid4()):
        with pytest.raises(ValidationError):
            record_returned(
                request=_request(s1.admin),
                payout_id=p1.pk,
                expected_state_version=p1.state_version,
                sequence=1,
                reason=RETURN_REASON,
                evidence_reference=bad_ref,
                returned=True,
            )

    # Wrong purpose (transfer_receipt).
    receipt = upload_evidence(
        actor=s1.admin, upload=image_upload(), purpose="transfer_receipt"
    )
    with pytest.raises(ValidationError, match="bank return document"):
        record_returned(
            request=_request(s1.admin),
            payout_id=p1.pk,
            expected_state_version=p1.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=receipt.public_reference,
            returned=True,
        )

    # Uploaded by another actor.
    others_doc = _return_doc(other)
    with pytest.raises(ValidationError, match="bank return document"):
        record_returned(
            request=_request(s1.admin),
            payout_id=p1.pk,
            expected_state_version=p1.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=others_doc.public_reference,
            returned=True,
        )

    # Incomplete or missing digest/object_key.
    incomplete = PayoutEvidence.objects.create(
        owner=s1.admin,
        purpose="return_evidence",
        upload_state="complete",
        digest="",
        object_key="",
        size_bytes=10,
    )
    with pytest.raises(ValidationError, match="bank return document"):
        record_returned(
            request=_request(s1.admin),
            payout_id=p1.pk,
            expected_state_version=p1.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=incomplete.public_reference,
            returned=True,
        )

    # Valid evidence used on p1 cannot be reused on p2 or on p1's attempt 2.
    doc1 = _return_doc(s1.admin)
    record_returned(
        request=_request(s1.admin),
        payout_id=p1.pk,
        expected_state_version=p1.state_version,
        sequence=1,
        reason=RETURN_REASON,
        evidence_reference=doc1.public_reference,
        returned=True,
    )
    with pytest.raises(ValidationError, match="already been used"):
        record_returned(
            request=_request(s1.admin),
            payout_id=p2.pk,
            expected_state_version=p2.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc1.public_reference,
            returned=True,
        )
    p1.refresh_from_db()
    p1 = _drive(p1, s1.admin, "sent", sequence=2)
    with pytest.raises(ValidationError, match="already been used"):
        record_returned(
            request=_request(s1.admin),
            payout_id=p1.pk,
            expected_state_version=p1.state_version,
            sequence=2,
            reason=RETURN_REASON,
            evidence_reference=doc1.public_reference,
            returned=True,
        )


def test_record_returned_guards_states_capabilities_holds_disputes_and_own_account(
    configured_h4, monkeypatch  # noqa: F811
):
    s, payout = _build_eur_ready("ret-guards")
    doc = _return_doc(s.admin)

    # Refused from eligible, scheduled, and processing.
    payout = _drive(payout, s.admin, "processing")
    with pytest.raises(ValidationError, match="state prevents"):
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )

    # Advance to sent.
    receipt = upload_evidence(
        actor=s.admin, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=s.admin,
        payout_id=payout.pk,
        sequence=1,
        evidence_reference=receipt.public_reference,
        confirmed=True,
    )
    payout.refresh_from_db()
    version = payout.state_version

    # Missing/non-True returned attestation & bad reasons.
    for bad in (False, None, 1, "true"):
        with pytest.raises(ValidationError, match="full amount"):
            record_returned(
                request=_request(s.admin),
                payout_id=payout.pk,
                expected_state_version=version,
                sequence=1,
                reason=RETURN_REASON,
                evidence_reference=doc.public_reference,
                returned=bad,
            )
    for bad_reason in ("", "   ", "x" * 501, None):
        with pytest.raises(ValidationError, match="reason"):
            record_returned(
                request=_request(s.admin),
                payout_id=payout.pk,
                expected_state_version=version,
                sequence=1,
                reason=bad_reason,
                evidence_reference=doc.public_reference,
                returned=True,
            )

    # Missing cancel_manual_payouts capability or missing authorize capability.
    for role in ("support", "ops", "trust_verification"):
        assign_admin_roles(s.outsider, [role])
        actor = type(s.outsider).objects.get(pk=s.outsider.pk)
        with pytest.raises(PermissionDenied):
            record_returned(
                request=_request(actor),
                payout_id=payout.pk,
                expected_state_version=version,
                sequence=1,
                reason=RETURN_REASON,
                evidence_reference=doc.public_reference,
                returned=True,
            )
    partial = make_user("ret-partial-cap@example.invalid", is_staff=True)
    group = Group.objects.create(name="ret-only-cancel-cap")
    group.permissions.add(
        Permission.objects.get(
            content_type__app_label="admin_panel", codename="cancel_manual_payouts"
        )
    )
    partial.groups.add(group)
    partial = type(partial).objects.get(pk=partial.pk)
    with pytest.raises(PermissionDenied):
        record_returned(
            request=_request(partial),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )

    # Stale two-step code before and after locks.
    with pytest.raises(PermissionDenied, match="fresh two-step"):
        record_returned(
            request=_request(s.admin, at=timezone.now() - timedelta(minutes=15)),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )
    windows = iter(
        (timezone.now() + timedelta(minutes=5), timezone.now() - timedelta(seconds=1))
    )
    monkeypatch.setattr(payout_manual, "fresh_until", lambda _req: next(windows))
    with pytest.raises(PermissionDenied, match="fresh two-step"):
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )
    monkeypatch.undo()

    # Session epoch changed.
    stale_actor = type(s.admin).objects.get(pk=s.admin.pk)
    type(s.admin).objects.filter(pk=s.admin.pk).update(session_epoch=F("session_epoch") + 1)
    with pytest.raises(PermissionDenied):
        record_returned(
            request=_request(stale_actor),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )
    type(s.admin).objects.filter(pk=s.admin.pk).update(session_epoch=stale_actor.session_epoch)

    # Own account refused (traveler and sender).
    for party in (s.traveler, s.sender):
        assign_admin_roles(party, ["finance"])
        party_actor = type(party).objects.get(pk=party.pk)
        party_doc = _return_doc(party_actor)
        with pytest.raises(PermissionDenied, match="own account"):
            record_returned(
                request=_request(party_actor),
                payout_id=payout.pk,
                expected_state_version=version,
                sequence=1,
                reason=RETURN_REASON,
                evidence_reference=party_doc.public_reference,
                returned=True,
            )

    # Active hold refuses.
    hold = open_hold(
        actor=s.admin,
        payout_id=payout.pk,
        kind="manual",
        reason_code="qa_review",
        source_reference="qa",
    )
    payout.refresh_from_db()
    with pytest.raises(ValidationError, match="hold"):
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )
    clear_hold(
        actor=s.admin,
        payout_id=payout.pk,
        hold_id=hold.pk,
        expected_generation=hold.generation,
        reason="Hold checked",
    )
    payout.refresh_from_db()

    # Active dispute refuses.
    dispute = Dispute.objects.create(
        deal=s.deal,
        opened_by=s.sender,
        opened_by_role="sender",
        category="other",
        reason_text="QA dispute",
    )
    with pytest.raises(ValidationError, match="dispute"):
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )
    Dispute.objects.filter(pk=dispute.pk).update(status="closed")

    # Wrong payment mode refuses.
    with override_settings(PAYMENTS_ENVIRONMENT="live"):
        with pytest.raises(ValidationError, match="payment environment"):
            record_returned(
                request=_request(s.admin),
                payout_id=payout.pk,
                expected_state_version=payout.state_version,
                sequence=1,
                reason=RETURN_REASON,
                evidence_reference=doc.public_reference,
                returned=True,
            )


def test_return_evidence_retention_protects_until_due_then_retires(
    configured_h4,  # noqa: F811
):
    with patch("apps.finance.payout_evidence_retention.storage_for") as private:
        private.return_value.delete.side_effect = configured_h4.pop
        s, payout = _build_eur_ready("ret-retention")
        payout = _drive(payout, s.admin, "paid")
        doc = _return_doc(s.admin, pdf=True)
        record_returned(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=doc.public_reference,
            returned=True,
        )
        # While payout is still open/eligible, return_evidence cannot be purged.
        future = timezone.now() + timedelta(days=200)
        assert purge_payment_evidence(now=future, days=90, limit=10) == 0
        assert not RetiredObject.objects.filter(scope="payout", object_id=doc.pk).exists()

        # Once repaid and past retention cutoff, it is retired and read_evidence raises EvidenceExpired.
        payout.refresh_from_db()
        _drive(payout, s.admin, "paid", sequence=2)
        far_future = timezone.now() + timedelta(days=400)
        assert purge_payment_evidence(now=far_future, days=90, limit=10) >= 1
        assert RetiredObject.objects.filter(scope="payout", object_id=doc.pk).exists()
        with pytest.raises(EvidenceExpired):
            read_evidence(actor=s.admin, reference=doc.public_reference)


def test_returned_payout_amended_to_new_approved_bank_details_and_resent(
    configured_h4,  # noqa: F811
):
    s, payout, method, old_profile, admin, _ = build_funded_manual_eur("ret-amend")
    payout = deliver_and_release(s, payout)
    payout = _drive(payout, admin, "paid")
    doc = _return_doc(admin)
    record_returned(
        request=_request(admin),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=1,
        reason=RETURN_REASON,
        evidence_reference=doc.public_reference,
        returned=True,
    )
    payout.refresh_from_db()

    # Traveler submits new EUR bank details (not yet approved).
    method.refresh_from_db()
    new_proof = upload_evidence(actor=s.traveler, upload=image_upload())
    method = submit_eur_manual_profile(
        actor=s.traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        bank_country="AE",
        iban=make_iban("AE", "9876543219876543219"),
        bic=make_bic("AE"),
        bank_name="Updated Bank",
        proof_reference=new_proof.public_reference,
    )
    new_version = method.current_version
    confirmation = confirm_instruction(
        actor=s.traveler,
        payout_id=payout.pk,
        new_version_id=new_version.pk,
        expected_state_version=payout.state_version,
    )
    # Unapproved destination is refused by amend_instruction.
    with pytest.raises(ValidationError, match="Reviewed current destination"):
        amend_instruction(
            actor=admin,
            traveler=s.traveler,
            payout_id=payout.pk,
            new_version_id=new_version.pk,
            expected_state_version=payout.state_version,
            reason_code="bank_return_updated_details",
            confirmed_at=confirmation.confirmed_at,
            confirmation_reference=confirmation.public_reference,
        )

    # Once Finance approves the new profile, amendment succeeds and resend goes to new_version.
    review_profile(
        actor=admin,
        reference=new_version.dzd_profile_revision.public_reference,
        approve=True,
    )
    amend_instruction(
        actor=admin,
        traveler=s.traveler,
        payout_id=payout.pk,
        new_version_id=new_version.pk,
        expected_state_version=payout.state_version,
        reason_code="bank_return_updated_details",
        confirmed_at=confirmation.confirmed_at,
        confirmation_reference=confirmation.public_reference,
    )
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == new_version.pk

    payout = _drive(payout, admin, "paid", sequence=2)
    assert payout.status == "paid"
    attempt2 = payout.attempts.get(sequence=2)
    assert attempt2.instruction_version_id == new_version.pk
    _assert_zero_net(payout, expected_payable=0)


def _submit_details(traveler, method, account):
    proof = upload_evidence(actor=traveler, upload=image_upload())
    method.refresh_from_db()
    return submit_eur_manual_profile(
        actor=traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        bank_country="AE",
        iban=make_iban("AE", account),
        bic=make_bic("AE"),
        bank_name="Corrected Bank",
        proof_reference=proof.public_reference,
    ).current_version


@pytest.mark.parametrize("approved_first", [True, False])
def test_a_returned_payout_must_use_the_corrected_approved_details(
    configured_h4, approved_first  # noqa: F811
):
    s, payout, method, _, admin, _ = build_funded_manual_eur(f"ret-fix-{approved_first}")
    payout = _drive(deliver_and_release(s, payout), admin, "sent")
    old = payout.active_instruction_version

    def approve(version):
        review_profile(
            actor=admin,
            reference=version.dzd_profile_revision.public_reference,
            approve=True,
        )

    def return_it():
        record_returned(
            request=_request(admin),
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            sequence=1,
            reason=RETURN_REASON,
            evidence_reference=_return_doc(admin).public_reference,
            returned=True,
        )
        payout.refresh_from_db()

    def use(actor=admin, version=None):
        return use_new_details(
            actor=actor,
            payout_id=payout.pk,
            expected_state_version=version or payout.state_version,
        )

    if not approved_first:
        return_it()
        assert details_after_return(payout) is None
    new = _submit_details(s.traveler, method, "9876543219876543219")
    if not approved_first:
        # Submitted, not approved: nothing to use, and nobody can use it early.
        with pytest.raises(ValidationError):
            use()
    approve(new)
    if approved_first:
        # A transfer on its way keeps the details it was started with.
        with pytest.raises(ValidationError):
            use()
        return_it()

    payout.refresh_from_db()
    assert details_after_return(payout) == new
    with pytest.raises(ValidationError, match="Corrected bank details"):
        prepare(actor=admin, payout_id=payout.pk, expected_state_version=payout.state_version)
    with pytest.raises(PermissionDenied):
        use(actor=make_user(f"nobody-{approved_first}@example.invalid", is_staff=True))
    with pytest.raises(ValidationError):
        use(version=payout.state_version - 1)
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == old.pk

    payout = use()
    assert payout.status == "eligible"
    assert payout.active_instruction_version_id == new.pk
    audit = AdminAuditLog.objects.get(action="payout.instruction_amended")
    assert audit.before == {"instruction_version": old.pk}
    assert audit.after == {"instruction_version": new.pk}
    assert audit.reason and audit.actor_id == admin.pk
    with pytest.raises(ValidationError):
        use()

    payout = _drive(payout, admin, "paid", sequence=2)
    assert payout.attempts.get(sequence=2).instruction_version_id == new.pk
    _assert_zero_net(payout, expected_payable=0)


def test_changed_details_leave_a_payout_the_bank_never_returned_alone(
    configured_h4,  # noqa: F811
):
    s, payout, method, _, admin, _ = build_funded_manual_eur("ret-none")
    payout = deliver_and_release(s, payout)
    payout = _drive(payout, admin, "sent")
    cancel_unsent(
        request=_request(admin),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=1,
        reason="Nothing left the bank.",
        unsent=True,
    )
    new = _submit_details(s.traveler, method, "9876543219876543219")
    review_profile(
        actor=admin, reference=new.dzd_profile_revision.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert details_after_return(payout) is None
    prepare(actor=admin, payout_id=payout.pk, expected_state_version=payout.state_version)


def test_returned_payout_notifications_in_en_fr_and_ar():
    expected_email = {
        "en": ("Your bank sent your payout back", "still owed", "bank details"),
        "fr": ("Votre banque a renvoyé votre versement", "toujours dû", "coordonnées bancaires"),
        "ar": ("أعاد بنكك تحويل أرباحك إلينا", "مستحقًا لك", "بياناتك البنكية"),
    }
    for lang, (subject_part, owed_part, bank_part) in expected_email.items():
        msg = OutboundMessage(
            kind=OutboundMessage.Kind.PAYOUT_STATUS,
            language=lang,
            context={
                "tracking_number": "WSL-7K3M9QXD",
                "payout_status": "eligible",
                "payout_event": "returned",
            },
        )
        subject, text, html = outbox.render_parts(msg)
        assert subject_part in subject
        for body in (text, html):
            assert owed_part in body
            assert bank_part in body
            if lang != "en":
                assert "Your bank sent" not in body

    user = make_user("ret-notif-lang@example.invalid")
    for lang, (title_part, owed_part, bank_part) in expected_email.items():
        [notice] = wording.write(
            [wording.Event(user.pk, "payout.status_changed", {"event": "returned"}, lang)],
            lock_screen=True,
        )
        assert title_part in notice.title
        assert owed_part in notice.next_step
        assert bank_part in notice.next_step


# ---------------------------------------------------------------------------
# Item 6: Handover of a claimed payout (`take_over`)
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("stage", ["scheduled", "processing", "sent"])
def test_take_over_at_each_stage_moves_version_blocks_old_operator_and_replays(
    configured_h4, stage  # noqa: F811
):
    s, payout = _build_eur_ready(f"handover-{stage}")
    op_a = s.admin
    op_b = _make_finance_staff(f"handover-b-{stage}")

    if stage == "scheduled":
        prepare(
            actor=op_a,
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
        )
        payout.refresh_from_db()
    else:
        payout = _drive(payout, op_a, stage)

    version = payout.state_version
    if stage in ("processing", "sent"):
        with pytest.raises(ValidationError, match="checked Wassla's bank account"):
            take_over(
                request=_request(op_b),
                payout_id=payout.pk,
                sequence=1,
                expected_state_version=version,
                reason=HANDOVER_REASON,
                checked=False,
            )

    result = take_over(
        request=_request(op_b),
        payout_id=payout.pk,
        sequence=1,
        expected_state_version=version,
        reason=f"  {HANDOVER_REASON}  ",
        checked=True if stage in ("processing", "sent") else None,
    )
    payout.refresh_from_db()
    attempt = payout.attempts.get(sequence=1)
    assert result.pk == payout.pk
    assert payout.state_version == version + 1
    assert attempt.operator_id == op_b.pk
    audit = AdminAuditLog.objects.get(
        action="payout.manual_attempt_handed_over", target_id=str(payout.pk)
    )
    assert audit.before["operator_id"] == op_a.pk
    assert audit.after["operator_id"] == op_b.pk
    _assert_audit_shape(
        audit, before_status=stage, after_status=stage, reason=HANDOVER_REASON
    )

    # Identical second call by B is a no-op; conflicting reason refuses.
    before_events = payout.events.count()
    before_audits = AdminAuditLog.objects.filter(
        action="payout.manual_attempt_handed_over", target_id=str(payout.pk)
    ).count()
    take_over(
        request=_request(op_b),
        payout_id=payout.pk,
        sequence=1,
        expected_state_version=version,
        reason=HANDOVER_REASON,
        checked=True if stage in ("processing", "sent") else None,
    )
    assert payout.events.count() == before_events
    assert (
        AdminAuditLog.objects.filter(
            action="payout.manual_attempt_handed_over", target_id=str(payout.pk)
        ).count()
        == before_audits
    )
    with pytest.raises(ValidationError, match="recorded reason"):
        take_over(
            request=_request(op_b),
            payout_id=payout.pk,
            sequence=1,
            expected_state_version=version,
            reason="Different handover reason",
            checked=True if stage in ("processing", "sent") else None,
        )

    # Former operator A can no longer act on the attempt.
    if stage == "scheduled":
        with pytest.raises(PermissionDenied, match="claiming operator"):
            begin(actor=op_a, payout_id=payout.pk, sequence=1)
        with pytest.raises(PermissionDenied, match="claiming operator"):
            release(actor=op_a, payout_id=payout.pk, sequence=1, reason=RELEASE_REASON)
    else:
        receipt = upload_evidence(
            actor=op_a, upload=image_upload(), purpose="transfer_receipt"
        )
        with pytest.raises(PermissionDenied, match="claiming operator"):
            confirm(
                actor=op_a,
                payout_id=payout.pk,
                sequence=1,
                evidence_reference=receipt.public_reference,
                confirmed=True,
                settled=True,
            )
        # Old page still at `version` is refused for cancel and return too.
        with pytest.raises(ValidationError, match="revision conflict"):
            cancel_unsent(
                request=_request(op_a),
                payout_id=payout.pk,
                expected_state_version=version,
                sequence=1,
                reason="Stale page cancel",
                unsent=True,
            )
        if stage == "sent":
            doc = _return_doc(op_a)
            with pytest.raises(ValidationError, match="revision conflict"):
                record_returned(
                    request=_request(op_a),
                    payout_id=payout.pk,
                    expected_state_version=version,
                    sequence=1,
                    reason="Stale page return",
                    evidence_reference=doc.public_reference,
                    returned=True,
                )


def test_take_over_sent_by_a_settled_by_b_then_returned_and_repaid(
    configured_h4,  # noqa: F811
):
    s, payout = _build_eur_ready("handover-ab-return")
    owed = payout.amount_eur_cents
    op_a = s.admin
    op_b = _make_finance_staff("handover-ab-b")
    op_c = _make_finance_staff("handover-ab-c")

    # A claims, starts, and marks sent.
    payout = _drive(payout, op_a, "sent")
    # B takes over at sent.
    take_over(
        request=_request(op_b),
        payout_id=payout.pk,
        sequence=1,
        expected_state_version=payout.state_version,
        reason=HANDOVER_REASON,
        checked=True,
    )
    payout.refresh_from_db()
    # B settles with B's final receipt.
    final_receipt = upload_evidence(
        actor=op_b, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=op_b,
        payout_id=payout.pk,
        sequence=1,
        evidence_reference=final_receipt.public_reference,
        confirmed=True,
        settled=True,
    )
    payout.refresh_from_db()
    assert payout.status == "paid"
    _assert_zero_net(payout, expected_payable=0)

    # C records the bank return (_reverse_paid_settlement must work after handover!).
    ret_doc = _return_doc(op_c, pdf=True)
    record_returned(
        request=_request(op_c),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=1,
        reason=RETURN_REASON,
        evidence_reference=ret_doc.public_reference,
        returned=True,
    )
    payout.refresh_from_db()
    assert payout.status == "eligible"
    assert payout.attempts.get(sequence=1).status == "returned"
    _assert_zero_net(payout, expected_payable=-owed)

    # B claims attempt 2 and settles.
    payout = _drive(payout, op_b, "paid", sequence=2)
    assert payout.status == "paid"
    _assert_zero_net(payout, expected_payable=0)


def test_take_over_allowed_during_hold_and_dispute_while_later_steps_stay_gated(
    configured_h4,  # noqa: F811
):
    s, payout = _build_eur_ready("handover-hold-dispute")
    op_a = s.admin
    op_b = _make_finance_staff("handover-hold-b")
    payout = _drive(payout, op_a, "processing")

    open_hold(
        actor=op_a,
        payout_id=payout.pk,
        kind="manual",
        reason_code="manual_transfer_review",
        source_reference="qa-hold",
    )
    Dispute.objects.create(
        deal=s.deal,
        opened_by=s.sender,
        opened_by_role="sender",
        category="other",
        reason_text="Dispute while claimed",
    )
    Payout.objects.filter(pk=payout.pk).update(status="frozen")
    payout.refresh_from_db()

    # Handover moves no money, so hold + dispute + frozen do not stop it.
    take_over(
        request=_request(op_b),
        payout_id=payout.pk,
        sequence=1,
        expected_state_version=payout.state_version,
        reason=HANDOVER_REASON,
        checked=True,
    )
    payout.refresh_from_db()
    assert payout.attempts.get(sequence=1).operator_id == op_b.pk

    # Every later step keeps its own hold/dispute gate.
    receipt = upload_evidence(
        actor=op_b, upload=image_upload(), purpose="transfer_receipt"
    )
    with pytest.raises(ValidationError):
        confirm(
            actor=op_b,
            payout_id=payout.pk,
            sequence=1,
            evidence_reference=receipt.public_reference,
            confirmed=True,
            settled=False,
        )
    with pytest.raises(ValidationError, match="dispute|hold"):
        cancel_unsent(
            request=_request(op_b),
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            sequence=1,
            reason="Blocked cancel",
            unsent=True,
        )


def test_take_over_authorization_own_account_and_db_trigger_protection(
    configured_h4,  # noqa: F811
):
    s, payout = _build_eur_ready("handover-auth")
    op_a = s.admin
    op_b = _make_finance_staff("handover-auth-b")
    prepare(actor=op_a, payout_id=payout.pk, expected_state_version=payout.state_version)
    payout.refresh_from_db()
    version = payout.state_version

    # Missing capability refused.
    for role in ("support", "ops", "trust_verification"):
        assign_admin_roles(s.outsider, [role])
        actor = type(s.outsider).objects.get(pk=s.outsider.pk)
        with pytest.raises(PermissionDenied):
            take_over(
                request=_request(actor),
                payout_id=payout.pk,
                sequence=1,
                expected_state_version=version,
                reason=HANDOVER_REASON,
            )

    # Own account refused (traveler and sender).
    for party in (s.traveler, s.sender):
        assign_admin_roles(party, ["finance"])
        actor = type(party).objects.get(pk=party.pk)
        with pytest.raises(PermissionDenied, match="own account"):
            take_over(
                request=_request(actor),
                payout_id=payout.pk,
                sequence=1,
                expected_state_version=version,
                reason=HANDOVER_REASON,
            )

    # Current owner cannot take over their own claim.
    with pytest.raises(ValidationError, match="already own"):
        take_over(
            request=_request(op_a),
            payout_id=payout.pk,
            sequence=1,
            expected_state_version=version,
            reason=HANDOVER_REASON,
        )

    # Direct DB mutation of attempt.operator_id without handover event stays blocked.
    if connection.vendor == "postgresql":
        with pytest.raises(DatabaseError, match="Manual operator commitment is immutable"):
            PayoutAttempt.objects.filter(payout=payout, sequence=1).update(operator=op_b)


# ---------------------------------------------------------------------------
# Item 14: Full audit rows (before, after, reason, event) and release reason
# ---------------------------------------------------------------------------


def test_every_manual_payout_action_writes_before_after_reason_and_event(
    configured_h4,  # noqa: F811
):
    s, payout = _build_eur_ready("audit-all-actions")
    op_a = s.admin
    op_b = _make_finance_staff("audit-all-b")

    # 1. prepare -> 2. release (with typed reason)
    prepare(actor=op_a, payout_id=payout.pk, expected_state_version=payout.state_version)
    release(actor=op_a, payout_id=payout.pk, sequence=1, reason=RELEASE_REASON)
    payout.refresh_from_db()

    # 3. prepare -> 4. begin -> 5. take_over -> 6. confirm(sent) -> 7. confirm(paid) -> 8. record_returned
    prepare(actor=op_a, payout_id=payout.pk, expected_state_version=payout.state_version)
    begin(actor=op_a, payout_id=payout.pk, sequence=2)
    payout.refresh_from_db()
    take_over(
        request=_request(op_b),
        payout_id=payout.pk,
        sequence=2,
        expected_state_version=payout.state_version,
        reason=HANDOVER_REASON,
        checked=True,
    )
    r1 = upload_evidence(actor=op_b, upload=image_upload(), purpose="transfer_receipt")
    confirm(
        actor=op_b,
        payout_id=payout.pk,
        sequence=2,
        evidence_reference=r1.public_reference,
        confirmed=True,
        settled=False,
    )
    r2 = upload_evidence(actor=op_b, upload=image_upload(), purpose="transfer_receipt")
    confirm(
        actor=op_b,
        payout_id=payout.pk,
        sequence=2,
        evidence_reference=r2.public_reference,
        confirmed=True,
        settled=True,
    )
    payout.refresh_from_db()
    doc = _return_doc(op_b)
    record_returned(
        request=_request(op_b),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=2,
        reason=RETURN_REASON,
        evidence_reference=doc.public_reference,
        returned=True,
    )
    payout.refresh_from_db()

    # 9. prepare -> 10. begin -> 11. cancel_unsent
    prepare(actor=op_a, payout_id=payout.pk, expected_state_version=payout.state_version)
    begin(actor=op_a, payout_id=payout.pk, sequence=3)
    payout.refresh_from_db()
    cancel_reason = "Transfer never submitted to bank."
    cancel_unsent(
        request=_request(op_a),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=3,
        reason=cancel_reason,
        unsent=True,
    )

    audits = sorted(
        AdminAuditLog.objects.filter(
            target_type="finance.payout",
            target_id=str(payout.pk),
            action__startswith="payout.manual_",
        ),
        key=lambda row: (row.after["state_version"], row.created_at),
    )
    actions = [row.action for row in audits]
    assert actions == [
        "payout.manual_instruction_created",
        "payout.manual_preparation_released",
        "payout.manual_instruction_created",
        "payout.manual_instruction_committed",
        "payout.manual_attempt_handed_over",
        "payout.manual_transfer_sent",
        "payout.manual_transfer_sent",
        "payout.manual_transfer_settled",
        "payout.manual_transfer_returned",
        "payout.manual_instruction_created",
        "payout.manual_instruction_committed",
        "payout.manual_transfer_cancelled",
    ]
    for row in audits:
        for side in (row.before, row.after):
            assert {
                "status",
                "state_version",
                "attempt_sequence",
                "attempt_status",
                "operator_id",
            } <= set(side), (row.action, side)
        assert row.after["event"]
        assert PayoutEvent.objects.filter(
            payout=payout, event_uuid=row.after["event"]
        ).exists()
        assert 1 <= len(row.reason) <= 500

    by_action = {row.action: row for row in audits}
    assert by_action["payout.manual_preparation_released"].reason == RELEASE_REASON
    assert by_action["payout.manual_attempt_handed_over"].reason == HANDOVER_REASON
    assert by_action["payout.manual_attempt_handed_over"].before["operator_id"] == op_a.pk
    assert by_action["payout.manual_attempt_handed_over"].after["operator_id"] == op_b.pk
    assert by_action["payout.manual_transfer_returned"].reason == RETURN_REASON
    assert by_action["payout.manual_transfer_cancelled"].reason == cancel_reason


def test_release_requires_typed_reason_in_domain_and_staff_api(
    configured_h4,  # noqa: F811
):
    s, payout = _build_eur_ready("release-reason")
    prepare(actor=s.admin, payout_id=payout.pk, expected_state_version=payout.state_version)

    for bad_reason in ("", "   ", "x" * 501, None):
        with pytest.raises(ValidationError, match="reason"):
            release(actor=s.admin, payout_id=payout.pk, sequence=1, reason=bad_reason)
    payout.refresh_from_db()
    assert payout.status == "scheduled"

    api = APIClient()
    staff_login(api, s.admin)
    resp = api.post(
        f"/api/admin/payouts/{payout.pk}/manual/release",
        {"sequence": 1},
        format="json",
    )
    assert resp.status_code == 400
    resp_ok = api.post(
        f"/api/admin/payouts/{payout.pk}/manual/release",
        {"sequence": 1, "reason": RELEASE_REASON},
        format="json",
    )
    assert resp_ok.status_code == 200
    assert resp_ok.data["status"] == "eligible"
    audit = AdminAuditLog.objects.get(
        action="payout.manual_preparation_released", target_id=str(payout.pk)
    )
    assert audit.reason == RELEASE_REASON
    assert (
        LedgerEntry.objects.filter(deal_id=s.deal.pk).aggregate(n=Sum("amount_eur_cents"))["n"]
        == 0
    )
