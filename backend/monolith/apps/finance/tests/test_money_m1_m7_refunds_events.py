"""Refunds that answer "pending", and provider events whose first read fails.

The refund tests drive the real Stripe adapter against an in-memory fake that
models Stripe's documented behaviour: an idempotency key replays its first
answer for a day, then is forgotten; a refund can be read by id; and refunds
can be listed by PaymentIntent with their metadata.

The event tests prove that a failed authoritative read keeps the event
retryable instead of recording it as applied, that each provider object owns
its own hold, and that a hold on the posting-deposit capture credited into a
deal's balance blocks that deal's payout.
"""

from __future__ import annotations

from copy import deepcopy
from datetime import timedelta
from urllib.parse import parse_qs, urlparse

import pytest
import requests
from django.test import TransactionTestCase
from django.utils import timezone

from importlib import import_module

from apps.core.models import BusinessSettingsVersion
from apps.finance import jobs
from apps.finance.models import (
    FinanceHold,
    LedgerAccount,
    LedgerEntry,
    LedgerTransaction,
    PaymentAttempt,
    PaymentOrder,
    PaymentProviderEvent,
    PaymentRefund,
    Payout,
    ScheduledJob,
)
from apps.finance.payout_domain import active_holds
from apps.finance.providers.base import (
    ProviderEvent,
    ProviderUnavailable,
    RefundResult,
)
from apps.finance.providers.mock import MockGateway
from apps.finance.providers.stripe import StripeGateway
from apps.finance.services import (
    RefundNotPermitted,
    _settle_refund_with_provider,
    apply_provider_event,
    apply_refund_observation,
    request_refund,
    settle_refund_manually,
)

from .factories import (
    build_scenario,
    pending_test_capture,
    reconcile_test_capture,
)
from .payout_execution_harness import FakeConnect

pytestmark = pytest.mark.usefixtures("simulated_stripe")

STRIPE_WEBHOOK_SECRET = "whsec_money_m1"


class _FakeResponse:
    def __init__(self, body: dict, *, status_code: int = 200):
        self.status_code = status_code
        self._body = body

    def json(self):
        return self._body


class FakeStripe:
    """Stripe's documented refund semantics, in memory, with call counters.

    A POST replays the first stored answer for a key it has seen; `forget_keys`
    is Stripe forgetting the key after its window. A GET by id answers the
    refund's *current* state, which may differ from the first answer.
    """

    def __init__(self):
        self.calls: list[dict] = []
        self.refunds: dict[str, dict] = {}
        self._first_answers: dict[str, dict] = {}
        self._seq = 0
        self.create_status = "succeeded"
        #: "ok" | "timeout_before" | "timeout_after"
        self.create_outcome = "ok"

    # -- test helpers ------------------------------------------------------

    def forget_keys(self) -> None:
        self._first_answers.clear()

    def set_status(self, refund_id: str, status: str) -> None:
        self.refunds[refund_id]["status"] = status

    def posts(self) -> list[dict]:
        return [call for call in self.calls if call["method"] == "POST"]

    def gets(self) -> list[dict]:
        return [call for call in self.calls if call["method"] == "GET"]

    # -- the requests-shaped session --------------------------------------

    def request(self, method, url, *, headers=None, data=None, timeout=None):
        parsed = urlparse(url)
        form = parse_qs(data or "")
        key = (headers or {}).get("Idempotency-Key", "")
        self.calls.append(
            {
                "method": method,
                "path": parsed.path,
                "query": parse_qs(parsed.query),
                "form": form,
                "key": key,
            }
        )
        if method == "POST" and parsed.path == "/v1/refunds":
            if key in self._first_answers:
                return _FakeResponse(deepcopy(self._first_answers[key]))
            if self.create_outcome == "timeout_before":
                raise requests.ConnectionError("stripe timed out")
            refund = {
                "id": f"re_{self._seq + 1}",
                "object": "refund",
                "payment_intent": form["payment_intent"][0],
                "amount": int(form["amount"][0]),
                "currency": "eur",
                "status": self.create_status,
                "metadata": {
                    "shiptrip_refund": form.get("metadata[shiptrip_refund]", [""])[0],
                    "shiptrip_reason": form.get("metadata[shiptrip_reason]", [""])[0],
                },
                "livemode": False,
            }
            self._seq += 1
            self.refunds[refund["id"]] = refund
            self._first_answers[key] = deepcopy(refund)
            if self.create_outcome == "timeout_after":
                raise requests.ConnectionError("answer lost in transit")
            return _FakeResponse(deepcopy(refund))
        if method == "GET" and parsed.path == "/v1/refunds":
            payment_intent = parse_qs(parsed.query).get("payment_intent", [""])[0]
            listed = [
                deepcopy(refund)
                for refund in self.refunds.values()
                if refund["payment_intent"] == payment_intent
            ]
            return _FakeResponse({"data": listed, "has_more": False})
        if method == "GET" and parsed.path.startswith("/v1/refunds/"):
            refund_id = parsed.path.rsplit("/", 1)[-1]
            refund = self.refunds.get(refund_id)
            if refund is None:
                return _FakeResponse(
                    {"error": {"code": "resource_missing"}}, status_code=404
                )
            return _FakeResponse(deepcopy(refund))
        raise AssertionError(f"unexpected fake Stripe call {method} {url}")


