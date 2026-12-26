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
    """Restore the seed chain after a flush, then enable Stripe in its policy."""

    from apps.core.tests.business_settings_seed import seed_business_settings

    active = seed_business_settings()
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
        self.scenario = build_scenario(prefix="money-m1", reward_eur_cents=3_200)
        self.scenario.accept_with_balance_due(shortfall=2_500)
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
        assert (
            LedgerTransaction.objects.filter(
                kind="refund", entries__refund_id=refund.pk
            )
            .distinct()
            .count()
            == 1
        )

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
        deposit = self.scenario.deposit_order()
        deposit_attempt = deposit.attempts.get(
            status=PaymentAttempt.Status.SUCCEEDED
        )
        hold = FinanceHold.objects.create(
            source_attempt=deposit_attempt,
            kind="refund",
            reason_code="external_provider_refund",
            source_reference="stripe_refund:re_deposit",
            amount_exposure_eur_cents=int(deposit_attempt.amount_eur_cents),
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


def _grant_role(user, role: str) -> None:
    """Restore role group permissions after TransactionTestCase truncation."""

    from django.contrib.auth.models import Permission

    from apps.admin_panel.permissions import (
        ROLE_PERMISSIONS,
        assign_admin_roles,
        role_group,
    )

    group = role_group(role)
    perms = Permission.objects.filter(
        content_type__app_label="admin_panel",
        codename__in=ROLE_PERMISSIONS[role],
    )
    group.permissions.set(perms)
    assign_admin_roles(user, [role])


class ManualSettledRefundReopenTests(MoneyTestCase):
    """Item 2: a refund already paid by hand is never reopened by provider notices."""

    def test_repeated_failures_after_hand_settlement_leave_books_and_queue_unchanged(
        self,
    ):
        from apps.admin_panel import worklist

        fake = FakeStripe()
        fake.create_status = "pending"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund()
        refund.refresh_from_db()
        assert (
            self._refund_failed_event(refund) == "own_refund_manual_action_required"
        )
        settled = settle_refund_manually(
            refund_id=refund.pk,
            admin_actor_id=self.scenario.admin.pk,
            settled_amount_minor=refund.provider_amount_minor,
            settlement_reference="BANK-HAND-1",
            settlement_note="SEPA transfer sent",
        )
        settled.refresh_from_db()
        succeeded_at = settled.succeeded_at
        self.order.refresh_from_db()
        expected_refunded = self.order.refunded_eur_cents
        ledger_before = list(
            LedgerEntry.objects.filter(refund=refund)
            .order_by("pk")
            .values_list("account", "amount_eur_cents")
        )

        # Three repeated failures + one canceled notice change nothing.
        for status in ("failed", "failed", "failed", "canceled"):
            result = apply_refund_observation(
                refund_id=refund.pk,
                result=RefundResult(
                    provider_refund_id=refund.provider_refund_id,
                    succeeded=False,
                    status=status,
                    amount_minor=refund.provider_amount_minor,
                    currency="EUR",
                    payment_intent=self.attempt.provider_payment_id,
                ),
            )
            assert result == "settled_by_hand"

        settled.refresh_from_db()
        self.order.refresh_from_db()
        assert settled.status == PaymentRefund.Status.SUCCEEDED
        assert settled.requires_manual_action is False
        assert settled.succeeded_at == succeeded_at
        assert settled.settled_by_id == self.scenario.admin.pk
        assert self.order.refunded_eur_cents == expected_refunded
        assert self.order.status == PaymentOrder.Status.REFUNDED
        assert (
            list(
                LedgerEntry.objects.filter(refund=refund)
                .order_by("pk")
                .values_list("account", "amount_eur_cents")
            )
            == ledger_before
        )
        assert not worklist.rows("refunds", self.scenario.admin).filter(
            pk=refund.pk
        ).exists()

        # Second hand settlement returns the first record unchanged.
        again = settle_refund_manually(
            refund_id=refund.pk,
            admin_actor_id=self.scenario.admin.pk,
            settled_amount_minor=refund.provider_amount_minor,
            settlement_reference="BANK-HAND-2",
        )
        assert again.pk == settled.pk
        assert again.settlement_reference == "BANK-HAND-1"
        assert (
            LedgerTransaction.objects.filter(
                kind="refund", entries__refund_id=refund.pk
            )
            .distinct()
            .count()
            == 1
        )

    def test_stripe_succeeded_after_hand_settlement_flags_possible_double_refund(self):
        from django.test import Client, override_settings
        from django.urls import reverse

        from apps.admin_panel.tests.two_step_helpers import staff_login
        from .factories import visible_page_text

        fake = FakeStripe()
        fake.create_status = "pending"
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund()
        refund.refresh_from_db()
        assert (
            self._refund_failed_event(refund) == "own_refund_manual_action_required"
        )
        settle_refund_manually(
            refund_id=refund.pk,
            admin_actor_id=self.scenario.admin.pk,
            settled_amount_minor=refund.provider_amount_minor,
            settlement_reference="BANK-HAND-DOUBLE",
        )
        ledger_count = LedgerTransaction.objects.filter(
            entries__refund_id=refund.pk
        ).distinct().count()

        with self.assertLogs("apps.finance.services", level="ERROR") as logs:
            outcome = apply_refund_observation(
                refund_id=refund.pk,
                result=RefundResult(
                    provider_refund_id=refund.provider_refund_id,
                    succeeded=True,
                    status="succeeded",
                    amount_minor=refund.provider_amount_minor,
                    currency="EUR",
                    payment_intent=self.attempt.provider_payment_id,
                ),
            )
        assert outcome == "provider_refund_after_manual"
        assert any("provider_refund_after_manual" in line for line in logs.output)

        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert refund.failure_code == "provider_refund_after_manual"
        assert refund.requires_manual_action is False
        assert (
            LedgerTransaction.objects.filter(entries__refund_id=refund.pk)
            .distinct()
            .count()
            == ledger_count
        )

        _grant_role(self.scenario.admin, "finance")
        client = Client()
        staff_login(client, self.scenario.admin)
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {
                    "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
                },
            }
        ):
            html = client.get(
                reverse("admin_console:refund-detail", args=[refund.pk])
            ).content.decode()
        assert 'class="say bad"' in html
        text = visible_page_text(html)
        assert "card refund also went through" in text and "paid twice" in text


