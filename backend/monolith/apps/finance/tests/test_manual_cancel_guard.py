"""Safety guards for staff cancellation of unsent manual payouts (phase 6)."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import connections
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.finance import ledger, payout_manual
from apps.finance.models import (
    LedgerTransaction,
    Payout,
    PayoutFundingAllocation,
    PayoutFundingRelease,
)
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_manual_cancel import (
    REASON,
    _cancel,
    _drive,
    _snapshot,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
)


@pytest.mark.django_db
def test_cancel_refuses_when_unreleased_allocations_are_missing(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-allocation")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    allocation = (
        payout.funding_allocations.filter(release__isnull=True)
        .order_by("pk")
        .first()
    )
    PayoutFundingRelease.objects.create(
        allocation=allocation, reason_code="qa_missing", actor=s.admin
    )
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="Prepared funding"):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before
    assert payout.attempts.get(sequence=1).status == "dispatch_committed"


@pytest.mark.django_db
def test_cancel_refuses_other_live_allocations(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="guard-other-allocation")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    existing = payout.funding_allocations.get(attempt__sequence=1)
    PayoutFundingAllocation.objects.create(
        payout=payout,
        attempt=None,
        source_attempt_id=existing.source_attempt_id,
        allocation_key=f"qa-other:{payout.pk}",
        source_charge_id=existing.source_charge_id,
        provider=existing.provider,
        provider_mode=existing.provider_mode,
        purpose=existing.purpose,
        currency=existing.currency,
        amount_eur_cents=existing.amount_eur_cents,
    )
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="current payout"):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before


@pytest.mark.django_db
def test_cancel_refuses_payout_whose_traveler_differs_from_the_deal(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-traveler")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    Payout.objects.filter(pk=payout.pk).update(traveler=s.outsider)
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="current payout"):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before


@pytest.mark.django_db
def test_cancel_rechecks_fresh_two_step_after_financial_lock_wait(
    configured_h4, monkeypatch  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-fresh")
    payout = _drive(payout, s.admin, "processing")
    before = _snapshot(payout)
    windows = iter(
        (timezone.now() + timedelta(minutes=5), timezone.now() - timedelta(seconds=1))
    )
    monkeypatch.setattr(payout_manual, "fresh_until", lambda request: next(windows))

    with pytest.raises(PermissionDenied, match="fresh two-step"):
        _cancel(payout, s.admin, expected_version=payout.state_version)

    assert _snapshot(payout) == before


@pytest.mark.django_db
def test_cancel_replay_requires_the_exact_actor(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="guard-actor")
    payout = _drive(payout, s.admin, "processing")
    version = payout.state_version
    _cancel(payout, s.admin, expected_version=version)
    after = _snapshot(payout)
    other = make_user("guard-cancel-other@example.invalid", is_staff=True)
    assign_admin_roles(other, ["finance"])
    other = type(other).objects.get(pk=other.pk)

    with pytest.raises(ValidationError, match="revision conflict"):
        _cancel(payout, other, expected_version=version, reason=REASON)

    assert _snapshot(payout) == after


@pytest.mark.django_db
def test_cancel_paid_denies_settlement_that_does_not_match_receipt_and_event(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-paid-link")
    payout = _drive(payout, s.admin, "paid")
    version = payout.state_version
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    Payout.objects.filter(pk=payout.pk).update(
        reference=f"manual:999:{payout.pk}"
    )
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="ledger"):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before
    assert not LedgerTransaction.objects.filter(reverses_id=original.pk).exists()


@pytest.mark.django_db
def test_cancel_sent_fails_closed_on_unreversed_settlement(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-sent-ledger")
    payout = _drive(payout, s.admin, "sent")
    version = payout.state_version
    ledger.record_payout(
        payout_id=payout.pk,
        deal_id=payout.deal_id,
        traveler_id=payout.traveler_id,
        amount_eur_cents=payout.amount_eur_cents,
    )
    before = _snapshot(payout)

    with pytest.raises(ValidationError, match="ledger"):
        _cancel(payout, s.admin, expected_version=version)

    assert _snapshot(payout) == before


@pytest.mark.django_db
def test_record_payout_does_not_infer_a_new_key_from_unrelated_correction(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-correction")
    payout = _drive(payout, s.admin, "paid")
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    ledger.record_correction(
        key=f"qa-unrelated-correction:{payout.pk}",
        note="QA unrelated correction",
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
    before = LedgerTransaction.objects.count()

    result = ledger.record_payout(
        payout_id=payout.pk,
        deal_id=payout.deal_id,
        traveler_id=payout.traveler_id,
        amount_eur_cents=payout.amount_eur_cents,
    )

    assert result.created is False
    assert result.transaction_id == original.pk
    assert LedgerTransaction.objects.count() == before
    assert not LedgerTransaction.objects.filter(
        key=f"payout:{payout.pk}:2"
    ).exists()


@pytest.mark.django_db
def test_record_payout_rejects_stale_direct_writer_after_cancellation(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="guard-stale-writer")
    payout = _drive(payout, s.admin, "paid")
    _cancel(payout, s.admin, expected_version=payout.state_version)
    payout.refresh_from_db()
    before = LedgerTransaction.objects.count()

    with pytest.raises(ValidationError, match="committed settlement"):
        ledger.record_payout(
            payout_id=payout.pk,
            deal_id=payout.deal_id,
            traveler_id=payout.traveler_id,
            amount_eur_cents=payout.amount_eur_cents,
        )

    assert LedgerTransaction.objects.count() == before
    assert not LedgerTransaction.objects.filter(
        key=f"payout:{payout.pk}:2"
    ).exists()


@pytest.mark.django_db(transaction=True)
def test_concurrent_double_cancel_posts_one_reversal(configured_h4):  # noqa: F811
    from apps.finance.tests.test_phase8fh3_concurrency import (
        _seed_admin_roles,
        _seed_settings,
    )

    _seed_settings()
    _seed_admin_roles()
    s, payout, _ = build_manual(prefix="guard-double-cancel")
    payout = _drive(payout, s.admin, "paid")
    version = payout.state_version
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    barrier = Barrier(2)

    def cancel(_index):
        connections.close_all()
        try:
            barrier.wait(timeout=10)
            return _cancel(payout, s.admin, expected_version=version).pk
        finally:
            connections.close_all()

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(cancel, range(2)))

    payout.refresh_from_db()
    assert results == [payout.pk, payout.pk]
    assert payout.status == "eligible" and payout.state_version == version + 2
    assert LedgerTransaction.objects.filter(reverses_id=original.pk).count() == 1
    assert (
        AdminAuditLog.objects.filter(
            action="payout.manual_transfer_cancelled", target_id=str(payout.pk)
        ).count()
        == 1
    )
    assert PayoutFundingRelease.objects.filter(allocation__payout=payout).count() == (
        PayoutFundingAllocation.objects.filter(payout=payout).count()
    )