def _gateway(fake: FakeStripe) -> StripeGateway:
    return StripeGateway(
        secret_key="sk_test_money",
        webhook_secret=STRIPE_WEBHOOK_SECRET,
        api_base="https://api.stripe.test",
        session=fake,
    )


def _seed_and_enable_stripe() -> None:
    """Like `test_recovery`: keep whatever active revision exists, enable Stripe.

    Rebuilding the whole seed chain here collides with the revisions the local
    PostgreSQL settings re-seed after every transactional test.
    """

    active = BusinessSettingsVersion.objects.filter(status="active").first()
    if active is None:
        document = import_module(
            "apps.core.migrations.0005_seed_phase3_payment_settings"
        ).PHASE3_POLICY
        active = BusinessSettingsVersion.objects.create(
            version=3,
            status=BusinessSettingsVersion.Status.ACTIVE,
            canonical_currency="EUR",
            commission_rate_bps=2_500,
            pricing_version="v1-payments-1",
            policy=deepcopy(document),
            activated_at=timezone.now(),
        )
    policy = deepcopy(active.policy)
    policy["payments"]["providers"]["stripe_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=active.pk).update(policy=policy)


def _platform_event(event_id: str, event_type: str, obj: dict) -> PaymentProviderEvent:
    payload = {
        "id": event_id,
        "type": event_type,
        "livemode": False,
        "data": {"object": obj},
    }
    return PaymentProviderEvent.objects.create(
        provider="stripe",
        provider_event_id=event_id,
        provider_mode="test",
        event_type=event_type,
        payload=payload,
        signature_verified=True,
    )


class MoneyTestCase(TransactionTestCase):
    reset_sequences = True

    def setUp(self):
        MockGateway.reset()
        _seed_and_enable_stripe()
        self.scenario = build_scenario(prefix="money-m1")
        self.scenario.accept(reward_eur_cents=3_200)
        self.order = self.scenario.balance_order()
        self.attempt = pending_test_capture(self.order, provider="stripe")
        assert reconcile_test_capture(self.attempt) == "applied"
        self.attempt.refresh_from_db()

    def _request_refund(self, amount: int | None = None) -> PaymentRefund:
        return request_refund(
            order_id=self.order.pk,
            attempt_id=self.attempt.pk,
            amount_eur_cents=(
                int(self.attempt.amount_eur_cents) if amount is None else amount
            ),
            reason=PaymentRefund.Reason.ADMIN,
            requested_by_id=self.scenario.admin.pk,
        )

    def _drive(self, refund: PaymentRefund) -> str:
        return _settle_refund_with_provider(refund_id=refund.pk)

    def _refund_failed_event(self, refund: PaymentRefund, status: str = "failed") -> str:
        connect = FakeConnect()
        connect.refund_detail = {
            "id": refund.provider_refund_id,
            "charge": "",
            "payment_intent": self.attempt.provider_payment_id,
            "amount": refund.provider_amount_minor,
            "currency": "EUR",
            "status": status,
            "livemode": False,
            "metadata_refund_key": refund.idempotency_key,
        }
        event = _platform_event(
            f"evt_refund_{status}_{refund.pk}",
            "refund.failed",
            {"id": refund.provider_refund_id, "object": "refund"},
        )
        from apps.finance.services import process_provider_event

        with _patch_connect(connect):
            return process_provider_event(event_id=event.pk)


class _patch_connect:
    """Patch every authoritative Connect read used by the platform handlers."""

    def __init__(self, gateway):
        self.gateway = gateway
        self._patch = None

    def __enter__(self):
        from unittest.mock import patch

        self._patch = patch(
            "apps.finance.payout_provider_events.get_connect_gateway",
            return_value=self.gateway,
        )
        return self._patch.start()

    def __exit__(self, *exc):
        self._patch.stop()
        return False


class RefundObservationTests(MoneyTestCase):
    def test_a_pending_refund_is_polled_and_never_posted_twice(self):
        fake = FakeStripe()
        fake.create_status = "pending"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
            refund.refresh_from_db()
            assert refund.status == PaymentRefund.Status.PENDING
            assert refund.provider_refund_id == "re_1"
            assert refund.provider_status == "pending"
            assert len(fake.posts()) == 1

            fake.set_status("re_1", "succeeded")
            assert self._drive(refund) == "succeeded"

        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert refund.provider_status == "succeeded"
        # The retry read the stored refund; it did not create a second one.
        assert len(fake.posts()) == 1
        assert len(fake.gets()) == 1
        assert len(fake.refunds) == 1
        assert LedgerTransaction.objects.filter(kind="refund").count() == 1

    def test_a_refund_event_finishes_the_local_refund(self):
        fake = FakeStripe()
        fake.create_status = "pending"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.PENDING

        fake.set_status("re_1", "succeeded")
        connect = FakeConnect()
        connect.refund_detail = {
            "id": "re_1",
            "charge": "",
            "payment_intent": self.attempt.provider_payment_id,
            "amount": 1_000,
            "currency": "EUR",
            "status": "succeeded",
            "livemode": False,
            "metadata_refund_key": refund.idempotency_key,
        }
        event = ProviderEvent(
            provider="stripe",
            event_id="evt_refund_updated",
            event_type="refund.updated",
            outcome="ignored",
            payload={
                "id": "evt_refund_updated",
                "type": "refund.updated",
                "livemode": False,
                "data": {"object": {"id": "re_1", "object": "refund"}},
            },
        )
        with _patch_connect(connect):
            outcome = apply_provider_event(event)
        assert outcome.note.startswith("own_refund_succeeded")

        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        record = PaymentProviderEvent.objects.get(provider_event_id="evt_refund_updated")
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.APPLIED
        assert len(fake.posts()) == 1

    def test_a_lost_create_answer_is_found_by_its_metadata(self):
        fake = FakeStripe()
        fake.create_status = "pending"
        fake.create_outcome = "timeout_after"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
            refund.refresh_from_db()
            # Stripe created the refund; the response never reached us.
            assert refund.status == PaymentRefund.Status.PENDING
            assert refund.provider_refund_id == ""
            assert len(fake.refunds) == 1

            fake.forget_keys()
            assert self._drive(refund) == "provider_pending"
            refund.refresh_from_db()
            assert refund.provider_refund_id == "re_1"
            assert len(fake.refunds) == 1

            fake.set_status("re_1", "succeeded")
            assert self._drive(refund) == "succeeded"

        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert len(fake.refunds) == 1
        assert len(fake.posts()) == 1

    def test_a_lost_create_that_stripe_never_made_is_posted_once(self):
        fake = FakeStripe()
        fake.create_status = "pending"
        fake.create_outcome = "timeout_before"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
            refund.refresh_from_db()
            assert refund.status == PaymentRefund.Status.PENDING
            assert refund.provider_refund_id == ""
            assert fake.refunds == {}

            fake.forget_keys()
            fake.create_outcome = "ok"
            assert self._drive(refund) == "provider_pending"
            refund.refresh_from_db()
            assert refund.provider_refund_id == "re_1"

        assert len(fake.refunds) == 1
        assert len(fake.posts()) == 2

    def test_a_failed_refund_reverses_the_ledger_and_allows_a_new_settlement(self):
        fake = FakeStripe()
        fake.create_status = "succeeded"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund()
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        self.order.refresh_from_db()
        assert self.order.status == PaymentOrder.Status.REFUNDED

        assert (
            self._refund_failed_event(refund) == "own_refund_manual_action_required"
        )
        refund.refresh_from_db()
        self.order.refresh_from_db()
        assert refund.status == PaymentRefund.Status.PENDING
        assert refund.requires_manual_action is True
        assert refund.failure_code == "provider_refund_failed"
        assert refund.provider_status == "failed"
        assert refund.provider_refund_id == "re_1"
        assert refund.succeeded_at is None
        assert self.order.refunded_eur_cents == 0
        assert self.order.status == PaymentOrder.Status.REFUND_PENDING
        assert LedgerTransaction.objects.filter(
            key=f"refund_reversal:{refund.pk}:1"
        ).exists()

        settled = settle_refund_manually(
            refund_id=refund.pk,
            settled_amount_minor=refund.provider_amount_minor,
            admin_actor_id=self.scenario.admin.pk,
            settlement_reference="BANK-AFTER-FAILURE-1",
        )
        assert settled.status == PaymentRefund.Status.SUCCEEDED
        self.order.refresh_from_db()
        assert self.order.refunded_eur_cents == int(self.attempt.amount_eur_cents)
        assert self.order.status == PaymentOrder.Status.REFUNDED
        assert LedgerTransaction.objects.filter(
            key=f"refund:{refund.pk}:1"
        ).exists()

        combined: dict[str, int] = {}
        for entry in LedgerEntry.objects.filter(
            transaction__kind__in=(
                LedgerTransaction.Kind.REFUND,
                LedgerTransaction.Kind.CORRECTION,
            ),
            refund=refund,
        ):
            combined[entry.account] = (
                combined.get(entry.account, 0) + entry.amount_eur_cents
            )
        assert combined == {
            LedgerAccount.DEAL_FUNDS: int(refund.amount_eur_cents),
            LedgerAccount.PROVIDER_CLEARING: -int(refund.amount_eur_cents),
        }

    def test_manual_settlement_waits_for_a_final_provider_answer(self):
        fake = FakeStripe()
        fake.create_status = "pending"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
        refund.refresh_from_db()
        with pytest.raises(RefundNotPermitted) as refused:
            settle_refund_manually(
                refund_id=refund.pk,
                settled_amount_minor=refund.provider_amount_minor,
                admin_actor_id=self.scenario.admin.pk,
                settlement_reference="BANK-TOO-SOON",
            )
        assert "has not given a final answer" in str(refused.value)

        fake.create_outcome = "timeout_before"
        with _patch_services_gateway(_gateway(fake)):
            unanswered = request_refund(
                order_id=self.order.pk,
                attempt_id=self.attempt.pk,
                amount_eur_cents=500,
                reason=PaymentRefund.Reason.SENDER_CANCELLED,
                requested_by_id=self.scenario.admin.pk,
            )
        with pytest.raises(RefundNotPermitted):
            settle_refund_manually(
                refund_id=unanswered.pk,
                settled_amount_minor=unanswered.provider_amount_minor,
                admin_actor_id=self.scenario.admin.pk,
                settlement_reference="BANK-NO-ANSWER",
            )

        # A definite failed answer is what makes a manual settlement safe.
        assert (
            self._refund_failed_event(refund)
            == "own_refund_manual_action_required"
        )
        settled = settle_refund_manually(
            refund_id=refund.pk,
            settled_amount_minor=refund.provider_amount_minor,
            admin_actor_id=self.scenario.admin.pk,
            settlement_reference="BANK-FAILED-OK",
        )
        assert settled.status == PaymentRefund.Status.SUCCEEDED

        # A worker answer is still in flight for ten minutes: wait for it.
        in_flight = PaymentRefund.objects.create(
            order=self.order,
            attempt=self.attempt,
            amount_eur_cents=100,
            provider_amount_minor=100,
            provider="stripe",
            provider_status="failed",
            idempotency_key="in-flight-refund",
            reason=PaymentRefund.Reason.ADMIN,
            status=PaymentRefund.Status.PROCESSING,
            processing_started_at=timezone.now(),
        )
        with pytest.raises(RefundNotPermitted):
            settle_refund_manually(
                refund_id=in_flight.pk,
                settled_amount_minor=in_flight.provider_amount_minor,
                admin_actor_id=self.scenario.admin.pk,
                settlement_reference="BANK-IN-FLIGHT",
            )
        PaymentRefund.objects.filter(pk=in_flight.pk).update(
            processing_started_at=timezone.now() - timedelta(minutes=11)
        )
        settle_refund_manually(
            refund_id=in_flight.pk,
            settled_amount_minor=in_flight.provider_amount_minor,
            admin_actor_id=self.scenario.admin.pk,
            settlement_reference="BANK-IN-FLIGHT-2",
        )

    def test_chargily_refunds_stay_manually_settleable(self):
        refund = PaymentRefund.objects.create(
            order=self.order,
            attempt=self.attempt,
            amount_eur_cents=500,
            provider_amount_minor=500,
            provider="chargily",
            idempotency_key="chargily-manual-refund",
            reason=PaymentRefund.Reason.ADMIN,
            status=PaymentRefund.Status.PENDING,
        )
        settled = settle_refund_manually(
            refund_id=refund.pk,
            settled_amount_minor=refund.provider_amount_minor,
            admin_actor_id=self.scenario.admin.pk,
            settlement_reference="CCP-OUT-1",
        )
        assert settled.status == PaymentRefund.Status.SUCCEEDED
        assert LedgerTransaction.objects.filter(
            key=f"refund:{refund.pk}"
        ).exists()

    def test_a_provider_observation_that_disagrees_escalates(self):
        fake = FakeStripe()
        fake.create_status = "pending"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
        result = RefundResult(
            provider_refund_id="re_1",
            succeeded=True,
            status="succeeded",
            amount_minor=999,
            currency="EUR",
            payment_intent=self.attempt.provider_payment_id,
        )
        assert (
            apply_refund_observation(refund_id=refund.pk, result=result)
            == "provider_refund_mismatch"
        )
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.PENDING
        assert refund.requires_manual_action is True
        assert refund.failure_code == "provider_refund_mismatch"


class ProviderEventReadFailureTests(MoneyTestCase):
    def _due_job(self, event: PaymentProviderEvent) -> ScheduledJob:
        return ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.PROVIDER_EVENT_PROCESS,
            payload__event_id=event.pk,
        )

    def test_a_failed_dispute_read_is_retried_and_then_opens_the_hold(self):
        connect = FakeConnect()
        connect.dispute_detail = {
            "id": "dp_retry",
            "charge": "",
            "payment_intent": self.attempt.provider_payment_id,
            "amount": 750,
            "currency": "EUR",
            "status": "needs_response",
            "livemode": False,
        }
        connect.fail["retrieve_dispute"] = ProviderUnavailable("stripe is down")
        event = ProviderEvent(
            provider="stripe",
            event_id="evt_dispute_retry",
            event_type="charge.dispute.created",
            outcome="ignored",
            payload={
                "id": "evt_dispute_retry",
                "type": "charge.dispute.created",
                "livemode": False,
                "data": {"object": {"id": "dp_retry", "object": "dispute"}},
            },
        )
        with _patch_connect(connect):
            outcome = apply_provider_event(event)
        assert outcome.note == "retry_scheduled"
        record = PaymentProviderEvent.objects.get(provider_event_id="evt_dispute_retry")
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.RETRYABLE
        job = self._due_job(record)
        assert job.status == ScheduledJob.Status.PENDING
        assert not FinanceHold.objects.filter(kind="provider_dispute").exists()

        with _patch_connect(connect):
            note = jobs.handle_provider_event_process({"event_id": record.pk})
        assert note == "provider_dispute_held"
        record.refresh_from_db()
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.APPLIED
        assert FinanceHold.objects.filter(
            kind="provider_dispute", cleared_at__isnull=True
        ).exists()

    def test_a_failed_refund_read_is_retried_instead_of_applied(self):
        connect = FakeConnect()
        connect.refund_detail = {
            "id": "re_external_retry",
            "charge": "",
            "payment_intent": self.attempt.provider_payment_id,
            "amount": 400,
            "currency": "EUR",
            "status": "succeeded",
            "livemode": False,
        }
        connect.fail["retrieve_refund"] = ProviderUnavailable("stripe is down")
        event = ProviderEvent(
            provider="stripe",
            event_id="evt_refund_retry",
            event_type="refund.created",
            outcome="ignored",
            payload={
                "id": "evt_refund_retry",
                "type": "refund.created",
                "livemode": False,
                "data": {"object": {"id": "re_external_retry", "object": "refund"}},
            },
        )
        with _patch_connect(connect):
            outcome = apply_provider_event(event)
        assert outcome.note == "retry_scheduled"
        record = PaymentProviderEvent.objects.get(provider_event_id="evt_refund_retry")
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.RETRYABLE
        assert not FinanceHold.objects.filter(kind="refund").exists()

        with _patch_connect(connect):
            note = jobs.handle_provider_event_process({"event_id": record.pk})
        assert note == "external_refund_held"
        record.refresh_from_db()
        assert record.processing_result == PaymentProviderEvent.ProcessingResult.APPLIED
        assert FinanceHold.objects.filter(
            kind="refund", cleared_at__isnull=True
        ).exists()

    def test_a_definite_read_refusal_is_recorded_as_ignored(self):
        connect = FakeConnect()
        from apps.finance.providers.base import ProviderCheckoutRejected

        connect.fail["retrieve_dispute"] = ProviderCheckoutRejected("no such dispute")
        connect.fail["retrieve_refund"] = ProviderCheckoutRejected("no such refund")
        dispute = ProviderEvent(
            provider="stripe",
            event_id="evt_dispute_refused",
            event_type="charge.dispute.created",
            outcome="ignored",
            payload={
                "id": "evt_dispute_refused",
                "type": "charge.dispute.created",
                "livemode": False,
                "data": {"object": {"id": "dp_missing", "object": "dispute"}},
            },
        )
        refund = ProviderEvent(
            provider="stripe",
            event_id="evt_refund_refused",
            event_type="refund.created",
            outcome="ignored",
            payload={
                "id": "evt_refund_refused",
                "type": "refund.created",
                "livemode": False,
                "data": {"object": {"id": "re_missing", "object": "refund"}},
            },
        )
        with _patch_connect(connect):
            assert apply_provider_event(dispute).note == "dispute_retrieve_refused"
            assert apply_provider_event(refund).note == "refund_retrieve_refused"
        for event_id in ("evt_dispute_refused", "evt_refund_refused"):
            record = PaymentProviderEvent.objects.get(provider_event_id=event_id)
            assert (
                record.processing_result
                == PaymentProviderEvent.ProcessingResult.IGNORED
            )


