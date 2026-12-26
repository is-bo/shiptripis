"""Control plane parity for cancelled unsent manual payouts (phase 6)."""

from datetime import timedelta

import pytest
from django.db import connection
from django.utils import timezone

from apps.admin_panel import exports
from apps.admin_panel.permissions import assign_admin_roles
from apps.finance import ledger
from apps.finance.control_plane.filters import Scope
from apps.finance.control_plane.snapshot import build_snapshot
from apps.finance.models import LedgerEntry, LedgerTransaction, Payout, PayoutEvent
from apps.finance.payout_evidence import upload_evidence
from apps.finance.payout_manual import confirm, record_returned, take_over
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_manual_cancel import _cancel, _drive, _request
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    deliver_and_release,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
    image_upload,
)
from apps.finance.tests.test_phase8fh5_control_plane import (  # noqa: F401
    no_provider_network,
)

pytestmark = [
    pytest.mark.django_db(transaction=True),
    pytest.mark.skipif(
        connection.vendor != "postgresql",
        reason="Control plane requires PostgreSQL snapshots",
    ),
]


def _board():
    return build_snapshot(Scope.parse({"mode": "test"}))


def _assert_parity(board, *, settled, outstanding):
    integrity = board["integrity"]
    assert board["metrics"]["payouts_settled"]["amount_eur_cents"] == settled
    assert board["metrics"]["traveler_outstanding"]["amount_eur_cents"] == outstanding
    comparison = integrity["comparisons"]["paid_settlements"]
    assert comparison["difference_eur_cents"] == 0
    assert comparison["row_mismatches"] == 0
    assert integrity["data_issues"]["discharge_without_payout_evidence"] == 0
    assert integrity["status"] == "ok", integrity


def test_cancel_paid_settlement_keeps_metrics_and_reconciliation_in_parity(
    configured_h4,  # noqa: F811
):
    scenario, payout, *_ = build_funded_manual_eur("cancel-parity")
    payout = deliver_and_release(scenario, payout)
    amount = payout.amount_eur_cents

    _assert_parity(_board(), settled=0, outstanding=amount)

    payout = _drive(payout, scenario.admin, "paid")
    _assert_parity(_board(), settled=amount, outstanding=0)

    _cancel(payout, scenario.admin, expected_version=payout.state_version)
    payout.refresh_from_db()
    _assert_parity(_board(), settled=0, outstanding=amount)

    _drive(payout, scenario.admin, "paid", sequence=2)
    _assert_parity(_board(), settled=amount, outstanding=0)


