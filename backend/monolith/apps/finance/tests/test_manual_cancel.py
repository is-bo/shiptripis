"""Staff cancel payout for manual EUR and DZD instructions (phase 6)."""

from datetime import timedelta
from types import SimpleNamespace

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import IntegrityError
from django.db.models import F, Sum
from django.test import override_settings
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import (
    ROLE_PERMISSIONS,
    assign_admin_roles,
    has_all_admin_permissions,
)
from apps.admin_panel.two_step import SESSION_KEY
from apps.admin_panel.tests.two_step_helpers import verified_session_value
from apps.disputes.models import Dispute
from apps.finance import ledger
from apps.finance.models import (
    LedgerAccount,
    LedgerEntry,
    LedgerTransaction,
    Payout,
    PayoutEvent,
    PayoutFundingAllocation,
    PayoutFundingRelease,
)
from apps.finance.payout_domain import clear_hold, open_hold
from apps.finance.payout_evidence import upload_evidence
from apps.finance.payout_manual import begin, cancel_unsent, confirm, prepare
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    deliver_and_release,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
    image_upload,
)
from apps.notifications.models import OutboundMessage

pytestmark = pytest.mark.django_db

REASON = "Bank statement confirms the transfer never left Wassla."


def _request(user, *, at=None, verified=True):
    session = {}
    if verified:
        session[SESSION_KEY] = verified_session_value(user, at=at)
    return SimpleNamespace(user=user, session=session)


def _cancel(
    payout,
    actor,
    *,
    expected_version=None,
    sequence=1,
    request=None,
    reason=REASON,
    unsent=True,
):
    return cancel_unsent(
        request=request or _request(actor),
        payout_id=payout.pk,
        expected_state_version=(
            payout.state_version if expected_version is None else expected_version
        ),
        sequence=sequence,
        reason=reason,
        unsent=unsent,
    )


def _drive(payout, actor, target, *, sequence=1):
    prepare(
        actor=actor,
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
    )
    begin(actor=actor, payout_id=payout.pk, sequence=sequence)
    if target == "processing":
        payout.refresh_from_db()
        return payout
    receipt = upload_evidence(
        actor=actor, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=actor,
        payout_id=payout.pk,
        sequence=sequence,
        evidence_reference=receipt.public_reference,
        confirmed=True,
    )
    if target == "sent":
        payout.refresh_from_db()
        return payout
    completed = upload_evidence(
        actor=actor, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=actor,
        payout_id=payout.pk,
        sequence=sequence,
        evidence_reference=completed.public_reference,
        confirmed=True,
        settled=True,
    )
    payout.refresh_from_db()
    return payout


def _entry_shape(entry):
    return (
        entry.account,
        entry.amount_eur_cents,
        entry.user_id,
        entry.order_id,
        entry.attempt_id,
        entry.refund_id,
        entry.payout_id,
        entry.deal_id,
    )


def _snapshot(payout):
    payout.refresh_from_db()
    attempt = payout.attempts.order_by("-sequence").first()
    return {
        "status": payout.status,
        "state_version": payout.state_version,
        "attempt": attempt.status if attempt else None,
        "events": payout.events.count(),
        "releases": PayoutFundingRelease.objects.filter(
            allocation__payout=payout
        ).count(),
        "ledger": LedgerTransaction.objects.count(),
        "audit": AdminAuditLog.objects.filter(
            action="payout.manual_transfer_cancelled", target_id=str(payout.pk)
        ).count(),
        "messages": OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=payout.deal_id
        ).count(),
    }


def _cancel_audit(payout):
    return AdminAuditLog.objects.get(
        action="payout.manual_transfer_cancelled", target_id=str(payout.pk)
    )


def test_cancel_capability_is_finance_and_super_admin_only():
    expected = {"finance", "super_admin"}
    assert "cancel_manual_payouts" in ROLE_PERMISSIONS["finance"]
    assert "cancel_manual_payouts" in ROLE_PERMISSIONS["super_admin"]
    for role in ROLE_PERMISSIONS:
        user = make_user(f"cancel-cap-{role}@example.invalid", is_staff=True)
        assign_admin_roles(user, [role])
        assert has_all_admin_permissions(user, "cancel_manual_payouts") is (
            role in expected
        )