class HoldScopeTests(MoneyTestCase):
    def test_two_disputes_on_one_deal_hold_and_clear_separately(self):
        connect = FakeConnect()

        def detail(dispute_id: str, status: str) -> dict:
            return {
                "id": dispute_id,
                "charge": "",
                "payment_intent": self.attempt.provider_payment_id,
                "amount": 600,
                "currency": "EUR",
                "status": status,
                "livemode": False,
            }

        from apps.finance.payout_provider_events import handle_platform_event

        with _patch_connect(connect):
            connect.dispute_detail = detail("dp_one", "needs_response")
            first = _platform_event(
                "evt_dp_one_open",
                "charge.dispute.created",
                {"id": "dp_one", "object": "dispute"},
            )
            assert handle_platform_event(first) == "provider_dispute_held"

            connect.dispute_detail = detail("dp_two", "needs_response")
            second = _platform_event(
                "evt_dp_two_open",
                "charge.dispute.created",
                {"id": "dp_two", "object": "dispute"},
            )
            assert handle_platform_event(second) == "provider_dispute_held"

            assert FinanceHold.objects.filter(
                kind="provider_dispute", cleared_at__isnull=True
            ).count() == 2

            connect.dispute_detail = detail("dp_one", "won")
            closed = _platform_event(
                "evt_dp_one_closed",
                "charge.dispute.closed",
                {"id": "dp_one", "object": "dispute"},
            )
            assert handle_platform_event(closed).startswith("provider_dispute_cleared")

        assert not FinanceHold.objects.filter(
            source_reference="stripe_dispute:dp_one", cleared_at__isnull=True
        ).exists()
        assert FinanceHold.objects.filter(
            source_reference="stripe_dispute:dp_two", cleared_at__isnull=True
        ).exists()

    def test_a_hold_on_the_credited_deposit_capture_blocks_the_payout(self):
        payout = Payout.objects.get(deal_id=self.scenario.deal.pk)
        deposit = PaymentOrder.objects.create(
            owner_id=self.scenario.sender.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            amount_eur_cents=500,
            paid_eur_cents=500,
            status=PaymentOrder.Status.PAID,
            delivery_request_id=self.scenario.delivery_request.pk,
            paid_at=timezone.now(),
        )
        deposit_attempt = PaymentAttempt.objects.create(
            order=deposit,
            provider="stripe",
            provider_mode="test",
            amount_eur_cents=500,
            payment_currency="EUR",
            provider_amount_minor=500,
            provider_payment_id="pi_deposit_hold",
            idempotency_key="deposit-hold-capture",
            status=PaymentAttempt.Status.SUCCEEDED,
            succeeded_at=timezone.now(),
        )
        PaymentOrder.objects.filter(pk=self.order.pk).update(
            credit_source=deposit,
            credited_eur_cents=500,
            amount_eur_cents=int(self.order.amount_eur_cents) + 500,
        )
        hold = FinanceHold.objects.create(
            source_attempt=deposit_attempt,
            kind="refund",
            reason_code="external_provider_refund",
            source_reference="stripe_refund:re_deposit",
            amount_exposure_eur_cents=500,
        )
        assert active_holds(payout).filter(pk=hold.pk).exists()


class _patch_services_gateway:
    def __init__(self, gateway):
        self.gateway = gateway
        self._patch = None

    def __enter__(self):
        from unittest.mock import patch

        self._patch = patch(
            "apps.finance.services.get_gateway", return_value=self.gateway
        )
        return self._patch.start()

    def __exit__(self, *exc):
        self._patch.stop()
        return False
