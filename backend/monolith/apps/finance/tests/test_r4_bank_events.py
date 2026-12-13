"""A connected bank payout is settled and reversed at most once per bank id."""

from dataclasses import replace
from datetime import UTC, datetime, timedelta
from unittest.mock import Mock

import pytest
from django.test import override_settings
from django.utils import timezone

from apps.core.case_retention import payments_due

from apps.finance import payout_provider_events, payout_reconciliation as reconciliation
from apps.finance.jobs import RetryableJobError, handle_payout_reconcile
from apps.finance.models import (
    LedgerTransaction,
    PaymentOrder,
    PaymentProviderEvent,
    Payout,
    ScheduledJob,
    PayoutProviderOperation,
    StripeDisbursement,
)
from apps.finance.payout_execution import admin_retry_bank_payout
from apps.finance.payout_sweeper import sweep_reconciliation
from apps.finance.providers.stripe_connect import ProviderResponse, _bank_payout_snapshot

from .payout_execution_harness import CONNECTED, FakeConnect, authorise_auto_stripe, build_stripe_payout
from .test_money_m5_m6_payout_execution import WEBHOOK_SETTINGS, connect_event, drive, post_connect

pytestmark = pytest.mark.django_db


@pytest.fixture
def bank(monkeypatch):
    with override_settings(**WEBHOOK_SETTINGS):
        authorise_auto_stripe(True)
        scenario, payout, _, _ = build_stripe_payout(prefix="bank-order")
        gateway = FakeConnect()
        monkeypatch.setattr(payout_provider_events, "get_connect_gateway", lambda: gateway)
        drive(payout, gateway, times=2)
        yield scenario, payout, StripeDisbursement.objects.get(), gateway


def event(disbursement, status, *, previous=None, stamp=1_797_000_000):
    obj = {"id": disbursement.provider_payout_id, "object": "payout", "status": status}
    if status == "failed":
        obj["failure_balance_transaction"] = f"txn_failed_{obj['id']}"
    payload = connect_event(event_id=f"evt_{status}", event_type=f"payout.{status}", obj=obj)
    payload["created"] = stamp
    if previous:
        payload["data"]["previous_attributes"] = {"status": previous, "unrelated": "private"}
    return payload


def _completed_job(kind, pk, payload):
    job, _ = ScheduledJob.objects.update_or_create(
        key=f"{kind}:{pk}",
        defaults={
            "kind": kind, "payload": payload, "status": "succeeded", "attempts": 3,
            "run_at": timezone.now(), "completed_at": timezone.now(),
        },
    )
    return job


def _assert_rearmed(job):
    job.refresh_from_db()
    assert job.status == "pending"
    assert not job.attempts and job.completed_at is None


def test_connected_balance_rearms_a_finished_execution(bank):
    _, payout, _, _ = bank
    job = _completed_job("payout_execute", payout.pk, {"payout_id": payout.pk})
    assert payout_provider_events.handle_connect_balance_available(CONNECTED) == "connected_balance_available:1"
    _assert_rearmed(job)


def test_unexpected_payout_rearms_a_finished_account_refresh(bank):
    _, _, disbursement, gateway = bank
    account = disbursement.account
    job = _completed_job("payout_account_refresh", account.pk, {"account_id": account.pk})
    gateway.payouts["external"] = gateway._payout_snapshot("po_outside", 9999)
    note = payout_provider_events.handle_connect_payout_event(
        {"data": {"object": {"id": "po_outside", "object": "payout"}}}, CONNECTED,
    )
    assert note == "unexpected_dashboard_payout"
    _assert_rearmed(job)


def _due(payout):
    return payments_due(
        PaymentOrder.objects.filter(deal_id=payout.deal_id),
        payouts=Payout.objects.filter(pk=payout.pk), cutoff=timezone.now() + timedelta(days=365),
        now=timezone.now() + timedelta(days=455),
    )


def test_retention_needs_settled_active_bank_evidence_even_when_payout_says_paid(bank):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    assert _due(payout)
    for status in ("pending", "in_transit", "unknown", "failed", "returned", "canceled"):
        StripeDisbursement.objects.filter(pk=disbursement.pk).update(status=status)
        assert not _due(payout), status
    StripeDisbursement.objects.filter(pk=disbursement.pk).update(status="paid")
    disbursement.allocations.update(active=False, released_at=timezone.now(), released_reason="returned")
    assert not _due(payout)