def test_cancel_processing_releases_funding_without_ledger_or_notification(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-processing")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    before = _snapshot(payout)

    result = _cancel(payout, s.admin, expected_version=version, reason=f"  {REASON}  ")

    payout.refresh_from_db()
    assert result.pk == payout.pk
    assert payout.status == "eligible"
    assert payout.state_version == version + 2
    assert payout.scheduled_for is None
    assert payout.sent_at is None
    assert payout.paid_at is None
    assert payout.reference == ""
    attempt = payout.attempts.get(sequence=1)
    assert attempt.status == "cancelled"
    allocations = list(payout.funding_allocations.filter(attempt=attempt))
    assert allocations
    releases = PayoutFundingRelease.objects.filter(allocation__in=allocations)
    assert releases.count() == len(allocations)
    assert all(
        release.actor_id == s.admin.pk
        and release.reason_code == "manual_transfer_cancelled"
        for release in releases
    )
    assert not LedgerTransaction.objects.filter(entries__payout_id=payout.pk).exists()
    events = list(payout.events.filter(sequence__gt=version).order_by("sequence"))
    assert [(event.previous_state, event.new_state) for event in events] == [
        ("processing", "failed"),
        ("failed", "eligible"),
    ]
    assert [event.reason_code for event in events] == [
        "manual_transfer_cancelled",
        "manual_payout_requeued",
    ]
    audit = _cancel_audit(payout)
    assert audit.actor_id == s.admin.pk
    assert audit.reason == REASON
    assert audit.before["status"] == "processing"
    assert audit.after["status"] == "eligible"
    assert audit.after["state_version"] == version + 2
    assert audit.after["unsent"] is True
    assert _snapshot(payout)["messages"] == before["messages"]


def test_cancel_sent_keeps_receipts_and_replays_without_side_effects(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-sent")
    payout = _drive(payout, s.admin, "sent")
    version = payout.state_version
    attempt = payout.attempts.get(sequence=1)
    receipt_ids = list(attempt.manual_receipts.order_by("pk").values_list("pk", flat=True))
    messages = OutboundMessage.objects.filter(
        kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
    ).count()

    _cancel(payout, s.admin, expected_version=version)

    payout.refresh_from_db()
    attempt.refresh_from_db()
    assert payout.status == "eligible"
    assert payout.sent_at is None
    assert attempt.status == "cancelled"
    assert list(
        attempt.manual_receipts.order_by("pk").values_list("pk", flat=True)
    ) == receipt_ids
    assert not LedgerTransaction.objects.filter(entries__payout_id=payout.pk).exists()
    assert (
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
        ).count()
        == messages + 1
    )
    newest = (
        OutboundMessage.objects.filter(kind=OutboundMessage.Kind.PAYOUT_STATUS)
        .order_by("-pk")
        .first()
    )
    assert newest.key == (
        f"payout_event:{payout.public_reference}:{version + 2}:eligible"
    )
    after = _snapshot(payout)
    _cancel(payout, s.admin, expected_version=version)
    assert _snapshot(payout) == after


def test_cancel_paid_reverses_exactly_and_replays_safely(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-paid")
    payout = _drive(payout, s.admin, "paid")
    version = payout.state_version
    attempt = payout.attempts.get(sequence=1)
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    original_entries = list(original.entries.order_by("pk"))
    receipt_ids = list(
        attempt.manual_receipts.order_by("pk").values_list("pk", flat=True)
    )
    messages = OutboundMessage.objects.filter(
        kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
    ).count()
    assert len(original_entries) == 2
    assert len(receipt_ids) == 2

    result = _cancel(
        payout, s.admin, expected_version=version, reason=f"  {REASON}  "
    )

    payout.refresh_from_db()
    assert result.status == "eligible"
    assert payout.state_version == version + 2
    assert payout.scheduled_for is None
    assert payout.sent_at is None
    assert payout.paid_at is None
    assert payout.settled_at is None
    assert payout.reference == ""
    assert payout.provider_payout_id == ""
    assert payout.admin_actor_id is None
    attempt.refresh_from_db()
    assert attempt.status == "cancelled"
    assert list(
        attempt.manual_receipts.order_by("pk").values_list("pk", flat=True)
    ) == receipt_ids
    allocations = list(payout.funding_allocations.filter(attempt=attempt))
    assert PayoutFundingRelease.objects.filter(allocation__in=allocations).count() == len(
        allocations
    )

    reversal = LedgerTransaction.objects.get(reverses_id=original.pk)
    assert reversal.kind == LedgerTransaction.Kind.CORRECTION
    assert reversal.key != original.key
    assert reversal.provider_mode == payout.provider_mode
    reversal_entries = list(reversal.entries.order_by("pk"))
    assert sorted(_entry_shape(entry) for entry in reversal_entries) == sorted(
        (
            entry.account,
            -entry.amount_eur_cents,
            entry.user_id,
            entry.order_id,
            entry.attempt_id,
            entry.refund_id,
            entry.payout_id,
            entry.deal_id,
        )
        for entry in original_entries
    )
    assert [_entry_shape(entry) for entry in original.entries.order_by("pk")] == [
        _entry_shape(entry) for entry in original_entries
    ]
    assert (
        LedgerEntry.objects.filter(
            deal_id=s.deal.pk, account=LedgerAccount.TRAVELER_PAYABLE
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        == -attempt.amount_eur_cents
    )
    assert (
        LedgerEntry.objects.filter(
            payout=payout, account=LedgerAccount.PROVIDER_CLEARING
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        == 0
    )
    events = list(payout.events.filter(sequence__gt=version).order_by("sequence"))
    assert [(event.previous_state, event.new_state) for event in events] == [
        ("paid", "failed"),
        ("failed", "eligible"),
    ]
    assert events[0].ledger_transaction_id == reversal.pk
    assert events[1].ledger_transaction_id is None
    audit = _cancel_audit(payout)
    assert audit.actor_id == s.admin.pk
    assert audit.reason == REASON
    assert audit.before["status"] == "paid"
    assert audit.before["state_version"] == version
    assert audit.before["paid_at"] is not None
    assert audit.after["status"] == "eligible"
    assert audit.after["reversal_transaction_id"] == reversal.pk
    assert (
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.PAYOUT_STATUS, deal_id=s.deal.pk
        ).count()
        == messages + 1
    )

    after = _snapshot(payout)
    _cancel(payout, s.admin, expected_version=version, reason=f" {REASON} ")
    assert _snapshot(payout) == after
    with pytest.raises(ValidationError, match="replay conflicts"):
        _cancel(payout, s.admin, expected_version=version, reason="A different reason")


def test_cancel_paid_eur_repay_posts_once_with_a_unique_key(
    configured_h4,  # noqa: F811
):
    scenario, payout, *_ = build_funded_manual_eur("cancel-eur")
    payout = deliver_and_release(scenario, payout)
    payout = _drive(payout, scenario.admin, "paid")
    original_key = f"payout:{payout.pk}"
    original = LedgerTransaction.objects.get(key=original_key)
    version = payout.state_version

    _cancel(payout, scenario.admin, expected_version=version)

    payout.refresh_from_db()
    assert payout.status == "eligible" and payout.payout_currency == "EUR"
    reversal = LedgerTransaction.objects.get(reverses_id=original.pk)
    first_attempt = payout.attempts.get(sequence=1)
    first_receipts = list(
        first_attempt.manual_receipts.order_by("pk").values_list("pk", flat=True)
    )

    payout = _drive(payout, scenario.admin, "paid", sequence=2)

    assert payout.status == "paid"
    assert payout.attempts.get(sequence=1).status == "cancelled"
    second_attempt = payout.attempts.get(sequence=2)
    assert second_attempt.status == "succeeded"
    payouts = list(
        LedgerTransaction.objects.filter(
            kind=LedgerTransaction.Kind.PAYOUT, entries__payout_id=payout.pk
        )
        .distinct()
        .order_by("pk")
    )
    assert [row.pk for row in payouts][0] == original.pk
    assert payouts[0].key == original_key
    assert len(payouts) == 2 and payouts[1].key != original_key
    assert LedgerTransaction.objects.get(reverses_id=original.pk).pk == reversal.pk
    assert not LedgerTransaction.objects.filter(reverses_id=payouts[1].pk).exists()
    assert (
        LedgerEntry.objects.filter(
            deal_id=scenario.deal.pk, account=LedgerAccount.TRAVELER_PAYABLE
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        == 0
    )
    assert list(
        payout.attempts.get(sequence=1)
        .manual_receipts.order_by("pk")
        .values_list("pk", flat=True)
    ) == first_receipts

    transactions = LedgerTransaction.objects.count()
    evidence_ref = second_attempt.manual_receipts.get(
        completed_attested=True
    ).evidence.public_reference
    replayed = confirm(
        actor=scenario.admin,
        payout_id=payout.pk,
        sequence=2,
        evidence_reference=evidence_ref,
        confirmed=True,
        settled=True,
    )
    assert replayed.status == "paid"
    assert LedgerTransaction.objects.count() == transactions
    direct_retry = ledger.record_payout(
        payout_id=payout.pk,
        deal_id=payout.deal_id,
        traveler_id=payout.traveler_id,
        amount_eur_cents=payout.amount_eur_cents,
    )
    assert direct_retry.created is False
    assert direct_retry.transaction_id == payouts[1].pk
    assert LedgerTransaction.objects.count() == transactions

    second_version = payout.state_version
    _cancel(
        payout,
        scenario.admin,
        expected_version=second_version,
        sequence=2,
        reason="Second cancel",
    )
    payout.refresh_from_db()
    assert payout.status == "eligible"
    corrections = LedgerTransaction.objects.filter(
        reverses_id__in=[row.pk for row in payouts]
    )
    assert corrections.count() == 2
    assert (
        LedgerEntry.objects.filter(
            deal_id=scenario.deal.pk, account=LedgerAccount.TRAVELER_PAYABLE
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        == -payout.amount_eur_cents
    )


def test_stale_request_never_cancels_a_later_attempt(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-stale")
    payout = _drive(payout, s.admin, "processing")
    first_version = payout.state_version
    _cancel(payout, s.admin, expected_version=first_version)
    payout.refresh_from_db()
    assert payout.status == "eligible"

    payout = _drive(payout, s.admin, "processing", sequence=2)
    second_version = payout.state_version
    assert payout.attempts.get(sequence=2).status == "dispatch_committed"
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="revision conflict"):
        _cancel(
            payout,
            s.admin,
            expected_version=first_version,
            sequence=1,
            reason="Stale repeat",
        )
    assert _snapshot(payout) == before
    with pytest.raises(ValidationError, match="current payout"):
        _cancel(payout, s.admin, expected_version=second_version, sequence=1)
    assert _snapshot(payout) == before
    assert payout.attempts.get(sequence=2).status == "dispatch_committed"

    _cancel(payout, s.admin, expected_version=second_version, sequence=2)
    payout.refresh_from_db()
    assert payout.status == "eligible"
    assert {
        attempt.sequence: attempt.status for attempt in payout.attempts.all()
    } == {1: "cancelled", 2: "cancelled"}
    assert (
        PayoutFundingRelease.objects.filter(allocation__payout=payout).count()
        == PayoutFundingAllocation.objects.filter(payout=payout).count()
    )


def test_cancel_authorization_inputs_and_optional_fresh_two_step(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-auth")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    before = _snapshot(payout)
    user_model = type(s.admin)

    with pytest.raises(PermissionDenied):
        _cancel(payout, s.admin, expected_version=version, request=_request(s.admin, verified=False))
    with pytest.raises(PermissionDenied):
        _cancel(
            payout,
            s.admin,
            expected_version=version,
            request=_request(s.admin, at=timezone.now() - timedelta(minutes=15)),
        )
    with override_settings(ADMIN_TWO_STEP_REQUIRED=False):
        with pytest.raises(PermissionDenied):
            _cancel(
                payout,
                s.admin,
                expected_version=version,
                request=_request(s.admin, verified=False),
            )
        with pytest.raises(PermissionDenied):
            _cancel(
                payout,
                s.admin,
                expected_version=version,
                request=_request(
                    s.admin, at=timezone.now() - timedelta(minutes=15)
                ),
            )
    wrong_session = _request(s.outsider)
    with pytest.raises(PermissionDenied):
        _cancel(payout, s.admin, expected_version=version, request=wrong_session)

    stale_actor = user_model.objects.get(pk=s.admin.pk)
    user_model.objects.filter(pk=s.admin.pk).update(
        session_epoch=F("session_epoch") + 1
    )
    with pytest.raises(PermissionDenied):
        _cancel(
            payout,
            stale_actor,
            expected_version=version,
            request=_request(stale_actor),
        )
    assert _snapshot(payout) == before
    user_model.objects.filter(pk=s.admin.pk).update(
        session_epoch=stale_actor.session_epoch
    )

    for role in ("ops", "support", "trust_verification"):
        assign_admin_roles(s.outsider, [role])
        actor = user_model.objects.get(pk=s.outsider.pk)
        with pytest.raises(PermissionDenied):
            _cancel(payout, actor, expected_version=version)
    former = make_user("cancel-former@example.invalid", is_staff=True)
    assign_admin_roles(former, ["finance"])
    assign_admin_roles(former, ["support"])
    former.refresh_from_db()
    with pytest.raises(PermissionDenied):
        _cancel(payout, former, expected_version=version)

    for bad in (False, None, 1, "true"):
        with pytest.raises(ValidationError, match="attestation"):
            _cancel(payout, s.admin, expected_version=version, unsent=bad)
    with pytest.raises(ValidationError, match="attestation"):
        cancel_unsent(
            request=_request(s.admin),
            payout_id=payout.pk,
            expected_state_version=version,
            sequence=1,
            reason=REASON,
        )
    for bad_reason in ("", "   ", "x" * 501, None):
        with pytest.raises(ValidationError, match="reason"):
            _cancel(payout, s.admin, expected_version=version, reason=bad_reason)
    for bad_version in (-1, True, "1"):
        with pytest.raises(ValidationError, match="revision conflict"):
            _cancel(payout, s.admin, expected_version=bad_version)
    for bad_sequence in (0, True, "1"):
        with pytest.raises(ValidationError, match="revision conflict"):
            _cancel(payout, s.admin, expected_version=version, sequence=bad_sequence)
    with pytest.raises(ValidationError, match="revision conflict"):
        _cancel(payout, s.admin, expected_version=version, sequence=99)
    with pytest.raises(ValidationError, match="revision conflict"):
        _cancel(payout, s.admin, expected_version=version - 1)
    with pytest.raises(ValidationError, match="Unknown manual payout"):
        cancel_unsent(
            request=_request(s.admin),
            payout_id=0,
            expected_state_version=version,
            sequence=1,
            reason=REASON,
            unsent=True,
        )
    assert _snapshot(payout) == before

    with override_settings(ADMIN_TWO_STEP_REQUIRED=False):
        _cancel(payout, s.admin, expected_version=version)
    payout.refresh_from_db()
    assert payout.status == "eligible"


def test_cancel_refuses_own_case_hold_dispute_frozen_and_foreign_mode(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-refuse")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    before = _snapshot(payout)
    user_model = type(s.admin)

    assign_admin_roles(s.traveler, ["finance"])
    traveler_actor = user_model.objects.get(pk=s.traveler.pk)
    with pytest.raises(PermissionDenied, match="own account"):
        _cancel(payout, traveler_actor, expected_version=version)
    assign_admin_roles(s.sender, ["finance"])
    sender_actor = user_model.objects.get(pk=s.sender.pk)
    with pytest.raises(PermissionDenied, match="own account"):
        _cancel(payout, sender_actor, expected_version=version)
    assert _snapshot(payout) == before

    hold = open_hold(
        actor=s.admin,
        payout_id=payout.pk,
        kind="manual",
        reason_code="qa_review",
        source_reference="qa",
    )
    with pytest.raises(ValidationError, match="hold"):
        _cancel(payout, s.admin, expected_version=version)
    clear_hold(
        actor=s.admin,
        payout_id=payout.pk,
        hold_id=hold.pk,
        expected_generation=hold.generation,
        reason="QA review complete",
    )
    payout.refresh_from_db()
    version = payout.state_version

    dispute = Dispute.objects.create(
        deal=s.deal,
        opened_by=s.sender,
        opened_by_role="sender",
        category="other",
        reason_text="QA dispute",
    )
    with pytest.raises(ValidationError, match="dispute"):
        _cancel(payout, s.admin, expected_version=version)
    Dispute.objects.filter(pk=dispute.pk).update(status="closed")
    after_dispute = _snapshot(payout)

    Payout.objects.filter(pk=payout.pk).update(status="frozen")
    with pytest.raises(ValidationError, match="frozen|dispute|hold"):
        _cancel(payout, s.admin, expected_version=version)
    Payout.objects.filter(pk=payout.pk).update(status="processing")
    payout.refresh_from_db()
    assert _snapshot(payout) == after_dispute

    with override_settings(PAYMENTS_ENVIRONMENT="live"):
        with pytest.raises(ValidationError, match="payment environment"):
            _cancel(payout, s.admin, expected_version=version)
    assert _snapshot(payout) == after_dispute


def test_cancel_refuses_stripe_payout(configured_h4):  # noqa: F811
    from apps.finance.tests.payout_execution_harness import (
        H3_SETTINGS,
        build_stripe_payout,
    )

    with override_settings(**H3_SETTINGS):
        scenario, payout, _, _ = build_stripe_payout(prefix="cancel-stripe")
        before = payout.status, payout.state_version
        with pytest.raises(ValidationError, match="Only manual"):
            _cancel(payout, scenario.admin)
        payout.refresh_from_db()
        assert (payout.status, payout.state_version) == before


@pytest.mark.parametrize("corrupt", ["amount", "missing_entry", "account"])
def test_cancel_paid_fails_closed_on_broken_ledger(
    configured_h4, corrupt  # noqa: F811
):
    s, payout, _ = build_manual(prefix=f"cancel-ledger-{corrupt}")
    payout = _drive(payout, s.admin, "paid")
    version = payout.state_version
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    entries = list(original.entries.order_by("pk"))
    if corrupt == "amount":
        LedgerEntry.objects.filter(pk=entries[0].pk).update(
            amount_eur_cents=entries[0].amount_eur_cents + 1
        )
    elif corrupt == "missing_entry":
        LedgerEntry.objects.filter(pk=entries[0].pk).delete()
    else:
        LedgerEntry.objects.filter(pk=entries[1].pk).update(account="deal_funds")
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="ledger"):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before
    assert payout.status == "paid"
    assert payout.attempts.get(sequence=1).status == "succeeded"
    assert not LedgerTransaction.objects.filter(reverses_id=original.pk).exists()
    assert not _cancel_audit_exists(payout)


def _cancel_audit_exists(payout):
    return AdminAuditLog.objects.filter(
        action="payout.manual_transfer_cancelled", target_id=str(payout.pk)
    ).exists()


def test_cancel_paid_rolls_back_everything_on_late_failure(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-rollback")
    payout = _drive(payout, s.admin, "paid")
    version = payout.state_version
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    PayoutEvent.objects.create(
        payout=payout,
        sequence=version + 2,
        previous_state="paid",
        new_state="paid",
        reason_code="qa_blocker",
    )
    before = _snapshot(payout)

    with pytest.raises(IntegrityError):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before
    assert payout.status == "paid"
    assert payout.attempts.get(sequence=1).status == "succeeded"
    assert not LedgerTransaction.objects.filter(reverses_id=original.pk).exists()
    assert not _cancel_audit_exists(payout)
