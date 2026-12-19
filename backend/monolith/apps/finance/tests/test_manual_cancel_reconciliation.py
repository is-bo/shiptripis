"""Control plane parity for cancelled unsent manual payouts (phase 6)."""

import pytest
from django.db import connection

from apps.finance import ledger
from apps.finance.control_plane.filters import Scope
from apps.finance.control_plane.snapshot import build_snapshot
from apps.finance.models import LedgerEntry, LedgerTransaction, Payout, PayoutEvent
from apps.finance.tests.test_manual_cancel import _cancel, _drive
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    deliver_and_release,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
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