def test_sweep_retires_both_paths_only_after_180_days_of_settlement(bank, monkeypatch):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    disbursement.refresh_from_db()
    end = disbursement.paid_at + timedelta(days=180)
    job = _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    monkeypatch.setattr(timezone, "now", lambda: end - timedelta(microseconds=1))
    assert sweep_reconciliation(limit=1) == 1
    _assert_rearmed(job)
    _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    monkeypatch.setattr(timezone, "now", lambda: end)
    assert sweep_reconciliation() == 0
    job.refresh_from_db()
    assert job.status == "succeeded"

    # Even an old settlement needs another check after a conflicting bank observation.
    disbursement.operations.filter(kind="bank_payout_create").update(provider_object_status="failed")
    assert sweep_reconciliation() == 1
    _assert_rearmed(job)


def test_signed_unresolved_transfer_reversal_reopens_even_an_old_settlement(bank):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    StripeDisbursement.objects.filter(pk=disbursement.pk).update(
        paid_at=timezone.now() - timedelta(days=365)
    )
    operation = PayoutProviderOperation.objects.get(kind="transfer_create")
    record = PaymentProviderEvent.objects.create(
        provider="stripe", provider_event_id="evt_reversal", event_type="transfer.reversed",
        provider_mode=operation.provider_mode, object_id=operation.provider_object_id,
        signature_verified=True, processing_result="retryable",
    )
    job = _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    assert sweep_reconciliation() == 1
    _assert_rearmed(job)
    record.processing_result = "applied"
    record.save(update_fields=["processing_result"])
    _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    assert sweep_reconciliation() == 0


def test_sweep_keeps_old_unsettled_work_and_late_bank_events(bank, client):
    _, payout, disbursement, gateway = bank
    old = timezone.now() - timedelta(days=365)
    PayoutProviderOperation.objects.update(created_at=old, first_request_at=old)
    StripeDisbursement.objects.update(submitted_at=old)
    _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    assert sweep_reconciliation() == 1

    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    StripeDisbursement.objects.update(paid_at=old)
    job = _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    assert sweep_reconciliation() == 0
    assert post_connect(client, event(disbursement, "failed", previous="paid")).status_code == 500
    assert PaymentProviderEvent.objects.get(provider_event_id="evt_failed").processing_result == "retryable"
    _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    assert sweep_reconciliation() == 1
    _assert_rearmed(job)