def test_missing_paid_evidence_without_cancellation_is_still_reported(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-evidence")
    payout = _drive(payout, s.admin, "paid")
    Payout.objects.filter(pk=payout.pk).update(status="eligible", paid_at=None)

    board = _board()
    issue = board["integrity"]["data_issues"]["discharge_without_payout_evidence"]
    assert issue == 1
    assert board["integrity"]["status"] == "mismatch"


def test_a_linked_correction_without_a_cancellation_event_is_not_excluded(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="cancel-fake-link")
    amount = payout.amount_eur_cents
    payout = _drive(payout, s.admin, "paid")
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    ledger.record_correction(
        key=f"qa-unrelated-correction:{payout.pk}",
        note="QA correction without a cancellation event",
        reverses_id=original.pk,
        legs=[
            ledger.Leg(
                account=entry.account,
                amount_eur_cents=-entry.amount_eur_cents,
                user_id=entry.user_id,
                order_id=entry.order_id,
                attempt_id=entry.attempt_id,
                refund_id=entry.refund_id,
                payout_id=entry.payout_id,
                deal_id=entry.deal_id,
                note=entry.note,
            )
            for entry in original.entries.order_by("pk")
        ],
    )
    paid = _board()
    assert paid["metrics"]["payouts_settled"]["amount_eur_cents"] == amount
    assert (
        paid["integrity"]["comparisons"]["paid_settlements"]["difference_eur_cents"]
        == 0
    )

    Payout.objects.filter(pk=payout.pk).update(status="eligible", paid_at=None)
    missing = _board()
    assert missing["integrity"]["data_issues"]["discharge_without_payout_evidence"] == 1
    assert missing["integrity"]["status"] == "mismatch"


@pytest.mark.parametrize("tamper", ["mode", "payout"])
def test_a_cancellation_missing_its_mode_or_payout_proof_is_still_reported(
    configured_h4,  # noqa: F811
    tamper,
):
    s, payout, _ = build_manual(prefix=f"cancel-tamper-{tamper}")
    payout = _drive(payout, s.admin, "paid")
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    reversal = LedgerTransaction.objects.create(
        key=f"qa-tampered-reversal:{tamper}:{payout.pk}",
        kind=LedgerTransaction.Kind.CORRECTION,
        provider_mode="live" if tamper == "mode" else payout.provider_mode,
        reverses_id=original.pk,
    )
    LedgerEntry.objects.bulk_create(
        [
            LedgerEntry(
                transaction=reversal,
                account=entry.account,
                amount_eur_cents=-entry.amount_eur_cents,
                user_id=entry.user_id,
                order_id=entry.order_id,
                attempt_id=entry.attempt_id,
                refund_id=entry.refund_id,
                payout_id=None if tamper == "payout" else entry.payout_id,
                deal_id=entry.deal_id,
                note=entry.note,
            )
            for entry in original.entries.order_by("pk")
        ]
    )
    PayoutEvent.objects.create(
        payout=payout,
        sequence=payout.state_version + 1,
        previous_state="paid",
        new_state="failed",
        reason_code="manual_transfer_cancelled",
        ledger_transaction_id=reversal.pk,
    )
    Payout.objects.filter(pk=payout.pk).update(status="eligible", paid_at=None)

    board = _board()
    issue = board["integrity"]["data_issues"]["discharge_without_payout_evidence"]
    assert issue == 1
    assert board["integrity"]["status"] == "mismatch"


def test_returned_paid_settlement_keeps_metrics_reconciliation_and_export_in_parity(
    configured_h4,  # noqa: F811
):
    scenario, payout, *_ = build_funded_manual_eur("return-parity")
    payout = deliver_and_release(scenario, payout)
    amount = payout.amount_eur_cents

    _assert_parity(_board(), settled=0, outstanding=amount)

    payout = _drive(payout, scenario.admin, "paid")
    _assert_parity(_board(), settled=amount, outstanding=0)

    doc = upload_evidence(
        actor=scenario.admin, upload=image_upload(), purpose="return_evidence"
    )
    record_returned(
        request=_request(scenario.admin),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=1,
        reason="Bank returned full euro transfer.",
        evidence_reference=doc.public_reference,
        returned=True,
    )
    payout.refresh_from_db()
    _assert_parity(_board(), settled=0, outstanding=amount)

    today = timezone.now().date()
    spec = exports.ExportRequest(
        kind=exports.PAYOUTS,
        mode="test",
        start=today - timedelta(days=1),
        end=today,
        as_of=timezone.now() + timedelta(seconds=1),
    )
    rows = [dict(zip(exports.COLUMNS[exports.PAYOUTS], r)) for r in exports.lines(spec)]
    row = next(r for r in rows if r["Payout reference"] == str(payout.public_reference))
    assert row["Status"] == "eligible" and row["Paid date (UTC)"] == ""

    _drive(payout, scenario.admin, "paid", sequence=2)
    _assert_parity(_board(), settled=amount, outstanding=0)

    spec_after = exports.ExportRequest(
        kind=exports.PAYOUTS,
        mode="test",
        start=today - timedelta(days=1),
        end=today,
        as_of=timezone.now() + timedelta(seconds=1),
    )
    rows_after = [
        dict(zip(exports.COLUMNS[exports.PAYOUTS], r)) for r in exports.lines(spec_after)
    ]
    row_after = next(
        r for r in rows_after if r["Payout reference"] == str(payout.public_reference)
    )
    assert row_after["Status"] == "paid" and row_after["Paid date (UTC)"] != ""


def test_handover_then_settled_then_returned_keeps_control_plane_in_parity(
    configured_h4,  # noqa: F811
):
    scenario, payout, *_ = build_funded_manual_eur("handover-return-parity")
    payout = deliver_and_release(scenario, payout)
    amount = payout.amount_eur_cents
    op_b = make_user("handover-parity-b@example.invalid", is_staff=True)
    assign_admin_roles(op_b, ["finance"])
    op_b = type(op_b).objects.get(pk=op_b.pk)

    payout = _drive(payout, scenario.admin, "sent")
    take_over(
        request=_request(op_b),
        payout_id=payout.pk,
        sequence=1,
        expected_state_version=payout.state_version,
        reason="Covering for Finance colleague.",
        checked=True,
    )
    receipt = upload_evidence(
        actor=op_b, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=op_b,
        payout_id=payout.pk,
        sequence=1,
        evidence_reference=receipt.public_reference,
        confirmed=True,
        settled=True,
    )
    payout.refresh_from_db()
    _assert_parity(_board(), settled=amount, outstanding=0)

    doc = upload_evidence(actor=op_b, upload=image_upload(), purpose="return_evidence")
    record_returned(
        request=_request(op_b),
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
        sequence=1,
        reason="Bank returned transfer after handover.",
        evidence_reference=doc.public_reference,
        returned=True,
    )
    _assert_parity(_board(), settled=0, outstanding=amount)


def test_a_return_event_without_evidence_is_not_excluded(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="return-no-ev")
    payout = _drive(payout, s.admin, "paid")
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    reversal = LedgerTransaction.objects.create(
        key=f"qa-return-no-ev:{payout.pk}",
        kind=LedgerTransaction.Kind.CORRECTION,
        provider_mode=payout.provider_mode,
        reverses_id=original.pk,
    )
    LedgerEntry.objects.bulk_create(
        [
            LedgerEntry(
                transaction=reversal,
                account=entry.account,
                amount_eur_cents=-entry.amount_eur_cents,
                user_id=entry.user_id,
                order_id=entry.order_id,
                attempt_id=entry.attempt_id,
                refund_id=entry.refund_id,
                payout_id=entry.payout_id,
                deal_id=entry.deal_id,
                note=entry.note,
            )
            for entry in original.entries.order_by("pk")
        ]
    )
    PayoutEvent.objects.create(
        payout=payout,
        sequence=payout.state_version + 1,
        previous_state="paid",
        new_state="failed",
        reason_code="manual_transfer_returned",
        ledger_transaction_id=reversal.pk,
    )
    Payout.objects.filter(pk=payout.pk).update(status="eligible", paid_at=None)

    board = _board()
    assert board["integrity"]["data_issues"]["discharge_without_payout_evidence"] == 1
    assert board["integrity"]["status"] == "mismatch"
