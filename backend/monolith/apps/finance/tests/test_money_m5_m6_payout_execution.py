"""Money M5/M6 — a failed transfer slice, a crash mid-send, and unbound events.

Three failure modes that all end the same way if nobody looks: a payout pays a
bank against money this obligation's own Transfers never covered, or a second
provider instruction is issued for one that may already have executed, or an
event the platform itself caused is classified as foreign.

The setup is always the same shape. The connected account already holds enough
available balance from elsewhere, so no test below can be explained by the
balance gate; what stops the bank stage has to be this payout's own coverage.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import time
from dataclasses import replace
from datetime import timedelta

import pytest
from django.test import override_settings
from django.urls import reverse
from django.utils import timezone

import apps.finance.payout_provider_events as provider_events
from apps.finance.models import (
    FinanceHold,
    PaymentProvider,
    PaymentProviderEvent,
    PayoutAttempt,
    PayoutProviderOperation,
    ScheduledJob,
    StripeDisbursement,
)
from apps.finance.payout_execution import (
    PayoutBlocked,
    PayoutUnresolved,
    _commit_bank_payout,
    _commit_dispatch,
    _operation_metadata,
    _plan_bank_payout,
    _reserve_dispatch,
    _resolve_charges,
    execute_payout,
    transfer_group,
)
from apps.finance.payout_provider_events import (
    handle_connect_payout_event,
    handle_platform_event,
)
from apps.finance.payout_reconciliation import reconcile_payout
from apps.finance.providers.base import (
    ProviderCheckoutRejected,
    ProviderError,
    ProviderUnavailable,
)

from .payout_execution_harness import (
    BANK,
    CONNECTED,
    H3_SETTINGS,
    FakeConnect,
    authorise_auto_stripe,
    build_stripe_payout,
    timeout,
)

pytestmark = pytest.mark.django_db

CONNECT_SECRET = "whsec_connect_test"
PLATFORM_SECRET = "whsec_platform_test"

WEBHOOK_SETTINGS = {
    **H3_SETTINGS,
    "STRIPE_WEBHOOK_SECRET": PLATFORM_SECRET,
    "STRIPE_CONNECT_WEBHOOK_SECRET": CONNECT_SECRET,
    "STRIPE_WEBHOOK_TOLERANCE_SECONDS": 300,
}


@pytest.fixture
def h3():
    with override_settings(**H3_SETTINGS):
        yield


@pytest.fixture
def single(h3):
    authorise_auto_stripe(True)
    scenario, payout, account, capture = build_stripe_payout(prefix="m6")
    return scenario, payout, account, capture


@pytest.fixture
def sliced(h3):
    """One payout funded by two captures, so it needs two Transfers."""

    authorise_auto_stripe(True)
    scenario, payout, account, capture = build_stripe_payout(
        prefix="m5", captures=(4000, 3500)
    )
    return scenario, payout, account, capture


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def drive(payout, gateway, *, times=1):
    notes = []
    for _ in range(times):
        notes.append(execute_payout(payout.pk, gateway=gateway))
        payout.refresh_from_db()
    return notes


def script_transfer_outcomes(gateway, *outcomes):
    """Make successive `create_transfer` calls fail with the given outcomes.

    `None` lets that call succeed; an exception instance is what that call
    raises. `FakeConnect.fail` holds one scripted failure at a time, so the
    order of failures across slices needs this queue.
    """

    original = gateway.create_transfer
    remaining = list(outcomes)

    def create(**kwargs):
        outcome = remaining.pop(0) if remaining else None
        if outcome is None:
            gateway.fail.pop("create_transfer", None)
        else:
            gateway.fail["create_transfer"] = outcome
        return original(**kwargs)

    gateway.create_transfer = create


def commit_transfer_plan(payout, gateway):
    """Stop exactly where a crash between the commit and the POST leaves it."""

    plan = _reserve_dispatch(payout.pk, _resolve_charges(payout.pk, gateway=gateway))
    return _commit_dispatch(plan)


def expire_leases(*, first_request_hours_ago=0):
    now = timezone.now()
    fields = {"retry_after": now - timedelta(seconds=1)}
    if first_request_hours_ago:
        fields["first_request_at"] = now - timedelta(hours=first_request_hours_ago)
    PayoutProviderOperation.objects.filter(
        status="committed", provider_object_id=""
    ).update(**fields)


def stripe_already_created_transfer(gateway, operation, payout):
    """The POST reached Stripe; our process died before recording the answer."""

    return gateway.create_transfer(
        amount_minor=int(operation.amount_minor),
        destination=CONNECTED,
        source_transaction=operation.funding_allocation.source_charge_id,
        transfer_group=transfer_group(payout),
        idempotency_key=operation.idempotency_key,
        metadata=_operation_metadata(operation, payout),
    )


def plan_and_commit_bank_payout(payout, gateway):
    attempt = payout.attempts.get()
    disbursement_id, operation_id = _plan_bank_payout(
        payout.pk, attempt_id=attempt.pk, currency="EUR",
        amount_minor=int(attempt.amount_eur_cents),
    )
    _commit_bank_payout(
        payout.pk, disbursement_id=disbursement_id, operation_id=operation_id
    )
    return (
        StripeDisbursement.objects.get(pk=disbursement_id),
        PayoutProviderOperation.objects.get(pk=operation_id),
    )


def stripe_already_created_bank_payout(gateway, operation, disbursement, payout):
    return gateway.create_bank_payout(
        account_id=CONNECTED,
        amount_minor=int(disbursement.amount_minor),
        destination=BANK,
        idempotency_key=operation.idempotency_key,
        metadata=_operation_metadata(operation, payout),
    )


def event_record(event_type, obj, *, event_id=None, livemode=False):
    return PaymentProviderEvent.objects.create(
        provider=PaymentProvider.STRIPE,
        provider_event_id=event_id or f"evt_{event_type}",
        provider_mode="test",
        event_type=event_type,
        payload={
            "id": event_id or f"evt_{event_type}",
            "type": event_type,
            "livemode": livemode,
            "data": {"object": obj},
        },
        signature_verified=True,
    )


def transfer_event_object(transfer_id, operation):
    return {
        "id": transfer_id,
        "object": "transfer",
        "metadata": {"shiptrip_operation": str(operation.public_reference)},
    }


def assert_no_bank_instruction(gateway):
    assert not StripeDisbursement.objects.exists()
    assert gateway.names("create_bank_payout") == []


# ---------------------------------------------------------------------------
# M5 — a failed transfer slice must stop the bank stage
# ---------------------------------------------------------------------------


class TestFailedTransferSlice:
    def test_a_rejected_slice_then_a_successful_one_stops_the_bank_stage(
        self, sliced
    ):
        _, payout, _, _ = sliced
        gateway = FakeConnect(balance_available=25_000)
        script_transfer_outcomes(
            gateway,
            ProviderCheckoutRejected(
                "no such destination", provider_code="account_invalid"
            ),
            None,
        )

        notes = drive(payout, gateway)[0]
        assert "transfer_rejected:account_invalid" in notes
        assert payout.status == "failed"
        attempt = payout.attempts.get()
        assert attempt.status == PayoutAttempt.Status.DISPATCH_COMMITTED
        assert FinanceHold.objects.filter(
            payout=payout,
            reason_code="transfer_slice_failed",
            cleared_at__isnull=True,
        ).exists()
        assert_no_bank_instruction(gateway)

        # A later run cannot reach the bank stage while the hold stands.
        with pytest.raises(PayoutBlocked):
            execute_payout(payout.pk, gateway=gateway)
        assert_no_bank_instruction(gateway)

    def test_a_successful_slice_then_a_rejected_one_stops_the_bank_stage(
        self, sliced
    ):
        _, payout, _, _ = sliced
        gateway = FakeConnect(balance_available=25_000)
        script_transfer_outcomes(
            gateway,
            None,
            ProviderCheckoutRejected(
                "no such destination", provider_code="account_invalid"
            ),
        )

        notes = drive(payout, gateway)[0]
        assert "transfer_rejected:account_invalid" in notes
        assert payout.status == "failed"
        assert payout.attempts.get().status == PayoutAttempt.Status.DISPATCH_COMMITTED
        assert FinanceHold.objects.filter(
            payout=payout,
            reason_code="transfer_slice_failed",
            cleared_at__isnull=True,
        ).exists()
        assert_no_bank_instruction(gateway)
        with pytest.raises(PayoutBlocked):
            execute_payout(payout.pk, gateway=gateway)
        assert_no_bank_instruction(gateway)

    def test_a_rejected_slice_and_an_unknown_one_stop_the_bank_stage(self, sliced):
        _, payout, _, _ = sliced
        gateway = FakeConnect(balance_available=25_000)
        script_transfer_outcomes(
            gateway,
            ProviderCheckoutRejected(
                "no such destination", provider_code="account_invalid"
            ),
            timeout(),
        )

        notes = drive(payout, gateway)[0]
        assert "transfer_unknown:timeout" in notes
        assert payout.status == "failed"
        assert payout.attempts.get().status == PayoutAttempt.Status.UNKNOWN
        assert FinanceHold.objects.filter(
            payout=payout,
            reason_code="transfer_slice_failed",
            cleared_at__isnull=True,
        ).exists()
        assert_no_bank_instruction(gateway)
        # The hold outranks recovering the ambiguous slice.
        with pytest.raises(PayoutBlocked):
            execute_payout(payout.pk, gateway=gateway)
        assert_no_bank_instruction(gateway)

    def test_a_reversed_slice_short_of_the_bank_amount_is_refused(self, sliced):
        _, payout, _, _ = sliced
        gateway = FakeConnect(balance_available=25_000)
        drive(payout, gateway)
        assert payout.attempts.get().status == PayoutAttempt.Status.ACCEPTED

        first = PayoutProviderOperation.objects.filter(
            kind="transfer_create"
        ).order_by("sequence").first()
        gateway.transfers[first.idempotency_key] = replace(
            gateway.transfers[first.idempotency_key],
            reversed=True,
            amount_reversed_minor=1000,
        )
        assert "transfer_reversed" in reconcile_payout(payout.pk, gateway=gateway)

        with pytest.raises(PayoutBlocked) as caught:
            execute_payout(payout.pk, gateway=gateway)
        assert caught.value.code == "transfer_coverage_short"
        assert FinanceHold.objects.filter(
            payout=payout,
            reason_code="transfer_coverage_short",
            cleared_at__isnull=True,
        ).exists()
        assert_no_bank_instruction(gateway)

    def test_covered_slices_still_reach_paid(self, sliced):
        _, payout, _, _ = sliced
        gateway = FakeConnect(balance_available=25_000)

        drive(payout, gateway, times=2)
        assert len(gateway.names("create_transfer")) == 2
        assert len(gateway.names("create_bank_payout")) == 1
        assert gateway.names("create_bank_payout")[0].kwargs["amount_minor"] == 6000

        gateway.payout_status = "paid"
        reconcile_payout(payout.pk, gateway=gateway)
        payout.refresh_from_db()
        assert payout.status == "paid"
        assert not FinanceHold.objects.filter(payout=payout).exists()


# ---------------------------------------------------------------------------
# M6 — a crash between the commit and the provider call
# ---------------------------------------------------------------------------


class TestCrashedTransferDispatch:
    def test_within_the_replay_window_the_same_key_is_replayed(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        assert gateway.names("create_transfer") == []
        expire_leases()

        drive(payout, gateway)
        assert len(gateway.names("create_transfer")) == 1
        assert len(gateway.transfers) == 1
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        assert operation.status == "accepted"
        assert operation.provider_object_id == "tr_1"

    def test_beyond_the_replay_window_an_absent_transfer_is_unresolved(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        expire_leases(first_request_hours_ago=30)

        with pytest.raises(PayoutUnresolved) as caught:
            execute_payout(payout.pk, gateway=gateway)
        assert caught.value.code == "transfer_unresolved"
        # Never re-POSTed past the window: absence was established by lookup.
        assert gateway.names("create_transfer") == []
        assert gateway.names("find_transfer_by_metadata")
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        assert operation.status == "unknown"
        assert operation.failure_code == "commit_lease_expired"

    def test_a_transfer_stripe_already_created_is_not_created_again(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        stripe_already_created_transfer(gateway, operation, payout)
        expire_leases()

        drive(payout, gateway)
        assert len(gateway.names("create_transfer")) == 2  # the lost POST + its replay
        assert len(gateway.transfers) == 1
        operation.refresh_from_db()
        assert operation.status == "accepted"
        assert operation.provider_object_id == "tr_1"

    def test_a_transfer_stripe_already_created_is_found_past_the_window(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        stripe_already_created_transfer(gateway, operation, payout)
        expire_leases(first_request_hours_ago=30)

        drive(payout, gateway)
        # No second POST: the existing transfer was identified by metadata.
        assert len(gateway.names("create_transfer")) == 1
        assert gateway.names("find_transfer_by_metadata")
        operation.refresh_from_db()
        assert operation.status == "accepted"
        assert operation.provider_object_id == "tr_1"


class TestCrashedBankPayoutDispatch:
    def test_within_the_replay_window_the_same_key_is_replayed(self, single):
        _, payout, account, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        disbursement, operation = plan_and_commit_bank_payout(payout, gateway)
        assert gateway.names("create_bank_payout") == []
        expire_leases()

        drive(payout, gateway)
        assert len(gateway.names("create_bank_payout")) == 1
        assert len(gateway.payouts) == 1
        operation.refresh_from_db()
        disbursement.refresh_from_db()
        assert operation.status == "accepted"
        assert disbursement.provider_payout_id == "po_1"

    def test_beyond_the_replay_window_an_absent_payout_is_unresolved(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        plan_and_commit_bank_payout(payout, gateway)
        expire_leases(first_request_hours_ago=30)

        with pytest.raises(PayoutUnresolved) as caught:
            execute_payout(payout.pk, gateway=gateway)
        assert caught.value.code == "bank_payout_unresolved"
        assert gateway.names("create_bank_payout") == []
        assert gateway.names("find_bank_payout_by_metadata")

    def test_a_payout_stripe_already_created_is_not_created_again(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        disbursement, operation = plan_and_commit_bank_payout(payout, gateway)
        stripe_already_created_bank_payout(gateway, operation, disbursement, payout)
        expire_leases()

        drive(payout, gateway)
        assert len(gateway.names("create_bank_payout")) == 2  # lost POST + replay
        assert len(gateway.payouts) == 1
        operation.refresh_from_db()
        assert operation.status == "accepted"
        assert operation.disbursement.provider_payout_id == "po_1"

    def test_a_payout_stripe_already_created_is_found_past_the_window(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        disbursement, operation = plan_and_commit_bank_payout(payout, gateway)
        stripe_already_created_bank_payout(gateway, operation, disbursement, payout)
        expire_leases(first_request_hours_ago=30)

        drive(payout, gateway)
        assert len(gateway.names("create_bank_payout")) == 1
        assert gateway.names("find_bank_payout_by_metadata")
        operation.refresh_from_db()
        assert operation.status == "accepted"
        assert operation.disbursement.provider_payout_id == "po_1"


# ---------------------------------------------------------------------------
# M6 — reconciliation and events that know an operation only by its metadata
# ---------------------------------------------------------------------------


class TestMetadataBinding:
    def test_reconciliation_binds_an_expired_commitment_without_posting(self, single):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        stripe_already_created_transfer(gateway, operation, payout)
        expire_leases()

        reconcile_payout(payout.pk, gateway=gateway)
        assert len(gateway.names("create_transfer")) == 1  # the lost POST only
        assert gateway.names("find_transfer_by_metadata")
        operation.refresh_from_db()
        assert operation.status == "accepted"
        assert operation.provider_object_id == "tr_1"

    def test_a_transfer_event_binds_the_operation_it_names(self, single, monkeypatch):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        snapshot = stripe_already_created_transfer(gateway, operation, payout)
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)

        record = event_record(
            "transfer.created", transfer_event_object(snapshot.transfer_id, operation)
        )
        assert handle_platform_event(record) == "transfer_bound"
        operation.refresh_from_db()
        assert operation.status == "accepted"
        assert operation.provider_object_id == snapshot.transfer_id
        assert len(gateway.names("create_transfer")) == 1  # no second POST
        assert payout.attempts.get().status == PayoutAttempt.Status.ACCEPTED

        # Bound, so the payout goes on to its bank stage.
        drive(payout, gateway)
        assert len(gateway.names("create_bank_payout")) == 1

    def test_a_transfer_event_that_does_not_match_opens_a_hold(
        self, single, monkeypatch
    ):
        _, payout, _, _ = single
        gateway = FakeConnect()
        commit_transfer_plan(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        snapshot = stripe_already_created_transfer(gateway, operation, payout)
        gateway.transfers[operation.idempotency_key] = replace(
            snapshot, amount_minor=int(snapshot.amount_minor) + 1
        )
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)

        record = event_record(
            "transfer.created", transfer_event_object(snapshot.transfer_id, operation)
        )
        assert handle_platform_event(record) == "transfer_binding_mismatch"
        assert FinanceHold.objects.filter(
            payout=payout,
            reason_code="transfer_binding_mismatch",
            cleared_at__isnull=True,
        ).exists()
        operation.refresh_from_db()
        assert operation.status == "committed"
        assert operation.provider_object_id == ""

    def test_a_connect_payout_event_binds_the_operation_it_names(
        self, single, monkeypatch
    ):
        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        disbursement, operation = plan_and_commit_bank_payout(payout, gateway)
        snapshot = stripe_already_created_bank_payout(
            gateway, operation, disbursement, payout
        )
        gateway.payout_status = "paid"
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)

        note = handle_connect_payout_event(
            {
                "data": {
                    "object": {
                        "id": snapshot.payout_id,
                        "object": "payout",
                        "metadata": {
                            "shiptrip_operation": str(operation.public_reference)
                        },
                    }
                }
            },
            CONNECTED,
        )
        assert note == "bank_payout_paid"
        operation.refresh_from_db()
        disbursement.refresh_from_db()
        payout.refresh_from_db()
        assert operation.status == "accepted"
        assert disbursement.provider_payout_id == "po_1"
        assert len(gateway.names("create_bank_payout")) == 1  # no second POST
        assert payout.status == "paid"


# ---------------------------------------------------------------------------
# M7 — provider unavailability answers the provider with "retry me"
# ---------------------------------------------------------------------------


def sign(body: bytes, secret: str, *, timestamp: int | None = None) -> str:
    stamp = int(time.time()) if timestamp is None else timestamp
    digest = hmac.new(
        secret.encode(), f"{stamp}".encode() + b"." + body, hashlib.sha256
    ).hexdigest()
    return f"t={stamp},v1={digest}"


def connect_event(*, event_id, event_type, obj):
    return {
        "id": event_id,
        "object": "event",
        "type": event_type,
        "account": CONNECTED,
        "livemode": False,
        "created": int(time.time()),
        "api_version": "2026-03-25.dahlia",
        "data": {"object": obj},
    }


def post_connect(client, event, *, url_name="finance-webhook-stripe-connect"):
    raw = json.dumps(event).encode()
    return client.post(
        reverse(url_name),
        data=raw,
        content_type="application/json",
        HTTP_STRIPE_SIGNATURE=sign(raw, CONNECT_SECRET),
    )


class TestProviderUnavailable:
    def test_a_connect_payout_that_cannot_be_read_is_retried_by_stripe(
        self, single, monkeypatch, client
    ):
        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway, times=2)
        disbursement = StripeDisbursement.objects.get()
        assert disbursement.provider_payout_id.startswith("po_")

        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)
        gateway.fail["retrieve_bank_payout"] = timeout()
        event = connect_event(
            event_id="evt_payout_retry",
            event_type="payout.paid",
            obj={"id": disbursement.provider_payout_id, "object": "payout"},
        )
        with override_settings(**WEBHOOK_SETTINGS):
            response = post_connect(client, event)
        assert response.status_code == 500
        record = PaymentProviderEvent.objects.get(provider_event_id="evt_payout_retry")
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.RETRYABLE
        # The payout is woken so reconciliation does not wait for Stripe.
        assert ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.PAYOUT_RECONCILE,
            key=f"payout_reconcile:{payout.pk}",
        ).exists()

        gateway.payout_status = "paid"
        with override_settings(**WEBHOOK_SETTINGS):
            response = post_connect(client, event)
        assert response.status_code == 200
        record.refresh_from_db()
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.APPLIED
        payout.refresh_from_db()
        assert payout.status == "paid"

    def test_a_transfer_that_cannot_be_read_is_retried_by_the_platform_endpoint(
        self, single, monkeypatch
    ):
        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)
        record = event_record(
            "transfer.created",
            {"id": operation.provider_object_id, "object": "transfer"},
        )
        gateway.fail["retrieve_transfer"] = timeout()

        with pytest.raises(ProviderUnavailable):
            handle_platform_event(record)
        assert ScheduledJob.objects.filter(
            kind=ScheduledJob.Kind.PAYOUT_RECONCILE,
            key=f"payout_reconcile:{payout.pk}",
        ).exists()

    def test_a_definitive_transfer_read_error_is_ignored_not_retried(
        self, single, monkeypatch
    ):
        from apps.finance.services import process_provider_event

        _, payout, _, _ = single
        gateway = FakeConnect()
        drive(payout, gateway)
        operation = PayoutProviderOperation.objects.get(kind="transfer_create")
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)
        record = event_record(
            "transfer.created",
            {"id": operation.provider_object_id, "object": "transfer"},
        )
        gateway.fail["retrieve_transfer"] = ProviderError(
            "no such transfer", provider_code="resource_missing"
        )

        assert process_provider_event(event_id=record.pk) == "transfer_retrieve_refused"
        record.refresh_from_db()
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.IGNORED