def test_a_newer_arrival_estimate_cannot_rewind_paid_or_sent(bank, client):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "in_transit"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    snapshot = gateway.retrieve_bank_payout(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    stale = replace(snapshot, status="pending", arrival_date=2_000_000_000)
    apply = reconciliation.apply_bank_payout_observation
    assert apply(disbursement, stale) == "superseded_by_newer_observation"
    gateway.payout_status = "paid"
    assert post_connect(client, event(disbursement, "paid")).status_code == 200
    payout.refresh_from_db()
    version = payout.state_version
    assert payout.status == "paid"
    for status in ("in_transit", "pending", "canceled", "paid"):
        apply(disbursement, replace(stale, status=status))
    disbursement.refresh_from_db()
    payout.refresh_from_db()
    assert disbursement.status == payout.status == "paid"
    assert payout.state_version == version
    assert disbursement.arrival_estimate is None
    assert LedgerTransaction.objects.filter(key__startswith="payout_bank_paid:").count() == 1


@pytest.mark.parametrize("first", ["paid", "failed"])
def test_signed_return_and_paid_in_either_order_once(bank, client, monkeypatch, first):
    _, payout, disbursement, gateway = bank
    paid = event(disbursement, "paid")
    failed = event(disbursement, "failed", previous="paid")
    notify = Mock()
    monkeypatch.setattr(reconciliation, "notify_payout_state", notify)
    if first == "paid":
        gateway.payout_status = "paid"
        assert post_connect(client, paid).status_code == 200
        payout.refresh_from_db()
        assert payout.status == "paid"
        paid_at = payout.paid_at
    else:
        paid_at = datetime.fromtimestamp(failed["created"], tz=UTC)
    gateway.payout_status = "failed"
    for payload in (failed, paid, failed):
        assert post_connect(client, payload).status_code == 200
    payout.refresh_from_db()
    disbursement.refresh_from_db()
    assert gateway.names("bank_payout_events") == []
    assert payout.paid_at == disbursement.paid_at == paid_at
    assert payout.status == "failed"
    assert disbursement.status == "returned"
    assert not disbursement.allocations.get().active
    assert not payout.funding_allocations.filter(release__isnull=False).exists()
    assert len(gateway.names("create_transfer")) == 1
    notices = [call.args[1] for call in notify.call_args_list]
    assert notices == (["paid", "returned"] if first == "paid" else ["returned"])
    for name in ("paid", "returned"):
        assert payout.events.filter(reason_code=f"bank_payout_{name}").count() == 1
        assert LedgerTransaction.objects.filter(key__startswith=f"payout_bank_{name}:").count() == 1
    record = PaymentProviderEvent.objects.get(provider_event_id="evt_failed")
    assert record.payload["created"] == failed["created"]
    assert record.payload["data"]["previous_attributes"] == {"status": "paid"}


def test_signed_callback_rechecks_a_lagging_read_and_accepts_a_newer_return(
    bank, client, monkeypatch
):
    _, payout, disbursement, gateway = bank
    retrieve = gateway.retrieve_bank_payout
    pending = retrieve(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    gateway.payout_status = "failed"
    failed = retrieve(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    reads = Mock(side_effect=[pending, failed])
    monkeypatch.setattr(gateway, "retrieve_bank_payout", reads)
    assert post_connect(client, event(disbursement, "paid")).status_code == 200
    assert reads.call_count == 2
    assert not gateway.names("bank_payout_events")
    payout.refresh_from_db()
    disbursement.refresh_from_db()
    assert payout.status == "failed"
    assert disbursement.status == "returned"
    assert not disbursement.allocations.get().active


def test_a_signed_failure_without_a_verified_reversal_waits_for_reconciliation(
    bank, client, monkeypatch
):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    snapshot = gateway.retrieve_bank_payout(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    monkeypatch.setattr(gateway, "retrieve_bank_payout", Mock(return_value=replace(snapshot, status="failed")))
    job = _completed_job("payout_reconcile", payout.pk, {"payout_id": payout.pk})
    before = timezone.now()
    assert post_connect(client, event(disbursement, "failed", previous="paid")).status_code == 500
    _assert_rearmed(job)
    assert job.run_at >= before + timedelta(seconds=60)
    assert not _due(payout)
    record = PaymentProviderEvent.objects.get(provider_event_id="evt_failed")
    assert record.processing_result == "retryable"
    monkeypatch.setattr(reconciliation, "get_connect_gateway", lambda: gateway)
    with pytest.raises(RetryableJobError) as caught:
        handle_payout_reconcile(job.payload)
    assert caught.value.code == "bank_payout_needs_reconciliation"
    payout.refresh_from_db()
    assert payout.status == "paid"
    assert disbursement.allocations.get().active


def test_signed_failure_protects_evidence_while_the_provider_read_lags(bank, client):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    assert _due(payout)
    assert post_connect(client, event(disbursement, "failed", previous="paid")).status_code == 500
    assert not _due(payout)


def test_missing_return_evidence_never_releases_paid_money(bank):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    snapshot = gateway.retrieve_bank_payout(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    for invalid in ("", "invalid", snapshot.balance_transaction_id):
        note = reconciliation.apply_bank_payout_observation(
            disbursement, replace(snapshot, status="failed", failure_balance_transaction_id=invalid)
        )
        assert note == "bank_payout_needs_reconciliation"
        assert not _due(payout)
    payout.refresh_from_db()
    assert payout.status == "paid"
    assert disbursement.allocations.get().active
    assert not LedgerTransaction.objects.filter(key__startswith="payout_bank_returned:").exists()


def test_poll_waits_for_prior_status_before_posting_a_return(bank, monkeypatch):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "failed"
    events = [event(disbursement, "failed")]
    monkeypatch.setattr(gateway, "bank_payout_events", lambda **kwargs: events)
    result = reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    assert "bank_payout_needs_reconciliation" in result
    assert disbursement.allocations.get().active
    events.append(event(disbursement, "paid", stamp=1_796_999_997))
    reconciliation.reconcile_payout(payout.pk, gateway=gateway)
    disbursement.refresh_from_db()
    assert disbursement.status == "returned"
    assert int(disbursement.paid_at.timestamp()) == 1_796_999_997
    assert not disbursement.allocations.get().active


def test_late_http_results_cannot_undo_a_webhook_or_a_new_attempt(bank, client):
    scenario, payout, disbursement, gateway = bank
    operation = PayoutProviderOperation.objects.get(kind="bank_payout_create")
    stale = gateway.retrieve_bank_payout(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    gateway.payout_status = "paid"
    assert post_connect(client, event(disbursement, "paid")).status_code == 200
    for phase in ("paid", "returned"):
        if phase == "returned":
            gateway.payout_status = "failed"
            reconciliation.reconcile_payout(payout.pk, gateway=gateway)
            payout.refresh_from_db()
            admin_retry_bank_payout(
                reason="Destination corrected", actor=scenario.admin, payout_id=payout.pk, expected_state_version=payout.state_version
            )
            gateway.payout_status = "pending"
            drive(payout, gateway)
        payout.refresh_from_db()
        version = payout.state_version
        reconciliation.apply_bank_payout_accepted(operation, disbursement, stale)
        reconciliation.apply_bank_payout_rejected(operation, disbursement, reason="late")
        reconciliation.mark_operation_unknown(operation, disbursement=disbursement, reason="timeout")
        reconciliation.apply_bank_payout_observation(disbursement, replace(stale, status="paid"))
        payout.refresh_from_db()
        operation.refresh_from_db()
        disbursement.refresh_from_db()
        assert payout.state_version == version
        assert disbursement.status == phase
        assert operation.status == "accepted"
        assert payout.disbursement_allocations.filter(active=True).count() == 1
    assert len(gateway.names("create_transfer")) == 1
    assert len(gateway.names("create_bank_payout")) == 2


def test_payout_identity_is_checked_before_settlement(bank):
    _, payout, disbursement, gateway = bank
    gateway.payout_status = "paid"
    snapshot = gateway.retrieve_bank_payout(account_id=CONNECTED, payout_id=disbursement.provider_payout_id)
    for change in (
        {"account_id": "acct_other"}, {"payout_id": "po_other"}, {"amount_minor": 5999},
        {"currency": "DZD"}, {"livemode": True}, {"destination": "ba_else"},
        {"automatic": True}, {"metadata": {}}, {"balance_transaction_id": "txn_other"},
    ):
        result = reconciliation.apply_bank_payout_observation(disbursement, replace(snapshot, **change))
        assert result == "bank_payout_identity_mismatch"
    with override_settings(STRIPE_CONNECT_PLATFORM_ACCOUNT_ID="acct_other"):
        result = reconciliation.apply_bank_payout_observation(disbursement, snapshot)
        assert result == "bank_payout_identity_mismatch"
    payout.refresh_from_db()
    disbursement.refresh_from_db()
    assert payout.status == "processing"
    assert disbursement.status == "pending"
    assert disbursement.allocations.get().active


def test_expanded_reversal_must_belong_to_this_bank_payment():
    reversal = {
        "id": "txn_return", "object": "balance_transaction", "source": "po_1",
        "amount": 6000, "currency": "eur", "type": "payout_failure",
    }
    def read(transaction):
        body = {
            "id": "po_1", "object": "payout", "amount": 6000, "currency": "eur",
            "status": "failed", "automatic": False, "balance_transaction": "txn_submit",
            "failure_balance_transaction": transaction,
        }
        return _bank_payout_snapshot(
            ProviderResponse(body=body, request_id="req_test"), account_id=CONNECTED
        ).failure_balance_transaction_id

    assert read(reversal) == "txn_return"
    for change in (
        {"source": "po_2"}, {"amount": 6001}, {"currency": "usd"},
        {"type": "payout_cancel"}, {"id": "txn_submit"},
    ):
        assert not read({**reversal, **change})
    assert not read("txn_return")