class RefundTakeOverAndFreshAnswerTests(MoneyTestCase):
    """Items 3 & 4: fresh final answer, take_refund_by_hand, four console faces."""

    def _take_over(self, refund):
        from apps.finance.services import take_refund_by_hand

        return take_refund_by_hand(
            refund_id=refund.pk,
            admin_actor_id=self.scenario.admin.pk,
            reason="Sending it from the bank",
        )

    def test_refused_then_accepted_with_lost_answer_refuses_hand_settle_then_finds_once(
        self,
    ):
        fake = FakeStripe()
        original_request = fake.request

        def refuse_first(method, url, **kwargs):
            if method == "POST" and "/v1/refunds" in url and len(fake.posts()) == 0:
                fake.calls.append({"method": method, "path": "/v1/refunds"})
                return _FakeResponse(
                    {"error": {"code": "insufficient_funds", "message": "try later"}},
                    status_code=400,
                )
            return original_request(method, url, **kwargs)

        fake.request = refuse_first
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
            refund.refresh_from_db()
            assert refund.provider_status == "rejected"

            # Next drive clears `rejected` before calling Stripe; Stripe creates
            # the refund and the reply is lost.
            fake.create_outcome = "timeout_after"
            fake.create_status = "succeeded"
            assert self._drive(refund) == "provider_unavailable"
            refund.refresh_from_db()
            assert refund.provider_status == ""
            assert len(fake.refunds) == 1

            # Hand settlement must be refused because no fresh refusal exists.
            with pytest.raises(RefundNotPermitted):
                settle_refund_manually(
                    refund_id=refund.pk,
                    admin_actor_id=self.scenario.admin.pk,
                    settled_amount_minor=refund.provider_amount_minor,
                    settlement_reference="TOO-SOON",
                )

            # Next drive searches by metadata (`find_refund`) and books once.
            fake.forget_keys()
            assert self._drive(refund) == "succeeded"

        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert refund.provider_refund_id == "re_1"
        assert len(fake.refunds) == 1
        assert (
            LedgerTransaction.objects.filter(
                kind="refund", entries__refund_id=refund.pk
            )
            .distinct()
            .count()
            == 1
        )

    def test_missing_refund_id_is_retried_with_find_refund_not_rejected(self):
        fake = FakeStripe()
        original_request = fake.request

        def drop_id_once(method, url, **kwargs):
            resp = original_request(method, url, **kwargs)
            if method == "POST" and "/v1/refunds" in url and len(fake.posts()) == 1:
                body = deepcopy(resp._body)
                body.pop("id", None)
                return _FakeResponse(body, status_code=200)
            return resp

        fake.request = drop_id_once
        with _patch_services_gateway(_gateway(fake)):
            refund = self._request_refund(1_000)
            refund.refresh_from_db()
            assert refund.provider_status == ""
            assert refund.status == PaymentRefund.Status.PENDING
            assert len(fake.refunds) == 1

            with pytest.raises(RefundNotPermitted):
                settle_refund_manually(
                    refund_id=refund.pk,
                    admin_actor_id=self.scenario.admin.pk,
                    settled_amount_minor=refund.provider_amount_minor,
                    settlement_reference="MISSING-ID",
                )

            assert self._drive(refund) == "succeeded"
        refund.refresh_from_db()
        assert refund.status == PaymentRefund.Status.SUCCEEDED
        assert refund.provider_refund_id == "re_1"
        assert len(fake.refunds) == 1

    def test_take_refund_by_hand_stops_stripe_retries_and_works_on_console_and_apis(
        self,
    ):
        from django.test import Client, override_settings
        from django.urls import reverse

        from apps.admin_panel.models import AdminAuditLog
        from apps.admin_panel.tests.two_step_helpers import staff_login
        from .factories import visible_page_text

        fake = FakeStripe()
        refund = PaymentRefund.objects.create(
            order=self.order,
            attempt=self.attempt,
            amount_eur_cents=500,
            provider_amount_minor=500,
            provider="stripe",
            provider_mode="test",
            provider_status="rejected",
            requires_manual_action=True,
            idempotency_key="rejected-takeover-1",
            reason=PaymentRefund.Reason.ADMIN,
            status=PaymentRefund.Status.PENDING,
        )
        ScheduledJob.objects.create(
            kind=ScheduledJob.Kind.REFUND_RECONCILE,
            key=f"refund_reconcile:{refund.pk}",
            run_at=timezone.now() + timedelta(hours=6),
            payload={"refund_id": refund.pk},
        )

        # Direct manual settlement on `rejected` is now refused.
        with pytest.raises(RefundNotPermitted):
            settle_refund_manually(
                refund_id=refund.pk,
                admin_actor_id=self.scenario.admin.pk,
                settled_amount_minor=500,
                settlement_reference="REF-1",
            )

        # Cannot take over while a drive is running (`PROCESSING`).
        PaymentRefund.objects.filter(pk=refund.pk).update(
            status=PaymentRefund.Status.PROCESSING,
            processing_started_at=timezone.now(),
        )
        with pytest.raises(RefundNotPermitted):
            self._take_over(refund)
        PaymentRefund.objects.filter(pk=refund.pk).update(
            status=PaymentRefund.Status.PENDING,
            processing_started_at=None,
        )

        # Console page shows Face 2 and takes over with audited reason.
        _grant_role(self.scenario.admin, "finance")
        client = Client()
        staff_login(client, self.scenario.admin)
        url = reverse("admin_console:refund-detail", args=[refund.pk])
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {
                    "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
                },
            }
        ):
            page = visible_page_text(client.get(url).content.decode())
            assert "The card refund was refused." in page
            assert "I will send it by hand" in page
            assert "Mark refund settled" not in page

            # Missing reason is refused.
            client.post(url, {"action": "take_by_hand", "reason": "   "})
            refund.refresh_from_db()
            assert refund.provider_status == "rejected"

            # Valid reason takes over and audits.
            resp = client.post(
                url,
                {
                    "action": "take_by_hand",
                    "reason": "Sending SEPA bank transfer today",
                },
            )
            assert resp.status_code == 302

        refund.refresh_from_db()
        assert refund.provider_status == "by_hand"
        job = ScheduledJob.objects.get(key=f"refund_reconcile:{refund.pk}")
        assert job.status == ScheduledJob.Status.SUCCEEDED
        audit = AdminAuditLog.objects.get(
            action="refund.taken_by_hand", target_id=str(refund.pk)
        )
        assert audit.before == {"status": "pending", "provider_status": "rejected"}
        assert audit.after == {"status": "pending", "provider_status": "by_hand"}
        assert audit.actor_id == self.scenario.admin.pk
        assert audit.reason == "Sending SEPA bank transfer today"

        # Calling take_refund_by_hand again is a no-op.
        assert self._take_over(refund).pk == refund.pk

        # A drive on a `by_hand` refund never calls Stripe again.
        with _patch_services_gateway(_gateway(fake)):
            assert self._drive(refund) == "manual_action_required"
        assert fake.calls == []

        # Settle via console with settlement_note -> audited with before + reason.
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {
                    "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
                },
            }
        ):
            resp = client.post(
                url,
                {
                    "action": "settle",
                    "settled_amount_minor": 500,
                    "settlement_reference": "SEPA-BYHAND-1",
                    "settlement_note": "Paid from BNP account",
                    "confirm": "on",
                },
            )
            assert resp.status_code == 302
        settled_audit = AdminAuditLog.objects.get(
            action="refund.manually_settled", target_id=str(refund.pk)
        )
        assert settled_audit.before == {"status": "pending", "provider_status": "by_hand"}
        assert settled_audit.reason == "Paid from BNP account"
        assert settled_audit.after["settled_amount_minor"] == 500

        # Recording it again with another transfer is refused in plain words.
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {
                    "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
                },
            }
        ):
            again = client.post(
                url,
                {
                    "action": "settle",
                    "settled_amount_minor": 500,
                    "settlement_reference": "SEPA-BYHAND-2",
                    "confirm": "on",
                },
                follow=True,
            ).content.decode()
        assert "nothing was recorded" in again
        refund.refresh_from_db()
        assert refund.settlement_reference == "SEPA-BYHAND-1"
        assert AdminAuditLog.objects.filter(action="refund.manually_settled").count() == 1

    def test_refund_page_and_queues_do_not_tell_staff_to_send_while_waiting(self):
        from django.test import Client, override_settings
        from django.urls import reverse

        from apps.admin_helper import resources as helper_resources
        from apps.admin_panel import worklist
        from apps.admin_panel.tests.two_step_helpers import staff_login
        from .factories import visible_page_text

        refund = PaymentRefund.objects.create(
            order=self.order,
            attempt=self.attempt,
            amount_eur_cents=500,
            provider_amount_minor=500,
            provider="stripe",
            provider_mode="test",
            provider_status="pending",
            processing_attempts=8,
            requires_manual_action=True,
            idempotency_key="pending-8-checks",
            reason=PaymentRefund.Reason.ADMIN,
            status=PaymentRefund.Status.PENDING,
        )

        _grant_role(self.scenario.admin, "finance")
        client = Client()
        staff_login(client, self.scenario.admin)
        detail_url = reverse("admin_console:refund-detail", args=[refund.pk])
        list_url = reverse("admin_console:refunds")
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {
                    "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
                },
            }
        ):
            detail_html = client.get(detail_url).content.decode()
            detail_text = visible_page_text(detail_html)
            assert "Do not send this money yet" in detail_text
            assert "The card refund may still arrive." in detail_text
            assert "Record this only after sending" not in detail_text
            assert 'name="action"' not in detail_html
            assert 'name="settled_amount_minor"' not in detail_html
            assert "I will send it by hand" not in detail_text
            assert "Mark refund settled" not in detail_text

            list_text = visible_page_text(client.get(list_url).content.decode())
            assert "Send €5.00 back" not in list_text
            assert "Do not send this money yet" in list_text

            # Helper resource and worklist must not tell staff to send money.
            helper_text = helper_resources._refund_next(refund)
            assert "Do not send money yet" in helper_text
            assert "settle it by hand" not in helper_text
            queue = next(q for q in worklist.QUEUES if q.code == "refunds")
            assert queue.verb != "Settle"
            assert "Only send money when the page says" in queue.next_step

            # Once Stripe answers failed, the page shows the amount to send and form.
            PaymentRefund.objects.filter(pk=refund.pk).update(provider_status="failed")
            after_html = client.get(detail_url).content.decode()
            after_text = visible_page_text(after_html)
            assert "Record this only after sending 5.00 EUR" in after_text
            assert "Mark refund settled" in after_text
            assert 'name="settled_amount_minor"' in after_html


class EarlyReversalAndReleaseGateTests(TransactionTestCase):
    """Item 1: early dispute or outside refund links when payment confirms and gates payouts."""

    reset_sequences = True

    def setUp(self):
        MockGateway.reset()
        _seed_and_enable_stripe()

    def _finish_delivery_and_protection(self, deal):
        from apps.deals.models import Deal

        now = timezone.now()
        Deal.objects.filter(pk=deal.pk).update(
            status="protection_window",
            pickup_confirmed_at=now - timedelta(hours=96),
            delivery_code_available_at=now - timedelta(hours=95),
            delivery_code_released_at=now - timedelta(hours=95),
            delivery_confirmed_at=now - timedelta(hours=72),
            funded_scheduled_arrival_floor_at=now - timedelta(hours=73),
            protection_ends_at=now - timedelta(hours=24),
        )

    def _h4_context(self):
        import base64
        import json
        from contextlib import ExitStack
        from unittest.mock import patch

        from django.test import override_settings

        from apps.finance.tests.test_phase8fh1_foundations import KEYS

        objects = {}

        class Store:
            def require_bucket(self):
                return "payout-test"

            def put(self, key, body, mime):
                objects[key] = body

            def get(self, key):
                return objects[key]

        stack = ExitStack()
        settings_override = {
            **KEYS,
            "PAYOUT_PROFILES_ENABLED": True,
            "PAYOUT_DZD_EXECUTION_ENABLED": True,
            "PAYOUT_DATA_ACTIVE_KEY_ID": "k2",
            "PAYOUT_DATA_KEYRING": json.dumps(
                {"k2": base64.b64encode(b"e" * 32).decode()}
            ),
        }
        stack.enter_context(override_settings(**settings_override))
        stack.enter_context(
            patch("apps.finance.payout_evidence.storage_for", return_value=Store())
        )
        return stack

    def _confirm_capture(
        self,
        attempt: PaymentAttempt,
        *,
        pi_id: str,
        charged_minor: int | None = None,
        charged_currency: str = "",
    ) -> str:
        from apps.finance.services import reconcile_attempt

        return reconcile_attempt(
            attempt_id=attempt.pk,
            outcome="succeeded",
            provider_payment_id=pi_id,
            provider_amount_minor=attempt.provider_amount_minor,
            provider_currency=attempt.payment_currency,
            charged_minor=charged_minor,
            charged_currency=charged_currency,
        )

    def _make_stripe_deal_pending_payment(self, prefix: str):
        from django.test import override_settings

        from apps.finance.models import PayoutMethodVersion, StripePayoutAccount
        from apps.finance.payout_profiles import set_preference
        from .factories import posting_order_for
        from .payout_execution_harness import (
            BANK,
            CONNECTED,
            CONTROLLER_SUMMARY,
            H3_SETTINGS,
            PLATFORM,
            authorise_auto_stripe,
        )

        with override_settings(PAYOUT_PROFILES_ENABLED=False):
            scenario = build_scenario(
                prefix=prefix, reward_eur_cents=6_000, open_request=False
            )
        with override_settings(**H3_SETTINGS):
            authorise_auto_stripe(True)
            method = set_preference(
                actor=scenario.traveler,
                currency="EUR",
                enabled=True,
                country="FR",
                expected_revision=0,
            )
            account = StripePayoutAccount.objects.create(
                traveler=scenario.traveler,
                platform_id=PLATFORM,
                provider_account_id=CONNECTED,
                provider_mode="test",
                declared_country="FR",
                verified_country="FR",
                creation_operation_key=f"acct-{prefix}",
                status="ready",
                transfers_status="active",
                payouts_enabled=True,
                details_submitted=True,
                eur_bank_present=True,
                external_account_id=BANK,
                default_currency="eur",
                controller_summary=dict(CONTROLLER_SUMMARY),
                payout_schedule_interval="manual",
                readiness_checked_at=timezone.now(),
            )
            version = PayoutMethodVersion.objects.create(
                method=method,
                sequence=2,
                rail="stripe_transfer",
                currency="EUR",
                country="FR",
                stripe_account=account,
                policy_version="payout_profile_v1",
                consent_at=timezone.now(),
                created_by=scenario.traveler,
            )
            method.current_version = version
            method.status = "ready"
            method.save(update_fields=["current_version", "status"])
            posting = posting_order_for(scenario.delivery_request)
            attempt = pending_test_capture(posting, provider="stripe")
            return scenario, posting, attempt

    def _make_manual_eur_deal_pending_payment(self, prefix: str):
        from django.test import override_settings

        from apps.finance.tests.test_manual_eur_payouts import (
            _setup_manual_eur_on,
            set_manual_eur_switch,
        )
        from .factories import posting_order_for

        with override_settings(PAYOUT_PROFILES_ENABLED=False):
            scenario = build_scenario(
                prefix=prefix, open_request=False, reward_eur_cents=6_000
            )
        set_manual_eur_switch(True)
        with self._h4_context():
            scenario.traveler.role = "traveler"
            scenario.traveler.save(update_fields=["role"])
            _grant_role(scenario.admin, "finance")
            _grant_role(scenario.outsider, "trust_verification")
            _setup_manual_eur_on(
                scenario.traveler, scenario.admin, scenario.outsider, approve=True
            )
            posting = posting_order_for(scenario.delivery_request)
            attempt = pending_test_capture(posting, provider="stripe")
            return scenario, posting, attempt

    def _dispute_event(self, event_id: str, dispute_id: str, pi_id: str, event_type: str = "charge.dispute.created"):
        return ProviderEvent(
            provider="stripe",
            event_id=event_id,
            event_type=event_type,
            outcome="ignored",
            payload={
                "id": event_id,
                "type": event_type,
                "livemode": False,
                "data": {
                    "object": {
                        "id": dispute_id,
                        "object": "dispute",
                        "payment_intent": pi_id,
                        "charge": f"ch_{pi_id}",
                    }
                },
            },
        )

    def _outside_refund_event(self, event_id: str, refund_id: str, pi_id: str):
        return ProviderEvent(
            provider="stripe",
            event_id=event_id,
            event_type="refund.created",
            outcome="ignored",
            payload={
                "id": event_id,
                "type": "refund.created",
                "livemode": False,
                "data": {
                    "object": {
                        "id": refund_id,
                        "object": "refund",
                        "payment_intent": pi_id,
                        "charge": f"ch_{pi_id}",
                    }
                },
            },
        )

    def test_early_dispute_blocks_auto_and_manual_payout_then_releases_on_win(self):
        from django.core.exceptions import ValidationError
        from django.test import override_settings

        from apps.admin_panel.console_manual_presenter import manual_view
        from apps.finance import payout_manual
        from apps.finance.models import ProviderDispute
        from apps.finance.payout_execution import (
            PayoutBlocked,
            PayoutDeferred,
            execute_payout,
        )
        from apps.finance.payout_release import evaluate_payout_release
        from .payout_execution_harness import H3_SETTINGS

        for rail in ("auto", "manual"):
            with self.subTest(rail=rail):
                if rail == "auto":
                    scenario, _, attempt = self._make_stripe_deal_pending_payment(
                        f"early-dp-{rail}"
                    )
                else:
                    scenario, _, attempt = self._make_manual_eur_deal_pending_payment(
                        f"early-dp-{rail}"
                    )
                pi_id = f"pi_early_dp_{rail}"
                connect = FakeConnect()
                connect.dispute_detail = {
                    "id": f"dp_early_{rail}",
                    "charge": f"ch_{pi_id}",
                    "payment_intent": pi_id,
                    "amount": 2_000,
                    "currency": "USD",
                    "status": "needs_response",
                    "livemode": False,
                }
                # 1. Dispute arrives BEFORE payment is confirmed.
                with _patch_connect(connect):
                    out = apply_provider_event(
                        self._dispute_event(f"evt_dp_{rail}", f"dp_early_{rail}", pi_id)
                    )
                assert out.note == "unknown_dispute_source"
                ev = PaymentProviderEvent.objects.get(provider_event_id=f"evt_dp_{rail}")
                assert ev.processing_result == PaymentProviderEvent.ProcessingResult.IGNORED
                dispute = ProviderDispute.objects.get(provider_object_id=f"dp_early_{rail}")
                assert dispute.source_attempt_id is None
                assert dispute.canonical_amount_eur_cents is None

                # 2. Payment confirms -> on_commit automatically rearms the early dispute.
                assert (
                    self._confirm_capture(
                        attempt,
                        pi_id=pi_id,
                        charged_minor=5_500,
                        charged_currency="USD",
                    )
                    == "applied"
                )
                ev.refresh_from_db()
                assert ev.processing_result == PaymentProviderEvent.ProcessingResult.RECEIVED
                job = ScheduledJob.objects.get(key=f"provider_event_process:{ev.pk}")
                assert job.status == ScheduledJob.Status.PENDING

                # 3. Offer accepted, delivery and protection finish BEFORE the rearmed event runs.
                scenario.delivery_request.refresh_from_db()
                if rail == "auto":
                    with override_settings(**H3_SETTINGS):
                        scenario.accept()
                else:
                    with self._h4_context():
                        scenario.accept()
                payout = Payout.objects.get(deal=scenario.deal)
                self._finish_delivery_and_protection(scenario.deal)
                if rail == "auto":
                    with override_settings(**H3_SETTINGS):
                        assert evaluate_payout_release(deal_id=scenario.deal.pk) == "provider_reversal_unresolved"
                else:
                    with self._h4_context():
                        assert evaluate_payout_release(deal_id=scenario.deal.pk) == "provider_reversal_unresolved"
                # Even if payout were marked eligible, the release gate still stops both rails!
                Payout.objects.filter(pk=payout.pk).update(
                    status="eligible", eligible_at=timezone.now()
                )
                payout.refresh_from_db()
                if rail == "auto":
                    with override_settings(**H3_SETTINGS), pytest.raises(PayoutDeferred) as exc:
                        execute_payout(payout.pk, gateway=FakeConnect())
                    assert exc.value.code == "provider_reversal_unresolved"
                else:
                    _grant_role(scenario.admin, "finance")
                    with self._h4_context():
                        view = manual_view(payout, user=scenario.admin)
                        assert any(
                            b["code"] == "provider_reversal_unresolved"
                            for b in view["blockers"]
                        )
                        with pytest.raises(ValidationError, match="still being checked"):
                            payout_manual.prepare(
                                actor=scenario.admin,
                                payout_id=payout.pk,
                                expected_state_version=payout.state_version,
                            )

                # 4. Now the rearmed event runs -> links dispute, fills canonical euros, opens hold ONCE.
                with _patch_connect(connect):
                    assert jobs.handle_provider_event_process({"event_id": ev.pk}) == "provider_dispute_held"
                dispute.refresh_from_db()
                assert dispute.source_attempt_id == attempt.pk
                expected_eur = -(-(int(attempt.amount_eur_cents) * 2_000) // 5_500)
                assert dispute.canonical_amount_eur_cents == expected_eur
                holds = FinanceHold.objects.filter(
                    source_reference=f"stripe_dispute:dp_early_{rail}",
                    cleared_at__isnull=True,
                )
                assert holds.count() == 1
                assert holds.get().amount_exposure_eur_cents == dispute.canonical_amount_eur_cents

                # Payout still blocked (now by the hold).
                if rail == "auto":
                    with override_settings(**H3_SETTINGS), pytest.raises(PayoutBlocked) as exc:
                        execute_payout(payout.pk, gateway=FakeConnect())
                    assert exc.value.code == "finance_hold_active"
                else:
                    with self._h4_context(), pytest.raises(
                        ValidationError, match="dispute or hold"
                    ):
                        payout_manual.prepare(
                            actor=scenario.admin,
                            payout_id=payout.pk,
                            expected_state_version=payout.state_version,
                        )

                # 5. Dispute won afterwards -> clears hold and payout proceeds.
                connect.dispute_detail["status"] = "won"
                with _patch_connect(connect):
                    won = apply_provider_event(
                        self._dispute_event(
                            f"evt_dp_won_{rail}",
                            f"dp_early_{rail}",
                            pi_id,
                            event_type="charge.dispute.closed",
                        )
                    )
                assert won.note == "provider_dispute_cleared:1"
                assert not active_holds(payout).exists()
                if rail == "auto":
                    with override_settings(**H3_SETTINGS):
                        assert execute_payout(payout.pk, gateway=FakeConnect()) == "transfer_accepted"
                else:
                    with self._h4_context():
                        prepared = payout_manual.prepare(
                            actor=scenario.admin,
                            payout_id=payout.pk,
                            expected_state_version=payout.state_version,
                        )
                        assert prepared.status == "scheduled"

    def test_early_outside_refund_blocks_auto_and_manual_payout_with_one_hold(self):
        from django.core.exceptions import ValidationError
        from django.test import override_settings

        from apps.finance import payout_manual
        from apps.finance.payout_execution import (
            PayoutBlocked,
            PayoutDeferred,
            execute_payout,
        )
        from .payout_execution_harness import H3_SETTINGS

        for rail in ("auto", "manual"):
            with self.subTest(rail=rail):
                if rail == "auto":
                    scenario, _, attempt = self._make_stripe_deal_pending_payment(
                        f"early-rf-{rail}"
                    )
                else:
                    scenario, _, attempt = self._make_manual_eur_deal_pending_payment(
                        f"early-rf-{rail}"
                    )
                pi_id = f"pi_early_rf_{rail}"
                connect = FakeConnect()
                connect.refund_detail = {
                    "id": f"re_ext_{rail}",
                    "charge": f"ch_{pi_id}",
                    "payment_intent": pi_id,
                    "amount": 5_000,
                    "currency": "EUR",
                    "status": "succeeded",
                    "livemode": False,
                }
                with _patch_connect(connect):
                    out = apply_provider_event(
                        self._outside_refund_event(
                            f"evt_rf_{rail}", f"re_ext_{rail}", pi_id
                        )
                    )
                assert out.note == "unknown_refund_source"

                assert self._confirm_capture(attempt, pi_id=pi_id) == "applied"
                ev = PaymentProviderEvent.objects.get(provider_event_id=f"evt_rf_{rail}")
                assert ev.processing_result == PaymentProviderEvent.ProcessingResult.RECEIVED

                scenario.delivery_request.refresh_from_db()
                if rail == "auto":
                    with override_settings(**H3_SETTINGS):
                        scenario.accept()
                else:
                    with self._h4_context():
                        scenario.accept()
                payout = Payout.objects.get(deal=scenario.deal)
                self._finish_delivery_and_protection(scenario.deal)
                Payout.objects.filter(pk=payout.pk).update(
                    status="eligible", eligible_at=timezone.now()
                )
                payout.refresh_from_db()

                if rail == "auto":
                    with override_settings(**H3_SETTINGS), pytest.raises(PayoutDeferred) as exc:
                        execute_payout(payout.pk, gateway=FakeConnect())
                    assert exc.value.code == "provider_reversal_unresolved"
                else:
                    _grant_role(scenario.admin, "finance")
                    with self._h4_context(), pytest.raises(
                        ValidationError, match="still being checked"
                    ):
                        payout_manual.prepare(
                            actor=scenario.admin,
                            payout_id=payout.pk,
                            expected_state_version=payout.state_version,
                        )

                with _patch_connect(connect):
                    assert (
                        jobs.handle_provider_event_process({"event_id": ev.pk})
                        == "external_refund_held"
                    )
                assert (
                    FinanceHold.objects.filter(
                        source_reference=f"stripe_refund:re_ext_{rail}",
                        cleared_at__isnull=True,
                    ).count()
                    == 1
                )
                if rail == "auto":
                    with override_settings(**H3_SETTINGS), pytest.raises(PayoutBlocked) as exc:
                        execute_payout(payout.pk, gateway=FakeConnect())
                    assert exc.value.code == "finance_hold_active"
                else:
                    with self._h4_context(), pytest.raises(
                        ValidationError, match="dispute or hold"
                    ):
                        payout_manual.prepare(
                            actor=scenario.admin,
                            payout_id=payout.pk,
                            expected_state_version=payout.state_version,
                        )

    def test_foreign_event_never_blocks_and_stuck_retryable_blocks(self):
        from django.test import override_settings

        from apps.finance.payout_execution import PayoutDeferred, execute_payout
        from apps.finance.payout_provider_events import has_unresolved_reversal_event
        from apps.finance.payout_release import evaluate_payout_release
        from .payout_execution_harness import H3_SETTINGS

        scenario, posting, attempt = self._make_stripe_deal_pending_payment("foreign-and-retry")
        pi_id = "pi_ours_retry"
        assert self._confirm_capture(attempt, pi_id=pi_id) == "applied"
        scenario.delivery_request.refresh_from_db()
        with override_settings(**H3_SETTINGS):
            scenario.accept()
        payout = Payout.objects.get(deal=scenario.deal)
        self._finish_delivery_and_protection(scenario.deal)

        # Our own refund event, once APPLIED, does not block the payout.
        own_refund = PaymentRefund.objects.create(
            order=posting,
            attempt=attempt,
            amount_eur_cents=100,
            provider_amount_minor=100,
            provider="stripe",
            provider_mode="test",
            provider_refund_id="re_own_applied",
            idempotency_key="own-refund-applied",
            reason=PaymentRefund.Reason.ADMIN,
            status=PaymentRefund.Status.PENDING,
        )
        own_connect = FakeConnect()
        own_connect.refund_detail = {
            "id": own_refund.provider_refund_id,
            "charge": f"ch_{pi_id}",
            "payment_intent": pi_id,
            "amount": 100,
            "currency": "EUR",
            "status": "succeeded",
            "livemode": False,
        }
        with _patch_connect(own_connect):
            own_out = apply_provider_event(
                self._outside_refund_event("evt_own_rf", own_refund.provider_refund_id, pi_id)
            )
        assert own_out.note == "own_refund_succeeded"
        assert (
            PaymentProviderEvent.objects.get(
                provider_event_id="evt_own_rf"
            ).processing_result
            == PaymentProviderEvent.ProcessingResult.APPLIED
        )
        assert has_unresolved_reversal_event(payout) is False

        # Foreign retryable + foreign unknown_source events never block our payout.
        PaymentProviderEvent.objects.create(
            provider="stripe",
            provider_event_id="evt_foreign_retryable",
            provider_mode="test",
            event_type="charge.dispute.created",
            processing_result=PaymentProviderEvent.ProcessingResult.RETRYABLE,
            signature_verified=True,
            payload={
                "id": "evt_foreign_retryable",
                "type": "charge.dispute.created",
                "livemode": False,
                "data": {"object": {"id": "dp_other", "payment_intent": "pi_somebody_else"}},
            },
        )
        PaymentProviderEvent.objects.create(
            provider="stripe",
            provider_event_id="evt_foreign_unknown",
            provider_mode="test",
            event_type="refund.created",
            processing_result=PaymentProviderEvent.ProcessingResult.IGNORED,
            processing_note="unknown_refund_source",
            signature_verified=True,
            payload={
                "id": "evt_foreign_unknown",
                "type": "refund.created",
                "livemode": False,
                "data": {"object": {"id": "re_other", "payment_intent": "pi_somebody_else"}},
            },
        )
        with override_settings(**H3_SETTINGS):
            assert evaluate_payout_release(deal_id=scenario.deal.pk) == "payout_eligible"
            payout.refresh_from_db()

            # Now an event for OUR payment is stuck retryable -> blocks execution.
            PaymentProviderEvent.objects.create(
                provider="stripe",
                provider_event_id="evt_ours_retryable",
                provider_mode="test",
                event_type="charge.dispute.created",
                processing_result=PaymentProviderEvent.ProcessingResult.RETRYABLE,
                signature_verified=True,
                payload={
                    "id": "evt_ours_retryable",
                    "type": "charge.dispute.created",
                    "livemode": False,
                    "data": {"object": {"id": "dp_ours", "payment_intent": pi_id}},
                },
            )
            with pytest.raises(PayoutDeferred) as exc:
                execute_payout(payout.pk, gateway=FakeConnect())
            assert exc.value.code == "provider_reversal_unresolved"

    def test_concurrent_event_processing_and_payment_confirmation_links_without_gap(
        self,
    ):
        from unittest.mock import patch

        from apps.finance import payout_provider_events
        from apps.finance.payout_sweeper import sweep_payouts

        scenario, _, attempt = self._make_stripe_deal_pending_payment("race-link")
        pi_id = "pi_race_1"
        ev = PaymentProviderEvent.objects.create(
            provider="stripe",
            provider_event_id="evt_race_dp",
            provider_mode="test",
            event_type="charge.dispute.created",
            processing_result=PaymentProviderEvent.ProcessingResult.RECEIVED,
            signature_verified=True,
            payload={
                "id": "evt_race_dp",
                "type": "charge.dispute.created",
                "livemode": False,
                "data": {
                    "object": {
                        "id": "dp_race",
                        "object": "dispute",
                        "payment_intent": pi_id,
                    }
                },
            },
        )
        job = ScheduledJob.objects.create(
            kind=ScheduledJob.Kind.PROVIDER_EVENT_PROCESS,
            key=f"provider_event_process:{ev.pk}",
            run_at=timezone.now(),
            payload={"event_id": ev.pk},
        )
        connect = FakeConnect()
        connect.dispute_detail = {
            "id": "dp_race",
            "charge": "",
            "payment_intent": pi_id,
            "amount": 1_500,
            "currency": "EUR",
            "status": "needs_response",
            "livemode": False,
        }

        real_handle = payout_provider_events.handle_platform_event
        confirmed_mid_flight = []

        def confirm_after_event_reads_attempt(record):
            note = real_handle(record)
            if not confirmed_mid_flight:
                confirmed_mid_flight.append(True)
                # Confirm payment WHILE the event is still PROCESSING: the
                # payment's on_commit callback cannot see an IGNORED event yet.
                assert self._confirm_capture(attempt, pi_id=pi_id) == "applied"
            return note

        # Run inside the real job runner (`claim_due_jobs` + `run_job`) so the
        # job is `RUNNING` when the event finishes and wakes itself.
        claimed = jobs.claim_due_jobs(limit=10)
        event_job = next(j for j in claimed if j.pk == job.pk)
        with (
            _patch_connect(connect),
            patch.object(
                payout_provider_events,
                "handle_platform_event",
                side_effect=confirm_after_event_reads_attempt,
            ),
        ):
            assert jobs.run_job(event_job) == "unknown_dispute_source"

        # The end-of-event rearm reset the event to RECEIVED and woke the
        # RUNNING job so `_complete_run` put it back to PENDING.
        ev.refresh_from_db()
        job.refresh_from_db()
        assert ev.processing_result == PaymentProviderEvent.ProcessingResult.RECEIVED
        assert job.status == ScheduledJob.Status.PENDING

        # Next run links the dispute and opens the hold.
        with _patch_connect(connect):
            assert jobs.handle_provider_event_process({"event_id": ev.pk}) == "provider_dispute_held"
        assert FinanceHold.objects.filter(
            source_reference="stripe_dispute:dp_race", cleared_at__isnull=True
        ).exists()

        # Also verify the recurring sweep recovers an unlinked event after a
        # simulated crash between commit and on_commit callback.
        ev_sweep = PaymentProviderEvent.objects.create(
            provider="stripe",
            provider_event_id="evt_sweep_rf",
            provider_mode="test",
            event_type="refund.created",
            processing_result=PaymentProviderEvent.ProcessingResult.IGNORED,
            processing_note="unknown_refund_source",
            signature_verified=True,
            payload={
                "id": "evt_sweep_rf",
                "type": "refund.created",
                "livemode": False,
                "data": {"object": {"id": "re_sweep", "payment_intent": pi_id}},
            },
        )
        assert sweep_payouts()["events"] >= 1
        ev_sweep.refresh_from_db()
        assert ev_sweep.processing_result == PaymentProviderEvent.ProcessingResult.RECEIVED
        assert ScheduledJob.objects.filter(
            key=f"provider_event_process:{ev_sweep.pk}",
            status=ScheduledJob.Status.PENDING,
        ).exists()
